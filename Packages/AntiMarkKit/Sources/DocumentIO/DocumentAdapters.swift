import Foundation

/// Supported or extensible document interchange formats for pluggable adapters.
public enum DocumentFormat: Sendable, Equatable, Hashable {
    case markdown
    case html
    case pdf
    case docx
    case rtf
    case custom(name: String, fileExtension: String)

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .html: return "html"
        case .pdf: return "pdf"
        case .docx: return "docx"
        case .rtf: return "rtf"
        case .custom(_, let ext): return ext
        }
    }

    public var displayName: String {
        switch self {
        case .markdown: return "Markdown"
        case .html: return "HTML (Self-Contained)"
        case .pdf: return "PDF"
        case .docx: return "Word Document (DOCX)"
        case .rtf: return "Rich Text (RTF)"
        case .custom(let name, _): return name
        }
    }

    public static func fromFileExtension(_ ext: String) -> DocumentFormat? {
        switch ext.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased() {
        case "md", "markdown", "mdown": return .markdown
        case "html", "htm": return .html
        case "pdf": return .pdf
        case "docx": return .docx
        case "rtf": return .rtf
        default: return nil
        }
    }
}

/// Request payload passed to any `DocumentExportAdapter`.
public struct DocumentExportRequest: Sendable, Equatable {
    public let markdown: String
    public let sourceDocumentURL: URL?
    public let destinationURL: URL
    public let format: DocumentFormat
    /// Optional reference `.docx` template passed to Pandoc (`--reference-doc`).
    public let referenceDocumentURL: URL?
    /// Embeds local images/resources into self-contained HTML (`--embed-resources`).
    public let embedResources: Bool
    /// Copies sibling `Attachments/` folder alongside the exported file when exporting into another directory.
    public let copyAttachments: Bool

    public init(
        markdown: String,
        sourceDocumentURL: URL? = nil,
        destinationURL: URL,
        format: DocumentFormat,
        referenceDocumentURL: URL? = nil,
        embedResources: Bool = true,
        copyAttachments: Bool = true
    ) {
        self.markdown = markdown
        self.sourceDocumentURL = sourceDocumentURL
        self.destinationURL = destinationURL
        self.format = format
        self.referenceDocumentURL = referenceDocumentURL
        self.embedResources = embedResources
        self.copyAttachments = copyAttachments
    }
}

/// Request payload passed to any `DocumentImportAdapter`.
public struct DocumentImportRequest: Sendable, Equatable {
    public let sourceURL: URL
    /// Target `.md` URL; when provided alongside `extractMediaToAttachments`, extracted media
    /// are normalized into its sibling `Attachments/` directory and linked relatively.
    public let destinationMarkdownURL: URL?
    public let extractMediaToAttachments: Bool

    public init(
        sourceURL: URL,
        destinationMarkdownURL: URL? = nil,
        extractMediaToAttachments: Bool = true
    ) {
        self.sourceURL = sourceURL
        self.destinationMarkdownURL = destinationMarkdownURL
        self.extractMediaToAttachments = extractMediaToAttachments
    }
}

/// Result returned by a `DocumentImportAdapter`.
public struct DocumentImportResult: Sendable, Equatable {
    public let markdown: String
    public let extractedAttachments: [URL]

    public init(markdown: String, extractedAttachments: [URL] = []) {
        self.markdown = markdown
        self.extractedAttachments = extractedAttachments
    }
}

/// Errors emitted by document import/export adapters.
public enum AdapterError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedFormat(DocumentFormat)
    case toolUnavailable(String)
    case unreadableFile(URL)
    case processFailed(tool: String, exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let format):
            return "Unsupported document format: \(format.displayName)"
        case .toolUnavailable(let tool):
            return "Required external converter '\(tool)' is not installed. Install it via Homebrew: brew install \(tool)"
        case .unreadableFile(let url):
            return "Could not read file '\(url.lastPathComponent)'."
        case .processFailed(let tool, let code, let stderr):
            let detail = stderr.isEmpty ? "No error output." : stderr
            return "Converter '\(tool)' exited with status \(code): \(detail)"
        }
    }
}

/// Pluggable export adapter interface (decoupled from CoreMarkdown and UI).
public protocol DocumentExportAdapter: Sendable {
    var identifier: String { get }
    var supportedFormats: [DocumentFormat] { get }
    func isAvailable() -> Bool
    func export(_ request: DocumentExportRequest) throws
}

/// Pluggable import adapter interface (decoupled from CoreMarkdown and UI).
public protocol DocumentImportAdapter: Sendable {
    var identifier: String { get }
    var supportedFormats: [DocumentFormat] { get }
    func isAvailable() -> Bool
    func importDocument(_ request: DocumentImportRequest) throws -> DocumentImportResult
}

public extension DocumentImportAdapter {
    func importMarkdown(from sourceURL: URL) throws -> String {
        try importDocument(DocumentImportRequest(sourceURL: sourceURL, extractMediaToAttachments: false)).markdown
    }
}

/// Built-in lossless UTF-8 Markdown exporter.
public struct MarkdownExportAdapter: DocumentExportAdapter {
    public let identifier = "de.antimark.adapter.markdown"
    public let supportedFormats: [DocumentFormat] = [.markdown]

    private let store: DocumentStore

    public init(store: DocumentStore = DocumentStore()) {
        self.store = store
    }

    public func isAvailable() -> Bool { true }

    public func export(_ request: DocumentExportRequest) throws {
        guard request.format == .markdown else {
            throw AdapterError.unsupportedFormat(request.format)
        }
        try store.writeText(request.markdown, to: request.destinationURL)
    }
}

/// Immutable registry mapping formats to export adapters.
public struct ExportAdapterRegistry: Sendable {
    public let adapters: [any DocumentExportAdapter]

    public init(adapters: [any DocumentExportAdapter] = [
        MarkdownExportAdapter(),
        PandocExportAdapter()
    ]) {
        self.adapters = adapters
    }

    public func adapter(for format: DocumentFormat) -> (any DocumentExportAdapter)? {
        adapters.first { $0.supportedFormats.contains(format) }
    }

    public var availableFormats: [DocumentFormat] {
        var seen: Set<DocumentFormat> = []
        var result: [DocumentFormat] = []
        for adapter in adapters where adapter.isAvailable() {
            for format in adapter.supportedFormats where seen.insert(format).inserted {
                result.append(format)
            }
        }
        return result
    }
}

/// Immutable registry mapping formats to import adapters.
public struct ImportAdapterRegistry: Sendable {
    public let adapters: [any DocumentImportAdapter]

    public init(adapters: [any DocumentImportAdapter] = [
        PDFKitImportAdapter(),
        PandocImportAdapter()
    ]) {
        self.adapters = adapters
    }

    public func adapter(for format: DocumentFormat) -> (any DocumentImportAdapter)? {
        adapters.first { $0.supportedFormats.contains(format) }
    }

    public func adapter(forFileURL url: URL) -> (any DocumentImportAdapter)? {
        guard let format = DocumentFormat.fromFileExtension(url.pathExtension) else {
            return nil
        }
        return adapter(for: format)
    }
}
