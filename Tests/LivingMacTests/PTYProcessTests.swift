#if canImport(AppKit)
import XCTest
import Combine
@testable import LivingMacCore

final class PTYProcessTests: XCTestCase {
    var bag: Set<AnyCancellable> = []

    override func tearDown() {
        bag.removeAll()
        super.tearDown()
    }

    func testEchoEmitsBytesAndExitsCleanly() throws {
        let pty = PTYProcess(id: "t")
        let outExp = expectation(description: "received output")
        let exitExp = expectation(description: "exited cleanly")

        var buffer = Data()
        pty.output.sink { data in
            buffer.append(data)
            if buffer.contains(where: { $0 == 0x68 }) /* 'h' */ {
                outExp.fulfill()
            }
        }.store(in: &bag)

        pty.stateChanges.sink { state in
            if case .exited = state { exitExp.fulfill() }
        }.store(in: &bag)

        let tmp = FileManager.default.temporaryDirectory
        pty.start(
            executable: "/bin/echo",
            args: ["hello"],
            cwd: tmp,
            env: ["TERM": "xterm-256color"]
        )

        wait(for: [outExp, exitExp], timeout: 5.0)
        let s = String(data: buffer, encoding: .utf8) ?? ""
        XCTAssertTrue(s.contains("hello"), "expected echoed 'hello' in PTY output, got: \(s)")
    }

    func testNonZeroExitCodeIsCaptured() {
        let pty = PTYProcess(id: "t")
        let exitExp = expectation(description: "non-zero exit")

        pty.stateChanges.sink { state in
            if case .exited(let code) = state {
                XCTAssertEqual(code, 7)
                exitExp.fulfill()
            }
        }.store(in: &bag)

        pty.start(
            executable: "/bin/sh",
            args: ["-c", "exit 7"],
            cwd: FileManager.default.temporaryDirectory,
            env: ["TERM": "xterm-256color"]
        )

        wait(for: [exitExp], timeout: 5.0)
    }

    func testWriteToCatRoundtrips() {
        let pty = PTYProcess(id: "t")
        let echoExp = expectation(description: "saw ping echo")

        var buffer = Data()
        var fulfilled = false
        pty.output.sink { data in
            buffer.append(data)
            if !fulfilled,
               let s = String(data: buffer, encoding: .utf8),
               s.contains("ping") {
                fulfilled = true
                echoExp.fulfill()
            }
        }.store(in: &bag)

        pty.start(
            executable: "/bin/cat",
            args: [],
            cwd: FileManager.default.temporaryDirectory,
            env: ["TERM": "xterm-256color"]
        )

        // Give cat a moment to attach to the PTY before writing.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
            pty.write("ping\n")
        }

        wait(for: [echoExp], timeout: 5.0)
        pty.terminate()
    }
}
#endif
