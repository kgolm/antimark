import Foundation

/// Deterministically recovers clean GFM Markdown from flattened plain-text / DOCX / Apple Pages / PDF re-imports
/// while strictly preserving YAML frontmatter, fenced code blocks, semantic XML tag lines, tables, headings,
/// blockquotes, attachment links, single CLI flags (`-v`, `-42`), and intentional Apple Notes hard breaks (`  \n`).
public enum TextToMarkdownCleaner {
    private static let tightHyphenItemRegex = try! NSRegularExpression(
        pattern: #"^([ ]*)-([A-Za-zÀ-ÖØ-öø-ÿ].*)$"#
    )
    private static let parenNumberedRegex = try! NSRegularExpression(
        pattern: #"^([ ]*)\(?(\d+)\)\s+(.+)$"#
    )
    private static let validOrderedListRegex = try! NSRegularExpression(
        pattern: #"^[ ]*\d+\.\s+.+$"#
    )
    private static let standaloneLinkOrImageRegex = try! NSRegularExpression(
        pattern: #"^\s*!?\[[^\]]*\]\([^)]+\)\s*$"#
    )

    /// Applies deterministic text-to-Markdown recovery to either the selected range (when `selection.length > 0`)
    /// or the entire document (when `selection` is `nil` or empty).
    public static func clean(_ text: String, selection: NSRange? = nil) -> TextEditResult {
        let nsText = text as NSString
        if let selection, selection.length > 0 {
            let safeLoc = min(max(selection.location, 0), nsText.length)
            let safeLen = min(max(selection.length, 0), nsText.length - safeLoc)
            let safeRange = NSRange(location: safeLoc, length: safeLen)

            let slice = nsText.substring(with: safeRange)
            let cleanedSlice = cleanFullSegment(slice, allowFrontmatterDetection: safeRange.location == 0)
            let updated = nsText.replacingCharacters(in: safeRange, with: cleanedSlice)
            return TextEditResult(
                text: updated,
                selection: NSRange(location: safeRange.location, length: (cleanedSlice as NSString).length)
            )
        }

        let cleaned = cleanFullSegment(text, allowFrontmatterDetection: true)
        let clampedCaret: Int
        if let selection {
            clampedCaret = min(max(selection.location, 0), (cleaned as NSString).length)
        } else {
            clampedCaret = min(nsText.length, (cleaned as NSString).length)
        }
        return TextEditResult(
            text: cleaned,
            selection: NSRange(location: clampedCaret, length: 0)
        )
    }

    private enum LineKind {
        case blank
        case protectedRaw        // Frontmatter, fenced code, XML tag line, heading, blockquote, table, HR, attachment
        case listItem            // Bullet, numbered, or checklist item
        case prose(hasHardBreak: Bool)
    }

    private struct ClassifiedLine {
        var text: String
        var kind: LineKind
    }

    private static func cleanFullSegment(_ source: String, allowFrontmatterDetection: Bool) -> String {
        guard !source.isEmpty else { return source }

        let normalizedLF = source.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalizedLF.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var protectedIndices = Set<Int>()

        // 1. Protect closed YAML frontmatter at line 1
        if allowFrontmatterDetection {
            let analysis = YAMLFrontmatterParser.analyze(normalizedLF)
            if let closedRange = analysis.closedLineRange {
                for lineNum in closedRange {
                    protectedIndices.insert(lineNum - 1)
                }
            }
        }

        // 2. Protect fenced code blocks (` ``` ` and ` ~~~ `)
        var activeFence: String?
        for (idx, line) in lines.enumerated() where !protectedIndices.contains(idx) {
            let wasInFence = (activeFence != nil)
            XMLPromptBlockSupport.updateFenceState(for: line, activeFence: &activeFence)
            if wasInFence || activeFence != nil {
                protectedIndices.insert(idx)
            }
        }

        // 3. Detect runs of >= 2 consecutive tight hyphen items (`-zeile1\n-zeile2`) outside protected zones
        var tightHyphenEligible = Set<Int>()
        var runStart: Int?
        for idx in 0...lines.count {
            let matchesHere: Bool
            if idx < lines.count && !protectedIndices.contains(idx) {
                matchesHere = matchesTightHyphenCandidate(lines[idx])
            } else {
                matchesHere = false
            }

            if matchesHere {
                if runStart == nil { runStart = idx }
            } else if let start = runStart {
                if idx - start >= 2 {
                    for k in start..<idx {
                        tightHyphenEligible.insert(k)
                    }
                }
                runStart = nil
            }
        }

        // 4. Normalize individual lines and classify them
        var classified: [ClassifiedLine] = []
        classified.reserveCapacity(lines.count)

        for (idx, rawLine) in lines.enumerated() {
            if protectedIndices.contains(idx) {
                classified.append(ClassifiedLine(text: rawLine, kind: .protectedRaw))
                continue
            }

            if rawLine.trimmingCharacters(in: .whitespaces).isEmpty {
                // Preserve exact blank line if empty, or normalize whitespace-only blank lines
                classified.append(ClassifiedLine(text: rawLine.allSatisfy({ $0 == " " }) ? rawLine : "", kind: .blank))
                continue
            }

            if isStructuralProtectedLine(rawLine) {
                classified.append(ClassifiedLine(text: rawLine, kind: .protectedRaw))
                continue
            }

            if let normalizedList = normalizeListLine(rawLine, allowTightHyphen: tightHyphenEligible.contains(idx)) {
                classified.append(ClassifiedLine(text: normalizedList, kind: .listItem))
                continue
            }

            let hasAppleNotesHardBreak = rawLine.hasSuffix("  ")
            classified.append(ClassifiedLine(text: rawLine, kind: .prose(hasHardBreak: hasAppleNotesHardBreak)))
        }

        // 5. Reflow broken hard wraps inside consecutive plain prose lines & ensure blank line separation around lists
        var output: [ClassifiedLine] = []
        for item in classified {
            guard let prev = output.last else {
                output.append(item)
                continue
            }

            switch (prev.kind, item.kind) {
            case (.prose(let prevHardBreak), .prose(let currHardBreak)):
                let prevTrimmed = prev.text.trimmingCharacters(in: .whitespaces)
                let currTrimmed = item.text.trimmingCharacters(in: .whitespaces)
                // Do not join if previous prose line intentionally ended with 2+ spaces (Apple Notes) or ':',
                // or if either line starts with a bare hyphen (e.g. isolated CLI flags `-v` or numbers `-42`).
                if !prevHardBreak && !prevTrimmed.hasSuffix(":") && !prevTrimmed.hasPrefix("-") && !currTrimmed.hasPrefix("-") {
                    let left = trimSingleTrailingSpace(prev.text)
                    let right = item.text.drop(while: { $0 == " " || $0 == "\t" })
                    output[output.count - 1] = ClassifiedLine(
                        text: "\(left) \(right)",
                        kind: .prose(hasHardBreak: currHardBreak)
                    )
                    continue
                }
                output.append(item)

            case (.prose, .listItem):
                // Ensure a blank line before a list block so GFM parses `<ul>`/`<ol>` cleanly
                output.append(ClassifiedLine(text: "", kind: .blank))
                output.append(item)

            case (.listItem, .prose):
                // Ensure a blank line after a list block before a new unindented paragraph
                if !item.text.hasPrefix("  ") && !item.text.hasPrefix("\t") {
                    output.append(ClassifiedLine(text: "", kind: .blank))
                }
                output.append(item)

            default:
                output.append(item)
            }
        }

        return output.map(\.text).joined(separator: "\n")
    }

    // MARK: - Line Helpers

    private static func matchesTightHyphenCandidate(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("--"), !trimmed.hasPrefix("- ") else { return false }
        let ns = line as NSString
        return tightHyphenItemRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static func isStructuralProtectedLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if XMLPromptBlockSupport.isStandaloneSemanticXMLTagLine(line) {
            return true
        }
        // Any standalone HTML/XML tag line `<...>`
        if trimmed.hasPrefix("<") && trimmed.hasSuffix(">") {
            return true
        }
        // Headings (`# ` .. `###### `) or standalone Apple Notes `#Tag` lines
        if trimmed.hasPrefix("#") {
            return true
        }
        // Blockquotes
        if trimmed.hasPrefix(">") {
            return true
        }
        // Thematic breaks (`---`, `***`, `___`)
        if isThematicBreak(trimmed) {
            return true
        }
        // GFM table rows
        if trimmed.hasPrefix("|") || (trimmed.contains(" | ") && trimmed.filter({ $0 == "|" }).count >= 2) {
            return true
        }
        // Standalone Markdown image or attachment/link line
        let ns = line as NSString
        if standaloneLinkOrImageRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil {
            return true
        }
        return false
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { $0 != " " }
        guard compact.count >= 3 else { return false }
        return compact.allSatisfy({ $0 == "-" })
            || compact.allSatisfy({ $0 == "*" })
            || compact.allSatisfy({ $0 == "_" })
    }

    private static func normalizeListLine(_ line: String, allowTightHyphen: Bool) -> String? {
        let leadingPrefix = line.prefix { $0 == " " || $0 == "\t" }
        let indent = leadingPrefix.replacingOccurrences(of: "\t", with: "  ")
        let rest = String(line.dropFirst(leadingPrefix.count))

        // Already valid GFM checklist or unordered/ordered list
        if rest.hasPrefix("- [ ] ") || rest.hasPrefix("- [x] ") || rest.hasPrefix("- [X] ") ||
           rest.hasPrefix("* [ ] ") || rest.hasPrefix("* [x] ") || rest.hasPrefix("* [X] ") ||
           rest.hasPrefix("- ") || rest.hasPrefix("* ") || rest.hasPrefix("+ ") {
            return line
        }
        let nsLine = line as NSString
        if validOrderedListRegex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) != nil {
            return line
        }

        // Flattened Unicode checkboxes (`☐ `, `☑ `, `☒ `) or bare `[ ] ` / `[x] `
        let uncheckedPrefixes = ["☐ ", "☐\t", "[ ] "]
        for prefix in uncheckedPrefixes where rest.hasPrefix(prefix) {
            let body = String(rest.dropFirst(prefix.count)).drop(while: { $0 == " " || $0 == "\t" })
            return "\(indent)- [ ] \(body)"
        }
        let checkedPrefixes = ["☑ ", "☑\t", "☒ ", "☒\t", "[x] ", "[X] "]
        for prefix in checkedPrefixes where rest.hasPrefix(prefix) {
            let body = String(rest.dropFirst(prefix.count)).drop(while: { $0 == " " || $0 == "\t" })
            return "\(indent)- [x] \(body)"
        }

        // Flattened Unicode bullets (`•`, `◦`, `▪`, `▫`, `‣`) with or without space, plus en/em-dash with space (`– `, `— `)
        let unambiguousBullets: [Character] = ["•", "◦", "▪", "▫", "‣"]
        if let first = rest.first, unambiguousBullets.contains(first) {
            let body = rest.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
            if !body.isEmpty {
                return "\(indent)- \(body)"
            }
        }
        for dashPrefix in ["– ", "–\t", "— ", "—\t"] where rest.hasPrefix(dashPrefix) {
            let body = rest.dropFirst(dashPrefix.count).drop(while: { $0 == " " || $0 == "\t" })
            if !body.isEmpty {
                return "\(indent)- \(body)"
            }
        }

        // Tight hyphen runs (`-zeile1` / `-zeile2` when >= 2 consecutive lines match)
        if allowTightHyphen,
           let match = tightHyphenItemRegex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) {
            let ind = nsLine.substring(with: match.range(at: 1))
            let body = nsLine.substring(with: match.range(at: 2))
            return "\(ind)- \(body)"
        }

        // Parenthesized numbered lists (`1) Step` or `(1) Step`)
        if let match = parenNumberedRegex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) {
            let ind = nsLine.substring(with: match.range(at: 1))
            let num = nsLine.substring(with: match.range(at: 2))
            let body = nsLine.substring(with: match.range(at: 3))
            return "\(ind)\(num). \(body)"
        }

        return nil
    }

    private static func trimSingleTrailingSpace(_ text: String) -> String {
        if text.hasSuffix(" ") && !text.hasSuffix("  ") {
            return String(text.dropLast())
        }
        return text
    }
}
