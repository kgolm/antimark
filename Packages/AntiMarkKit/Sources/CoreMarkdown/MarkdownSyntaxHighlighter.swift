import Foundation

/// Semantic token kinds used by the source editor for subtle Markdown syntax highlighting.
public enum SyntaxHighlightKind: Sendable, Equatable {
    case heading1
    case heading2
    case heading3
    case headingOther
    case syntaxMarker
    case bold
    case italic
    case strikethrough
    case inlineCode
    case codeBlock
    case blockquote
    case listMarker
    case checkboxUnchecked
    case checkboxChecked
    case linkText
    case linkURL
    case appleTag
    case tableDelimiter
}

/// A UTF-16 range and highlight classification for `NSTextView` styling.
public struct SyntaxHighlightToken: Sendable, Equatable {
    public let range: NSRange
    public let kind: SyntaxHighlightKind

    public init(range: NSRange, kind: SyntaxHighlightKind) {
        self.range = range
        self.kind = kind
    }
}

/// Pure, fast, line-oriented Markdown syntax tokenizer returning UTF-16 `NSRange` tokens.
public enum MarkdownSyntaxHighlighter {
    private static let inlineCodeRegex = try! NSRegularExpression(pattern: #"`[^`\n]+`"#)
    private static let boldRegex = try! NSRegularExpression(pattern: #"\*\*[^*\n]+\*\*"#)
    private static let italicRegex = try! NSRegularExpression(pattern: #"(?<!\*)\*(?!\*)[^*\n]+(?<!\*)\*(?!\*)"#)
    private static let strikeRegex = try! NSRegularExpression(pattern: #"~~[^~\n]+~~"#)
    private static let linkRegex = try! NSRegularExpression(pattern: #"(!?\[)([^\]]*)(\]\()([^)\n]*)(\))"#)
    private static let appleTagRegex = try! NSRegularExpression(pattern: #"(?:^|[\s(])(#[A-Za-zÀ-ÖØ-öø-ÿ0-9_-]+)"#)

    public static func tokenize(_ source: String) -> [SyntaxHighlightToken] {
        let nsSource = source as NSString
        guard nsSource.length > 0 else { return [] }

        var tokens: [SyntaxHighlightToken] = []
        var location = 0
        var inFencedCodeBlock = false

        while location < nsSource.length {
            let lineRange = nsSource.lineRange(for: NSRange(location: location, length: 0))
            let rawLine = nsSource.substring(with: lineRange)
            let contentLength = rawLine.hasSuffix("\n") ? lineRange.length - 1 : lineRange.length
            let contentRange = NSRange(location: lineRange.location, length: max(0, contentLength))
            let line = nsSource.substring(with: contentRange)
            let trimmedLeading = line.drop(while: { $0 == " " })

            // Fenced code blocks (```)
            if trimmedLeading.hasPrefix("```") {
                tokens.append(SyntaxHighlightToken(range: contentRange, kind: .syntaxMarker))
                inFencedCodeBlock.toggle()
                location = lineRange.location + lineRange.length
                continue
            }

            if inFencedCodeBlock {
                if contentRange.length > 0 {
                    tokens.append(SyntaxHighlightToken(range: contentRange, kind: .codeBlock))
                }
                location = lineRange.location + lineRange.length
                continue
            }

            // Headings (# .. ###### + space)
            if let headingMatch = matchHeading(in: line, baseLocation: contentRange.location) {
                tokens.append(SyntaxHighlightToken(range: headingMatch.markerRange, kind: .syntaxMarker))
                tokens.append(SyntaxHighlightToken(range: headingMatch.textRange, kind: headingMatch.kind))
                tokenizeInline(in: line, baseLocation: contentRange.location, into: &tokens)
                location = lineRange.location + lineRange.length
                continue
            }

            // Blockquote
            if trimmedLeading.hasPrefix(">") {
                tokens.append(SyntaxHighlightToken(range: contentRange, kind: .blockquote))
            }

            // Checklists & lists
            if let listToken = matchListOrCheckbox(in: line, baseLocation: contentRange.location) {
                tokens.append(listToken)
            }

            // Table delimiter rows (| --- | --- |)
            if isTableDelimiterLine(line) {
                tokens.append(SyntaxHighlightToken(range: contentRange, kind: .tableDelimiter))
            }

            tokenizeInline(in: line, baseLocation: contentRange.location, into: &tokens)
            location = lineRange.location + lineRange.length
        }

        return tokens
    }

    private static func matchHeading(
        in line: String,
        baseLocation: Int
    ) -> (markerRange: NSRange, textRange: NSRange, kind: SyntaxHighlightKind)? {
        var hashes = 0
        var idx = line.startIndex
        while idx < line.endIndex && line[idx] == "#" && hashes < 6 {
            hashes += 1
            idx = line.index(after: idx)
        }
        guard hashes > 0, idx < line.endIndex, line[idx] == " " else { return nil }
        let markerLen = hashes + 1
        let lineUTF16Len = (line as NSString).length
        let kind: SyntaxHighlightKind
        switch hashes {
        case 1: kind = .heading1
        case 2: kind = .heading2
        case 3: kind = .heading3
        default: kind = .headingOther
        }
        return (
            markerRange: NSRange(location: baseLocation, length: markerLen),
            textRange: NSRange(location: baseLocation + markerLen, length: max(0, lineUTF16Len - markerLen)),
            kind: kind
        )
    }

    private static func matchListOrCheckbox(in line: String, baseLocation: Int) -> SyntaxHighlightToken? {
        let leadingSpaces = line.prefix(while: { $0 == " " }).count
        let rest = String(line.dropFirst(leadingSpaces))

        if rest.hasPrefix("- [ ] ") || rest.hasPrefix("* [ ] ") {
            return SyntaxHighlightToken(
                range: NSRange(location: baseLocation + leadingSpaces, length: 5),
                kind: .checkboxUnchecked
            )
        }
        if rest.hasPrefix("- [x] ") || rest.hasPrefix("- [X] ") ||
           rest.hasPrefix("* [x] ") || rest.hasPrefix("* [X] ") {
            return SyntaxHighlightToken(
                range: NSRange(location: baseLocation + leadingSpaces, length: 5),
                kind: .checkboxChecked
            )
        }
        if rest.hasPrefix("* ") || rest.hasPrefix("- ") {
            return SyntaxHighlightToken(
                range: NSRange(location: baseLocation + leadingSpaces, length: 1),
                kind: .listMarker
            )
        }
        // Ordered list (e.g. "1. ")
        let digits = rest.prefix(while: \.isNumber)
        if !digits.isEmpty, rest.dropFirst(digits.count).hasPrefix(". ") {
            return SyntaxHighlightToken(
                range: NSRange(location: baseLocation + leadingSpaces, length: digits.count + 1),
                kind: .listMarker
            )
        }
        return nil
    }

    private static func isTableDelimiterLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), trimmed.contains("-") else { return false }
        return trimmed.allSatisfy { $0 == "|" || $0 == "-" || $0 == ":" || $0 == " " }
    }

    private static func tokenizeInline(
        in line: String,
        baseLocation: Int,
        into tokens: inout [SyntaxHighlightToken]
    ) {
        let nsLine = line as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)
        guard fullRange.length > 0 else { return }

        for match in inlineCodeRegex.matches(in: line, range: fullRange) {
            tokens.append(SyntaxHighlightToken(range: offset(match.range, by: baseLocation), kind: .inlineCode))
        }
        for match in boldRegex.matches(in: line, range: fullRange) {
            tokens.append(SyntaxHighlightToken(range: offset(match.range, by: baseLocation), kind: .bold))
        }
        for match in italicRegex.matches(in: line, range: fullRange) {
            tokens.append(SyntaxHighlightToken(range: offset(match.range, by: baseLocation), kind: .italic))
        }
        for match in strikeRegex.matches(in: line, range: fullRange) {
            tokens.append(SyntaxHighlightToken(range: offset(match.range, by: baseLocation), kind: .strikethrough))
        }
        for match in linkRegex.matches(in: line, range: fullRange) {
            tokens.append(SyntaxHighlightToken(range: offset(match.range(at: 1), by: baseLocation), kind: .syntaxMarker))
            tokens.append(SyntaxHighlightToken(range: offset(match.range(at: 2), by: baseLocation), kind: .linkText))
            tokens.append(SyntaxHighlightToken(range: offset(match.range(at: 3), by: baseLocation), kind: .syntaxMarker))
            tokens.append(SyntaxHighlightToken(range: offset(match.range(at: 4), by: baseLocation), kind: .linkURL))
            tokens.append(SyntaxHighlightToken(range: offset(match.range(at: 5), by: baseLocation), kind: .syntaxMarker))
        }
        for match in appleTagRegex.matches(in: line, range: fullRange) {
            tokens.append(SyntaxHighlightToken(range: offset(match.range(at: 1), by: baseLocation), kind: .appleTag))
        }
    }

    private static func offset(_ range: NSRange, by delta: Int) -> NSRange {
        NSRange(location: range.location + delta, length: range.length)
    }
}
