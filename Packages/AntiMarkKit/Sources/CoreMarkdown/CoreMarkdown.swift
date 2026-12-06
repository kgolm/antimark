import Foundation
import Markdown

/// Represents a local or remote asset link discovered in a Markdown document.
public struct AttachmentReference: Sendable, Equatable, Hashable {
    public enum Kind: Sendable, Equatable, Hashable {
        case image
        case pdf
        case audio
        case document
        case externalLink
    }

    public let rawDestination: String
    public let label: String
    public let usesImageSyntax: Bool
    public let kind: Kind

    public init(rawDestination: String, label: String, usesImageSyntax: Bool, kind: Kind) {
        self.rawDestination = rawDestination
        self.label = label
        self.usesImageSyntax = usesImageSyntax
        self.kind = kind
    }

    public static func classify(destination: String, usesImageSyntax: Bool) -> Kind {
        let lower = destination.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") {
            return usesImageSyntax ? .image : .externalLink
        }
        // Any other explicit URI scheme (e.g. javascript:, tel:, notes:) except file: is not a local document attachment
        if let colonIdx = lower.firstIndex(of: ":"), !lower.hasPrefix("file:") {
            let scheme = lower[..<colonIdx]
            if !scheme.isEmpty && scheme.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == "." }) {
                return usesImageSyntax ? .image : .externalLink
            }
        }
        let pathWithoutQuery = lower.split(separator: "?").first.map(String.init) ?? lower
        let ext = (pathWithoutQuery as NSString).pathExtension
        switch ext {
        case "pdf":
            return .pdf
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "svg":
            return .image
        case "m4a", "mp3", "wav", "aac", "aiff", "ogg":
            return .audio
        default:
            return usesImageSyntax ? .image : .document
        }
    }
}

/// Entry point for AntiMark's Markdown parsing, AST inspection, rendering,
/// editing transformations, syntax tokenization, and Apple Notes compatibility layer.
public struct MarkdownEngine: Sendable {
    public init() {}

    /// Parses Markdown source into a swift-markdown AST document (GFM enabled).
    public func parse(_ source: String) -> Document {
        Document(parsing: source, options: [.parseBlockDirectives])
    }

    /// Returns the number of top-level blocks in the parsed document.
    public func topLevelBlockCount(in source: String) -> Int {
        let document = parse(source)
        return Array(document.children).count
    }

    /// Extracts all image and link references (including Apple Notes PDFs using `![PDF](...)` syntax
    /// as well as attachments nested inside semantic XML prompt blocks).
    public func extractAttachmentReferences(from source: String) -> [AttachmentReference] {
        let frontmatter = YAMLFrontmatterParser.analyze(source)
        let neutralized = XMLPromptBlockSupport.neutralizeWrapperLines(in: frontmatter.linePreservingMarkdownBody)
        var collector = AttachmentCollector()
        collector.visit(parse(neutralized))
        return collector.references
    }

    /// Renders Markdown to an HTML fragment (suitable for Rich-Text clipboard export or embedding).
    public func renderHTMLFragment(
        _ source: String,
        options: HTMLRenderOptions = .init()
    ) -> String {
        var renderer = MarkdownHTMLRenderer(options: options)
        return renderer.renderFragment(source: source)
    }

    /// Renders Markdown into a complete offline HTML document with macOS Light/Dark CSS.
    public func renderPreviewDocument(
        _ source: String,
        options: HTMLRenderOptions = .init()
    ) -> String {
        var renderer = MarkdownHTMLRenderer(options: options)
        return renderer.renderFullDocument(source: source)
    }

    /// Analyzes optional YAML frontmatter (`--- ... ---`) at the top of a file and returns entries + diagnostics.
    public func analyzeFrontmatter(in source: String) -> YAMLFrontmatterAnalysis {
        YAMLFrontmatterParser.analyze(source)
    }

    /// Computes collapsible heading (`#`–`######`) and multi-line semantic XML prompt block regions.
    public func foldRegions(in source: String) -> [FoldRegion] {
        MarkdownFoldAnalyzer.regions(in: source)
    }

    /// Evaluates a plain-text or regular-expression search query against `source`.
    public func search(in source: String, query: MarkdownSearchQuery) -> MarkdownSearchEvaluation {
        MarkdownSearchEngine.findAll(in: source, query: query)
    }

    /// Replaces the active/next match for `query` with `replacement` (supporting regex capture groups `$1`).
    public func replaceSingle(
        in source: String,
        selection: NSRange,
        query: MarkdownSearchQuery,
        replacement: String
    ) -> MarkdownReplaceResult {
        MarkdownSearchEngine.replaceSingle(in: source, selection: selection, query: query, replacement: replacement)
    }

    /// Replaces all matches for `query` in `source` atomically.
    public func replaceAll(
        in source: String,
        selection: NSRange = NSRange(location: 0, length: 0),
        query: MarkdownSearchQuery,
        replacement: String
    ) -> MarkdownReplaceResult {
        MarkdownSearchEngine.replaceAll(in: source, selection: selection, query: query, replacement: replacement)
    }

    /// Deterministically cleans up flattened bullets, checklists, numbered lists, and broken hard wraps.
    public func cleanUpTextToMarkdown(_ source: String, selection: NSRange? = nil) -> TextEditResult {
        TextToMarkdownCleaner.clean(source, selection: selection)
    }

    /// Inserts a minimal valid YAML frontmatter block at line 1 if none is present yet (idempotent).
    public func insertYAMLFrontmatter(into source: String, suggestedName: String? = nil) -> TextEditResult {
        AgenticSnippetTemplates.insertYAMLFrontmatter(into: source, suggestedName: suggestedName)
    }

    /// Inserts a structured Agentic workflow template snippet at the given UTF-16 selection.
    public func insertAgenticTemplate(
        _ kind: AgenticTemplateKind,
        into source: String,
        selection: NSRange,
        suggestedName: String? = nil
    ) -> TextEditResult {
        AgenticSnippetTemplates.insertTemplate(kind, into: source, selection: selection, suggestedName: suggestedName)
    }

    /// Applies an editing/formatting command (e.g., Apple Notes shortcut) to source text and UTF-16 selection.
    public func apply(
        command: MarkdownFormattingCommand,
        to text: String,
        selection: NSRange
    ) -> TextEditResult {
        MarkdownFormattingCommands.apply(command, to: text, selection: selection)
    }

    /// Toggles the checkbox (`[ ]` <-> `[x]`) at the given 0-based checklist item index without reformatting.
    public func toggleCheckbox(in text: String, atCheckboxIndex index: Int) -> String {
        MarkdownFormattingCommands.toggleCheckbox(in: text, atCheckboxIndex: index)
    }

    /// Computes syntax-highlighting token ranges (UTF-16 NSRange) for the source editor.
    public func syntaxTokens(in source: String) -> [SyntaxHighlightToken] {
        MarkdownSyntaxHighlighter.tokenize(source)
    }

    /// Converts HTML (e.g., copied from Apple Notes) into clean Markdown.
    public func convertHTMLToMarkdown(_ html: String) -> String {
        HTMLToMarkdownConverter.convert(html)
    }
}

private struct AttachmentCollector: MarkupWalker {
    var references: [AttachmentReference] = []

    mutating func visitImage(_ image: Image) {
        if let source = image.source, !source.isEmpty {
            let kind = AttachmentReference.classify(destination: source, usesImageSyntax: true)
            references.append(
                AttachmentReference(
                    rawDestination: source,
                    label: image.plainText,
                    usesImageSyntax: true,
                    kind: kind
                )
            )
        }
        descendInto(image)
    }

    mutating func visitLink(_ link: Link) {
        if let destination = link.destination, !destination.isEmpty {
            let kind = AttachmentReference.classify(destination: destination, usesImageSyntax: false)
            references.append(
                AttachmentReference(
                    rawDestination: destination,
                    label: link.plainText,
                    usesImageSyntax: false,
                    kind: kind
                )
            )
        }
        descendInto(link)
    }
}
