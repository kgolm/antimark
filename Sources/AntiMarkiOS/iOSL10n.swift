import Foundation

/// Typed localization accessor backed by `en.lproj` and `de.lproj` in the iOS/iPadOS app bundle.
enum iOSL10n {
    static func string(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: .main, value: key, comment: "")
    }

    static func format(_ key: String, _ args: any CVarArg...) -> String {
        let template = string(key)
        return String(format: template, locale: Locale.current, arguments: args)
    }
}
