import Foundation
import Security

/// Accounts live in the Keychain. Some re-signed installs have no usable Keychain access,
/// so a protected file inside the app container is the fallback.
enum AccountStore {
    private static let service = "app.taplus.tatv.accounts"
    private static var file: URL {
        let dir = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "accounts.dat")
    }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "all"]
    }

    static func load() -> [Account] {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        let data = SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : try? Data(contentsOf: file)
        return data.flatMap { try? JSONDecoder().decode([Account].self, from: $0) } ?? []
    }

    static func save(_ accounts: [Account]) {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(q as CFDictionary, nil) == errSecSuccess {
            try? FileManager.default.removeItem(at: file)
        } else {
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var url = file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
    }
}
