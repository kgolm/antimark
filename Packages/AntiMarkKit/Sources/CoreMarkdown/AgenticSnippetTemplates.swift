import Foundation

/// Built-in Agentic workflow templates inserted at the active cursor position.
public enum AgenticTemplateKind: String, CaseIterable, Sendable, Equatable, Identifiable {
    case structuredPrompt
    case preCodeTestMatrix
    case agentSkillSkeleton

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .structuredPrompt:
            return "Structured Agent Prompt"
        case .preCodeTestMatrix:
            return "Pre-Code Test Matrix"
        case .agentSkillSkeleton:
            return "Agent Skill / Rule Skeleton"
        }
    }
}

/// Deterministic, UTF-16–accurate template and YAML frontmatter generators for AI agent files.
public enum AgenticSnippetTemplates {
    /// Prepends a minimal, valid YAML frontmatter block (`--- ... ---`) at line 1 if none exists.
    /// Strictly idempotent: if closed frontmatter or an unclosed leading `---` fence is already present,
    /// returns the document unchanged without inserting a duplicate block.
    public static func insertYAMLFrontmatter(
        into text: String,
        suggestedName: String? = nil
    ) -> TextEditResult {
        let analysis = YAMLFrontmatterParser.analyze(text)
        if analysis.hasClosedFrontmatter {
            return TextEditResult(text: text, selection: NSRange(location: 0, length: 0))
        }

        let firstLine = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map(String.init) ?? ""
        let normalizedFirst = firstLine.hasPrefix("\u{FEFF}") ? String(firstLine.dropFirst()) : firstLine
        if YAMLFrontmatterParser.isOpeningFence(normalizedFirst) {
            return TextEditResult(text: text, selection: NSRange(location: 0, length: 0))
        }

        let safeName = sanitizeFrontmatterName(suggestedName)
        let prefix = "---\nname: \(safeName)\ndescription: \"\"\n---\n\n"

        let updated: String
        if text.isEmpty {
            updated = prefix
        } else if text.hasPrefix("\n") {
            updated = "---\nname: \(safeName)\ndescription: \"\"\n---\n" + text
        } else {
            updated = prefix + text
        }

        let nameOffset = ("---\nname: " as NSString).length
        let nameLength = (safeName as NSString).length
        return TextEditResult(
            text: updated,
            selection: NSRange(location: nameOffset, length: nameLength)
        )
    }

    /// Inserts a structured Agentic template snippet at the given UTF-16 `selection`.
    public static func insertTemplate(
        _ kind: AgenticTemplateKind,
        into text: String,
        selection: NSRange,
        suggestedName: String? = nil
    ) -> TextEditResult {
        let nsText = text as NSString
        let safeLoc = min(max(selection.location, 0), nsText.length)
        let safeLen = min(max(selection.length, 0), nsText.length - safeLoc)
        let safeRange = NSRange(location: safeLoc, length: safeLen)

        let rawSnippet: String
        let placeholderToSelect: String
        switch kind {
        case .structuredPrompt:
            rawSnippet = """
            <role>
            You are a senior software engineer.
            </role>

            <context>
            Describe relevant repository state, constraints, and architecture here.
            </context>

            <task>
            State the concrete deliverable and acceptance criteria.
            </task>

            <constraints>
            - Keep changes minimal, deterministic, and well-tested.
            - Do not break existing invariants.
            </constraints>

            <output_format>
            Provide a concise summary of changes, verification results, and open questions.
            </output_format>
            """
            placeholderToSelect = "You are a senior software engineer."

        case .preCodeTestMatrix:
            rawSnippet = """
            | Scenario | Input / Fixture | Expected Artifact / Result | Verified Invariant / Negative Assertion |
            | :--- | :--- | :--- | :--- |
            | **T1 (Unit):** Core happy path | Representative input | Deterministic output | No unexpected side effects |
            | **T2 (Error Path):** Invalid input | Missing or malformed input | Explicit typed error | Never crashes or silently drops data |
            | **T3 (E2E Artifact):** Real disk round-trip | Golden master fixture | Verified output artifact | No internal scheme or home-path leaks |
            | **T4 (Negative):** Protected boundary | Edge-case payload | Boundary preserved | Forbidden output never appears |
            """
            placeholderToSelect = "Core happy path"

        case .agentSkillSkeleton:
            let safeName = sanitizeFrontmatterName(suggestedName)
            let analysis = YAMLFrontmatterParser.analyze(text)
            let includeFrontmatter = !analysis.hasClosedFrontmatter && safeRange.location == 0
            let header = includeFrontmatter
                ? "---\nname: \(safeName)\ndescription: \"Describe when this skill or rule applies.\"\n---\n\n"
                : ""
            rawSnippet = """
            \(header)# \(safeName)

            <instructions>
            1. Inspect relevant files before proposing changes.
            2. Verify all changes against automated tests.
            </instructions>

            <constraints>
            - Preserve existing formatting and public contracts.
            </constraints>

            <example>
            Input → Expected output
            </example>
            """
            placeholderToSelect = includeFrontmatter ? safeName : "Inspect relevant files before proposing changes."
        }

        // Ensure block templates begin on a clean line when inserted mid-line
        let needsLeadingNewline = safeRange.location > 0
            && nsText.substring(with: NSRange(location: safeRange.location - 1, length: 1)) != "\n"
        let needsTrailingNewline = (safeRange.location + safeRange.length) < nsText.length
            && nsText.substring(with: NSRange(location: safeRange.location + safeRange.length, length: 1)) != "\n"

        var insertion = ""
        if needsLeadingNewline { insertion.append("\n") }
        insertion.append(rawSnippet)
        if needsTrailingNewline { insertion.append("\n") }

        let updated = nsText.replacingCharacters(in: safeRange, with: insertion)
        let nsInsertion = insertion as NSString
        let placeholderRange = nsInsertion.range(of: placeholderToSelect)
        let finalSelection: NSRange
        if placeholderRange.location != NSNotFound {
            finalSelection = NSRange(
                location: safeRange.location + placeholderRange.location,
                length: placeholderRange.length
            )
        } else {
            finalSelection = NSRange(location: safeRange.location + nsInsertion.length, length: 0)
        }

        return TextEditResult(text: updated, selection: finalSelection)
    }

    private static func sanitizeFrontmatterName(_ raw: String?) -> String {
        guard let raw else { return "untitled" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "untitled" }
        // Keep clean slug-like characters safe as an unquoted YAML scalar
        let filtered = trimmed.replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return filtered.isEmpty ? "untitled" : filtered
    }
}
