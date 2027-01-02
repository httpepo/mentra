import Foundation
import Security

struct KeychainItem: Sendable {
    let service: String
    let account: String
    let label: String

    func load() throws -> Data? {
        var query = item
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return data
    }

    func store(_ data: Data) throws {
        var status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = item
            add[kSecValueData] = data
            add[kSecAttrLabel] = label
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func read() -> String? {
        do {
            return try load().flatMap { String(data: $0, encoding: .utf8) }
        } catch {
            NSLog("Mentra: reading \(label) failed: \(error)")
            return nil
        }
    }

    func save(_ value: String) {
        do { try store(Data(value.utf8)) } catch { NSLog("Mentra: saving \(label) failed: \(error)") }
    }

    func delete() {
        let status = SecItemDelete(item as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound { NSLog("Mentra: removing \(label) failed: \(status)") }
    }

    private var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: "\(Bundle.main.bundleIdentifier ?? "app.mentra.Mentra").\(service)",
         kSecAttrAccount: account]
    }
}
