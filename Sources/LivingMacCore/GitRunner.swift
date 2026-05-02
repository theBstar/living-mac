// Thin abstraction over `git` invocations that WorktreeManager (and tests)
// depend on. The real impl shells out to /usr/bin/env git; tests inject a fake.

import Foundation

public protocol GitRunning: AnyObject {
    func run(_ args: [String], cwd: String?) throws -> String
}

public struct GitError: Error, Equatable {
    public let exitCode: Int32
    public let stderr: String
    public init(exitCode: Int32, stderr: String) {
        self.exitCode = exitCode
        self.stderr = stderr
    }
}

public final class SystemGitRunner: GitRunning {
    public init() {}

    public func run(_ args: [String], cwd: String?) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git"] + args
        if let cwd = cwd {
            process.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        try process.run()
        process.waitUntilExit()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        let stdout = String(data: outData, encoding: .utf8) ?? ""
        let stderr = String(data: errData, encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            throw GitError(exitCode: process.terminationStatus, stderr: stderr)
        }
        return stdout
    }
}

/// In-memory fake for unit tests. Records every invocation and returns scripted
/// stdout / errors keyed by the first arg.
public final class FakeGitRunner: GitRunning {
    public struct Invocation: Equatable {
        public let args: [String]
        public let cwd: String?
    }

    public var invocations: [Invocation] = []
    public var stdoutByCommand: [String: String] = [:]
    public var errorByCommand: [String: GitError] = [:]
    /// Sequential errors keyed by command (consumed in order). Useful for
    /// simulating a branch collision: first invocation fails, second succeeds.
    public var errorQueueByCommand: [String: [GitError]] = [:]

    public init() {}

    public func run(_ args: [String], cwd: String?) throws -> String {
        invocations.append(.init(args: args, cwd: cwd))
        let key = args.first ?? ""
        if var queue = errorQueueByCommand[key], !queue.isEmpty {
            let next = queue.removeFirst()
            errorQueueByCommand[key] = queue
            throw next
        }
        if let err = errorByCommand[key] { throw err }
        return stdoutByCommand[key] ?? ""
    }
}
