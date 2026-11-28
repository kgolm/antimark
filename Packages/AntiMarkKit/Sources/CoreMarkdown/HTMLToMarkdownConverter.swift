import Foundation

/// Converts HTML (such as rich text copied from Apple Notes) into clean, Apple-Notes-compatible Markdown.
public enum HTMLToMarkdownConverter {
    public static func convert(_ html: String) -> String {
        let cleaned = stripNonContentBlocks(html)
        let tokens = tokenize(cleaned)
        var builder = MarkdownBuilder()
        builder.process(tokens)
        return builder.result
    }

    // MARK: - Pre-cleaning

    private static func stripNonContentBlocks(_ html: String) -> String {
        var output = html
        let patterns = [
            #"(?is)<head\b[^>]*>.*?</head>"#,
            #"(?is)<style\b[^>]*>.*?</style>"#,
            #"(?is)<script\b[^>]*>.*?</script>"#,
            #"(?is)<!--.*?-->"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let ns = output as NSString
                output = regex.stringByReplacingMatches(
                    in: output,
                    range: NSRange(location: 0, length: ns.length),
                    withTemplate: ""
                )
            }
        }
        return output
    }

    // MARK: - Tokenizer

    private enum Token {
        case openTag(name: String, attributes: [String: String], selfClosing: Bool)
        case closeTag(name: String)
        case text(String)
    }

    private static func tokenize(_ html: String) -> [Token] {
        var tokens: [Token] = []
        var idx = html.startIndex

        while idx < html.endIndex {
            if html[idx] == "<", let closeIdx = html[idx...].firstIndex(of: ">") {
                let rawTag = String(html[html.index(after: idx)..<closeIdx])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                idx = html.index(after: closeIdx)

                if rawTag.isEmpty || rawTag.hasPrefix("!") || rawTag.hasPrefix("?") {
                    continue
                }
                if rawTag.hasPrefix("/") {
                    let name = rawTag.dropFirst()
                        .split(whereSeparator: \.isWhitespace)
                        .first
                        .map { String($0).lowercased() } ?? ""
                    if !name.isEmpty {
                        tokens.append(.closeTag(name: name))
                    }
                } else {
                    let selfClosing = rawTag.hasSuffix("/")
                    let tagBody = selfClosing ? String(rawTag.dropLast()) : rawTag
                    let (name, attrs) = parseTagNameAndAttributes(tagBody)
                    if !name.isEmpty {
                        tokens.append(.openTag(name: name, attributes: attrs, selfClosing: selfClosing))
                    }
                }
            } else {
                let nextTag = html[idx...].firstIndex(of: "<") ?? html.endIndex
                let rawText = String(html[idx..<nextTag])
                if !rawText.isEmpty {
                    tokens.append(.text(decodeHTMLEntities(rawText)))
                }
                idx = nextTag
            }
        }
        return tokens
    }

    private static func parseTagNameAndAttributes(_ body: String) -> (String, [String: String]) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstSpace = trimmed.firstIndex(where: \.isWhitespace) else {
            return (trimmed.lowercased(), [:])
        }
        let name = String(trimmed[..<firstSpace]).lowercased()
        let attrSection = String(trimmed[firstSpace...])
        var attrs: [String: String] = [:]

        let pattern = #"([A-Za-z0-9_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = attrSection as NSString
            for match in regex.matches(in: attrSection, range: NSRange(location: 0, length: ns.length)) {
                let key = ns.substring(with: match.range(at: 1)).lowercased()
                let value: String
                if match.range(at: 2).location != NSNotFound {
                    value = decodeHTMLEntities(ns.substring(with: match.range(at: 2)))
                } else if match.range(at: 3).location != NSNotFound {
                    value = decodeHTMLEntities(ns.substring(with: match.range(at: 3)))
                } else if match.range(at: 4).location != NSNotFound {
                    value = decodeHTMLEntities(ns.substring(with: match.range(at: 4)))
                } else {
                    value = ""
                }
                attrs[key] = value
            }
        }
        return (name, attrs)
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")

        // Numeric entities: &#123; or &#x1F;
        if result.contains("&#"),
           let regex = try? NSRegularExpression(pattern: #"&#(x[0-9A-Fa-f]+|[0-9]+);"#) {
            let ns = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let codeStr = ns.substring(with: match.range(at: 1))
                let scalarValue: UInt32?
                if codeStr.hasPrefix("x") || codeStr.hasPrefix("X") {
                    scalarValue = UInt32(codeStr.dropFirst(), radix: 16)
                } else {
                    scalarValue = UInt32(codeStr, radix: 10)
                }
                if let value = scalarValue,
                   let scalar = UnicodeScalar(value),
                   let swiftRange = Range(match.range, in: result) {
                    result.replaceSubrange(swiftRange, with: String(scalar))
                }
            }
        }
        return result
    }

    // MARK: - Stateful Markdown Builder

    private struct ListContext {
        let ordered: Bool
        var counter: Int
    }

    private struct LinkContext {
        let href: String
        var text: String = ""
    }

    private struct TableContext {
        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentCell: String = ""
        var inCell: Bool = false
    }

    private struct MarkdownBuilder {
        private var output = ""
        private var listStack: [ListContext] = []
        private var linkStack: [LinkContext] = []
        private var table: TableContext?
        private var inPre = false
        private var inBlockquote = false
        private var inSpanStyleStack: [String] = []

        var result: String {
            var lines = output
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)

            // Collapse runs of more than 2 blank lines
            var normalized: [String] = []
            var consecutiveEmpty = 0
            for line in lines {
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    consecutiveEmpty += 1
                    if consecutiveEmpty <= 1 {
                        normalized.append("")
                    }
                } else {
                    consecutiveEmpty = 0
                    normalized.append(line)
                }
            }
            while normalized.first == "" { normalized.removeFirst() }
            while normalized.last == "" { normalized.removeLast() }
            lines = normalized
            return lines.joined(separator: "\n")
        }

        private mutating func emit(_ string: String) {
            if !linkStack.isEmpty {
                linkStack[linkStack.count - 1].text.append(string)
            } else if table?.inCell == true {
                table?.currentCell.append(string)
            } else {
                output.append(string)
            }
        }

        private mutating func ensureBlankLine() {
            if output.isEmpty { return }
            if output.hasSuffix("\n\n") { return }
            if output.hasSuffix("\n") {
                output.append("\n")
            } else {
                output.append("\n\n")
            }
        }

        private mutating func ensureLineBreak() {
            if !output.isEmpty && !output.hasSuffix("\n") {
                output.append("\n")
            }
        }

        mutating func process(_ tokens: [Token]) {
            for token in tokens {
                switch token {
                case .text(let text):
                    handleText(text)
                case .openTag(let name, let attrs, let selfClosing):
                    handleOpenTag(name: name, attrs: attrs, selfClosing: selfClosing)
                case .closeTag(let name):
                    handleCloseTag(name: name)
                }
            }
        }

        private mutating func handleText(_ text: String) {
            if inPre {
                emit(text)
                return
            }
            let collapsed = text.replacingOccurrences(
                of: #"[\t\n\r ]+"#,
                with: " ",
                options: .regularExpression
            )
            if collapsed == " " && (output.isEmpty || output.hasSuffix("\n")) && linkStack.isEmpty && table?.inCell != true {
                return
            }
            emit(collapsed)
        }

        private mutating func handleOpenTag(name: String, attrs: [String: String], selfClosing: Bool) {
            switch name {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = Int(String(name.dropFirst())) ?? 1
                ensureBlankLine()
                emit(String(repeating: "#", count: level) + " ")
            case "p", "div":
                if listStack.isEmpty && table == nil {
                    ensureLineBreak()
                }
                if inBlockquote && output.hasSuffix("\n") {
                    emit("> ")
                }
            case "br":
                if table?.inCell == true {
                    emit(" ")
                } else {
                    emit("\n")
                    if inBlockquote {
                        emit("> ")
                    }
                }
            case "hr":
                ensureBlankLine()
                emit("---\n\n")
            case "strong", "b":
                emit("**")
            case "em", "i":
                emit("*")
            case "del", "s", "strike":
                emit("~~")
            case "code":
                if !inPre {
                    emit("`")
                }
            case "pre":
                ensureBlankLine()
                inPre = true
                emit("```\n")
            case "blockquote":
                ensureBlankLine()
                inBlockquote = true
                emit("> ")
            case "ul":
                if listStack.isEmpty { ensureBlankLine() } else { ensureLineBreak() }
                listStack.append(ListContext(ordered: false, counter: 1))
            case "ol":
                if listStack.isEmpty { ensureBlankLine() } else { ensureLineBreak() }
                let start = attrs["start"].flatMap(Int.init) ?? 1
                listStack.append(ListContext(ordered: true, counter: start))
            case "li":
                ensureLineBreak()
                let indent = String(repeating: "  ", count: max(0, listStack.count - 1))
                if let top = listStack.last {
                    if top.ordered {
                        let num = top.counter
                        listStack[listStack.count - 1].counter += 1
                        emit("\(indent)\(num). ")
                    } else {
                        emit("\(indent)- ")
                    }
                } else {
                    emit("- ")
                }
            case "input":
                if attrs["type"]?.lowercased() == "checkbox" {
                    let isChecked = attrs.keys.contains("checked")
                    let marker = isChecked ? "[x] " : "[ ] "
                    if output.hasSuffix("- ") {
                        emit(marker)
                    } else {
                        emit("- \(marker)")
                    }
                }
            case "a":
                let href = attrs["href"] ?? ""
                linkStack.append(LinkContext(href: href))
            case "img":
                let alt = attrs["alt"] ?? ""
                let src = attrs["src"] ?? ""
                if !src.isEmpty {
                    emit("![\(alt)](\(src))")
                }
            case "table":
                ensureBlankLine()
                table = TableContext()
            case "tr":
                table?.currentRow = []
            case "th", "td":
                table?.currentCell = ""
                table?.inCell = true
            case "span":
                let style = (attrs["style"] ?? "").lowercased()
                if style.contains("font-weight: bold") || style.contains("font-weight:bold") || style.contains("font-weight: 700") {
                    inSpanStyleStack.append("**")
                    emit("**")
                } else if style.contains("font-style: italic") || style.contains("font-style:italic") {
                    inSpanStyleStack.append("*")
                    emit("*")
                } else if style.contains("line-through") {
                    inSpanStyleStack.append("~~")
                    emit("~~")
                } else {
                    inSpanStyleStack.append("")
                }
            default:
                _ = selfClosing
            }
        }

        private mutating func handleCloseTag(name: String) {
            switch name {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                emit("\n\n")
            case "p", "div":
                if listStack.isEmpty && table == nil {
                    ensureLineBreak()
                }
            case "strong", "b":
                emit("**")
            case "em", "i":
                emit("*")
            case "del", "s", "strike":
                emit("~~")
            case "code":
                if !inPre {
                    emit("`")
                }
            case "pre":
                if !output.hasSuffix("\n") { emit("\n") }
                emit("```\n\n")
                inPre = false
            case "blockquote":
                inBlockquote = false
                ensureBlankLine()
            case "ul", "ol":
                if !listStack.isEmpty { listStack.removeLast() }
                if listStack.isEmpty { ensureBlankLine() }
            case "li":
                ensureLineBreak()
            case "a":
                if let link = linkStack.popLast() {
                    let label = link.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if link.href.isEmpty {
                        emit(label)
                    } else {
                        emit("[\(label)](\(link.href))")
                    }
                }
            case "th", "td":
                if let cell = table?.currentCell {
                    let trimmed = cell
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: "|", with: "\\|")
                    table?.currentRow.append(trimmed)
                }
                table?.currentCell = ""
                table?.inCell = false
            case "tr":
                if let row = table?.currentRow, !row.isEmpty {
                    table?.rows.append(row)
                }
                table?.currentRow = []
            case "table":
                if let builtTable = table, !builtTable.rows.isEmpty {
                    let colCount = builtTable.rows.map(\.count).max() ?? 0
                    if colCount > 0 {
                        for (rowIndex, row) in builtTable.rows.enumerated() {
                            let padded = row + Array(repeating: "", count: max(0, colCount - row.count))
                            output.append("| " + padded.joined(separator: " | ") + " |\n")
                            if rowIndex == 0 {
                                let sep = Array(repeating: "---", count: colCount)
                                output.append("| " + sep.joined(separator: " | ") + " |\n")
                            }
                        }
                        output.append("\n")
                    }
                }
                table = nil
            case "span":
                if let marker = inSpanStyleStack.popLast(), !marker.isEmpty {
                    emit(marker)
                }
            default:
                break
            }
        }
    }
}
