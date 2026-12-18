import Foundation
import Security

/// Face Unlock's secrets, stored as generic passwords in the login keychain under one service. The data
/// protection keychain would need entitlements that a locally signed build does not have.
struct FaceUnlockKeychain {
    enum Account: String {
        case password
        case faces
    }

    var service = "app.mentra.faceunlock"

    /// Replaces the item. Deleting it first gives the new item a fresh access list that trusts this build.
    func save(_ data: Data, for account: Account) throws {
        try delete(account)
        var attributes = query(account)
        attributes[kSecValueData] = data
        attributes[kSecAttrLabel] = "Mentra Face Unlock (\(account.rawValue))"
        try check(SecItemAdd(attributes as CFDictionary, nil))
    }

    /// The item's data, or nil when there is none. After Mentra is rebuilt with a new signature, macOS asks
    /// the user once whether this build may read it.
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

    /// Whether the item exists. Reads only its attributes, which never asks the user for access.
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
