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
    case yamlFrontmatterDelimiter
    case yamlKey
    case yamlValue
    case yamlComment
    case xmlPromptTag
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
    private static let xmlTagRegex = try! NSRegularExpression(pattern: #"</?([A-Za-z_][A-Za-z0-9_.-]*)(?:\s+[^<>]*)?>"#)

    public static func tokenize(_ source: String) -> [SyntaxHighlightToken] {
        let nsSource = source as NSString
        guard nsSource.length > 0 else { return [] }

        let frontmatter = YAMLFrontmatterParser.analyze(source)
        let closedFrontmatterLines = frontmatter.closedLineRange

        var tokens: [SyntaxHighlightToken] = []
        var location = 0
        var currentLineNumber = 0
        var activeFence: String?

        while location < nsSource.length {
            currentLineNumber += 1
            let lineRange = nsSource.lineRange(for: NSRange(location: location, length: 0))
            let rawLine = nsSource.substring(with: lineRange)
            let contentLength = rawLine.hasSuffix("\n") ? lineRange.length - 1 : lineRange.length
            let contentRange = NSRange(location: lineRange.location, length: max(0, contentLength))
            let line = nsSource.substring(with: contentRange)
            let trimmedLeading = line.drop(while: { $0 == " " })

            // Closed YAML frontmatter at top of document
            if let fmRange = closedFrontmatterLines, fmRange.contains(currentLineNumber) {
                tokenizeYAMLFrontmatterLine(
                    line,
                    lineNumber: currentLineNumber,
                    frontmatterRange: fmRange,
                    baseLocation: contentRange.location,
                    into: &tokens
                )
                location = lineRange.location + lineRange.length
                continue
            }

            // Fenced code blocks (``` or ~~~)
            let wasInFence = (activeFence != nil)
            XMLPromptBlockSupport.updateFenceState(for: line, activeFence: &activeFence)
            if wasInFence != (activeFence != nil) {
                tokens.append(SyntaxHighlightToken(range: contentRange, kind: .syntaxMarker))
                location = lineRange.location + lineRange.length
                continue
            }

            if activeFence != nil {
                if contentRange.length > 0 {
                    tokens.append(SyntaxHighlightToken(range: contentRange, kind: .codeBlock))
                }
                location = lineRange.location + lineRange.length
                continue
            }

            // Standalone semantic XML prompt tag lines
            if XMLPromptBlockSupport.parseStandaloneOpeningTag(line) != nil
                || XMLPromptBlockSupport.parseStandaloneClosingTag(line) != nil {
                tokens.append(SyntaxHighlightToken(range: contentRange, kind: .xmlPromptTag))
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

        var codeRanges: [NSRange] = []
        for match in inlineCodeRegex.matches(in: line, range: fullRange) {
            codeRanges.append(match.range)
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
            let tagRange = match.range(at: 1)
            let insideCode = codeRanges.contains { NSIntersectionRange($0, tagRange).length > 0 }
            if !insideCode {
                tokens.append(SyntaxHighlightToken(range: offset(tagRange, by: baseLocation), kind: .appleTag))
            }
        }
        for match in xmlTagRegex.matches(in: line, range: fullRange) {
            let tagRange = match.range
            let insideCode = codeRanges.contains { NSIntersectionRange($0, tagRange).length > 0 }
            guard !insideCode else { continue }
            let name = nsLine.substring(with: match.range(at: 1))
            if XMLPromptBlockSupport.isValidPromptTagName(name) {
                tokens.append(SyntaxHighlightToken(range: offset(tagRange, by: baseLocation), kind: .xmlPromptTag))
            }
        }
    }

    private static func tokenizeYAMLFrontmatterLine(
        _ line: String,
        lineNumber: Int,
        frontmatterRange: ClosedRange<Int>,
        baseLocation: Int,
        into tokens: inout [SyntaxHighlightToken]
    ) {
        let nsLine = line as NSString
        guard nsLine.length > 0 else { return }
        let fullLineRange = NSRange(location: baseLocation, length: nsLine.length)

        if lineNumber == frontmatterRange.lowerBound || lineNumber == frontmatterRange.upperBound {
            tokens.append(SyntaxHighlightToken(range: fullLineRange, kind: .yamlFrontmatterDelimiter))
            return
        }

        let trimmedLeading = line.drop(while: { $0 == " " || $0 == "\t" })
        if trimmedLeading.hasPrefix("#") {
            tokens.append(SyntaxHighlightToken(range: fullLineRange, kind: .yamlComment))
            return
        }

        if let colonIdx = YAMLFrontmatterParser.findMappingColon(in: line) {
            let keySlice = String(line[..<colonIdx])
            let keyUTF16Len = (keySlice as NSString).length
            let leadingUTF16Len = (String(line.prefix(while: { $0 == " " || $0 == "\t" })) as NSString).length
            if keyUTF16Len > leadingUTF16Len {
                tokens.append(
                    SyntaxHighlightToken(
                        range: NSRange(location: baseLocation + leadingUTF16Len, length: keyUTF16Len - leadingUTF16Len),
                        kind: .yamlKey
                    )
                )
            }
            tokens.append(
                SyntaxHighlightToken(
                    range: NSRange(location: baseLocation + keyUTF16Len, length: 1),
                    kind: .syntaxMarker
                )
            )
            let afterColonStart = keyUTF16Len + 1
            if afterColonStart < nsLine.length {
                let valueSubstring = nsLine.substring(from: afterColonStart)
                if let commentOffset = findUnquotedYAMLCommentOffset(in: valueSubstring) {
                    if commentOffset > 0 {
                        tokens.append(
                            SyntaxHighlightToken(
                                range: NSRange(location: baseLocation + afterColonStart, length: commentOffset),
                                kind: .yamlValue
                            )
                        )
                    }
                    tokens.append(
                        SyntaxHighlightToken(
                            range: NSRange(
                                location: baseLocation + afterColonStart + commentOffset,
                                length: nsLine.length - afterColonStart - commentOffset
                            ),
                            kind: .yamlComment
                        )
                    )
                } else {
                    tokens.append(
                        SyntaxHighlightToken(
                            range: NSRange(location: baseLocation + afterColonStart, length: nsLine.length - afterColonStart),
                            kind: .yamlValue
                        )
                    )
                }
            }
            return
        }

        // Sequence items (`- value`) or scalar continuation lines
        tokens.append(SyntaxHighlightToken(range: fullLineRange, kind: .yamlValue))
    }

    private static func findUnquotedYAMLCommentOffset(in text: String) -> Int? {
        var inSingle = false
        var inDouble = false
        var escaped = false
        var prevWasSpace = false
        var utf16Offset = 0

        for ch in text {
            let step = String(ch).utf16.count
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
                return utf16Offset
            } else {
                prevWasSpace = (ch == " " || ch == "\t")
            }
            utf16Offset += step
        }
        return nil
    }

    private static func offset(_ range: NSRange, by delta: Int) -> NSRange {
        NSRange(location: range.location + delta, length: range.length)
    }
}
