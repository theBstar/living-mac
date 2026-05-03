// CommandRunner: thin abstraction over arbitrary `/usr/bin/env <exe>` calls
// that MergeService (and tests) depend on. Mirrors GitRunning's shape but
// general so both `git` and `gh` invocations can share a mock in tests.
//
// We keep GitRunning around unchanged because WorktreeManager + its tests
// already use it. CommandRunner is purely additive.

import Foundation

public struct CommandResult: Equatable {
    public let stdout: String
    public let stderr: String
    public let exitCode: Int32

    public init(stdout: String, stderr: String, exitCode: Int32) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }
}

public struct CommandError: Error, Equatable {
    public let executable: String
    public let args: [String]
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(executable: String, args: [String], exitCode: Int32, stdout: String, stderr: String) {
        self.executable = executable
        self.args = args
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public protocol CommandRunning: AnyObject {
    /// Runs `executable` with the given args. Returns stdout on success,
    /// throws ``CommandError`` on non-zero exit.
    /// `stdin` is optional UTF-8 text piped to the child process — useful for
    /// `gh pr create --body-file -` to avoid shell-escaping the body.
    func run(_ executable: String, args: [String], cwd: String?, stdin: String?) throws -> CommandResult
}

public extension CommandRunning {
    func run(_ executable: String, args: [String], cwd: String?) throws -> CommandResult {
        try run(executable, args: args, cwd: cwd, stdin: nil)
    }
}

public final class SystemCommandRunner: CommandRunning {
    public init() {}

    public func run(_ executable: String, args: [String], cwd: String?, stdin: String?) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [executable] + args
        if let cwd = cwd {
            process.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe: Pipe? = (stdin != nil) ? Pipe() : nil
        process.standardOutput = outPipe
        process.standardError = errPipe
        if let inPipe = inPipe {
            process.standardInput = inPipe
        }
        try process.run()
        if let inPipe = inPipe, let stdin = stdin {
            inPipe.fileHandleForWriting.write(Data(stdin.utf8))
            try? inPipe.fileHandleForWriting.close()
        }
        process.waitUntilExit()
        let stdout = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let code = process.terminationStatus
        if code != 0 {
            throw CommandError(executable: executable, args: args, exitCode: code, stdout: stdout, stderr: stderr)
        }
        return CommandResult(stdout: stdout, stderr: stderr, exitCode: code)
    }
}

/// Test double. Records every invocation; returns scripted (stdout, stderr,
/// exitCode) keyed by ``(executable, args[0])`` (the subcommand). Errors thrown
/// when ``errorByCommand`` has an entry for that key.
public final class FakeCommandRunner: CommandRunning {
    public struct Invocation: Equatable {
        public let executable: String
        public let args: [String]
        public let cwd: String?
        public let stdin: String?
    }

    public var invocations: [Invocation] = []

    /// Map from "<executable> <subcommand>" -> stdout to return.
    public var responseByCommand: [String: CommandResult] = [:]

    /// Map from "<executable> <subcommand>" -> error to throw.
    public var errorByCommand: [String: CommandError] = [:]

    /// Sequential stdout responses. Each call to the same key consumes one.
    /// When the queue is empty, falls back to ``responseByCommand``.
    public var responseQueueByCommand: [String: [CommandResult]] = [:]

    public init() {}

    public func run(_ executable: String, args: [String], cwd: String?, stdin: String?) throws -> CommandResult {
        invocations.append(.init(executable: executable, args: args, cwd: cwd, stdin: stdin))
        let key = Self.key(executable: executable, args: args)
        if let err = errorByCommand[key] {
            throw err
        }
        if var queue = responseQueueByCommand[key], !queue.isEmpty {
            let next = queue.removeFirst()
            responseQueueByCommand[key] = queue
            return next
        }
        return responseByCommand[key] ?? CommandResult(stdout: "", stderr: "", exitCode: 0)
    }

    /// Stable key: "git push" / "gh pr create" / etc.
    public static func key(executable: String, args: [String]) -> String {
        guard let first = args.first else { return executable }
        // gh subcommands are "gh pr create" — two-word. git is one-word.
        if executable == "gh", args.count >= 2 {
            return "\(executable) \(first) \(args[1])"
        }
        return "\(executable) \(first)"
    }
}
