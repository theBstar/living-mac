// PTYProcess: thin wrapper around SwiftTerm's `LocalProcess` (forkpty(3) +
// dispatch IO). Exposes start/write/terminate plus Combine outputs for
// streamed bytes and lifecycle state changes.
//
// Used by AgentSubprocess (via PTYAgentRuntimeLauncher) to run agent CLIs
// inside a real pseudo-terminal so ANSI escapes, cursor positioning, and
// progress UIs render correctly. Also used by interactive shell sessions
// opened from the WorktreePane "+" tab.

#if canImport(AppKit)

import Foundation
import Combine
import Darwin
import SwiftTerm

public final class PTYProcess {
    public enum State: Equatable {
        case idle
        case running
        case exited(code: Int32)
        case failed(String)
    }

    public let id: String
    public private(set) var state: State = .idle

    public let output = PassthroughSubject<Data, Never>()
    public let stateChanges = PassthroughSubject<State, Never>()

    private var process: LocalProcess!
    private var pendingCols: UInt16 = 120
    private var pendingRows: UInt16 = 32
    private let bridge: Bridge

    public init(id: String) {
        self.id = id
        self.bridge = Bridge()
        // `LocalProcess` keeps a `weak var delegate` — keep `bridge` alive
        // for the PTY's lifetime by holding it on `self`.
        self.process = LocalProcess(delegate: bridge)
        bridge.parent = self
    }

    /// Spawn an executable attached to a PTY at `cwd`. `env` is converted to
    /// the `KEY=value` array form `LocalProcess` expects.
    public func start(
        executable: String,
        args: [String],
        cwd: URL,
        env: [String: String],
        cols: UInt16 = 120,
        rows: UInt16 = 32
    ) {
        pendingCols = cols
        pendingRows = rows
        let envList = env.map { "\($0.key)=\($0.value)" }
        process.startProcess(
            executable: executable,
            args: args,
            environment: envList,
            execName: nil,
            currentDirectory: cwd.path
        )
        state = .running
        stateChanges.send(.running)
    }

    public func write(_ bytes: ArraySlice<UInt8>) {
        process.send(data: bytes)
    }

    public func write(_ string: String) {
        let bytes = Array(string.utf8)
        process.send(data: bytes[...])
    }

    public func resize(cols: UInt16, rows: UInt16) {
        pendingCols = cols
        pendingRows = rows
        guard process.running else { return }
        var size = winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
        _ = PseudoTerminalHelpers.setWinSize(masterPtyDescriptor: process.childfd, windowSize: &size)
    }

    public func terminate() {
        process.terminate()
    }

    public var pid: pid_t { process.shellPid }
    public var isRunning: Bool { process.running }

    /// Bridge object that satisfies SwiftTerm's `LocalProcessDelegate` and
    /// forwards events to the owning `PTYProcess`'s Combine subjects.
    private final class Bridge: NSObject, LocalProcessDelegate {
        weak var parent: PTYProcess?

        func processTerminated(_ source: LocalProcess, exitCode: Int32?) {
            guard let parent = parent else { return }
            // SwiftTerm forwards the raw `wait4`-style status word; decode it
            // the same way `WEXITSTATUS` would, and surface signal-terminated
            // children as `failed`.
            let new: State
            if let raw = exitCode {
                if (raw & 0x7f) == 0 {
                    new = .exited(code: (raw >> 8) & 0xff)
                } else {
                    new = .failed("killed by signal \(raw & 0x7f)")
                }
            } else {
                new = .failed("terminated without exit code")
            }
            parent.state = new
            parent.stateChanges.send(new)
        }

        func dataReceived(slice: ArraySlice<UInt8>) {
            guard let parent = parent else { return }
            let data = Data(slice)
            parent.output.send(data)
        }

        func getWindowSize() -> winsize {
            guard let parent = parent else {
                return winsize(ws_row: 32, ws_col: 120, ws_xpixel: 0, ws_ypixel: 0)
            }
            return winsize(
                ws_row: parent.pendingRows,
                ws_col: parent.pendingCols,
                ws_xpixel: 0, ws_ypixel: 0
            )
        }
    }
}

// MARK: - Launcher

/// PTY-backed implementation of `AgentRuntimeLauncher`. The visible terminal
/// renders the raw byte stream; the `onLine` sidecar only carries structured
/// events (info on start, system on exit/failure). Stdout/stderr lines are
/// NOT forwarded to `onLine` — that would double-display them (once in the
/// terminal, once in the event log).
public final class PTYAgentRuntimeLauncher: AgentRuntimeLauncher {
    public init() {}

    public func launch(
        executable: String,
        args: [String],
        cwd: String,
        env: [String: String],
        onLine: @escaping (TerminalLine) -> Void,
        onExit: @escaping (AgentRuntimeStatus) -> Void
    ) throws -> AgentHandle {
        let pty = PTYProcess(id: UUID().uuidString)

        let invocation = "$ \(executable) \(args.joined(separator: " "))  (cwd: \(cwd))"
        onLine(TerminalLine(kind: .info, text: invocation))

        let cancellable = pty.stateChanges.sink { state in
            switch state {
            case .running:
                break
            case .exited(let code):
                onLine(TerminalLine(kind: .system, text: "[agent exited code \(code)]"))
                onExit(.exited(code: code))
            case .failed(let msg):
                onLine(TerminalLine(kind: .error, text: "[agent failed: \(msg)]"))
                onExit(.crashed(signal: -1))
            case .idle:
                break
            }
        }

        pty.start(
            executable: executable,
            args: args,
            cwd: URL(fileURLWithPath: cwd),
            env: env
        )

        return PTYAgentHandle(pty: pty, cancellable: cancellable)
    }
}

public final class PTYAgentHandle: AgentHandle {
    public let pty: PTYProcess
    private let cancellable: AnyCancellable

    init(pty: PTYProcess, cancellable: AnyCancellable) {
        self.pty = pty
        self.cancellable = cancellable
    }

    public var pid: Int32 { Int32(pty.pid) }
    public var isRunning: Bool { pty.isRunning }

    public func writeStdin(_ s: String) throws {
        let payload = s.hasSuffix("\n") ? s : s + "\n"
        pty.write(payload)
    }

    public func terminate() {
        pty.terminate()
    }
}

#endif
