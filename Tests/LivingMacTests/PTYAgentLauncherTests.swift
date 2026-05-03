#if canImport(AppKit)
import XCTest
@testable import LivingMacCore

/// Regression: in 0.1.0 the protocol extension `AgentHandle.pty` and the
/// stored `PTYAgentHandle.pty` had the same name, and the extension's
/// `PTYProcess?` return type matched call sites better than the stored
/// non-optional. Result: `AgentSubprocess.pty` recursed into itself
/// (handle?.pty → extension → cast → extension → ...) and SIGSEGV'd on
/// stack overflow the moment the first task dispatched.
final class PTYAgentLauncherTests: XCTestCase {
    func testPTYAgentHandlePtyDoesNotRecurse() throws {
        let launcher = PTYAgentRuntimeLauncher()
        let handle = try launcher.launch(
            executable: "/bin/echo",
            args: ["hi"],
            cwd: NSTemporaryDirectory(),
            env: ["TERM": "xterm-256color"],
            onLine: { _ in },
            onExit: { _ in }
        )
        // The body of these accessors used to stack-overflow before the fix.
        let castHandle = handle as? PTYAgentHandle
        XCTAssertNotNil(castHandle, "PTY launcher must return a PTYAgentHandle")
        let pty = castHandle?.pty
        XCTAssertNotNil(pty, "PTYAgentHandle must expose its underlying PTYProcess")
    }

    func testAgentSubprocessPtyResolvesViaPTYLauncher() throws {
        let sp = AgentSubprocess(taskId: "t1", runtime: .claudeCode,
                                 launcher: PTYAgentRuntimeLauncher())
        try sp.start(cwd: NSTemporaryDirectory(),
                     args: [],
                     extraEnv: [:],
                     executablePath: "/bin/echo")
        XCTAssertNotNil(sp.pty, "PTY-backed subprocess must surface its PTYProcess")
    }
}
#endif
