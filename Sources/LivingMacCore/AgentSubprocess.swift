// AgentSubprocess: wraps a Foundation Process running the user's locally-
// installed agent CLI inside a worktree. Exposes a Combine publisher for
// stdout/stderr lines and a stdin write API for intervention input.
//
// The spike uses pipes rather than a real pty. Pipes preserve the FULL
// coverage requirement (we capture every byte) and avoid pulling in a node-pty
// equivalent. If the agent CLI insists on a TTY for color etc, we can swap to
// a pseudo-tty in v0+1 without changing the public API of this type.

import Foundation
import Combine

public enum AgentRuntimeStatus: Equatable, Sendable {
    case spawning
    case running(pid: Int32)
    case exited(code: Int32)
    case crashed(signal: Int32)
    case launchFailed(message: String)
}

public protocol AgentRuntimeLauncher: AnyObject {
    /// Launches the runtime. Returns the running pid or throws.
    /// Implementations MUST start a thread/queue that drains the supplied
    /// stdout/stderr pipes line-by-line via `onLine` and signals exit via
    /// `onExit`.
    func launch(
        executable: String,
        args: [String],
        cwd: String,
        env: [String: String],
        onLine: @escaping (TerminalLine) -> Void,
        onExit: @escaping (AgentRuntimeStatus) -> Void
    ) throws -> AgentHandle
}

public protocol AgentHandle: AnyObject {
    var pid: Int32 { get }
    func writeStdin(_ s: String) throws
    func terminate()
    var isRunning: Bool { get }
}

/// Real launcher backed by Foundation.Process.
public final class SystemAgentRuntimeLauncher: AgentRuntimeLauncher {
    public init() {}

    public func launch(
        executable: String,
        args: [String],
        cwd: String,
        env: [String: String],
        onLine: @escaping (TerminalLine) -> Void,
        onExit: @escaping (AgentRuntimeStatus) -> Void
    ) throws -> AgentHandle {
        let p = Process()
        if executable.hasPrefix("/") {
            // Absolute path: invoke directly so we don't depend on the GUI
            // app's PATH (which doesn't include shell-modified entries).
            p.executableURL = URL(fileURLWithPath: executable)
            p.arguments = args
        } else {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = [executable] + args
        }
        p.currentDirectoryURL = URL(fileURLWithPath: cwd)
        p.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        p.standardInput = inPipe

        do {
            try p.run()
        } catch {
            onExit(.launchFailed(message: error.localizedDescription))
            throw error
        }

        let handle = SystemAgentHandle(process: p, stdinPipe: inPipe)

        Self.streamLines(from: outPipe.fileHandleForReading, kind: .stdout, onLine: onLine)
        Self.streamLines(from: errPipe.fileHandleForReading, kind: .stderr, onLine: onLine)

        p.terminationHandler = { proc in
            let reason = proc.terminationReason
            let code = proc.terminationStatus
            if reason == .uncaughtSignal {
                onExit(.crashed(signal: code))
            } else {
                onExit(.exited(code: code))
            }
        }

        return handle
    }

    private static func streamLines(
        from handle: FileHandle,
        kind: TerminalLineKind,
        onLine: @escaping (TerminalLine) -> Void
    ) {
        let queue = DispatchQueue(label: "living.agent.\(kind.rawValue)")
        var buffer = Data()
        handle.readabilityHandler = { fh in
            let chunk = fh.availableData
            if chunk.isEmpty {
                queue.async {
                    if !buffer.isEmpty,
                       let s = String(data: buffer, encoding: .utf8) {
                        onLine(TerminalLine(kind: kind, text: s))
                        buffer.removeAll()
                    }
                }
                fh.readabilityHandler = nil
                return
            }
            queue.async {
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of: 0x0A) {
                    let lineData = buffer.prefix(upTo: nl)
                    buffer.removeSubrange(0...nl)
                    if let s = String(data: lineData, encoding: .utf8) {
                        // Strip trailing \r if present.
                        let trimmed = s.hasSuffix("\r") ? String(s.dropLast()) : s
                        onLine(TerminalLine(kind: kind, text: trimmed))
                    }
                }
            }
        }
    }
}

public final class SystemAgentHandle: AgentHandle {
    private let process: Process
    private let stdinPipe: Pipe

    public init(process: Process, stdinPipe: Pipe) {
        self.process = process
        self.stdinPipe = stdinPipe
    }

    public var pid: Int32 { process.processIdentifier }
    public var isRunning: Bool { process.isRunning }

    public func writeStdin(_ s: String) throws {
        let payload = s.hasSuffix("\n") ? s : s + "\n"
        guard let data = payload.data(using: .utf8) else { return }
        try stdinPipe.fileHandleForWriting.write(contentsOf: data)
    }

    public func terminate() {
        if process.isRunning {
            process.terminate()
        }
    }
}

/// AgentSubprocess is the high-level wrapper UIs interact with. Holds an
/// AgentHandle, publishes stdout/stderr lines, and tracks status transitions.
public final class AgentSubprocess: @unchecked Sendable {
    public let taskId: String
    public let runtime: AgentRuntime
    public let lines = PassthroughSubject<TerminalLine, Never>()
    public let statusEvents = PassthroughSubject<AgentRuntimeStatus, Never>()

    public private(set) var status: AgentRuntimeStatus = .spawning {
        didSet { statusEvents.send(status) }
    }

    private let launcher: AgentRuntimeLauncher
    private var handle: AgentHandle?

    public init(taskId: String, runtime: AgentRuntime, launcher: AgentRuntimeLauncher = SystemAgentRuntimeLauncher()) {
        self.taskId = taskId
        self.runtime = runtime
        self.launcher = launcher
    }

    /// Spawns the agent. Args are passed through unchanged. If
    /// `executablePath` is supplied (recommended in production) we use the
    /// resolved absolute path; otherwise we fall back to PATH lookup via
    /// /usr/bin/env, which only works in `swift run` shells.
    public func start(cwd: String, args: [String], extraEnv: [String: String] = [:], executablePath: String? = nil) throws {
        var env = ProcessInfo.processInfo.environment
        for (k, v) in extraEnv { env[k] = v }

        let onLine: (TerminalLine) -> Void = { [weak self] line in
            self?.lines.send(line)
        }
        let onExit: (AgentRuntimeStatus) -> Void = { [weak self] s in
            self?.status = s
        }

        let exec = executablePath ?? runtime.binaryName
        let h = try launcher.launch(
            executable: exec,
            args: args,
            cwd: cwd,
            env: env,
            onLine: onLine,
            onExit: onExit
        )
        self.handle = h
        self.status = .running(pid: h.pid)
    }

    public func sendIntervention(_ text: String) throws {
        guard let h = handle else { return }
        try h.writeStdin(text)
        lines.send(TerminalLine(kind: .info, text: "$ \(text)"))
    }

    public func stop() {
        handle?.terminate()
    }

    public var pid: Int32? { handle?.pid }
}
