import Foundation
import Markdown

/// Configuration for rendering Markdown AST into HTML.
public struct HTMLRenderOptions: Sendable {
    public enum Mode: Sendable, Equatable {
        /// Interactive preview rendered inside AntiMark's offline WKWebView.
        case preview
        /// Clean light-mode print document tailored for native `WKWebView.createPDF` export.
        case printPDF
        /// Clean HTML tailored for pasting rich text into Apple Notes and other macOS apps.
        case clipboard
    }

    public var mode: Mode
    /// Optional closure mapping raw Markdown image/media destinations (e.g. `Attachments/UUID.png`)
    /// into a displayable URL string (e.g. `antimark-asset://...`).
    public var assetURLResolver: (@Sendable (String) -> String)?
    /// Optional closure mapping clickable link & attachment-card destinations (`<a href="...">`).
    /// Falls back to `assetURLResolver` when `nil`. Separating this from `assetURLResolver` ensures
    /// native PDF export embeds images via `antimark-asset://` while emitting real `file://` hyperlinks.
    public var linkURLResolver: (@Sendable (String) -> String)?
    /// 1-based start lines of collapsed headings or multi-line XML prompt blocks (honored ONLY in `.preview` mode;
    /// `.printPDF` and `.clipboard` always render 100% of the document).
    public var collapsedStartLines: Set<Int>
    /// Whether interactive fold chevrons are emitted on headings & XML headers in `.preview` mode.
    public var enableFoldingControls: Bool

    public init(
        mode: Mode = .preview,
        assetURLResolver: (@Sendable (String) -> String)? = nil,
        linkURLResolver: (@Sendable (String) -> String)? = nil,
        collapsedStartLines: Set<Int> = [],
        enableFoldingControls: Bool = true
    ) {
        self.mode = mode
        self.assetURLResolver = assetURLResolver
        self.linkURLResolver = linkURLResolver
        self.collapsedStartLines = collapsedStartLines
        self.enableFoldingControls = enableFoldingControls
    }
}

/// Visits a `swift-markdown` AST and produces semantic HTML5 output with Apple Notes compatibility.
public struct MarkdownHTMLRenderer {
    private let options: HTMLRenderOptions
    private var checkboxCounter: Int = 0
    private var foldableHeadingLines: Set<Int> = []
    private var hiddenLineRanges: [ClosedRange<Int>] = []

    public init(options: HTMLRenderOptions = .init()) {
        self.options = options
    }

    public mutating func renderFragment(_ document: Document) -> String {
        checkboxCounter = 0
        foldableHeadingLines = []
        hiddenLineRanges = []
        return document.children.map { render($0) }.joined()
    }

    public mutating func renderFragment(source: String) -> String {
        checkboxCounter = 0
        if options.mode == .preview {
            let regions = MarkdownFoldAnalyzer.regions(in: source)
            foldableHeadingLines = Set(
                regions.compactMap { region in
                    if case .heading = region.kind { return region.startLine }
                    return nil
                }
            )
            hiddenLineRanges = MarkdownFoldAnalyzer.hiddenLineRanges(
                in: regions,
                collapsedStartLines: options.collapsedStartLines
            )
        } else {
            foldableHeadingLines = []
            hiddenLineRanges = []
        }

        let frontmatter = YAMLFrontmatterParser.analyze(source)
        var html = ""

        if frontmatter.hasClosedFrontmatter && (options.mode == .preview || options.mode == .printPDF) {
            html += renderFrontmatterCard(frontmatter)
        }

        let segments = XMLPromptBlockSupport.segment(frontmatter.linePreservingMarkdownBody)
        html += renderSegments(segments)
        return html
    }

    public mutating func renderFullDocument(_ document: Document) -> String {
        wrapBodyInFullDocument(renderFragment(document))
    }

    public mutating func renderFullDocument(source: String) -> String {
        wrapBodyInFullDocument(renderFragment(source: source))
    }

    private func wrapBodyInFullDocument(_ body: String) -> String {
        let stylesheet = options.mode == .printPDF
            ? Self.previewStylesheet + "\n" + Self.printOverridesStylesheet
            : Self.previewStylesheet
        let scriptSection = options.mode == .printPDF
            ? ""
            : "<script>\n\(Self.previewScript)\n</script>"
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <style>
        \(stylesheet)
        </style>
        </head>
        <body>
        <article class="markdown-body">
        \(body)
        </article>
        \(scriptSection)
        </body>
        </html>
        """
    }

    private mutating func renderSegments(_ segments: [XMLPromptBlockSupport.Segment]) -> String {
        var out = ""
        for segment in segments {
            switch segment {
            case .markdown(let slice):
                let doc = Document(parsing: slice, options: [.parseBlockDirectives])
                out += doc.children.map { render($0) }.joined()
            case .xmlBlock(let openLine, let closeLine, let tagName, let rawAttributes, let children):
                let innerHTML = renderSegments(children)
                let labelText = rawAttributes.isEmpty ? tagName : "\(tagName) \(rawAttributes)"
                if options.mode == .clipboard {
                    out += "<p><code>&lt;\(Self.escapeHTML(labelText))&gt;</code></p>\n\(innerHTML)<p><code>&lt;/\(Self.escapeHTML(tagName))&gt;</code></p>\n"
                } else {
                    let isMultiLine = closeLine > openLine
                    let isCollapsed = options.mode == .preview && isMultiLine && options.collapsedStartLines.contains(openLine)
                    let isHidden = options.mode == .preview && isLineHidden(openLine)
                    let lineAttribute = options.mode == .preview ? " data-line=\"\(openLine)\"" : ""
                    let sectionClass = isCollapsed ? "xml-prompt-block is-collapsed" : "xml-prompt-block"
                    let sectionHidden = isHidden ? " data-fold-hidden=\"true\" hidden" : ""
                    let bodyHidden = isCollapsed ? " data-fold-hidden=\"true\" hidden" : ""
                    let toggleButton: String
                    let ellipsisSpan: String
                    if options.mode == .preview && options.enableFoldingControls && isMultiLine {
                        let chevronSVG = Self.foldChevronSVG(collapsed: isCollapsed)
                        let expanded = isCollapsed ? "false" : "true"
                        toggleButton = "<button type=\"button\" class=\"fold-toggle xml-fold-toggle\" data-fold-line=\"\(openLine)\" aria-expanded=\"\(expanded)\">\(chevronSVG)</button>"
                        ellipsisSpan = isCollapsed ? "<button type=\"button\" class=\"fold-ellipsis\" data-fold-line=\"\(openLine)\" aria-label=\"Expand section\">&ctdot;</button>" : ""
                    } else {
                        toggleButton = ""
                        ellipsisSpan = ""
                    }
                    out += """
                    <section class="\(sectionClass)"\(lineAttribute)\(sectionHidden) data-xml-tag="\(Self.escapeAttribute(tagName))">
                    <div class="xml-prompt-header">\(toggleButton)<span class="xml-prompt-badge">&lt;\(Self.escapeHTML(labelText))&gt;</span>\(ellipsisSpan)</div>
                    <div class="xml-prompt-body"\(bodyHidden)>
                    \(innerHTML)</div>
                    </section>
                    """
                    out += "\n"
                }
            }
        }
        return out
    }

    private func renderFrontmatterCard(_ frontmatter: YAMLFrontmatterAnalysis) -> String {
        let lineAttribute = options.mode == .preview ? " data-line=\"1\"" : ""
        var rowsHTML = ""
        if frontmatter.entries.isEmpty {
            rowsHTML = "<div class=\"yaml-empty\">Empty YAML frontmatter</div>"
        } else {
            rowsHTML += "<dl class=\"yaml-grid\">"
            for entry in frontmatter.entries {
                rowsHTML += "<dt>\(Self.escapeHTML(entry.key))</dt><dd>\(Self.escapeHTML(entry.value))</dd>"
            }
            rowsHTML += "</dl>"
        }
        return """
        <section class="yaml-frontmatter"\(lineAttribute)>
        <div class="yaml-frontmatter-header">YAML Frontmatter</div>
        \(rowsHTML)
        </section>
        """ + "\n"
    }

    // MARK: - Block & Inline Dispatch

    private mutating func render(_ markup: any Markup) -> String {
        switch markup {
        case let heading as Heading:
            return renderHeading(heading)
        case let paragraph as Paragraph:
            return renderParagraph(paragraph)
        case let text as Text:
            return renderText(text.string)
        case let strong as Strong:
            return "<strong>\(renderChildren(strong))</strong>"
        case let emphasis as Emphasis:
            return "<em>\(renderChildren(emphasis))</em>"
        case let strike as Strikethrough:
            return "<del>\(renderChildren(strike))</del>"
        case let inlineCode as InlineCode:
            return "<code>\(Self.escapeHTML(inlineCode.code))</code>"
        case let codeBlock as CodeBlock:
            return renderCodeBlock(codeBlock)
        case let blockQuote as BlockQuote:
            return "<blockquote\(blockAttrs(blockQuote))>\(renderChildren(blockQuote))</blockquote>\n"
        case let unorderedList as UnorderedList:
            let hasTasks = unorderedList.listItems.contains { $0.checkbox != nil }
            let cls = hasTasks ? " class=\"task-list\"" : ""
            return "<ul\(cls)\(blockAttrs(unorderedList))>\n\(renderChildren(unorderedList))</ul>\n"
        case let orderedList as OrderedList:
            let start = orderedList.startIndex != 1 ? " start=\"\(orderedList.startIndex)\"" : ""
            return "<ol\(start)\(blockAttrs(orderedList))>\n\(renderChildren(orderedList))</ol>\n"
        case let listItem as ListItem:
            return renderListItem(listItem)
        case let table as Table:
            return renderTable(table)
        case let image as Image:
            return renderImage(image)
        case let link as Link:
            return renderLink(link)
        case let thematicBreak as ThematicBreak:
            return "<hr\(blockAttrs(thematicBreak))>\n"
        case is LineBreak:
            return "<br>\n"
        case is SoftBreak:
            return "\n"
        case let inlineHTML as InlineHTML:
            if let sanitizedImg = renderSafeHTMLImageTag(inlineHTML.rawHTML, markup: inlineHTML) {
                return sanitizedImg
            }
            return Self.escapeHTML(inlineHTML.rawHTML)
        case let htmlBlock as HTMLBlock:
            if let sanitizedImg = renderSafeHTMLImageTag(htmlBlock.rawHTML, markup: htmlBlock) {
                return "<p\(blockAttrs(htmlBlock))>\(sanitizedImg)</p>\n"
            }
            return "<pre class=\"raw-html\"\(blockAttrs(htmlBlock))><code>\(Self.escapeHTML(htmlBlock.rawHTML))</code></pre>\n"
        default:
            return renderChildren(markup)
        }
    }

    private mutating func renderChildren(_ markup: any Markup) -> String {
        markup.children.map { render($0) }.joined()
    }

    private mutating func renderHeading(_ heading: Heading) -> String {
        let level = min(max(heading.level, 1), 6)
        let inner = renderChildren(heading)
        if options.mode == .preview, options.enableFoldingControls, let startLine = heading.range?.lowerBound.line, foldableHeadingLines.contains(startLine) {
            let isCollapsed = options.collapsedStartLines.contains(startLine)
            let cls = isCollapsed ? "foldable-heading is-collapsed" : "foldable-heading"
            let chevronSVG = Self.foldChevronSVG(collapsed: isCollapsed)
            let expanded = isCollapsed ? "false" : "true"
            let ellipsis = isCollapsed ? "<button type=\"button\" class=\"fold-ellipsis\" data-fold-line=\"\(startLine)\" aria-label=\"Expand section\">&ctdot;</button>" : ""
            return "<h\(level) class=\"\(cls)\"\(blockAttrs(heading))><button type=\"button\" class=\"fold-toggle\" data-fold-line=\"\(startLine)\" aria-expanded=\"\(expanded)\">\(chevronSVG)</button><span class=\"heading-title\">\(inner)</span>\(ellipsis)</h\(level)>\n"
        }
        return "<h\(level)\(blockAttrs(heading))>\(inner)</h\(level)>\n"
    }

    private mutating func renderParagraph(_ paragraph: Paragraph) -> String {
        "<p\(blockAttrs(paragraph))>\(renderChildren(paragraph))</p>\n"
    }

    private func renderCodeBlock(_ codeBlock: CodeBlock) -> String {
        let langClass: String
        if let language = codeBlock.language?.trimmingCharacters(in: .whitespacesAndNewlines),
           !language.isEmpty {
            let safeLang = language.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "+" }
            langClass = safeLang.isEmpty ? "" : " class=\"language-\(safeLang)\""
        } else {
            langClass = ""
        }
        return "<pre\(blockAttrs(codeBlock))><code\(langClass)>\(Self.escapeHTML(codeBlock.code))</code></pre>\n"
    }

    private mutating func renderListItem(_ item: ListItem) -> String {
        if let checkbox = item.checkbox {
            let index = checkboxCounter
            checkboxCounter += 1
            let isChecked = (checkbox == .checked)
            let inner = renderListItemInnerContent(item)
            if options.mode == .clipboard {
                let symbol = isChecked ? "☑" : "☐"
                return "<li>\(symbol) \(inner)</li>\n"
            }
            if options.mode == .printPDF {
                let checkedAttr = isChecked ? " checked" : ""
                let itemClass = isChecked ? "task-list-item checked" : "task-list-item"
                return "<li class=\"\(itemClass)\"><span class=\"task-label\"><input type=\"checkbox\" class=\"task-checkbox\" disabled\(checkedAttr)><span class=\"task-text\">\(inner)</span></span></li>\n"
            }
            let checkedAttr = isChecked ? " checked" : ""
            let itemClass = isChecked ? "task-list-item checked" : "task-list-item"
            return "<li class=\"\(itemClass)\"\(lineAttr(item))><label class=\"task-label\"><input type=\"checkbox\" class=\"task-checkbox\" data-checkbox-index=\"\(index)\"\(checkedAttr)><span class=\"task-text\">\(inner)</span></label></li>\n"
        }
        let inner = renderListItemInnerContent(item)
        return "<li\(lineAttr(item))>\(inner)</li>\n"
    }

    private mutating func renderListItemInnerContent(_ item: ListItem) -> String {
        let children = Array(item.children)
        if children.count == 1, let paragraph = children.first as? Paragraph {
            return renderChildren(paragraph)
        }
        return children.map { render($0) }.joined()
    }

    private mutating func renderTable(_ table: Table) -> String {
        let alignments = table.columnAlignments
        var html = "<div class=\"table-wrapper\"\(blockAttrs(table))><table>\n"

        // Head
        html += "<thead>\n<tr>\n"
        for (colIdx, cell) in table.head.cells.enumerated() {
            let align = alignmentStyle(for: alignments, index: colIdx)
            html += "<th\(align)>\(renderChildren(cell))</th>\n"
        }
        html += "</tr>\n</thead>\n"

        // Body
        let bodyRows = Array(table.body.rows)
        if !bodyRows.isEmpty {
            html += "<tbody>\n"
            for row in bodyRows {
                html += "<tr>\n"
                for (colIdx, cell) in row.cells.enumerated() {
                    let align = alignmentStyle(for: alignments, index: colIdx)
                    html += "<td\(align)>\(renderChildren(cell))</td>\n"
                }
                html += "</tr>\n"
            }
            html += "</tbody>\n"
        }

        html += "</table></div>\n"
        return html
    }

    private func alignmentStyle(for alignments: [Table.ColumnAlignment?], index: Int) -> String {
        guard index < alignments.count, let alignment = alignments[index] else { return "" }
        switch alignment {
        case .left:
            return " style=\"text-align: left;\""
        case .center:
            return " style=\"text-align: center;\""
        case .right:
            return " style=\"text-align: right;\""
        }
    }

    private func renderImage(_ image: Image) -> String {
        let rawSource = image.source ?? ""
        let safeRaw = sanitizeURL(rawSource)
        let alt = image.plainText
        let kind = AttachmentReference.classify(destination: safeRaw, usesImageSyntax: true)

        // Apple Notes exports PDF attachments using Markdown image syntax: ![PDF](Attachments/<UUID>.pdf)
        if kind == .pdf {
            let resolvedLink = sanitizeURL(resolveLinkURL(safeRaw))
            let displayName = alt.isEmpty ? (safeRaw as NSString).lastPathComponent : alt
            if options.mode == .clipboard {
                return "<a href=\"\(Self.escapeAttribute(resolvedLink))\">\(Self.escapeHTML(displayName))</a>"
            }
            return """
            <a class="attachment-card attachment-pdf"\(lineAttr(image)) href="\(Self.escapeAttribute(resolvedLink))" data-attachment-path="\(Self.escapeAttribute(safeRaw))"><span class="attachment-badge">PDF</span><span class="attachment-name">\(Self.escapeHTML(displayName))</span></a>
            """
        }

        let resolvedSource = sanitizeURL(resolveAssetURL(safeRaw))
        let titleAttr = image.title.map { " title=\"\(Self.escapeAttribute($0))\"" } ?? ""
        return "<img src=\"\(Self.escapeAttribute(resolvedSource))\" alt=\"\(Self.escapeAttribute(alt))\"\(lineAttr(image))\(titleAttr) loading=\"lazy\">"
    }

    private mutating func renderLink(_ link: Link) -> String {
        let rawDestination = link.destination ?? ""
        let safeRaw = sanitizeURL(rawDestination)
        let resolvedLink = sanitizeURL(resolveLinkURL(safeRaw))
        let resolvedMedia = sanitizeURL(resolveAssetURL(safeRaw))
        let kind = AttachmentReference.classify(destination: safeRaw, usesImageSyntax: false)
        let innerHTML = renderChildren(link)
        let titleAttr = link.title.map { " title=\"\(Self.escapeAttribute($0))\"" } ?? ""

        if (options.mode == .preview || options.mode == .printPDF) && safeRaw != "#" && (kind == .audio || kind == .document || kind == .pdf) {
            let ext = ((safeRaw as NSString).pathExtension).uppercased()
            let badge = ext.isEmpty ? "FILE" : ext
            let cardClass = kind == .audio ? "attachment-card attachment-audio" : "attachment-card"
            let card = """
            <a class="\(cardClass)"\(lineAttr(link)) href="\(Self.escapeAttribute(resolvedLink))"\(titleAttr) data-attachment-path="\(Self.escapeAttribute(safeRaw))"><span class="attachment-badge">\(Self.escapeHTML(badge))</span><span class="attachment-name">\(innerHTML)</span></a>
            """
            if kind == .audio && options.mode == .preview {
                return """
                <span class="audio-attachment"\(lineAttr(link))>\(card)<audio controls preload="metadata" src="\(Self.escapeAttribute(resolvedMedia))"></audio></span>
                """
            }
            return card
        }

        return "<a href=\"\(Self.escapeAttribute(resolvedLink))\"\(titleAttr)>\(innerHTML)</a>"
    }

    private func renderText(_ text: String) -> String {
        let escaped = Self.escapeHTML(text)
        guard options.mode == .preview || options.mode == .printPDF else {
            return escaped
        }
        return Self.highlightAppleNotesTags(inEscapedHTML: escaped)
    }

    private func resolveAssetURL(_ raw: String) -> String {
        if let resolver = options.assetURLResolver {
            return resolver(raw)
        }
        return raw
    }

    private func resolveLinkURL(_ raw: String) -> String {
        if let resolver = options.linkURLResolver {
            return resolver(raw)
        }
        return resolveAssetURL(raw)
    }

    private static let standaloneImgTagRegex = try? NSRegularExpression(
        pattern: #"^\s*<img\b([^>]+)/?>\s*$"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let htmlAttrRegex = try? NSRegularExpression(
        pattern: #"([A-Za-z0-9_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
        options: []
    )

    private func renderSafeHTMLImageTag(_ rawHTML: String, markup: any Markup) -> String? {
        guard let tagRegex = Self.standaloneImgTagRegex,
              let attrRegex = Self.htmlAttrRegex else { return nil }
        let nsRaw = rawHTML as NSString
        guard let match = tagRegex.firstMatch(in: rawHTML, range: NSRange(location: 0, length: nsRaw.length)) else {
            return nil
        }
        let attrSlice = nsRaw.substring(with: match.range(at: 1))
        let nsAttr = attrSlice as NSString
        var attrs: [String: String] = [:]
        for attrMatch in attrRegex.matches(in: attrSlice, range: NSRange(location: 0, length: nsAttr.length)) {
            let key = nsAttr.substring(with: attrMatch.range(at: 1)).lowercased()
            let val: String
            if attrMatch.range(at: 2).location != NSNotFound {
                val = nsAttr.substring(with: attrMatch.range(at: 2))
            } else if attrMatch.range(at: 3).location != NSNotFound {
                val = nsAttr.substring(with: attrMatch.range(at: 3))
            } else {
                val = ""
            }
            attrs[key] = val
        }
        guard let rawSrc = attrs["src"], !rawSrc.isEmpty else { return nil }
        let safeRaw = sanitizeURL(rawSrc)
        let resolvedSrc = sanitizeURL(resolveAssetURL(safeRaw))
        let alt = attrs["alt"] ?? ""
        return "<img src=\"\(Self.escapeAttribute(resolvedSrc))\" alt=\"\(Self.escapeAttribute(alt))\"\(lineAttr(markup)) loading=\"lazy\">"
    }

    private func sanitizeURL(_ url: String) -> String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("javascript:") || lower.hasPrefix("vbscript:") || lower.hasPrefix("data:text/html") {
            return "#"
        }
        return trimmed
    }

    private func lineAttr(_ markup: any Markup) -> String {
        guard options.mode == .preview, let line = markup.range?.lowerBound.line else {
            return ""
        }
        return " data-line=\"\(line)\""
    }

    private func isLineHidden(_ line: Int) -> Bool {
        MarkdownFoldAnalyzer.isLineHidden(line, in: hiddenLineRanges)
    }

    private func blockAttrs(_ markup: any Markup) -> String {
        guard options.mode == .preview, let line = markup.range?.lowerBound.line else {
            return ""
        }
        if isLineHidden(line) {
            return " data-line=\"\(line)\" data-fold-hidden=\"true\" hidden"
        }
        return " data-line=\"\(line)\""
    }

    // MARK: - Escaping & Apple Notes Tags

    static func escapeHTML(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for char in text {
            switch char {
            case "&": result.append("&amp;")
            case "<": result.append("&lt;")
            case ">": result.append("&gt;")
            default: result.append(char)
            }
        }
        return result
    }

    static func escapeAttribute(_ text: String) -> String {
        escapeHTML(text)
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func foldChevronSVG(collapsed: Bool) -> String {
        if collapsed {
            return "<svg class=\"fold-chevron\" viewBox=\"0 0 12 12\" width=\"11\" height=\"11\" fill=\"none\" aria-hidden=\"true\"><path d=\"M4.2 2.4L8.2 6L4.2 9.6\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/></svg>"
        }
        return "<svg class=\"fold-chevron\" viewBox=\"0 0 12 12\" width=\"11\" height=\"11\" fill=\"none\" aria-hidden=\"true\"><path d=\"M2.4 4.2L6 8.2L9.6 4.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/></svg>"
    }

    private static let appleTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(^|[\s(])(#[A-Za-zÀ-ÖØ-öø-ÿ0-9_-]+)"#,
        options: []
    )

    static func highlightAppleNotesTags(inEscapedHTML escaped: String) -> String {
        guard let regex = appleTagRegex, escaped.contains("#") else {
            return escaped
        }
        let nsText = escaped as NSString
        let matches = regex.matches(in: escaped, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return escaped }

        var output = escaped
        for match in matches.reversed() {
            let tagRange = match.range(at: 2)
            guard let swiftRange = Range(tagRange, in: output) else { continue }
            let tag = String(output[swiftRange])
            // Do not style numeric HTML entities like &#39; (already preceded by & so regex excludes it, extra guard).
            guard !tag.hasPrefix("#x"), tag.count > 1 else { continue }
            output.replaceSubrange(swiftRange, with: "<span class=\"apple-tag\">\(tag)</span>")
        }
        return output
    }

    // MARK: - Offline Preview Stylesheet & Script

    private static let previewStylesheet = """
    :root {
        color-scheme: light dark;
        --bg: #ffffff;
        --fg: #1d1d1f;
        --fg-secondary: #6e6e73;
        --border: #d2d2d7;
        --surface: #f5f5f7;
        --accent: #e5a00d;
        --link: #0066cc;
        --tag-bg: rgba(229, 160, 13, 0.14);
        --tag-fg: #a16c00;
        --code-bg: #f5f5f7;
        --quote-border: #d2d2d7;
    }
    @media (prefers-color-scheme: dark) {
        :root {
            --bg: #1e1e1e;
            --fg: #f5f5f7;
            --fg-secondary: #a1a1a6;
            --border: #3a3a3c;
            --surface: #2c2c2e;
            --accent: #ffd60a;
            --link: #4da3ff;
            --tag-bg: rgba(255, 214, 10, 0.16);
            --tag-fg: #ffd60a;
            --code-bg: #2c2c2e;
            --quote-border: #48484a;
        }
    }
    * { box-sizing: border-box; }
    html, body {
        margin: 0;
        padding: 0;
        background: var(--bg);
        color: var(--fg);
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
        font-size: 15px;
        line-height: 1.6;
        -webkit-font-smoothing: antialiased;
    }
    .markdown-body {
        max-width: 820px;
        margin: 0 auto;
        padding: 24px 28px 64px 34px;
        word-wrap: break-word;
    }
    h1, h2, h3, h4, h5, h6 {
        margin-top: 1.35em;
        margin-bottom: 0.45em;
        font-weight: 700;
        line-height: 1.25;
        letter-spacing: -0.015em;
    }
    h1 { font-size: 1.85em; margin-top: 0.2em; }
    h2 { font-size: 1.4em; }
    h3 { font-size: 1.15em; }
    p { margin: 0.65em 0; }
    a { color: var(--link); text-decoration: none; }
    a:hover { text-decoration: underline; }
    code {
        font-family: "SF Mono", ui-monospace, Menlo, monospace;
        font-size: 0.88em;
        background: var(--code-bg);
        padding: 0.14em 0.38em;
        border-radius: 5px;
    }
    pre {
        background: var(--code-bg);
        border: 1px solid var(--border);
        border-radius: 8px;
        padding: 12px 14px;
        overflow-x: auto;
        line-height: 1.5;
    }
    pre code {
        background: transparent;
        padding: 0;
        border-radius: 0;
        font-size: 0.86em;
    }
    blockquote {
        margin: 0.9em 0;
        padding: 0.15em 0 0.15em 14px;
        border-left: 3px solid var(--quote-border);
        color: var(--fg-secondary);
    }
    ul, ol {
        padding-left: 1.5em;
        margin: 0.6em 0;
    }
    li { margin: 0.25em 0; }
    ul.task-list {
        list-style: none;
        padding-left: 0.2em;
    }
    .task-label {
        display: inline-flex;
        align-items: flex-start;
        gap: 8px;
        cursor: pointer;
    }
    .task-checkbox {
        margin-top: 4px;
        accent-color: var(--accent);
        cursor: pointer;
    }
    .task-list-item.checked .task-text {
        color: var(--fg-secondary);
        text-decoration: line-through;
    }
    .table-wrapper {
        overflow-x: auto;
        margin: 1em 0;
    }
    table {
        border-collapse: collapse;
        width: 100%;
        font-size: 0.94em;
    }
    th, td {
        border: 1px solid var(--border);
        padding: 8px 12px;
        text-align: left;
        vertical-align: top;
    }
    thead th {
        background: var(--surface);
        font-weight: 600;
    }
    hr {
        border: none;
        border-top: 1px solid var(--border);
        margin: 1.4em 0;
    }
    img {
        max-width: 100%;
        height: auto;
        border-radius: 8px;
        margin: 0.5em 0;
        display: block;
    }
    .apple-tag {
        display: inline-block;
        padding: 0.05em 0.45em;
        border-radius: 6px;
        background: var(--tag-bg);
        color: var(--tag-fg);
        font-weight: 500;
    }
    .attachment-card {
        display: inline-flex;
        align-items: center;
        gap: 8px;
        padding: 7px 12px;
        margin: 4px 0;
        border-radius: 8px;
        border: 1px solid var(--border);
        background: var(--surface);
        color: var(--fg);
        text-decoration: none;
        font-size: 0.92em;
    }
    .attachment-card:hover {
        border-color: var(--link);
        text-decoration: none;
    }
    .attachment-badge {
        display: inline-block;
        padding: 2px 6px;
        border-radius: 4px;
        background: var(--link);
        color: #ffffff;
        font-size: 0.72em;
        font-weight: 700;
        letter-spacing: 0.04em;
    }
    .attachment-pdf .attachment-badge {
        background: #d93025;
    }
    .attachment-audio .attachment-badge {
        background: #af52de;
    }
    .audio-attachment {
        display: inline-flex;
        flex-direction: column;
        gap: 6px;
        margin: 4px 0;
    }
    .audio-attachment audio {
        max-width: 320px;
        height: 32px;
    }
    .yaml-frontmatter {
        margin: 0 0 1.25em 0;
        padding: 10px 14px;
        border-radius: 8px;
        border: 1px solid var(--border);
        background: var(--surface);
        font-size: 0.88em;
    }
    .yaml-frontmatter-header {
        font-size: 0.75em;
        font-weight: 700;
        text-transform: uppercase;
        letter-spacing: 0.05em;
        color: var(--fg-secondary);
        margin-bottom: 6px;
    }
    .yaml-grid {
        display: grid;
        grid-template-columns: minmax(90px, max-content) 1fr;
        gap: 4px 12px;
        margin: 0;
    }
    .yaml-grid dt {
        font-family: "SF Mono", ui-monospace, Menlo, monospace;
        font-weight: 600;
        color: var(--fg-secondary);
    }
    .yaml-grid dd {
        margin: 0;
        color: var(--fg);
        word-break: break-word;
    }
    .yaml-empty {
        color: var(--fg-secondary);
        font-style: italic;
    }
    .xml-prompt-block {
        margin: 0.95em 0;
        border: 1px solid var(--border);
        border-left: 3px solid var(--link);
        border-radius: 8px;
        background: var(--surface);
        overflow: hidden;
    }
    .xml-prompt-header {
        padding: 5px 12px;
        border-bottom: 1px solid var(--border);
        background: rgba(127, 127, 127, 0.06);
    }
    .xml-prompt-badge {
        font-family: "SF Mono", ui-monospace, Menlo, monospace;
        font-size: 0.8em;
        font-weight: 600;
        color: var(--link);
    }
    .xml-prompt-body {
        padding: 8px 14px;
        background: var(--bg);
    }
    .xml-prompt-body > :first-child {
        margin-top: 0.2em;
    }
    .xml-prompt-body > :last-child {
        margin-bottom: 0.2em;
    }
    [data-fold-hidden="true"] {
        display: none !important;
    }
    .foldable-heading {
        position: relative;
        display: flex;
        align-items: center;
        gap: 6px;
    }
    .foldable-heading .heading-title {
        min-width: 0;
    }
    .fold-toggle {
        appearance: none;
        -webkit-appearance: none;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        border: none;
        background: transparent;
        color: var(--fg-secondary);
        padding: 2px;
        margin-left: -22px;
        width: 16px;
        height: 16px;
        cursor: pointer;
        opacity: 0.55;
        transition: opacity 0.14s ease, color 0.14s ease;
        flex-shrink: 0;
    }
    .foldable-heading:hover .fold-toggle,
    .fold-toggle:focus-visible {
        opacity: 1;
    }
    .foldable-heading.is-collapsed .fold-toggle,
    .xml-prompt-block.is-collapsed .xml-fold-toggle {
        color: var(--accent);
        opacity: 1;
    }
    .xml-prompt-header {
        display: flex;
        align-items: center;
        gap: 6px;
    }
    .xml-fold-toggle {
        margin-left: 0;
        width: 16px;
        height: 16px;
        padding: 1px;
        opacity: 0.65;
    }
    .xml-prompt-header:hover .xml-fold-toggle {
        opacity: 1;
    }
    .xml-prompt-block.is-collapsed {
        padding-bottom: 0;
    }
    .xml-prompt-block.is-collapsed .xml-prompt-header {
        border-bottom: none;
    }
    .fold-ellipsis {
        appearance: none;
        -webkit-appearance: none;
        display: inline-flex;
        align-items: center;
        flex-shrink: 0;
        cursor: pointer;
        font-size: 0.68em;
        font-weight: 600;
        color: var(--fg-secondary);
        background: var(--surface);
        border: 1px solid var(--border);
        border-radius: 999px;
        padding: 0 6px;
        margin-left: 4px;
        line-height: 1.45;
        vertical-align: middle;
    }
    .fold-ellipsis:hover {
        border-color: var(--accent);
        color: var(--fg);
    }
    """

    private static let printOverridesStylesheet = """
    :root {
        color-scheme: light !important;
        --bg: #ffffff;
        --fg: #1d1d1f;
        --fg-secondary: #55555a;
        --border: #d2d2d7;
        --surface: #f5f5f7;
        --accent: #c98600;
        --link: #0055b3;
        --tag-bg: rgba(229, 160, 13, 0.14);
        --tag-fg: #8c5c00;
        --code-bg: #f5f5f7;
        --quote-border: #c7c7cc;
    }
    @media (prefers-color-scheme: dark) {
        :root {
            --bg: #ffffff;
            --fg: #1d1d1f;
            --fg-secondary: #55555a;
            --border: #d2d2d7;
            --surface: #f5f5f7;
            --accent: #c98600;
            --link: #0055b3;
            --tag-bg: rgba(229, 160, 13, 0.14);
            --tag-fg: #8c5c00;
            --code-bg: #f5f5f7;
            --quote-border: #c7c7cc;
        }
    }
    html, body {
        background: #ffffff !important;
        color: #1d1d1f !important;
        font-size: 13.5px;
    }
    .markdown-body {
        max-width: 100%;
        padding: 28px 36px;
    }
    pre, blockquote, table, img, .attachment-card, .yaml-frontmatter, .xml-prompt-block {
        break-inside: avoid;
        page-break-inside: avoid;
    }
    """

    private static let previewScript = """
    document.addEventListener('change', function(event) {
        const target = event.target;
        if (target && target.classList && target.classList.contains('task-checkbox')) {
            const index = parseInt(target.getAttribute('data-checkbox-index'), 10);
            if (!isNaN(index) && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antimark) {
                window.webkit.messageHandlers.antimark.postMessage({ type: 'toggleCheckbox', index: index });
            }
        }
    });
    document.addEventListener('click', function(event) {
        const btn = event.target && event.target.closest ? event.target.closest('.fold-toggle, .fold-ellipsis') : null;
        if (btn) {
            const line = parseInt(btn.getAttribute('data-fold-line'), 10);
            if (!isNaN(line) && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.antimark) {
                event.preventDefault();
                event.stopPropagation();
                window.webkit.messageHandlers.antimark.postMessage({ type: 'toggleFold', line: line });
            }
        }
    });
    window.antimarkUpdateBody = function(html) {
        const scrollX = window.scrollX;
        const scrollY = window.scrollY;
        const body = document.querySelector('.markdown-body');
        if (body) {
            body.innerHTML = html;
            window.scrollTo({ left: scrollX, top: scrollY, behavior: 'auto' });
            requestAnimationFrame(function() {
                window.scrollTo({ left: scrollX, top: scrollY, behavior: 'auto' });
            });
        }
    };
    window.antimarkScrollToRatio = function(ratio) {
        const clamped = Math.max(0, Math.min(1, ratio));
        const maxScroll = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
        window.scrollTo({ top: maxScroll * clamped, behavior: 'auto' });
    };
    window.antimarkScrollToLine = function(exactLine, totalLines, isAtBottom) {
        const maxScroll = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
        if (maxScroll <= 0) {
            return;
        }
        if (isAtBottom) {
            window.scrollTo({ top: maxScroll, behavior: 'auto' });
            return;
        }
        if (exactLine <= 1.02) {
            window.scrollTo({ top: 0, behavior: 'auto' });
            return;
        }

        const nodes = document.querySelectorAll('[data-line]');
        const anchors = [];
        for (const node of nodes) {
            const line = parseInt(node.getAttribute('data-line'), 10);
            if (isNaN(line)) continue;
            const rect = node.getBoundingClientRect();
            if (rect.height === 0 && rect.width === 0) continue;
            const y = Math.max(0, rect.top + window.scrollY - 16);
            anchors.push({ line: line, y: y });
        }

        if (anchors.length === 0) {
            const ratio = Math.max(0, Math.min(1, (exactLine - 1) / Math.max(1, totalLines - 1)));
            window.scrollTo({ top: maxScroll * ratio, behavior: 'auto' });
            return;
        }

        anchors.sort(function(a, b) {
            return a.line !== b.line ? a.line - b.line : a.y - b.y;
        });

        // Deduplicate by line (keep earliest vertical anchor) and enforce monotonic y
        const points = [{ line: 1, y: 0 }];
        for (const anchor of anchors) {
            const last = points[points.length - 1];
            if (anchor.line === last.line) continue;
            const clampedY = Math.min(maxScroll, Math.max(last.y, anchor.y));
            points.push({ line: anchor.line, y: clampedY });
        }
        const lastPoint = points[points.length - 1];
        const endLine = Math.max(totalLines, lastPoint.line + 1);
        if (endLine > lastPoint.line) {
            points.push({ line: endLine, y: maxScroll });
        }

        // Piecewise-linear interpolation between bracketing line anchors
        let prev = points[0];
        let next = points[points.length - 1];
        for (let i = 0; i < points.length; i++) {
            if (points[i].line <= exactLine) {
                prev = points[i];
            } else {
                next = points[i];
                break;
            }
        }

        let targetY = prev.y;
        if (next.line > prev.line) {
            const t = Math.max(0, Math.min(1, (exactLine - prev.line) / (next.line - prev.line)));
            targetY = prev.y + t * (next.y - prev.y);
        }
        window.scrollTo({ top: Math.max(0, Math.min(maxScroll, targetY)), behavior: 'auto' });
    };
    """
}
