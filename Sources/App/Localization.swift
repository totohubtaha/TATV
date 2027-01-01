import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case arabic = "ar", english = "en"
    var id: String { rawValue }
    var label: String { self == .arabic ? "العربية" : "English" }

    static var current: AppLanguage {
        get {
            if let saved = UserDefaults.standard.string(forKey: "language").flatMap(AppLanguage.init) { return saved }
            return Locale.preferredLanguages.first?.hasPrefix("ar") == true ? .arabic : .english
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "language") }
    }
    var locale: Locale { Locale(identifier: self == .arabic ? "ar@numbers=latn" : "en") }
}

enum Brand { static let name = "TA TV" }

func L(_ ar: String, _ en: String) -> String { AppLanguage.current == .arabic ? ar : en }
