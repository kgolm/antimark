import os
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let markdownDocument = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
    #if os(iOS)
    nonisolated static let mdcDocument = UTType(importedAs: "de.antimark.mdc", conformingTo: .markdownDocument)
    nonisolated static let promptDocument = UTType(importedAs: "de.antimark.prompt", conformingTo: .markdownDocument)
    #else
    nonisolated static let mdcDocument = UTType(filenameExtension: "mdc", conformingTo: .markdownDocument) ?? .markdownDocument
    nonisolated static let promptDocument = UTType(filenameExtension: "prompt", conformingTo: .markdownDocument) ?? .markdownDocument
    #endif
}

/// Thread-safe FIFO queue supplying initial Markdown text for new unsaved windows opened via
/// macOS Share Sheet handoff (`antimark://share?...`) without mutating any existing open window.
final class PendingDocumentTextQueue: Sendable {
    static let shared = PendingDocumentTextQueue()

    private let pendingTexts = OSAllocatedUnfairLock<[String]>(initialState: [])

    func enqueue(_ markdown: String) {
        pendingTexts.withLock { $0.append(markdown) }
    }

    func dequeue() -> String? {
        pendingTexts.withLock { queue in
            guard !queue.isEmpty else { return nil }
            return queue.removeFirst()
        }
    }

    func clear() {
        pendingTexts.withLock { $0.removeAll() }
    }
}

struct MarkdownDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        var types: [UTType] = [.markdownDocument, .mdcDocument, .promptDocument, .plainText, .utf8PlainText]
        for ext in ["md", "markdown", "mdown", "mkd", "mdc", "prompt"] {
            if let resolved = UTType(filenameExtension: ext), !types.contains(resolved) {
                types.append(resolved)
            }
        }
        return types
    }

    static let writableContentTypes: [UTType] = [.markdownDocument, .mdcDocument, .promptDocument, .plainText]

    var text: String

    init(text: String = "") {
        self.text = text
    }

    /// Factory invoked by SwiftUI's `DocumentGroup(newDocument:)` autoclosure.
    /// Dequeues any pending Share Extension text so incoming shares open as fresh unsaved documents.
    static func makeForNewWindow() -> MarkdownDocument {
        if let queued = PendingDocumentTextQueue.shared.dequeue() {
            return MarkdownDocument(text: queued)
        }
        return MarkdownDocument()
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard let string = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        self.text = string
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = Data(text.utf8)
        return FileWrapper(regularFileWithContents: data)
    }
}
