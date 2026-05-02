// KeychainAuth: stores/retrieves the Living MCP API key in the macOS Keychain.
//
// In production we use Security.framework's SecItem* APIs. For unit tests we
// inject an in-memory backend so tests don't pollute the real Keychain.

import Foundation
#if canImport(Security)
import Security
#endif

public protocol KeychainBackend: AnyObject {
    func set(service: String, account: String, value: String) throws
    func get(service: String, account: String) -> String?
    func delete(service: String, account: String) throws
}

public final class InMemoryKeychainBackend: KeychainBackend {
    private struct Key: Hashable { let service: String; let account: String }
    private var store: [Key: String] = [:]
    public init() {}
    public func set(service: String, account: String, value: String) {
        store[Key(service: service, account: account)] = value
    }
    public func get(service: String, account: String) -> String? {
        store[Key(service: service, account: account)]
    }
    public func delete(service: String, account: String) {
        store.removeValue(forKey: Key(service: service, account: account))
    }
}

#if canImport(Security)
public final class SecKeychainBackend: KeychainBackend {
    public init() {}

    public func set(service: String, account: String, value: String) throws {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        // Try update first; if not found, add.
        let updateAttrs: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, updateAttrs as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(addStatus))
            }
        } else if status != errSecSuccess {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public func get(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func delete(service: String, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}
#endif

public final class KeychainAuth: TokenProvider {
    public static let defaultService = "team.numen.living"
    public static let defaultAccount = "mcp-api-key"

    public let service: String
    public let account: String
    private let backend: KeychainBackend

    public init(
        service: String = KeychainAuth.defaultService,
        account: String = KeychainAuth.defaultAccount,
        backend: KeychainBackend
    ) {
        self.service = service
        self.account = account
        self.backend = backend
    }

    public func storeToken(_ token: String) throws {
        try backend.set(service: service, account: account, value: token)
    }

    public func getToken() -> String? {
        backend.get(service: service, account: account)
    }

    /// Replaces an existing token. Same as storeToken but explicit at call site.
    public func rotateToken(_ newToken: String) throws {
        try backend.set(service: service, account: account, value: newToken)
    }

    public func clear() throws {
        try backend.delete(service: service, account: account)
    }

    /// Parses `living://auth/callback?token=...` and stores the token.
    /// Returns the stored token on success; nil if the URL didn't match.
    @discardableResult
    public func handleCallbackURL(_ url: URL) throws -> String? {
        guard url.scheme == "living",
              url.host == "auth",
              url.path == "/callback" else {
            return nil
        }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let token = comps?.queryItems?.first(where: { $0.name == "token" })?.value,
              !token.isEmpty else {
            return nil
        }
        try storeToken(token)
        return token
    }
}
