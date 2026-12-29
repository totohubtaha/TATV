import CoreText
import SwiftUI

/// The app's typeface. It isn't in the repository: its licence allows it only inside a packaged app,
/// so it is added to the finished build. Without it everything uses the system font.
@MainActor
enum Typeface {
    private(set) static var name: String?

    static func install() {
        var url = Bundle.main.url(forResource: "type", withExtension: "dat")
        #if DEBUG
        if let path = UserDefaults.standard.string(forKey: "testFont") { url = URL(filePath: path) }
        #endif
        if let url, let data = try? Data(contentsOf: url), let provider = CGDataProvider(data: PackedFile.transform(data) as CFData), let font = CGFont(provider),
           CTFontManagerRegisterGraphicsFont(font, nil), let postScript = font.postScriptName as String?, UIFont(name: postScript, size: 12) != nil {
            name = postScript
        }
        #if DEBUG
        if UserDefaults.standard.string(forKey: "testFont") != nil { NSLog("TEST font=%@", name ?? "none") }
        #endif
        guard let name else { return }
        func scaled(_ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont { UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(name: name, size: size) ?? .systemFont(ofSize: size)) }
        // Only the font is set, so the bars keep the system's own glass.
        UINavigationBar.appearance().titleTextAttributes = [.font: scaled(17, .headline)]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: scaled(33, .largeTitle)]
        if let tab = UIFont(name: name, size: 10.5) {
            UITabBarItem.appearance().setTitleTextAttributes([.font: tab], for: .normal)
            UITabBarItem.appearance().setTitleTextAttributes([.font: tab], for: .selected)
        }
    }
    static func size(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }
}

extension Font {
    /// The app typeface at a system text size, following the user's text-size setting.
    @MainActor static func ta(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font {
        if let name = Typeface.name { return .custom(name, size: Typeface.size(style), relativeTo: style) }
        return weight.map { Font.system(style).weight($0) } ?? .system(style)
    }
}
