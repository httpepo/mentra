import Foundation
import Security

struct FaceUnlockKeychain {
    enum Account: String {
        case password
        case faces
    }

    var service = "app.mentra.faceunlock"

    func save(_ data: Data, for account: Account) throws {
        try delete(account)
        var attributes = query(account)
        attributes[kSecValueData] = data
        attributes[kSecAttrLabel] = "Mentra Face Unlock (\(account.rawValue))"
        try check(SecItemAdd(attributes as CFDictionary, nil))
    }

    func data(for account: Account) throws -> Data? {
        var query = query(account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return result as? Data
    }

    func contains(_ account: Account) -> Bool {
        var query = query(account)
        query[kSecReturnAttributes] = true
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    func delete(_ account: Account) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func query(_ account: Account) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account.rawValue,
         kSecUseDataProtectionKeychain: false]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}

struct KeychainError: Error, CustomStringConvertible {
    let status: OSStatus
    var description: String { SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)" }
}
