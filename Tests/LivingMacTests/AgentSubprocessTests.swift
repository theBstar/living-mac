import XCTest
import Combine
@testable import LivingMacCore

final class AgentSubprocessTests: XCTestCase {
    var bag: Set<AnyCancellable> = []

    override func tearDown() { bag.removeAll() }

    func testStartTransitionsToRunningAndPublishesPid() throws {
        let launcher = FakeLauncher()
        launcher.handle = FakeAgentHandle(pid: 4242)
        let sp = AgentSubprocess(taskId: "t1", runtime: .claudeCode, launcher: launcher)

        try sp.start(cwd: "/tmp", args: ["go"])

        guard case .running(let pid) = sp.status else {
            return XCTFail("expected running, got \(sp.status)")
        }
        XCTAssertEqual(pid, 4242)
    }

    func testStdoutLinesArePublishedThroughTerminalLineSubject() throws {
        let launcher = FakeLauncher()
        launcher.handle = FakeAgentHandle(pid: 7)
        let sp = AgentSubprocess(taskId: "t1", runtime: .codex, launcher: launcher)

        var captured: [TerminalLine] = []
        sp.lines.sink { captured.append($0) }.store(in: &bag)
        try sp.start(cwd: "/tmp", args: [])

        launcher.emit(TerminalLine(kind: .stdout, text: "hello"))
        launcher.emit(TerminalLine(kind: .stderr, text: "warn"))

        XCTAssertEqual(captured.count, 2)
        XCTAssertEqual(captured[0].text, "hello")
        XCTAssertEqual(captured[1].kind, .stderr)
    }

    func testCrashTransitionsToCrashed() throws {
        let launcher = FakeLauncher()
        launcher.handle = FakeAgentHandle(pid: 1)
        let sp = AgentSubprocess(taskId: "t1", runtime: .cursor, launcher: launcher)
        try sp.start(cwd: "/tmp", args: [])

        launcher.signalExit(.crashed(signal: 11))

        guard case .crashed(let sig) = sp.status else {
            return XCTFail("expected crashed")
        }
        XCTAssertEqual(sig, 11)
    }

    func testInterventionInputReachesStdin() throws {
        let launcher = FakeLauncher()
        let h = FakeAgentHandle(pid: 1)
        launcher.handle = h
        let sp = AgentSubprocess(taskId: "t1", runtime: .claudeCode, launcher: launcher)
        try sp.start(cwd: "/tmp", args: [])

        try sp.sendIntervention("retry please")

        XCTAssertEqual(h.stdinWrites, ["retry please\n"])
    }

    func testStopCallsTerminate() throws {
        let launcher = FakeLauncher()
        let h = FakeAgentHandle(pid: 1)
        launcher.handle = h
        let sp = AgentSubprocess(taskId: "t1", runtime: .claudeCode, launcher: launcher)
        try sp.start(cwd: "/tmp", args: [])

        sp.stop()

        XCTAssertTrue(h.terminated)
    }

    func testLaunchFailureSurfaces() {
        let launcher = FakeLauncher()
        launcher.shouldFailLaunch = true
        let sp = AgentSubprocess(taskId: "t1", runtime: .claudeCode, launcher: launcher)
        XCTAssertThrowsError(try sp.start(cwd: "/tmp", args: []))
    }

    func testExitedTransitionForCleanExit() throws {
        let launcher = FakeLauncher()
        launcher.handle = FakeAgentHandle(pid: 1)
        let sp = AgentSubprocess(taskId: "t1", runtime: .claudeCode, launcher: launcher)
        try sp.start(cwd: "/tmp", args: [])

        launcher.signalExit(.exited(code: 0))

        guard case .exited(let code) = sp.status else {
            return XCTFail("expected exited")
        }
        XCTAssertEqual(code, 0)
    }
}

// MARK: - Test doubles

final class FakeAgentHandle: AgentHandle {
    var pid: Int32
    var stdinWrites: [String] = []
    var terminated: Bool = false
    var isRunning: Bool = true

    init(pid: Int32) { self.pid = pid }

    func writeStdin(_ s: String) throws {
        let payload = s.hasSuffix("\n") ? s : s + "\n"
        stdinWrites.append(payload)
    }
    func terminate() { terminated = true; isRunning = false }
}

final class FakeLauncher: AgentRuntimeLauncher {
    var handle: FakeAgentHandle?
    var shouldFailLaunch: Bool = false
    private var onLine: ((TerminalLine) -> Void)?
    private var onExit: ((AgentRuntimeStatus) -> Void)?

    func launch(
        executable: String,
        args: [String],
        cwd: String,
        env: [String: String],
        onLine: @escaping (TerminalLine) -> Void,
        onExit: @escaping (AgentRuntimeStatus) -> Void
    ) throws -> AgentHandle {
        if shouldFailLaunch {
            throw NSError(domain: "test", code: -1)
        }
        self.onLine = onLine
        self.onExit = onExit
        return handle!
    }

    func emit(_ line: TerminalLine) { onLine?(line) }
    func signalExit(_ status: AgentRuntimeStatus) { onExit?(status) }
}
