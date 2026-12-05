import Foundation

/// Supported application UI & documentation locales, resolved deterministically from macOS preferred languages.
public enum AppLocale: String, Sendable, Equatable, CaseIterable {
    case english = "en"
    case german = "de"

    /// Active locale derived from `Locale.preferredLanguages` (honors `-AppleLanguages (de)` / `(en)` launch flags).
    public static var current: AppLocale {
        resolved(from: Locale.preferredLanguages)
    }

    /// Resolves the first supported locale (`de*` → `.german`, `en*` → `.english`), falling back to `.english`.
    public static func resolved(from preferredLanguages: [String]) -> AppLocale {
        for raw in preferredLanguages {
            let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower == "de" || lower.hasPrefix("de-") || lower.hasPrefix("de_") {
                return .german
            }
            if lower == "en" || lower.hasPrefix("en-") || lower.hasPrefix("en_") {
                return .english
            }
        }
        return .english
    }
}
