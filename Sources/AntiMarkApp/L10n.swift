import CoreMarkdown
import Foundation

/// Typed localization accessor backed by `en.lproj` and `de.lproj` `Localizable.strings` in the app bundle.
enum L10n {
    static func string(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: .main, value: key, comment: "")
    }

    static func format(_ key: String, _ args: any CVarArg...) -> String {
        let template = string(key)
        return String(format: template, locale: Locale.current, arguments: args)
    }

    static func templateTitle(_ kind: AgenticTemplateKind) -> String {
        switch kind {
        case .structuredPrompt:
            return string("menu.agent.template.structuredPrompt")
        case .preCodeTestMatrix:
            return string("menu.agent.template.preCodeTestMatrix")
        case .agentSkillSkeleton:
            return string("menu.agent.template.agentSkillSkeleton")
        }
    }

    static func compactBundleMetrics(chars: Int, tokens: Int) -> String {
        let c = format("bundle.summary.chars.format", chars.formatted())
        let t = format("bundle.summary.tokens.format", tokens.formatted())
        return "\(c) · \(t)"
    }
}
