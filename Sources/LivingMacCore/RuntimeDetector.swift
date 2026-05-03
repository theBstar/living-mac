// RuntimeDetector: locate the absolute path of installed agent CLIs.
//
// GUI-launched .app bundles do NOT inherit the user's shell PATH. Spawning
// `claude` or `codex` via /usr/bin/env relies on PATH and silently fails when
// the app is launched from Finder. We resolve the absolute path once at
// startup and pass it directly to Foundation.Process.

import Foundation

public struct RuntimeInfo: Equatable, Sendable {
    public let runtime: AgentRuntime
    public let path: String?
    public let version: String?
    public let installHint: String

    public init(runtime: AgentRuntime, path: String?, version: String?, installHint: String) {
        self.runtime = runtime
        self.path = path
        self.version = version
        self.installHint = installHint
    }

    public var isInstalled: Bool { path != nil }
}

public enum RuntimeDetector {
    /// Runtimes whose absence should block onboarding dismissal. Cursor is
    /// "coming soon" — we don't gate on it.
    public static let supportedRuntimes: [AgentRuntime] = [.claudeCode, .codex]

    public static func detectAll() -> [AgentRuntime: RuntimeInfo] {
        var out: [AgentRuntime: RuntimeInfo] = [:]
        for r in AgentRuntime.allCases {
            out[r] = detect(r)
        }
        return out
    }

    public static func detect(_ runtime: AgentRuntime) -> RuntimeInfo {
        let hint = installHint(for: runtime)
        if runtime == .cursor {
            // Cursor has no stable headless CLI yet.
            return RuntimeInfo(runtime: runtime, path: nil, version: nil, installHint: hint)
        }
        guard let path = resolvePath(for: runtime) else {
            return RuntimeInfo(runtime: runtime, path: nil, version: nil, installHint: hint)
        }
        let version = runVersion(at: path)
        return RuntimeInfo(runtime: runtime, path: path, version: version, installHint: hint)
    }

    /// Search order documented inline. Returns the first existing, executable
    /// path. Falls back to a login-shell `which` to pick up paths added by the
    /// user's shell rc that GUI apps cannot see.
    static func resolvePath(for runtime: AgentRuntime) -> String? {
        let name = binaryName(for: runtime)
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        var candidates: [String] = []
        switch runtime {
        case .claudeCode:
            candidates.append("\(home)/.claude/local/claude")
        case .codex:
            candidates.append("\(home)/.codex/bin/\(name)")
        default:
            break
        }
        candidates.append("/opt/homebrew/bin/\(name)")
        candidates.append("/usr/local/bin/\(name)")
        candidates.append("\(home)/.local/bin/\(name)")

        for c in candidates {
            if isExecutable(c) { return c }
        }

        // Last resort: ask a login zsh, which sources ~/.zshrc and exposes
        // anything the user installed via volta/nvm/asdf/mise/etc.
        if let viaShell = whichViaLoginShell(name), isExecutable(viaShell) {
            return viaShell
        }
        return nil
    }

    static func binaryName(for runtime: AgentRuntime) -> String {
        switch runtime {
        case .claudeCode: return "claude"
        case .codex: return "codex"
        case .cursor: return "cursor-agent"
        }
    }

    public static func installHint(for runtime: AgentRuntime) -> String {
        switch runtime {
        case .claudeCode: return "https://docs.claude.com/claude-code/quickstart"
        case .codex: return "https://github.com/openai/codex"
        case .cursor: return "Coming soon"
        }
    }

    private static func isExecutable(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        let fm = FileManager.default
        guard fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else { return false }
        return fm.isExecutableFile(atPath: path)
    }

    private static func whichViaLoginShell(_ name: String) -> String? {
        runProcess(executable: "/bin/zsh", args: ["-lc", "command -v \(name)"], timeout: 2.0)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func runVersion(at path: String) -> String? {
        runProcess(executable: path, args: ["--version"], timeout: 2.0)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0.split(separator: "\n").first.map(String.init) }
    }

    private static func runProcess(executable: String, args: [String], timeout: TimeInterval) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        let out = Pipe()
        let err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return nil }

        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if p.isRunning {
            p.terminate()
            return nil
        }
        let data = (try? out.fileHandleForReading.readToEnd()) ?? Data()
        return String(data: data, encoding: .utf8)
    }
}
