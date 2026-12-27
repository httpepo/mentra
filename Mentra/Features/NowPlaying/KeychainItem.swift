import Foundation
import Security

struct KeychainItem: Sendable {
    let service: String
    let account: String
    let label: String

    func read() -> String? {
        var query = item
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status != errSecSuccess, status != errSecItemNotFound { NSLog("Mentra: reading \(label) failed: \(status)") }
        return (result as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }

    func save(_ value: String) {
        let data = Data(value.utf8)
        var status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = item
            add[kSecValueData] = data
            add[kSecAttrLabel] = label
            status = SecItemAdd(add as CFDictionary, nil)
        }
        if status != errSecSuccess { NSLog("Mentra: saving \(label) failed: \(status)") }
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
