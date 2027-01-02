import CoreMarkdown
import Foundation

/// Lightweight localization helper for `AntiMarkiOS` (EN & DE).
enum iOSL10n {
    static func string(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: .main, value: key, comment: "")
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        let format = string(key)
        return String(format: format, locale: .current, arguments: arguments)
    }

    static func templateTitle(_ kind: AgenticTemplateKind) -> String {
        switch kind {
        case .structuredPrompt:
            return string("agent.template.structuredPrompt")
        case .preCodeTestMatrix:
            return string("agent.template.preCodeTestMatrix")
        case .agentSkillSkeleton:
            return string("agent.template.agentSkillSkeleton")
        }
    }
}
