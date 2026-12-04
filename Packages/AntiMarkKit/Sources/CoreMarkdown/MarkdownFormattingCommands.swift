import Foundation
import Markdown

/// Formatting commands aligned with macOS Apple Notes keyboard shortcuts (Option A).
public enum MarkdownFormattingCommand: Sendable, Equatable {
    case bold                   // ⌘B
    case italic                 // ⌘I
    case strikethrough          // ⇧⌘X
    case monospace              // ⇧⌘M (inline code or fenced code block)
    case heading1               // ⇧⌘T (Title)
    case heading2               // ⇧⌘H (Heading)
    case heading3               // ⇧⌘J (Subheading)
    case body                   // ⇧⌘B (Body / strip block prefix)
    case checklist              // ⇧⌘L (Toggle - [ ] prefix)
    case toggleChecklistState   // ⇧⌘U (Toggle [ ] <-> [x])
    case bulletList             // Toggle * prefix
    case numberedList           // Toggle 1. prefix
    case blockquote             // ⌘' (Toggle > prefix)
    case link(url: String?)     // ⌘K
    case wrapXMLTag(name: String) // ⌃⌘X (Wrap selection/line in semantic XML prompt tag)
    case cleanUpTextToMarkdown    // ⌃⇧⌘M (Deterministic Text-to-Markdown recovery)
    case insertYAMLFrontmatter(suggestedName: String?) // ⌃⌥⌘Y (Idempotent frontmatter quick-insert)
    case insertAgenticTemplate(AgenticTemplateKind, suggestedName: String?) // Insert structured prompt/matrix snippet
}

/// Pure result of applying a formatting transformation to Markdown text and its UTF-16 selection.
public struct TextEditResult: Sendable, Equatable {
    public let text: String
    public let selection: NSRange

    public init(text: String, selection: NSRange) {
        self.text = text
        self.selection = selection
    }
}

/// Pure, UI-independent Markdown text editing transformations.
public enum MarkdownFormattingCommands {
    public static func apply(
        _ command: MarkdownFormattingCommand,
        to text: String,
        selection: NSRange
    ) -> TextEditResult {
        let nsText = text as NSString
        let clampedLocation = min(max(selection.location, 0), nsText.length)
        let clampedLength = min(max(selection.length, 0), nsText.length - clampedLocation)
        let safeSelection = NSRange(location: clampedLocation, length: clampedLength)

        switch command {
        case .bold:
            return toggleInlineDelimiter("**", in: text, selection: safeSelection)
        case .italic:
            return toggleInlineDelimiter("*", in: text, selection: safeSelection)
        case .strikethrough:
            return toggleInlineDelimiter("~~", in: text, selection: safeSelection)
        case .monospace:
            return toggleMonospace(in: text, selection: safeSelection)
        case .heading1:
            return toggleHeading(level: 1, in: text, selection: safeSelection)
        case .heading2:
            return toggleHeading(level: 2, in: text, selection: safeSelection)
        case .heading3:
            return toggleHeading(level: 3, in: text, selection: safeSelection)
        case .body:
            return convertToBody(in: text, selection: safeSelection)
        case .checklist:
            return toggleChecklistPrefix(in: text, selection: safeSelection)
        case .toggleChecklistState:
            return toggleChecklistCompletionOnSelectedLines(in: text, selection: safeSelection)
        case .bulletList:
            return toggleLinePrefix("* ", in: text, selection: safeSelection)
        case .numberedList:
            return toggleNumberedList(in: text, selection: safeSelection)
        case .blockquote:
            return toggleLinePrefix("> ", in: text, selection: safeSelection)
        case .link(let url):
            return insertLink(url: url, in: text, selection: safeSelection)
        case .wrapXMLTag(let name):
            return wrapInXMLTag(rawName: name, in: text, selection: safeSelection)
        case .cleanUpTextToMarkdown:
            return TextToMarkdownCleaner.clean(text, selection: safeSelection)
        case .insertYAMLFrontmatter(let suggestedName):
            return AgenticSnippetTemplates.insertYAMLFrontmatter(into: text, suggestedName: suggestedName)
        case .insertAgenticTemplate(let kind, let suggestedName):
            return AgenticSnippetTemplates.insertTemplate(kind, into: text, selection: safeSelection, suggestedName: suggestedName)
        }
    }

    /// Toggles the checkbox at the given 0-based AST checklist item index without reformatting other lines.
    public static func toggleCheckbox(in text: String, atCheckboxIndex targetIndex: Int) -> String {
        guard targetIndex >= 0 else { return text }
        let frontmatter = YAMLFrontmatterParser.analyze(text)
        let neutralized = XMLPromptBlockSupport.neutralizeWrapperLines(in: frontmatter.linePreservingMarkdownBody)
        let document = Document(parsing: neutralized)
        var finder = CheckboxRangeFinder(targetIndex: targetIndex)
        finder.visit(document)
        guard let sourceRange = finder.foundRange else { return text }

        let lines = text.components(separatedBy: "\n")
        let lineIndex = sourceRange.lowerBound.line - 1
        guard lineIndex >= 0 && lineIndex < lines.count else { return text }

        var line = lines[lineIndex]
        if let uncheckedRange = line.range(of: "[ ]") {
            line.replaceSubrange(uncheckedRange, with: "[x]")
        } else if let checkedLower = line.range(of: "[x]") {
            line.replaceSubrange(checkedLower, with: "[ ]")
        } else if let checkedUpper = line.range(of: "[X]") {
            line.replaceSubrange(checkedUpper, with: "[ ]")
        } else {
            return text
        }

        var updatedLines = lines
        updatedLines[lineIndex] = line
        return updatedLines.joined(separator: "\n")
    }

    // MARK: - Inline Transformations

    private static func toggleInlineDelimiter(
        _ delimiter: String,
        in text: String,
        selection: NSRange
    ) -> TextEditResult {
        let nsText = text as NSString
        let delimLen = (delimiter as NSString).length
        let selectedText = nsText.substring(with: selection)

        // Case 1: Selected text itself starts and ends with the delimiter (avoid mistaking ** for *)
        if selection.length >= delimLen * 2,
           selectedText.hasPrefix(delimiter),
           selectedText.hasSuffix(delimiter),
           !(delimiter == "*" && selectedText.hasPrefix("**") && selectedText.hasSuffix("**") && selectedText.count >= 4) {
            let inner = (selectedText as NSString).substring(
                with: NSRange(location: delimLen, length: selection.length - delimLen * 2)
            )
            let updated = nsText.replacingCharacters(in: selection, with: inner)
            return TextEditResult(
                text: updated,
                selection: NSRange(location: selection.location, length: (inner as NSString).length)
            )
        }

        // Case 2: Delimiters sit immediately outside the current selection
        if selection.location >= delimLen,
           selection.location + selection.length + delimLen <= nsText.length {
            let beforeRange = NSRange(location: selection.location - delimLen, length: delimLen)
            let afterRange = NSRange(location: selection.location + selection.length, length: delimLen)
            let before = nsText.substring(with: beforeRange)
            let after = nsText.substring(with: afterRange)

            var isDoubleStarCollision = false
            if delimiter == "*",
               selection.location >= 2,
               selection.location + selection.length + 2 <= nsText.length {
                let before2 = nsText.substring(with: NSRange(location: selection.location - 2, length: 2))
                let after2 = nsText.substring(with: NSRange(location: selection.location + selection.length, length: 2))
                if before2 == "**" && after2 == "**" {
                    // Check if triple-star (bold+italic), which IS allowed to unwrap single *
                    let hasThirdBefore = selection.location >= 3 &&
                        nsText.substring(with: NSRange(location: selection.location - 3, length: 3)) == "***"
                    if !hasThirdBefore {
                        isDoubleStarCollision = true
                    }
                }
            }

            if before == delimiter && after == delimiter && !isDoubleStarCollision {
                let outerRange = NSRange(
                    location: selection.location - delimLen,
                    length: selection.length + delimLen * 2
                )
                let updated = nsText.replacingCharacters(in: outerRange, with: selectedText)
                return TextEditResult(
                    text: updated,
                    selection: NSRange(location: selection.location - delimLen, length: selection.length)
                )
            }
        }

        // Case 3: Wrap selection (or insert empty pair with cursor inside)
        let replacement = "\(delimiter)\(selectedText)\(delimiter)"
        let updated = nsText.replacingCharacters(in: selection, with: replacement)
        return TextEditResult(
            text: updated,
            selection: NSRange(location: selection.location + delimLen, length: selection.length)
        )
    }

    private static func toggleMonospace(in text: String, selection: NSRange) -> TextEditResult {
        let nsText = text as NSString
        let selectedText = nsText.substring(with: selection)
        if selectedText.contains("\n") {
            let trimmed = selectedText
            if trimmed.hasPrefix("```\n") && trimmed.hasSuffix("\n```") {
                let inner = String(trimmed.dropFirst(4).dropLast(4))
                let updated = nsText.replacingCharacters(in: selection, with: inner)
                return TextEditResult(
                    text: updated,
                    selection: NSRange(location: selection.location, length: (inner as NSString).length)
                )
            }
            let fenced = "```\n\(selectedText)\n```"
            let updated = nsText.replacingCharacters(in: selection, with: fenced)
            return TextEditResult(
                text: updated,
                selection: NSRange(location: selection.location + 4, length: (selectedText as NSString).length)
            )
        }
        return toggleInlineDelimiter("`", in: text, selection: selection)
    }

    private static func insertLink(url: String?, in text: String, selection: NSRange) -> TextEditResult {
        let nsText = text as NSString
        let selectedText = nsText.substring(with: selection)
        let label = selectedText.isEmpty ? "Link" : selectedText
        let targetURL = url ?? "https://"
        let replacement = "[\(label)](\(targetURL))"
        let updated = nsText.replacingCharacters(in: selection, with: replacement)

        if selectedText.isEmpty {
            // Select "Link" so the user can type the link title immediately
            return TextEditResult(
                text: updated,
                selection: NSRange(location: selection.location + 1, length: (label as NSString).length)
            )
        } else {
            // Select the URL placeholder inside (...) so the user can paste/type URL immediately
            let urlOffset = selection.location + 1 + (label as NSString).length + 2
            return TextEditResult(
                text: updated,
                selection: NSRange(location: urlOffset, length: (targetURL as NSString).length)
            )
        }
    }

    // MARK: - Line / Block Transformations

    private static func transformSelectedLines(
        in text: String,
        selection: NSRange,
        transform: ([String]) -> [String]
    ) -> TextEditResult {
        let nsText = text as NSString
        let lineRange = nsText.lineRange(for: selection)

        // Separate trailing newline so we don't accidentally transform an extra empty line
        let blockSubstring = nsText.substring(with: lineRange)
        let endsWithNewline = blockSubstring.hasSuffix("\n")
        let contentWithoutTrailingNewline = endsWithNewline ? String(blockSubstring.dropLast()) : blockSubstring
        let lines = contentWithoutTrailingNewline.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        let transformedLines = transform(lines)
        var replacement = transformedLines.joined(separator: "\n")
        if endsWithNewline {
            replacement.append("\n")
        }

        let updated = nsText.replacingCharacters(in: lineRange, with: replacement)
        let newContentLength = (replacement as NSString).length - (endsWithNewline ? 1 : 0)
        return TextEditResult(
            text: updated,
            selection: NSRange(location: lineRange.location, length: max(0, newContentLength))
        )
    }

    private static func stripHeadingPrefix(_ line: String) -> String {
        var idx = line.startIndex
        var hashes = 0
        while idx < line.endIndex && line[idx] == "#" && hashes < 6 {
            hashes += 1
            idx = line.index(after: idx)
        }
        if hashes > 0 && idx < line.endIndex && line[idx] == " " {
            return String(line[line.index(after: idx)...])
        }
        return line
    }

    private static func stripBlockPrefix(_ line: String) -> String {
        let withoutHeading = stripHeadingPrefix(line)
        if withoutHeading != line { return withoutHeading }

        let prefixes = ["- [ ] ", "- [x] ", "- [X] ", "* [ ] ", "* [x] ", "* [X] ", "* ", "- ", "> "]
        for prefix in prefixes where line.hasPrefix(prefix) {
            return String(line.dropFirst(prefix.count))
        }

        // Ordered list prefix like "1. " or "12. "
        var idx = line.startIndex
        while idx < line.endIndex && line[idx].isNumber {
            idx = line.index(after: idx)
        }
        if idx > line.startIndex, idx < line.endIndex, line[idx] == "." {
            let afterDot = line.index(after: idx)
            if afterDot < line.endIndex && line[afterDot] == " " {
                return String(line[line.index(after: afterDot)...])
            }
        }
        return line
    }

    private static func toggleHeading(level: Int, in text: String, selection: NSRange) -> TextEditResult {
        let prefix = String(repeating: "#", count: level) + " "
        return transformSelectedLines(in: text, selection: selection) { lines in
            let allHaveTarget = lines.allSatisfy { $0.hasPrefix(prefix) }
            return lines.map { line in
                if allHaveTarget {
                    return String(line.dropFirst(prefix.count))
                }
                return prefix + stripHeadingPrefix(line)
            }
        }
    }

    private static func convertToBody(in text: String, selection: NSRange) -> TextEditResult {
        transformSelectedLines(in: text, selection: selection) { lines in
            lines.map { stripBlockPrefix($0) }
        }
    }

    private static func toggleChecklistPrefix(in text: String, selection: NSRange) -> TextEditResult {
        transformSelectedLines(in: text, selection: selection) { lines in
            let allChecklists = lines.allSatisfy {
                $0.hasPrefix("- [ ] ") || $0.hasPrefix("- [x] ") || $0.hasPrefix("- [X] ")
            }
            return lines.map { line in
                if allChecklists {
                    return String(line.dropFirst(6))
                }
                return "- [ ] " + stripBlockPrefix(line)
            }
        }
    }

    private static func toggleChecklistCompletionOnSelectedLines(
        in text: String,
        selection: NSRange
    ) -> TextEditResult {
        transformSelectedLines(in: text, selection: selection) { lines in
            lines.map { line in
                if line.hasPrefix("- [ ] ") {
                    return "- [x] " + line.dropFirst(6)
                } else if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
                    return "- [ ] " + line.dropFirst(6)
                }
                return line
            }
        }
    }

    private static func toggleLinePrefix(
        _ prefix: String,
        in text: String,
        selection: NSRange
    ) -> TextEditResult {
        transformSelectedLines(in: text, selection: selection) { lines in
            let allPrefixed = lines.allSatisfy { $0.hasPrefix(prefix) }
            return lines.map { line in
                if allPrefixed {
                    return String(line.dropFirst(prefix.count))
                }
                return prefix + line
            }
        }
    }

    private static func toggleNumberedList(in text: String, selection: NSRange) -> TextEditResult {
        transformSelectedLines(in: text, selection: selection) { lines in
            let numberedRegex = try? NSRegularExpression(pattern: #"^\d+\.\s"#)
            let allNumbered = lines.allSatisfy { line in
                let ns = line as NSString
                return numberedRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil
            }
            if allNumbered {
                return lines.map { stripBlockPrefix($0) }
            }
            return lines.enumerated().map { idx, line in
                "\(idx + 1). \(stripBlockPrefix(line))"
            }
        }
    }

    private static func wrapInXMLTag(rawName: String, in text: String, selection: NSRange) -> TextEditResult {
        let tag = XMLPromptBlockSupport.sanitizeTagName(rawName) ?? "context"
        let openTag = "<\(tag)>"
        let closeTag = "</\(tag)>"
        let nsText = text as NSString

        if selection.length == 0 {
            let lineRange = nsText.lineRange(for: selection)
            let rawLine = nsText.substring(with: lineRange)
            let endsWithLF = rawLine.hasSuffix("\n")
            let lineContent = endsWithLF ? String(rawLine.dropLast()) : rawLine

            if lineContent.trimmingCharacters(in: .whitespaces).isEmpty {
                let block = "\(openTag)\n\n\(closeTag)"
                let updated = nsText.replacingCharacters(in: selection, with: block)
                let caretOffset = selection.location + (openTag as NSString).length + 1
                return TextEditResult(
                    text: updated,
                    selection: NSRange(location: caretOffset, length: 0)
                )
            } else {
                var wrapped = "\(openTag)\n\(lineContent)\n\(closeTag)"
                if endsWithLF {
                    wrapped.append("\n")
                }
                let updated = nsText.replacingCharacters(in: lineRange, with: wrapped)
                let innerOffset = lineRange.location + (openTag as NSString).length + 1
                return TextEditResult(
                    text: updated,
                    selection: NSRange(location: innerOffset, length: (lineContent as NSString).length)
                )
            }
        }

        let selectedText = nsText.substring(with: selection)
        let fullLinesRange = nsText.lineRange(for: selection)
        let startsAtLineStart = (selection.location == fullLinesRange.location)
        let endsAtLineEnd = (selection.location + selection.length == fullLinesRange.location + fullLinesRange.length)
            || (selection.location + selection.length + 1 == fullLinesRange.location + fullLinesRange.length
                && nsText.substring(with: fullLinesRange).hasSuffix("\n"))

        if selectedText.contains("\n") || (startsAtLineStart && endsAtLineEnd) {
            let endsWithLF = selectedText.hasSuffix("\n")
            let inner = endsWithLF ? String(selectedText.dropLast()) : selectedText
            var wrapped = "\(openTag)\n\(inner)\n\(closeTag)"
            if endsWithLF {
                wrapped.append("\n")
            }
            let updated = nsText.replacingCharacters(in: selection, with: wrapped)
            let innerOffset = selection.location + (openTag as NSString).length + 1
            return TextEditResult(
                text: updated,
                selection: NSRange(location: innerOffset, length: (inner as NSString).length)
            )
        } else {
            let wrapped = "\(openTag)\(selectedText)\(closeTag)"
            let updated = nsText.replacingCharacters(in: selection, with: wrapped)
            let innerOffset = selection.location + (openTag as NSString).length
            return TextEditResult(
                text: updated,
                selection: NSRange(location: innerOffset, length: (selectedText as NSString).length)
            )
        }
    }
}

private struct CheckboxRangeFinder: MarkupWalker {
    let targetIndex: Int
    var currentIndex: Int = 0
    var foundRange: SourceRange?

    mutating func visitListItem(_ listItem: ListItem) {
        guard foundRange == nil else { return }
        if listItem.checkbox != nil {
            if currentIndex == targetIndex {
                foundRange = listItem.range
                return
            }
            currentIndex += 1
        }
        descendInto(listItem)
    }
}
