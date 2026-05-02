import XCTest
@testable import LivingMacCore

final class ModelsTests: XCTestCase {
    func testSlugifyBasic() {
        XCTAssertEqual(slugify("Fix the login bug"), "fix-the-login-bug")
    }

    func testSlugifyStripsLeadingTrailingDashes() {
        XCTAssertEqual(slugify("  --hello world!--  "), "hello-world")
    }

    func testSlugifyEmpty() {
        XCTAssertEqual(slugify("!!!!"), "task")
    }

    func testSlugifyTruncatesLong() {
        let s = String(repeating: "a", count: 80)
        XCTAssertLessThanOrEqual(slugify(s).count, 40)
    }

    func testAnyCodableRoundTripsObject() throws {
        let payload: [String: AnyCodable] = [
            "n": AnyCodable(42),
            "s": AnyCodable("hi"),
            "b": AnyCodable(true)
        ]
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode([String: AnyCodable].self, from: data)
        XCTAssertEqual(decoded, payload)
    }
}
