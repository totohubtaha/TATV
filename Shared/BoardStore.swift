import Foundation
import Security

/// Hands the board from the app to its widgets.
///
/// An install signed with someone's own certificate may not have the app group the app was built with, or any group at all.
/// So the groups are read from the signing profile, and the Keychain, which many signers share between the two, is the fallback.
enum BoardStore {
    private static let service = "app.taplus.tatv.board"
    private static let name = "board.json"

    private static func groups() -> [String] {
        var found = ["group.app.taplus.tatv"]
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url),
           let from = data.range(of: Data("<?xml".utf8)), let to = data.range(of: Data("</plist>".utf8), in: from.lowerBound..<data.endIndex),
           let profile = try? PropertyListSerialization.propertyList(from: data[from.lowerBound..<to.upperBound], format: nil) as? [String: Any],
           let rights = profile["Entitlements"] as? [String: Any], let listed = rights["com.apple.security.application-groups"] as? [String] {
            found += listed.filter { !$0.contains("*") && !found.contains($0) }
        }
        return found
    }
    private static func files() -> [URL] {
        groups().compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)?.appending(path: name) }
    }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "board"]
    }

    static func save(_ board: WidgetBoard) {
        if let data = try? JSONEncoder().encode(board) {
            for file in files() { try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        }
        guard let small = try? JSONEncoder().encode(board.trimmed(to: 90_000)) else { return }
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = small
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
    #if DEBUG
    static var report: String {
        var out: CFTypeRef?
        return "groups=\(files().count) readable=\(files().filter { FileManager.default.isReadableFile(atPath: $0.path) }.count) keychain=\(SecItemCopyMatching(query as CFDictionary, &out))"
    }
    #endif
    static func load() -> WidgetBoard? {
        for file in files() {
            if let data = try? Data(contentsOf: file), let board = try? JSONDecoder().decode(WidgetBoard.self, from: data) { return board }
        }
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetBoard.self, from: data)
    }
}
