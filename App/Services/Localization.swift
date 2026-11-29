import Foundation
import Observation

/// The language the app speaks. "System" follows the Mac's preferred language.
enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system, nl, en
    var id: String { rawValue }

    /// Names are always shown in their own language, so they're findable after a mistake.
    var displayName: String {
        switch self {
        case .system: L("Systeem", "System")
        case .nl: "Nederlands"
        case .en: "English"
        }
    }
}

/// Current language. Views that call `L` re-render automatically when it changes,
/// because reading `isEnglish` is tracked by Observation.
@Observable
final class Localization: @unchecked Sendable {
    static let shared = Localization()

    var language: AppLanguage = .system

    var isEnglish: Bool {
        switch language {
        case .en: return true
        case .nl: return false
        case .system: return !(Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("nl")
        }
    }

    var locale: Locale { Locale(identifier: isEnglish ? "en_GB" : "nl_NL") }
}

/// Picks the Dutch or English text for the current language.
func L(_ nl: String, _ en: String) -> String {
    Localization.shared.isEnglish ? en : nl
}
