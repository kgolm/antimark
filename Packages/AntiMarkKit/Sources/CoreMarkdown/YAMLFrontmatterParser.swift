import Foundation

/// A single parsed top-level metadata entry from a YAML frontmatter block.
public struct YAMLFrontmatterEntry: Sendable, Equatable {
    public let key: String
    public let value: String
    public let lineNumber: Int

    public init(key: String, value: String, lineNumber: Int) {
        self.key = key
        self.value = value
        self.lineNumber = lineNumber
    }
}

/// Non-destructive syntax or structural hint emitted for YAML frontmatter at the top of a file.
public struct YAMLFrontmatterDiagnostic: Sendable, Equatable, Identifiable {
    public enum Severity: String, Sendable, Equatable {
        case warning
        case error
    }

    public var id: String { "\(lineNumber):\(severity.rawValue):\(message)" }
    public let lineNumber: Int
    public let severity: Severity
    public let message: String

    public init(lineNumber: Int, severity: Severity, message: String) {
        self.lineNumber = lineNumber
        self.severity = severity
        self.message = message
    }

    /// Returns a human-readable diagnostic message localized for `locale` (keeping `message` in English).
    public func localizedMessage(for locale: AppLocale = .current) -> String {
        guard locale == .german else { return message }
        if message.hasPrefix("Unclosed YAML frontmatter") {
            return "Ungeschlossenes YAML-Frontmatter: abschließendes '---' fehlt."
        }
        if message.hasPrefix("YAML forbids tab characters") {
            return "YAML erlaubt keine Tabulatoren zur Einrückung; bitte Leerzeichen verwenden."
        }
        if message.hasPrefix("Invalid YAML mapping syntax") {
            return "Ungültige YAML-Syntax: 'Schlüssel: Wert' erwartet."
        }
        if message.hasPrefix("Empty YAML key") {
            return "Leerer YAML-Schlüssel vor ':'."
        }
        if message.hasPrefix("Duplicate top-level YAML key '"), message.hasSuffix("'.") {
            let key = String(message.dropFirst("Duplicate top-level YAML key '".count).dropLast(2))
            return "Doppelter YAML-Schlüssel '\(key)'."
        }
        if message.hasPrefix("Unbalanced double quote") {
            return "Ungeschlossenes doppeltes Anführungszeichen im YAML-Wert."
        }
        if message.hasPrefix("Unbalanced single quote") {
            return "Ungeschlossenes einfaches Anführungszeichen im YAML-Wert."
        }
        if message.hasPrefix("Unexpected characters after closing single quote") {
            return "Unerwartete Zeichen nach schließendem einfachen Anführungszeichen im YAML-Wert."
        }
        return message
    }
}

/// Result of inspecting a Markdown/agentic source string for leading YAML frontmatter (`--- ... ---`).
public struct YAMLFrontmatterAnalysis: Sendable, Equatable {
    /// `true` only when a valid opening `---` on line 1 is closed by a matching `---` or `...` delimiter.
    public let hasClosedFrontmatter: Bool
    /// 1-based inclusive line range of the closed frontmatter block (`nil` if absent or unclosed).
    public let closedLineRange: ClosedRange<Int>?
    /// Raw YAML body lines between the opening and closing delimiters.
    public let rawYAML: String?
    /// Parsed top-level key/value entries for compact preview rendering.
    public let entries: [YAMLFrontmatterEntry]
    /// Structural or syntax diagnostics (empty when absent or valid).
    public let diagnostics: [YAMLFrontmatterDiagnostic]
    /// Markdown source with closed frontmatter lines replaced by empty newlines so all subsequent
    /// 1-based AST line numbers (`data-line`, checkbox indices) remain 100% aligned with the editor.
    public let linePreservingMarkdownBody: String
    /// Markdown source with closed frontmatter stripped cleanly (used when exporting/copying without blank padding).
    public let strippedMarkdownBody: String

    public init(
        hasClosedFrontmatter: Bool,
        closedLineRange: ClosedRange<Int>?,
        rawYAML: String?,
        entries: [YAMLFrontmatterEntry],
        diagnostics: [YAMLFrontmatterDiagnostic],
        linePreservingMarkdownBody: String,
        strippedMarkdownBody: String
    ) {
        self.hasClosedFrontmatter = hasClosedFrontmatter
        self.closedLineRange = closedLineRange
        self.rawYAML = rawYAML
        self.entries = entries
        self.diagnostics = diagnostics
        self.linePreservingMarkdownBody = linePreservingMarkdownBody
        self.strippedMarkdownBody = strippedMarkdownBody
    }
}

/// Deterministic, zero-dependency parser and structural linter for YAML frontmatter (`--- ... ---`).
public enum YAMLFrontmatterParser {
    public static func analyze(_ source: String) -> YAMLFrontmatterAnalysis {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let firstRaw = lines.first else {
            return emptyAnalysis(for: source)
        }

        let firstLine = firstRaw.hasPrefix("\u{FEFF}") ? String(firstRaw.dropFirst()) : firstRaw
        guard isOpeningFence(firstLine) else {
            return emptyAnalysis(for: source)
        }

        // Scan for closing `---` or `...` fence starting at line index 1 (1-based line 2)
        var closingIndex: Int?
        for idx in 1..<lines.count {
            if isClosingFence(lines[idx]) {
                closingIndex = idx
                break
            }
        }

        guard let closeIdx = closingIndex else {
            // Line 1 starts with `---`, check whether this looks like an unclosed YAML frontmatter
            // vs. a deliberate standalone horizontal rule followed immediately by blank line + Markdown.
            let looksLikeYAMLAttempt = lines.dropFirst().prefix(5).contains { candidate in
                let trimmed = candidate.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("# ") || trimmed.hasPrefix("## ") {
                    return false
                }
                return trimmed.contains(":") || candidate.hasPrefix("\t")
            }

            let diagnostics: [YAMLFrontmatterDiagnostic]
            if looksLikeYAMLAttempt || lines.count == 1 || !lines[1].trimmingCharacters(in: .whitespaces).isEmpty {
                diagnostics = [
                    YAMLFrontmatterDiagnostic(
                        lineNumber: 1,
                        severity: .error,
                        message: "Unclosed YAML frontmatter: missing closing '---' delimiter."
                    )
                ]
            } else {
                diagnostics = []
            }

            return YAMLFrontmatterAnalysis(
                hasClosedFrontmatter: false,
                closedLineRange: nil,
                rawYAML: nil,
                entries: [],
                diagnostics: diagnostics,
                linePreservingMarkdownBody: source,
                strippedMarkdownBody: source
            )
        }

        let yamlLines = Array(lines[1..<closeIdx])
        let rawYAML = yamlLines.joined(separator: "\n")
        let (entries, diagnostics) = parseAndLintYAMLLines(yamlLines, startingAtLine: 2)

        // Replace lines 0...closeIdx with empty strings so joining with "\n" preserves exact 1-based line numbers
        var preservedLines = lines
        for i in 0...closeIdx {
            preservedLines[i] = ""
        }
        let linePreservingBody = preservedLines.joined(separator: "\n")

        let remainingLines = Array(lines[(closeIdx + 1)...])
        let strippedBody = remainingLines.joined(separator: "\n")

        return YAMLFrontmatterAnalysis(
            hasClosedFrontmatter: true,
            closedLineRange: 1...(closeIdx + 1),
            rawYAML: rawYAML,
            entries: entries,
            diagnostics: diagnostics,
            linePreservingMarkdownBody: linePreservingBody,
            strippedMarkdownBody: strippedBody
        )
    }

    static func isOpeningFence(_ line: String) -> Bool {
        let strippedCR = line.hasSuffix("\r") ? String(line.dropLast()) : line
        guard strippedCR.hasPrefix("---") else { return false }
        return strippedCR.dropFirst(3).allSatisfy { $0 == " " }
    }

    static func isClosingFence(_ line: String) -> Bool {
        let strippedCR = line.hasSuffix("\r") ? String(line.dropLast()) : line
        if strippedCR.hasPrefix("---") {
            return strippedCR.dropFirst(3).allSatisfy { $0 == " " }
        }
        if strippedCR.hasPrefix("...") {
            return strippedCR.dropFirst(3).allSatisfy { $0 == " " }
        }
        return false
    }

    private static func emptyAnalysis(for source: String) -> YAMLFrontmatterAnalysis {
        YAMLFrontmatterAnalysis(
            hasClosedFrontmatter: false,
            closedLineRange: nil,
            rawYAML: nil,
            entries: [],
            diagnostics: [],
            linePreservingMarkdownBody: source,
            strippedMarkdownBody: source
        )
    }

    private static func parseAndLintYAMLLines(
        _ lines: [String],
        startingAtLine baseLine: Int
    ) -> ([YAMLFrontmatterEntry], [YAMLFrontmatterDiagnostic]) {
        var entries: [YAMLFrontmatterEntry] = []
        var diagnostics: [YAMLFrontmatterDiagnostic] = []
        var seenTopLevelKeys: Set<String> = []

        var activeKey: String?
        var activeKeyLine: Int = baseLine
        var activeValues: [String] = []
        var inBlockScalar = false
        var blockScalarBaseIndent: Int?

        func flushActiveEntry() {
            guard let key = activeKey else { return }
            let combined = activeValues
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            entries.append(YAMLFrontmatterEntry(key: key, value: combined, lineNumber: activeKeyLine))
            activeKey = nil
            activeValues = []
            inBlockScalar = false
            blockScalarBaseIndent = nil
        }

        for (offset, rawLine) in lines.enumerated() {
            let lineNum = baseLine + offset
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine

            // Check leading indentation for illegal tab characters
            let leadingWhitespace = line.prefix { $0 == " " || $0 == "\t" }
            if leadingWhitespace.contains("\t") {
                diagnostics.append(
                    YAMLFrontmatterDiagnostic(
                        lineNumber: lineNum,
                        severity: .error,
                        message: "YAML forbids tab characters for indentation; use spaces instead."
                    )
                )
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }

            let indentCount = leadingWhitespace.count

            // Continuation inside `|` or `>` block scalar
            if inBlockScalar {
                if indentCount > 0 {
                    if blockScalarBaseIndent == nil {
                        blockScalarBaseIndent = indentCount
                    }
                    activeValues.append(trimmed)
                    continue
                } else {
                    flushActiveEntry()
                }
            }

            // Indented sequence / nested mapping continuation under an active top-level key
            if indentCount > 0 && activeKey != nil {
                if trimmed.hasPrefix("- ") || trimmed == "-" {
                    let item = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                    if let quoteError = checkBalancedQuotes(in: item) {
                        diagnostics.append(YAMLFrontmatterDiagnostic(lineNumber: lineNum, severity: .warning, message: quoteError))
                    }
                    if !item.isEmpty {
                        activeValues.append(unquoteYAMLValue(item))
                    }
                } else if let colonIdx = findMappingColon(in: trimmed) {
                    let subKey = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
                    let subVal = stripInlineComment(String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces))
                    if let quoteError = checkBalancedQuotes(in: subVal) {
                        diagnostics.append(YAMLFrontmatterDiagnostic(lineNumber: lineNum, severity: .warning, message: quoteError))
                    }
                    let rendered = subVal.isEmpty ? subKey : "\(subKey): \(unquoteYAMLValue(subVal))"
                    activeValues.append(rendered)
                } else {
                    activeValues.append(trimmed)
                }
                continue
            }

            // Top-level list item directly under active key (`tags:\n- foo`)
            if indentCount == 0 && (trimmed.hasPrefix("- ") || trimmed == "-") && activeKey != nil {
                let item = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                if let quoteError = checkBalancedQuotes(in: item) {
                    diagnostics.append(YAMLFrontmatterDiagnostic(lineNumber: lineNum, severity: .warning, message: quoteError))
                }
                if !item.isEmpty {
                    activeValues.append(unquoteYAMLValue(item))
                }
                continue
            }

            flushActiveEntry()

            guard let colonIdx = findMappingColon(in: trimmed) else {
                diagnostics.append(
                    YAMLFrontmatterDiagnostic(
                        lineNumber: lineNum,
                        severity: .error,
                        message: "Invalid YAML mapping syntax: expected 'key: value'."
                    )
                )
                continue
            }

            let rawKey = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
            let rawValuePart = String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)

            if rawKey.isEmpty {
                diagnostics.append(
                    YAMLFrontmatterDiagnostic(
                        lineNumber: lineNum,
                        severity: .error,
                        message: "Empty YAML key before ':'."
                    )
                )
                continue
            }

            if !seenTopLevelKeys.insert(rawKey).inserted {
                diagnostics.append(
                    YAMLFrontmatterDiagnostic(
                        lineNumber: lineNum,
                        severity: .warning,
                        message: "Duplicate top-level YAML key '\(rawKey)'."
                    )
                )
            }

            activeKey = rawKey
            activeKeyLine = lineNum

            let cleanedValue = stripInlineComment(rawValuePart)
            if cleanedValue == "|" || cleanedValue == "|-" || cleanedValue == "|+" ||
               cleanedValue == ">" || cleanedValue == ">-" || cleanedValue == ">+" {
                inBlockScalar = true
            } else if !cleanedValue.isEmpty {
                if let quoteError = checkBalancedQuotes(in: cleanedValue) {
                    diagnostics.append(
                        YAMLFrontmatterDiagnostic(
                            lineNumber: lineNum,
                            severity: .error,
                            message: quoteError
                        )
                    )
                }
                activeValues.append(unquoteYAMLValue(cleanedValue))
            }
        }

        flushActiveEntry()
        return (entries, diagnostics)
    }

    /// Finds the mapping colon `:` outside quotes.
    static func findMappingColon(in text: String) -> String.Index? {
        var inSingle = false
        var inDouble = false
        var escaped = false
        var idx = text.startIndex
        while idx < text.endIndex {
            let ch = text[idx]
            if escaped {
                escaped = false
            } else if ch == "\\" && inDouble {
                escaped = true
            } else if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if ch == ":" && !inSingle && !inDouble {
                let next = text.index(after: idx)
                if next == text.endIndex || text[next] == " " || text[next] == "\t" {
                    return idx
                }
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    private static func stripInlineComment(_ value: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        var prevWasSpace = false
        var idx = value.startIndex
        while idx < value.endIndex {
            let ch = value[idx]
            if escaped {
                escaped = false
                prevWasSpace = false
            } else if ch == "\\" && inDouble {
                escaped = true
                prevWasSpace = false
            } else if ch == "'" && !inDouble {
                inSingle.toggle()
                prevWasSpace = false
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
                prevWasSpace = false
            } else if ch == "#" && !inSingle && !inDouble && prevWasSpace {
                return String(value[..<idx]).trimmingCharacters(in: .whitespaces)
            } else {
                prevWasSpace = (ch == " " || ch == "\t")
            }
            idx = value.index(after: idx)
        }
        return value
    }

    private static func checkBalancedQuotes(in value: String) -> String? {
        guard let first = value.first else { return nil }
        if first == "\"" {
            var escaped = false
            var closedAtEnd = false
            for (i, ch) in value.dropFirst().enumerated() {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    if i == value.count - 2 {
                        closedAtEnd = true
                    } else {
                        let tail = value.dropFirst(i + 2).trimmingCharacters(in: .whitespaces)
                        if tail.isEmpty || tail.hasPrefix("#") {
                            closedAtEnd = true
                        }
                    }
                    break
                }
            }
            return closedAtEnd ? nil : "Unbalanced double quote in YAML value."
        }
        if first == "'" {
            let chars = Array(value)
            var idx = 1
            while idx < chars.count {
                if chars[idx] == "'" {
                    if idx + 1 < chars.count && chars[idx + 1] == "'" {
                        idx += 2
                        continue
                    }
                    let tail = String(chars[(idx + 1)...]).trimmingCharacters(in: .whitespaces)
                    if tail.isEmpty || tail.hasPrefix("#") {
                        return nil
                    }
                    return "Unexpected characters after closing single quote in YAML value."
                }
                idx += 1
            }
            return "Unbalanced single quote in YAML value."
        }
        return nil
    }

    private static func unquoteYAMLValue(_ value: String) -> String {
        if value.count >= 2 {
            if value.hasPrefix("\"") && value.hasSuffix("\"") {
                return String(value.dropFirst().dropLast())
                    .replacingOccurrences(of: "\\\"", with: "\"")
                    .replacingOccurrences(of: "\\n", with: "\n")
            }
            if value.hasPrefix("'") && value.hasSuffix("'") {
                return String(value.dropFirst().dropLast())
                    .replacingOccurrences(of: "''", with: "'")
            }
        }
        return value
    }
}
