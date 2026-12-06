import Foundation

/// Built-in semantic XML prompt tag presets and line-preserving block segmentation for AI agent files.
public enum XMLPromptBlockSupport {
    /// Standard semantic XML prompt tags offered as one-click menu presets.
    public static let presetTagNames: [String] = [
        "context",
        "instructions",
        "constraints",
        "example",
        "output_format"
    ]

    /// Standard HTML & dangerous executable tags that must NEVER be promoted to semantic XML prompt containers.
    private static let excludedHTMLTagNames: Set<String> = [
        // Executable / security-sensitive tags
        "script", "style", "iframe", "object", "embed", "applet", "form", "input",
        "button", "textarea", "select", "option", "meta", "link", "base", "svg", "math",
        // Standard HTML structural & inline tags
        "html", "head", "body", "div", "span", "p", "a", "img", "ul", "ol", "li",
        "table", "thead", "tbody", "tfoot", "tr", "th", "td", "caption", "colgroup", "col",
        "pre", "code", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "br",
        "strong", "em", "b", "i", "u", "del", "ins", "s", "sub", "sup", "mark", "small",
        "details", "summary", "audio", "video", "source", "track", "picture", "canvas",
        "figure", "figcaption", "section", "article", "header", "footer", "nav", "main", "aside"
    ]

    /// Segment inside a Markdown document preserving exact 1-based line offsets for `data-line` scroll sync.
    public enum Segment: Sendable, Equatable {
        case markdown(linePreservingSource: String)
        case xmlBlock(
            openLine: Int,
            closeLine: Int,
            tagName: String,
            rawAttributes: String,
            children: [Segment]
        )
    }

    /// Normalizes user-entered tag input (e.g. `"<context>"` or `" output_format "`) and validates XML tag syntax.
    public static func sanitizeTagName(_ raw: String) -> String? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("</") {
            cleaned.removeFirst(2)
        } else if cleaned.hasPrefix("<") {
            cleaned.removeFirst()
        }
        if cleaned.hasSuffix("/>") {
            cleaned.removeLast(2)
        } else if cleaned.hasSuffix(">") {
            cleaned.removeLast()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip any attributes if user pasted `<context role="system">`
        if let spaceIdx = cleaned.firstIndex(where: { $0.isWhitespace }) {
            cleaned = String(cleaned[..<spaceIdx])
        }
        guard isValidPromptTagName(cleaned) else { return nil }
        return cleaned
    }

    /// Returns `true` when `name` is a valid XML tag identifier and not a standard/dangerous HTML element.
    public static func isValidPromptTagName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 64 else { return false }
        guard !excludedHTMLTagNames.contains(name.lowercased()) else { return false }

        var scalars = name.unicodeScalars.makeIterator()
        guard let first = scalars.next(),
              CharacterSet.letters.contains(first) || first == "_" else {
            return false
        }
        while let scalar = scalars.next() {
            let ok = CharacterSet.letters.contains(scalar)
                || CharacterSet.decimalDigits.contains(scalar)
                || scalar == "_" || scalar == "-" || scalar == "."
            if !ok { return false }
        }
        return true
    }

    // MARK: - Line-Level Tag Parsing

    struct OpeningTagMatch: Equatable {
        let tagName: String
        let rawAttributes: String
    }

    struct SingleLineTagMatch: Equatable {
        let tagName: String
        let rawAttributes: String
        let innerContent: String
    }

    static func parseStandaloneOpeningTag(_ line: String) -> OpeningTagMatch? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("<"),
              !trimmed.hasPrefix("</"),
              !trimmed.hasPrefix("<!"),
              !trimmed.hasPrefix("<?"),
              trimmed.hasSuffix(">"),
              !trimmed.hasSuffix("/>") else {
            return nil
        }
        let inner = String(trimmed.dropFirst().dropLast())
        // Must be a single tag without nested `<` or `>`
        guard !inner.contains("<"), !inner.contains(">") else { return nil }

        let parts = inner.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard let rawName = parts.first.map(String.init),
              isValidPromptTagName(rawName) else {
            return nil
        }
        let attrs = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
        guard areSafeDisplayAttributes(attrs) else { return nil }
        return OpeningTagMatch(tagName: rawName, rawAttributes: attrs)
    }

    static func parseStandaloneClosingTag(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("</"), trimmed.hasSuffix(">") else { return nil }
        let name = String(trimmed.dropFirst(2).dropLast()).trimmingCharacters(in: .whitespaces)
        guard isValidPromptTagName(name) else { return nil }
        return name
    }

    static func parseSingleLinePairedTag(_ line: String) -> SingleLineTagMatch? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("<"),
              !trimmed.hasPrefix("</"),
              let openCloseIdx = trimmed.firstIndex(of: ">") else {
            return nil
        }
        let openHeader = String(trimmed[...openCloseIdx])
        guard let openMatch = parseStandaloneOpeningTag(openHeader) else { return nil }

        let closingToken = "</\(openMatch.tagName)>"
        guard trimmed.hasSuffix(closingToken),
              trimmed.count >= openHeader.count + closingToken.count else {
            return nil
        }
        let startInner = trimmed.index(after: openCloseIdx)
        let endInner = trimmed.index(trimmed.endIndex, offsetBy: -closingToken.count)
        guard startInner <= endInner else { return nil }
        let inner = String(trimmed[startInner..<endInner])
        return SingleLineTagMatch(
            tagName: openMatch.tagName,
            rawAttributes: openMatch.rawAttributes,
            innerContent: inner
        )
    }

    public static func isStandaloneSemanticXMLTagLine(_ line: String) -> Bool {
        parseStandaloneOpeningTag(line) != nil
            || parseStandaloneClosingTag(line) != nil
            || parseSingleLinePairedTag(line) != nil
    }

    private static func areSafeDisplayAttributes(_ attrs: String) -> Bool {
        guard !attrs.isEmpty else { return true }
        let lower = attrs.lowercased()
        if lower.contains("javascript:") || lower.contains("onerror") || lower.contains("onload") || lower.contains("onclick") {
            return false
        }
        return true
    }

    // MARK: - Line-Preserving Segmentation

    /// Splits line-preserving Markdown (after YAML frontmatter neutralization) into alternating Markdown
    /// and paired semantic XML prompt containers while keeping exact 1-based line numbers for every block.
    public static func segment(_ linePreservingSource: String, maxDepth: Int = 8) -> [Segment] {
        let lines = linePreservingSource.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return segmentLines(lines, range: 0..<lines.count, totalLineCount: lines.count, depth: 0, maxDepth: maxDepth)
    }

    /// Replaces matched standalone semantic XML opening/closing wrapper lines with empty strings so AST walkers
    /// (`extractAttachmentReferences`, `toggleCheckbox`) inspect Markdown inside XML blocks at exact 1-based lines.
    public static func neutralizeWrapperLines(in linePreservingSource: String) -> String {
        var lines = linePreservingSource.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        neutralizeRange(&lines, range: 0..<lines.count, depth: 0, maxDepth: 8)
        return lines.joined(separator: "\n")
    }

    private static func segmentLines(
        _ allLines: [String],
        range: Range<Int>,
        totalLineCount: Int,
        depth: Int,
        maxDepth: Int
    ) -> [Segment] {
        guard !range.isEmpty else { return [] }
        guard depth < maxDepth else {
            return [.markdown(linePreservingSource: buildSlice(from: allLines, keeping: range))]
        }

        var segments: [Segment] = []
        var markdownRunStart = range.lowerBound
        var idx = range.lowerBound
        var activeFence: String?

        func flushMarkdownRun(upTo endExclusive: Int) {
            guard markdownRunStart < endExclusive else { return }
            let sliceRange = markdownRunStart..<endExclusive
            let hasContent = allLines[sliceRange].contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if hasContent {
                segments.append(.markdown(linePreservingSource: buildSlice(from: allLines, keeping: sliceRange)))
            }
        }

        while idx < range.upperBound {
            let line = allLines[idx]
            updateFenceState(for: line, activeFence: &activeFence)

            if activeFence == nil {
                // 1. Single-line paired `<tag>content</tag>`
                if let single = parseSingleLinePairedTag(line) {
                    flushMarkdownRun(upTo: idx)
                    var syntheticLines = Array(repeating: "", count: idx + 1)
                    syntheticLines[idx] = single.innerContent
                    let innerSlice = syntheticLines.joined(separator: "\n")
                    segments.append(
                        .xmlBlock(
                            openLine: idx + 1,
                            closeLine: idx + 1,
                            tagName: single.tagName,
                            rawAttributes: single.rawAttributes,
                            children: single.innerContent.trimmingCharacters(in: .whitespaces).isEmpty
                                ? []
                                : [.markdown(linePreservingSource: innerSlice)]
                        )
                    )
                    idx += 1
                    markdownRunStart = idx
                    continue
                }

                // 2. Multi-line paired `<tag> ... </tag>`
                if let openMatch = parseStandaloneOpeningTag(line),
                   let closeIdx = findMatchingCloseIndex(
                       in: allLines,
                       tagName: openMatch.tagName,
                       searchRange: (idx + 1)..<range.upperBound
                   ) {
                    flushMarkdownRun(upTo: idx)
                    let innerChildren = segmentLines(
                        allLines,
                        range: (idx + 1)..<closeIdx,
                        totalLineCount: totalLineCount,
                        depth: depth + 1,
                        maxDepth: maxDepth
                    )
                    segments.append(
                        .xmlBlock(
                            openLine: idx + 1,
                            closeLine: closeIdx + 1,
                            tagName: openMatch.tagName,
                            rawAttributes: openMatch.rawAttributes,
                            children: innerChildren
                        )
                    )
                    idx = closeIdx + 1
                    markdownRunStart = idx
                    continue
                }
            }

            idx += 1
        }

        flushMarkdownRun(upTo: range.upperBound)
        return segments
    }

    private static func neutralizeRange(
        _ lines: inout [String],
        range: Range<Int>,
        depth: Int,
        maxDepth: Int
    ) {
        guard !range.isEmpty, depth < maxDepth else { return }
        var idx = range.lowerBound
        var activeFence: String?

        while idx < range.upperBound {
            let line = lines[idx]
            updateFenceState(for: line, activeFence: &activeFence)

            if activeFence == nil {
                if let single = parseSingleLinePairedTag(line) {
                    lines[idx] = single.innerContent
                    idx += 1
                    continue
                }
                if let openMatch = parseStandaloneOpeningTag(line),
                   let closeIdx = findMatchingCloseIndex(
                       in: lines,
                       tagName: openMatch.tagName,
                       searchRange: (idx + 1)..<range.upperBound
                   ) {
                    lines[idx] = ""
                    lines[closeIdx] = ""
                    neutralizeRange(&lines, range: (idx + 1)..<closeIdx, depth: depth + 1, maxDepth: maxDepth)
                    idx = closeIdx + 1
                    continue
                }
            }
            idx += 1
        }
    }

    private static func findMatchingCloseIndex(
        in lines: [String],
        tagName: String,
        searchRange: Range<Int>
    ) -> Int? {
        var nesting = 1
        var activeFence: String?
        for i in searchRange {
            let line = lines[i]
            updateFenceState(for: line, activeFence: &activeFence)
            if activeFence != nil { continue }

            if parseSingleLinePairedTag(line) != nil {
                continue
            }
            if let open = parseStandaloneOpeningTag(line), open.tagName == tagName {
                nesting += 1
            } else if let close = parseStandaloneClosingTag(line), close == tagName {
                nesting -= 1
                if nesting == 0 {
                    return i
                }
            }
        }
        return nil
    }

    private static func buildSlice(from allLines: [String], keeping range: Range<Int>) -> String {
        var slice = Array(repeating: "", count: range.upperBound)
        for i in range {
            slice[i] = allLines[i]
        }
        return slice.joined(separator: "\n")
    }

    static func updateFenceState(for line: String, activeFence: inout String?) {
        let trimmed = line.drop(while: { $0 == " " })
        if trimmed.hasPrefix("```") {
            let ticks = String(trimmed.prefix(while: { $0 == "`" }))
            if let current = activeFence {
                if current.hasPrefix("`") && ticks.count >= current.count && trimmed.dropFirst(ticks.count).allSatisfy({ $0 == " " || $0 == "\r" }) {
                    activeFence = nil
                }
            } else {
                activeFence = ticks
            }
        } else if trimmed.hasPrefix("~~~") {
            let tildes = String(trimmed.prefix(while: { $0 == "~" }))
            if let current = activeFence {
                if current.hasPrefix("~") && tildes.count >= current.count && trimmed.dropFirst(tildes.count).allSatisfy({ $0 == " " || $0 == "\r" }) {
                    activeFence = nil
                }
            } else {
                activeFence = tildes
            }
        }
    }
}
