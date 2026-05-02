import XCTest
@testable import LivingMacCore

final class KeychainAuthTests: XCTestCase {
    func testStoreAndRetrieve() throws {
        let backend = InMemoryKeychainBackend()
        let auth = KeychainAuth(backend: backend)

        try auth.storeToken("secret-1")

        XCTAssertEqual(auth.getToken(), "secret-1")
    }

    func testRotateReplacesToken() throws {
        let backend = InMemoryKeychainBackend()
        let auth = KeychainAuth(backend: backend)
        try auth.storeToken("old")

        try auth.rotateToken("new")

        XCTAssertEqual(auth.getToken(), "new")
    }

    func testGetTokenReturnsNilWhenAbsent() {
        let backend = InMemoryKeychainBackend()
        let auth = KeychainAuth(backend: backend)
        XCTAssertNil(auth.getToken())
    }

    func testClearRemovesToken() throws {
        let backend = InMemoryKeychainBackend()
        let auth = KeychainAuth(backend: backend)
        try auth.storeToken("x")
        try auth.clear()
        XCTAssertNil(auth.getToken())
    }

    func testHandleCallbackURLStoresToken() throws {
        let backend = InMemoryKeychainBackend()
        let auth = KeychainAuth(backend: backend)
        let url = URL(string: "living://auth/callback?token=abc123")!

        let stored = try auth.handleCallbackURL(url)

        XCTAssertEqual(stored, "abc123")
        XCTAssertEqual(auth.getToken(), "abc123")
    }

    func testHandleCallbackURLIgnoresWrongScheme() throws {
        let backend = InMemoryKeychainBackend()
        let auth = KeychainAuth(backend: backend)
        let url = URL(string: "https://example.com/auth/callback?token=abc")!

        let stored = try auth.handleCallbackURL(url)

        XCTAssertNil(stored)
        XCTAssertNil(auth.getToken())
    }

    func testHandleCallbackURLIgnoresMissingToken() throws {
        let backend = InMemoryKeychainBackend()
        let auth = KeychainAuth(backend: backend)
        let url = URL(string: "living://auth/callback?other=value")!

        let stored = try auth.handleCallbackURL(url)

        XCTAssertNil(stored)
    }
}
