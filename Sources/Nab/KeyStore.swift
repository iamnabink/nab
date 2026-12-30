import CryptoKit
import Foundation
import Security

/// The key that encrypts clipboard history, kept in the user's login keychain.
enum KeyStore {
    private static let base: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "Nab",
        kSecAttrAccount: "Clipboard history key",
    ]

    /// Returns nil if the keychain is locked or access was refused, so history is never replaced by mistake.
    static func load() -> SymmetricKey? {
        var query = base
        query[kSecReturnData] = true
        var found: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &found) {
        case errSecSuccess:
            guard let data = found as? Data, data.count == 32 else { return nil }
            return SymmetricKey(data: data)
        case errSecItemNotFound:
            let key = SymmetricKey(size: .bits256)
            var item = base
            item[kSecValueData] = key.withUnsafeBytes { Data($0) }
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? key : nil
        case let status:
            NSLog("Nab: couldn't read the clipboard key: %d", status)
            return nil
        }
    }
}
