import XCTest
@testable import LivingMacCore

final class RuntimeDetectorTests: XCTestCase {
    func testCursorAlwaysComingSoon() {
        let info = RuntimeDetector.detect(.cursor)
        XCTAssertNil(info.path)
        XCTAssertEqual(info.installHint, "Coming soon")
        XCTAssertFalse(info.isInstalled)
    }

    func testBinaryNamesUseCanonical() {
        XCTAssertEqual(RuntimeDetector.binaryName(for: .claudeCode), "claude")
        XCTAssertEqual(RuntimeDetector.binaryName(for: .codex), "codex")
    }

    func testInstallHintsAreNonEmpty() {
        for r in AgentRuntime.allCases {
            XCTAssertFalse(RuntimeDetector.installHint(for: r).isEmpty)
        }
    }

    func testDetectAllReturnsEntryForEveryRuntime() {
        let all = RuntimeDetector.detectAll()
        for r in AgentRuntime.allCases {
            XCTAssertNotNil(all[r], "missing entry for \(r)")
        }
    }

    func testSupportedRuntimesExcludeCursor() {
        XCTAssertFalse(RuntimeDetector.supportedRuntimes.contains(.cursor))
    }
}
