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
        case .html: return "HTML"
        case .pdf: return "PDF"
        case .docx: return "Word Document (DOCX)"
        case .rtf: return "Rich Text (RTF)"
        case .custom(let name, _): return name
        }
    }
}

/// Request payload passed to any `DocumentExportAdapter`.
public struct DocumentExportRequest: Sendable, Equatable {
    public let markdown: String
    public let sourceDocumentURL: URL?
    public let destinationURL: URL
    public let format: DocumentFormat

    public init(
        markdown: String,
        sourceDocumentURL: URL? = nil,
        destinationURL: URL,
        format: DocumentFormat
    ) {
        self.markdown = markdown
        self.sourceDocumentURL = sourceDocumentURL
        self.destinationURL = destinationURL
        self.format = format
    }
}

/// Errors emitted by document import/export adapters.
public enum AdapterError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedFormat(DocumentFormat)
    case toolUnavailable(String)
    case processFailed(tool: String, exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let format):
            return "Unsupported export format: \(format.displayName)"
        case .toolUnavailable(let tool):
            return "Required external converter '\(tool)' is not installed."
        case .processFailed(let tool, let code, let stderr):
            return "Converter '\(tool)' exited with status \(code): \(stderr)"
        }
    }
}

/// Pluggable export adapter interface (allows adding Pandoc/PDF/DOCX exporters without touching CoreMarkdown or UI).
public protocol DocumentExportAdapter: Sendable {
    var identifier: String { get }
    var supportedFormats: [DocumentFormat] { get }
    func isAvailable() -> Bool
    func export(_ request: DocumentExportRequest) throws
}

/// Pluggable import adapter interface (allows adding external importers such as DOCX -> Markdown via Pandoc).
public protocol DocumentImportAdapter: Sendable {
    var identifier: String { get }
    var supportedFormats: [DocumentFormat] { get }
    func isAvailable() -> Bool
    func importMarkdown(from sourceURL: URL) throws -> String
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

/// Pandoc-backed adapter ready for future DOCX / PDF / HTML / RTF conversion without coupling to the editor core.
public struct PandocExportAdapter: DocumentExportAdapter {
    public let identifier = "de.antimark.adapter.pandoc"
    public let supportedFormats: [DocumentFormat] = [.docx, .pdf, .html, .rtf]
    public let executableSearchPaths: [String]

    public init(executableSearchPaths: [String] = [
        "/opt/homebrew/bin/pandoc",
        "/usr/local/bin/pandoc",
        "/usr/bin/pandoc"
    ]) {
        self.executableSearchPaths = executableSearchPaths
    }

    public func resolvedExecutableURL() -> URL? {
        for path in executableSearchPaths where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    public func isAvailable() -> Bool {
        resolvedExecutableURL() != nil
    }

    public func export(_ request: DocumentExportRequest) throws {
        guard supportedFormats.contains(request.format) else {
            throw AdapterError.unsupportedFormat(request.format)
        }
        guard let pandocURL = resolvedExecutableURL() else {
            throw AdapterError.toolUnavailable("pandoc")
        }

        let process = Process()
        process.executableURL = pandocURL
        var arguments = ["-f", "gfm", "-o", request.destinationURL.path]
        if let sourceDir = request.sourceDocumentURL?.deletingLastPathComponent().path {
            arguments.append(contentsOf: ["--resource-path", sourceDir])
        }
        process.arguments = arguments

        let inputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardInput = inputPipe
        process.standardError = errorPipe

        try process.run()
        inputPipe.fileHandleForWriting.write(Data(request.markdown.utf8))
        try inputPipe.fileHandleForWriting.close()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let errData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let stderr = String(data: errData, encoding: .utf8) ?? ""
            throw AdapterError.processFailed(
                tool: "pandoc",
                exitCode: process.terminationStatus,
                stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }
}

/// Immutable registry mapping formats to available export adapters.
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
