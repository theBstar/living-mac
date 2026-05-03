// CrashReporter: writes uncaught exceptions and fatal signals to
// ~/Library/Logs/Living/crash.log so users can share a stack trace
// instead of "the app crashed".
//
// Mac apps don't get a free crash log surface like iOS — when SIGSEGV /
// SIGABRT fires, the system writes a `.ips` to ~/Library/Logs/DiagnosticReports
// but most users won't know to look there. This module appends a compact
// human-readable line plus the call stack to a known path on every crash.
//
// Install once at app launch (LivingMacApp.init).

import Foundation
import Darwin

// Top-level @convention(c) handlers — NSSetUncaughtExceptionHandler and
// signal(2) require C function pointers, which cannot capture context.
private func livingExceptionHandler(_ exception: NSException) {
    CrashReporter.recordException(exception)
}

private func livingSignalHandler(_ sig: Int32) {
    CrashReporter.handleSignal(sig)
}

enum CrashReporter {
    static let logURL: URL = {
        let logs = FileManager.default
            .urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs/Living", isDirectory: true)
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        return logs.appendingPathComponent("crash.log")
    }()

    static func install() {
        NSSetUncaughtExceptionHandler(livingExceptionHandler)
        for sig in [SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGPIPE] {
            signal(sig, livingSignalHandler)
        }
        append("[\(timestamp())] CrashReporter installed (pid \(getpid()))\n")
    }

    fileprivate static func recordException(_ exception: NSException) {
        let stack = exception.callStackSymbols.joined(separator: "\n  ")
        let entry = """
        [\(timestamp())] UNCAUGHT NSException
          name:     \(exception.name.rawValue)
          reason:   \(exception.reason ?? "(no reason)")
          userInfo: \(exception.userInfo ?? [:])
          stack:
          \(stack)

        """
        append(entry)
    }

    fileprivate static func handleSignal(_ sig: Int32) {
        let name: String
        switch sig {
        case SIGSEGV: name = "SIGSEGV"
        case SIGABRT: name = "SIGABRT"
        case SIGBUS:  name = "SIGBUS"
        case SIGILL:  name = "SIGILL"
        case SIGFPE:  name = "SIGFPE"
        case SIGPIPE: name = "SIGPIPE"
        default:      name = "signal \(sig)"
        }
        let stack = Thread.callStackSymbols.joined(separator: "\n  ")
        let entry = """
        [\(timestamp())] FATAL \(name) (signal \(sig))
          thread: \(Thread.current)
          stack:
          \(stack)

        """
        append(entry)
        // Re-raise so the system still produces a .ips diagnostic.
        signal(sig, SIG_DFL)
        raise(sig)
    }

    fileprivate static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    fileprivate static func timestamp() -> String { formatter.string(from: Date()) }

    fileprivate static func append(_ s: String) {
        guard let data = s.data(using: .utf8) else { return }
        if !FileManager.default.fileExists(atPath: logURL.path) {
            try? data.write(to: logURL)
            return
        }
        if let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
    }
}
