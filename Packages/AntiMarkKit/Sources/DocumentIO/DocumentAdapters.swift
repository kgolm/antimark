import Foundation

/// Supported or extensible document interchange formats for pluggable adapters.
public enum DocumentFormat: Sendable, Equatable, Hashable {
    case markdown
    case html
    case pdf
    case docx
    case rtf
    case pages
    case custom(name: String, fileExtension: String)

    public var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .html: return "html"
        case .pdf: return "pdf"
        case .docx: return "docx"
        case .rtf: return "rtf"
        case .pages: return "pages"
        case .custom(_, let ext): return ext
        }
    }

    public var displayName: String {
        localizedDisplayName(isGerman: Self.prefersGermanLocale)
    }

    public func localizedDisplayName(isGerman: Bool) -> String {
        if isGerman {
            switch self {
            case .markdown: return "Markdown"
            case .html: return "HTML (eigenständig)"
            case .pdf: return "PDF"
            case .docx: return "Word-Dokument (DOCX)"
            case .rtf: return "Rich Text (RTF)"
            case .pages: return "Apple Pages (.pages)"
            case .custom(let name, _): return name
            }
        }
        switch self {
        case .markdown: return "Markdown"
        case .html: return "HTML (Self-Contained)"
        case .pdf: return "PDF"
        case .docx: return "Word Document (DOCX)"
        case .rtf: return "Rich Text (RTF)"
        case .pages: return "Apple Pages (.pages)"
        case .custom(let name, _): return name
        }
    }

    private static var prefersGermanLocale: Bool {
        for raw in Locale.preferredLanguages {
            let lower = raw.lowercased()
            if lower == "de" || lower.hasPrefix("de-") || lower.hasPrefix("de_") { return true }
            if lower == "en" || lower.hasPrefix("en-") || lower.hasPrefix("en_") { return false }
        }
        return false
    }

    public static func fromFileExtension(_ ext: String) -> DocumentFormat? {
        switch ext.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased() {
        case "md", "markdown", "mdown", "mdc", "prompt": return .markdown
        case "html", "htm": return .html
        case "pdf": return .pdf
        case "docx": return .docx
        case "rtf": return .rtf
        case "pages": return .pages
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
    /// Optional override for resolving exported local `file://` attachment links (used by multi-stage bridges like Pages).
    public let linkBaseDirectoryURL: URL?

    public init(
        markdown: String,
        sourceDocumentURL: URL? = nil,
        destinationURL: URL,
        format: DocumentFormat,
        referenceDocumentURL: URL? = nil,
        embedResources: Bool = true,
        copyAttachments: Bool = true,
        linkBaseDirectoryURL: URL? = nil
    ) {
        self.markdown = markdown
        self.sourceDocumentURL = sourceDocumentURL
        self.destinationURL = destinationURL
        self.format = format
        self.referenceDocumentURL = referenceDocumentURL
        self.embedResources = embedResources
        self.copyAttachments = copyAttachments
        self.linkBaseDirectoryURL = linkBaseDirectoryURL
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
    case passwordProtected(URL)
    case automationPermissionDenied(app: String)
    case timedOut(tool: String, seconds: Int)
    case processFailed(tool: String, exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        localizedDescription(isGerman: Self.prefersGermanLocale)
    }

    public func localizedDescription(isGerman: Bool) -> String {
        if isGerman {
            switch self {
            case .unsupportedFormat(let format):
                return "Nicht unterstütztes Dokumentformat: \(format.localizedDisplayName(isGerman: true))"
            case .toolUnavailable(let tool):
                if tool.lowercased().contains("pages") {
                    return "Apple Pages ist nicht installiert. Bitte installiere Pages aus dem Mac App Store, um .pages-Dokumente zu importieren oder zu exportieren."
                }
                return "Erforderlicher Konverter '\(tool)' ist nicht installiert. Installation per Homebrew: brew install \(tool)"
            case .unreadableFile(let url):
                return "Die Datei '\(url.lastPathComponent)' konnte nicht gelesen oder validiert werden."
            case .passwordProtected(let url):
                return "Die Datei '\(url.lastPathComponent)' ist passwortgeschützt und kann nicht automatisch importiert werden. Bitte entferne das Passwort zuerst in Apple Pages."
            case .automationPermissionDenied(let app):
                return "macOS hat die Automation-Berechtigung für \(app) verweigert. Aktiviere AntiMark unter Systemeinstellungen → Datenschutz & Sicherheit → Automation."
            case .timedOut(let tool, let seconds):
                return "Zeitüberschreitung bei '\(tool)' nach \(seconds) Sekunden. Prüfe, ob ein Dialog (z. B. Passwortabfrage) das Programm blockiert."
            case .processFailed(let tool, let code, let stderr):
                let detail = stderr.isEmpty ? "Keine Fehlerausgabe." : stderr
                return "Konverter '\(tool)' wurde mit Status \(code) beendet: \(detail)"
            }
        }
        switch self {
        case .unsupportedFormat(let format):
            return "Unsupported document format: \(format.localizedDisplayName(isGerman: false))"
        case .toolUnavailable(let tool):
            if tool.lowercased().contains("pages") {
                return "Apple Pages is not installed. Please install Pages from the Mac App Store to import or export .pages documents."
            }
            return "Required external converter '\(tool)' is not installed. Install it via Homebrew: brew install \(tool)"
        case .unreadableFile(let url):
            return "Could not read or validate file '\(url.lastPathComponent)'."
        case .passwordProtected(let url):
            return "The file '\(url.lastPathComponent)' is password-protected and cannot be imported automatically. Please remove the password in Apple Pages first."
        case .automationPermissionDenied(let app):
            return "macOS denied Automation permission for \(app). Enable AntiMark under System Settings → Privacy & Security → Automation."
        case .timedOut(let tool, let seconds):
            return "Converter '\(tool)' timed out after \(seconds) seconds. Check whether an interactive dialog (such as a password prompt) is blocking the application."
        case .processFailed(let tool, let code, let stderr):
            let detail = stderr.isEmpty ? "No error output." : stderr
            return "Converter '\(tool)' exited with status \(code): \(detail)"
        }
    }

    private static var prefersGermanLocale: Bool {
        for raw in Locale.preferredLanguages {
            let lower = raw.lowercased()
            if lower == "de" || lower.hasPrefix("de-") || lower.hasPrefix("de_") { return true }
            if lower == "en" || lower.hasPrefix("en-") || lower.hasPrefix("en_") { return false }
        }
        return false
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

    public static var defaultAdapters: [any DocumentExportAdapter] {
        #if os(macOS)
        [
            MarkdownExportAdapter(),
            PandocExportAdapter(),
            PagesExportAdapter()
        ]
        #else
        [
            MarkdownExportAdapter()
        ]
        #endif
    }

    public init(adapters: [any DocumentExportAdapter] = ExportAdapterRegistry.defaultAdapters) {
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

    public static var defaultAdapters: [any DocumentImportAdapter] {
        #if os(macOS)
        [
            PDFKitImportAdapter(),
            PandocImportAdapter(),
            PagesImportAdapter()
        ]
        #else
        [
            PDFKitImportAdapter()
        ]
        #endif
    }

    public init(adapters: [any DocumentImportAdapter] = ImportAdapterRegistry.defaultAdapters) {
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
