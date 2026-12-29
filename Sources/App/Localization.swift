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

/// "3 أيام متتالية" / "3-day streak", with the Arabic form that fits the number.
func streakText(_ days: Int) -> String {
    let arabic = switch days { case 1: "يوم واحد"; case 2: "يومان متتاليان"; case 3...10: "\(days) أيام متتالية"; default: "\(days) يومًا متتاليًا" }
    return L(arabic, "\(days)-day streak")
}

func L(_ ar: String, _ en: String) -> String { AppLanguage.current == .arabic ? ar : en }
