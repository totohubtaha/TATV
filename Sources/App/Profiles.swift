import SwiftUI

/// A person using the app. Favourites, history, hidden sections and the theme belong to the profile.
struct Profile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var avatar = 0
    var photo: String?
    var theme: String?
    var locked = false
}

enum ProfileStore {
    private static var folder: URL {
        let url = URL.applicationSupportDirectory.appending(path: "Profiles")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private static var index: URL { folder.appending(path: "profiles.json") }

    static func load() -> [Profile] {
        (try? Data(contentsOf: index)).flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
    }
    static func save(_ profiles: [Profile]) { try? JSONEncoder().encode(profiles).write(to: index, options: .atomic) }

    static func userFile(_ account: UUID, _ profile: UUID) -> URL { folder.appending(path: "user-\(account.uuidString)-\(profile.uuidString).json") }
    /// Where versions before profiles kept favourites and history.
    static func oldUserFile(_ account: UUID) -> URL { URL.applicationSupportDirectory.appending(path: "user-\(account.uuidString).json") }

    static func savePhoto(_ image: UIImage) -> String? {
        let name = UUID().uuidString + ".jpg"
        guard let data = image.jpegData(compressionQuality: 0.88), (try? data.write(to: folder.appending(path: name), options: .atomic)) != nil else { return nil }
        return name
    }
    static func deletePhoto(_ name: String?) { if let name { try? FileManager.default.removeItem(at: folder.appending(path: name)) } }

    nonisolated(unsafe) private static let photos = NSCache<NSString, UIImage>()
    static func photo(_ name: String) -> UIImage? {
        if let hit = photos.object(forKey: name as NSString) { return hit }
        guard let image = UIImage(contentsOfFile: folder.appending(path: name).path) else { return nil }
        photos.setObject(image, forKey: name as NSString)
        return image
    }
}

struct Avatar {
    let symbol: String
    let top: Color
    let bottom: Color
    private init(_ symbol: String, _ hue: Double) {
        self.symbol = symbol
        top = Color(hue: hue, saturation: 0.62, brightness: 0.92)
        bottom = Color(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.78, brightness: 0.42)
    }
    static let all = [Avatar("cat.fill", 0.54), Avatar("dog.fill", 0.08), Avatar("hare.fill", 0.88), Avatar("bird.fill", 0.45), Avatar("fish.fill", 0.6), Avatar("tortoise.fill", 0.35),
                      Avatar("gamecontroller.fill", 0.74), Avatar("star.fill", 0.13), Avatar("moon.stars.fill", 0.67), Avatar("bolt.fill", 0.03), Avatar("crown.fill", 0.1), Avatar("heart.fill", 0.95)]
}
