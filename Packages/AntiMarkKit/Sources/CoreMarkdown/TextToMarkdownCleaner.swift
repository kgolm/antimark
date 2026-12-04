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
                let smoothedList = unescapeSafePandocArtifacts(in: normalizedList)
                classified.append(ClassifiedLine(text: smoothedList, kind: .listItem))
                continue
            }

            let hasAppleNotesHardBreak = rawLine.hasSuffix("  ")
            let smoothedProse = unescapeSafePandocArtifacts(in: rawLine)
            classified.append(ClassifiedLine(text: smoothedProse, kind: .prose(hasHardBreak: hasAppleNotesHardBreak)))
        }

        // 5. Collapse runs of >= 3 consecutive blank lines outside protected zones into a single blank line
        var collapsedBlanks: [ClassifiedLine] = []
        collapsedBlanks.reserveCapacity(classified.count)
        var blankRun: [ClassifiedLine] = []

        func flushBlankRun() {
            guard !blankRun.isEmpty else { return }
            if blankRun.count >= 3 {
                collapsedBlanks.append(ClassifiedLine(text: "", kind: .blank))
            } else {
                collapsedBlanks.append(contentsOf: blankRun)
            }
            blankRun.removeAll(keepingCapacity: true)
        }

        for entry in classified {
            if case .blank = entry.kind {
                blankRun.append(entry)
            } else {
                flushBlankRun()
                collapsedBlanks.append(entry)
            }
        }
        flushBlankRun()

        // 6. Reflow broken hard wraps inside consecutive plain prose lines & ensure blank line separation around lists
        var output: [ClassifiedLine] = []
        for item in collapsedBlanks {
            guard let prev = output.last else {
                output.append(item)
                continue
            }

            switch (prev.kind, item.kind) {
            case (.prose(let prevHardBreak), .prose(let currHardBreak)):
                let prevTrimmed = prev.text.trimmingCharacters(in: .whitespaces)
                let currTrimmed = item.text.trimmingCharacters(in: .whitespaces)
                // Do not join if previous prose line intentionally ended with 2+ spaces (Apple Notes) or ':',
                // or if either line starts with a bare hyphen (`-v`, `-42`) or an escaped block marker (`\#`, `\-`, `1\.`).
                if !prevHardBreak
                    && !prevTrimmed.hasSuffix(":")
                    && !prevTrimmed.hasPrefix("-")
                    && !currTrimmed.hasPrefix("-")
                    && !startsWithEscapedBlockMarker(prevTrimmed)
                    && !startsWithEscapedBlockMarker(currTrimmed) {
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

    private static func startsWithEscapedBlockMarker(_ trimmed: String) -> Bool {
        if trimmed.hasPrefix("\\#") || trimmed.hasPrefix("\\-") || trimmed.hasPrefix("\\*") || trimmed.hasPrefix("\\>") {
            return true
        }
        let digits = trimmed.prefix(while: \.isNumber)
        if !digits.isEmpty && trimmed.dropFirst(digits.count).hasPrefix("\\.") {
            return true
        }
        return false
    }

    // MARK: - Safe Pandoc Backslash-Escape Smoothing

    private static let inlineCodeSpanRegex = try! NSRegularExpression(pattern: #"(`+)[^`\n]*?\1"#)
    private static let linkDestinationRegex = try! NSRegularExpression(pattern: #"!?\[[^\]]*\]\([^)\n]+\)"#)

    /// Removes unambiguous Pandoc DOCX/Pages backslash-escapes (`\'`, `\"`, mid-line `\-`, intraword `\_`,
    /// mid-line `\#`, non-list `\.`, and lone `\*`) while strictly protecting inline code spans, link URLs,
    /// line-start Markdown syntax triggers (`\#`, `\-`, `1\.`), and paired asterisk expressions (`2 \* 3 \* 4`).
    private static func unescapeSafePandocArtifacts(in line: String) -> String {
        guard line.contains("\\") else { return line }

        let nsLine = line as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)

        var protectedUTF16Ranges: [NSRange] = []
        for match in inlineCodeSpanRegex.matches(in: line, range: fullRange) {
            protectedUTF16Ranges.append(match.range)
        }
        for match in linkDestinationRegex.matches(in: line, range: fullRange) {
            protectedUTF16Ranges.append(match.range)
        }

        func isInsideProtectedSpan(_ utf16Offset: Int) -> Bool {
            protectedUTF16Ranges.contains { utf16Offset >= $0.location && utf16Offset < ($0.location + $0.length) }
        }

        // Count all asterisks (escaped or unescaped) outside protected spans so we never accidentally
        // create paired `*italic*` emphasis from expressions like `2 \* 3 \* 4`.
        var totalAsterisksOutsideProtected = 0
        do {
            var offset = 0
            for ch in line {
                let step = String(ch).utf16.count
                if ch == "*" && !isInsideProtectedSpan(offset) {
                    totalAsterisksOutsideProtected += 1
                }
                offset += step
            }
        }

        let chars = Array(line)
        var utf16Offsets: [Int] = []
        utf16Offsets.reserveCapacity(chars.count)
        var runningOffset = 0
        for ch in chars {
            utf16Offsets.append(runningOffset)
            runningOffset += String(ch).utf16.count
        }

        var result = ""
        result.reserveCapacity(line.count)

        var idx = 0
        while idx < chars.count {
            let ch = chars[idx]
            let utf16Pos = utf16Offsets[idx]

            if ch == "\\" && idx + 1 < chars.count && !isInsideProtectedSpan(utf16Pos) {
                let next = chars[idx + 1]
                let prefixSlice = chars[0..<idx]
                let isAtLineStart = prefixSlice.allSatisfy { $0 == " " || $0 == "\t" }
                let trimmedPrefix = prefixSlice.drop(while: { $0 == " " || $0 == "\t" })
                let isAfterLeadingDigits = !trimmedPrefix.isEmpty && trimmedPrefix.allSatisfy(\.isNumber)
                let prevIsWordChar = idx > 0 && (chars[idx - 1].isLetter || chars[idx - 1].isNumber)
                let nextNextIsWordChar = (idx + 2 < chars.count) && (chars[idx + 2].isLetter || chars[idx + 2].isNumber)

                var shouldUnescape = false
                switch next {
                case "'", "\"":
                    shouldUnescape = true
                case "-":
                    shouldUnescape = !isAtLineStart
                case "_":
                    shouldUnescape = prevIsWordChar && nextNextIsWordChar
                case "#":
                    shouldUnescape = !isAtLineStart
                case ".":
                    shouldUnescape = !isAfterLeadingDigits
                case "*":
                    shouldUnescape = !isAtLineStart && totalAsterisksOutsideProtected <= 1
                default:
                    shouldUnescape = false
                }

                if shouldUnescape {
                    result.append(next)
                    idx += 2
                    continue
                }
            }

            result.append(ch)
            idx += 1
        }

        return result
    }
}
