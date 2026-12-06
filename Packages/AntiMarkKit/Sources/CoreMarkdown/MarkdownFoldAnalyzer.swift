import Foundation

/// A collapsible structural region in a Markdown / Agentic document (ATX heading or multi-line paired XML prompt block).
public struct FoldRegion: Sendable, Equatable, Hashable, Identifiable {
    public enum Kind: Sendable, Equatable, Hashable {
        case heading(level: Int)
        case xmlBlock(tagName: String)
    }

    public var id: Int { startLine }

    /// 1-based line number of the visible header line (`# Heading` or `<tag>`).
    public let startLine: Int

    /// 1-based inclusive end line of the collapsible body (strictly `> startLine`).
    public let endLine: Int

    public let kind: Kind

    public init(startLine: Int, endLine: Int, kind: Kind) {
        self.startLine = startLine
        self.endLine = endLine
        self.kind = kind
    }

    /// 1-based closed range of lines hidden when this region is collapsed (`(startLine + 1)...endLine`).
    public var hiddenLineRange: ClosedRange<Int> {
        (startLine + 1)...endLine
    }
}

/// Pure, OS-independent analyzer for collapsible Markdown headings (`#`–`######`)
/// and multi-line paired semantic XML prompt blocks (`<tag>...</tag>`).
/// Strictly respects YAML frontmatter, fenced code blocks, and XML nesting boundaries.
public enum MarkdownFoldAnalyzer {
    /// Computes all valid, non-empty fold regions in `source`, sorted by 1-based `startLine`.
    public static func regions(in source: String) -> [FoldRegion] {
        guard !source.isEmpty else { return [] }

        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count >= 2 else { return [] }

        let frontmatter = YAMLFrontmatterParser.analyze(source)
        let firstScanIndex = frontmatter.closedLineRange.map { $0.upperBound } ?? 0
        guard firstScanIndex < lines.count else { return [] }

        // Last meaningful document line (exclude the synthetic empty trailing element after a final `\n`)
        let effectiveLastLine: Int
        if lines.count > 1, lines.last == "" {
            effectiveLastLine = lines.count - 1
        } else {
            effectiveLastLine = lines.count
        }
        guard effectiveLastLine >= 2 else { return [] }

        // 1. Collect all multi-line paired semantic XML blocks outside YAML frontmatter and fenced code blocks.
        var xmlRegions: [FoldRegion] = []
        collectXMLRegions(
            in: lines,
            range: firstScanIndex..<effectiveLastLine,
            depth: 0,
            maxDepth: 8,
            into: &xmlRegions
        )

        // 2. Collect all ATX headings (`#`..`######`) outside YAML frontmatter and fenced code blocks.
        var headings: [(line: Int, level: Int)] = []
        var activeFence: String?
        for idx in firstScanIndex..<effectiveLastLine {
            let line = lines[idx]
            XMLPromptBlockSupport.updateFenceState(for: line, activeFence: &activeFence)
            if activeFence != nil { continue }

            if let level = parseATXHeadingLevel(line) {
                headings.append((line: idx + 1, level: level))
            }
        }

        // 3. Resolve each heading's fold boundary (clamped to any enclosing XML block and next heading of <= level).
        var headingRegions: [FoldRegion] = []
        for (hIndex, heading) in headings.enumerated() {
            let enclosingXML = innermostEnclosingXMLBlock(forLine: heading.line, in: xmlRegions)
            let maxAllowedEnd = enclosingXML.map { $0.endLine - 1 } ?? effectiveLastLine

            var rawEnd = maxAllowedEnd
            if hIndex + 1 < headings.count {
                for next in headings[(hIndex + 1)...] {
                    if next.line > maxAllowedEnd {
                        break
                    }
                    // A sibling or higher-level heading ends this section, provided it isn't nested inside a deeper XML block
                    // that started after this heading.
                    let nextEnclosingXML = innermostEnclosingXMLBlock(forLine: next.line, in: xmlRegions)
                    if nextEnclosingXML == enclosingXML && next.level <= heading.level {
                        rawEnd = next.line - 1
                        break
                    }
                }
            }

            guard rawEnd > heading.line else { continue }

            // Require at least one non-empty body line (never emit a fold region for empty headings)
            let hasNonEmptyBody = ((heading.line + 1)...rawEnd).contains { lineNum in
                !lines[lineNum - 1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            guard hasNonEmptyBody else { continue }

            headingRegions.append(
                FoldRegion(startLine: heading.line, endLine: rawEnd, kind: .heading(level: heading.level))
            )
        }

        return (xmlRegions + headingRegions).sorted { $0.startLine < $1.startLine }
    }

    /// Returns the fold region starting at `line` (1-based), if any.
    public static func region(startingAt line: Int, in regions: [FoldRegion]) -> FoldRegion? {
        regions.first { $0.startLine == line }
    }

    /// Returns the innermost fold region covering `line` (either on its header line or inside its body).
    public static func innermostRegion(containingLine line: Int, in regions: [FoldRegion]) -> FoldRegion? {
        if let exact = region(startingAt: line, in: regions) {
            return exact
        }
        return regions
            .filter { $0.startLine <= line && line <= $0.endLine }
            .max { lhs, rhs in
                if lhs.startLine != rhs.startLine {
                    return lhs.startLine < rhs.startLine
                }
                return lhs.endLine > rhs.endLine
            }
    }

    /// Computes sorted, merged 1-based closed line ranges hidden by `collapsedStartLines`.
    public static func hiddenLineRanges(
        in regions: [FoldRegion],
        collapsedStartLines: Set<Int>
    ) -> [ClosedRange<Int>] {
        guard !collapsedStartLines.isEmpty else { return [] }
        let raw = regions
            .filter { collapsedStartLines.contains($0.startLine) }
            .map(\.hiddenLineRange)
            .sorted { $0.lowerBound < $1.lowerBound }

        var merged: [ClosedRange<Int>] = []
        for range in raw {
            if let last = merged.last, range.lowerBound <= last.upperBound + 1 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// Returns `true` when 1-based `line` is currently hidden inside any collapsed region's body.
    public static func isLineHidden(_ line: Int, in hiddenRanges: [ClosedRange<Int>]) -> Bool {
        for range in hiddenRanges {
            if line < range.lowerBound { return false }
            if range.contains(line) { return true }
        }
        return false
    }

    /// Computes UTF-16 `NSRange`s corresponding to hidden body lines for TextKit 1 glyph folding.
    /// The visible header line's trailing `\n` is ALWAYS preserved so caret placement at header EOL stays intact.
    public static func collapsedUTF16Ranges(
        in source: String,
        regions: [FoldRegion],
        collapsedStartLines: Set<Int>
    ) -> [NSRange] {
        let hidden = hiddenLineRanges(in: regions, collapsedStartLines: collapsedStartLines)
        guard !hidden.isEmpty, !source.isEmpty else { return [] }

        let lineUTF16Ranges = utf16LineRanges(in: source)
        guard !lineUTF16Ranges.isEmpty else { return [] }

        var result: [NSRange] = []
        for range in hidden {
            let startIdx = range.lowerBound - 1
            let endIdx = min(range.upperBound - 1, lineUTF16Ranges.count - 1)
            guard startIdx >= 0, startIdx <= endIdx, startIdx < lineUTF16Ranges.count else {
                continue
            }
            let location = lineUTF16Ranges[startIdx].location
            let endLoc = lineUTF16Ranges[endIdx].location + lineUTF16Ranges[endIdx].length
            if endLoc > location {
                result.append(NSRange(location: location, length: endLoc - location))
            }
        }
        return result
    }

    /// Removes any collapsed regions whose body contains `line` (1-based), returning the updated collapsed set.
    /// Used for auto-reveal on search navigation (`⌘G`), YAML diagnostic jumps, and edits into hidden text.
    public static func expandingRegions(
        containingLine line: Int,
        in regions: [FoldRegion],
        collapsedStartLines: Set<Int>
    ) -> Set<Int> {
        guard !collapsedStartLines.isEmpty else { return collapsedStartLines }
        var updated = collapsedStartLines
        for region in regions where updated.contains(region.startLine) {
            if region.hiddenLineRange.contains(line) {
                updated.remove(region.startLine)
            }
        }
        return updated
    }

    /// Remaps `previousCollapsed` line numbers across a text edit so folds above/below the edited span stay anchored.
    public static func remappingCollapsedLines(
        previousCollapsed: Set<Int>,
        oldText: String,
        newText: String
    ) -> Set<Int> {
        guard !previousCollapsed.isEmpty else { return [] }
        let newRegions = regions(in: newText)
        let validNewLines = Set(newRegions.map(\.startLine))
        guard !validNewLines.isEmpty else { return [] }

        if oldText == newText {
            return previousCollapsed.intersection(validNewLines)
        }

        let oldLines = oldText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let newLines = newText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var commonPrefix = 0
        let minCount = min(oldLines.count, newLines.count)
        while commonPrefix < minCount && oldLines[commonPrefix] == newLines[commonPrefix] {
            commonPrefix += 1
        }

        var commonSuffix = 0
        while commonSuffix < (minCount - commonPrefix)
            && oldLines[oldLines.count - 1 - commonSuffix] == newLines[newLines.count - 1 - commonSuffix] {
            commonSuffix += 1
        }

        let oldSuffixStartLine = oldLines.count - commonSuffix + 1 // 1-based
        let lineDelta = newLines.count - oldLines.count

        var remapped: Set<Int> = []
        for oldLine in previousCollapsed {
            let candidateLine: Int
            if oldLine <= commonPrefix {
                candidateLine = oldLine
            } else if oldLine >= oldSuffixStartLine {
                candidateLine = oldLine + lineDelta
            } else {
                // Inside the modified middle span: preserve only if same line still starts a valid fold region
                // with identical trimmed header text.
                candidateLine = oldLine
                if candidateLine >= 1,
                   candidateLine <= newLines.count,
                   oldLine >= 1,
                   oldLine <= oldLines.count,
                   oldLines[oldLine - 1].trimmingCharacters(in: .whitespaces)
                    != newLines[candidateLine - 1].trimmingCharacters(in: .whitespaces) {
                    continue
                }
            }
            if validNewLines.contains(candidateLine) {
                remapped.insert(candidateLine)
            }
        }
        return remapped
    }

    // MARK: - Internal Helpers

    /// Parses CommonMark/GFM ATX heading level (`1...6`), rejecting `#Tag` without space/tab/EOL.
    public static func parseATXHeadingLevel(_ line: String) -> Int? {
        var leadingSpaces = 0
        var idx = line.startIndex
        while idx < line.endIndex && line[idx] == " " && leadingSpaces < 3 {
            leadingSpaces += 1
            idx = line.index(after: idx)
        }
        guard idx < line.endIndex && line[idx] == "#" else { return nil }

        var hashes = 0
        while idx < line.endIndex && line[idx] == "#" && hashes <= 6 {
            hashes += 1
            idx = line.index(after: idx)
        }
        guard hashes >= 1, hashes <= 6 else { return nil }

        if idx == line.endIndex {
            return hashes
        }
        let nextChar = line[idx]
        if nextChar == " " || nextChar == "\t" || nextChar == "\r" {
            return hashes
        }
        return nil
    }

    private static func collectXMLRegions(
        in allLines: [String],
        range: Range<Int>,
        depth: Int,
        maxDepth: Int,
        into regions: inout [FoldRegion]
    ) {
        guard !range.isEmpty, depth < maxDepth else { return }
        var idx = range.lowerBound
        var activeFence: String?

        while idx < range.upperBound {
            let line = allLines[idx]
            XMLPromptBlockSupport.updateFenceState(for: line, activeFence: &activeFence)

            if activeFence == nil {
                if XMLPromptBlockSupport.parseSingleLinePairedTag(line) != nil {
                    idx += 1
                    continue
                }
                if let openMatch = XMLPromptBlockSupport.parseStandaloneOpeningTag(line),
                   let closeIdx = findMatchingCloseIndex(
                       in: allLines,
                       tagName: openMatch.tagName,
                       searchRange: (idx + 1)..<range.upperBound
                   ) {
                    regions.append(
                        FoldRegion(
                            startLine: idx + 1,
                            endLine: closeIdx + 1,
                            kind: .xmlBlock(tagName: openMatch.tagName)
                        )
                    )
                    collectXMLRegions(
                        in: allLines,
                        range: (idx + 1)..<closeIdx,
                        depth: depth + 1,
                        maxDepth: maxDepth,
                        into: &regions
                    )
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
            XMLPromptBlockSupport.updateFenceState(for: line, activeFence: &activeFence)
            if activeFence != nil { continue }

            if XMLPromptBlockSupport.parseSingleLinePairedTag(line) != nil {
                continue
            }
            if let open = XMLPromptBlockSupport.parseStandaloneOpeningTag(line), open.tagName == tagName {
                nesting += 1
            } else if let close = XMLPromptBlockSupport.parseStandaloneClosingTag(line), close == tagName {
                nesting -= 1
                if nesting == 0 {
                    return i
                }
            }
        }
        return nil
    }

    private static func innermostEnclosingXMLBlock(
        forLine line: Int,
        in xmlRegions: [FoldRegion]
    ) -> FoldRegion? {
        xmlRegions
            .filter { $0.startLine < line && line < $0.endLine }
            .max { lhs, rhs in
                if lhs.startLine != rhs.startLine {
                    return lhs.startLine < rhs.startLine
                }
                return lhs.endLine > rhs.endLine
            }
    }

    /// Returns UTF-16 `NSRange` (including trailing `\n` when present) for each 1-based line in `source`.
    public static func utf16LineRanges(in source: String) -> [NSRange] {
        let ns = source as NSString
        let totalLength = ns.length
        guard totalLength > 0 else { return [NSRange(location: 0, length: 0)] }

        var ranges: [NSRange] = []
        var location = 0
        while location < totalLength {
            let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
            ranges.append(lineRange)
            location = lineRange.location + lineRange.length
        }
        // Preserve trailing empty line if text ends with `\n`
        if source.hasSuffix("\n") {
            ranges.append(NSRange(location: totalLength, length: 0))
        }
        return ranges
    }
}
