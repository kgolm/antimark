import AppKit
import CoreMarkdown
import DocumentIO
import Foundation

/// Deterministic host-app resolution for an incoming Share Extension payload.
enum ResolvedIncomingShareAction: Equatable, Sendable {
    case openNewDocument(markdown: String)
    case openExistingFile(URL)
    case importWithSaveDialog(sourceURL: URL, format: DocumentFormat)
    case unsupportedFile(fileExtension: String, filename: String)
}

/// Receives `antimark://share?file=...` handoff URLs from `AntiMarkShareExtension`,
/// validates and consumes staged payloads via `ShareHandoffStore`, converts HTML/RTF/PDF/Web URLs
/// into Markdown, and routes them safely without mutating any existing open document.
@MainActor
final class ShareHandoffCoordinator {
    static let shared = ShareHandoffCoordinator()

    private let engine = MarkdownEngine()
    private let documentStore = DocumentStore()
    private let pdfImporter = PDFKitImportAdapter()

    /// Resolves a consumed `ShareHandoffPayload` into its concrete host-app action.
    func resolveAction(for payload: ShareHandoffPayload) async throws -> ResolvedIncomingShareAction {
        switch payload.kind {
        case .plainText:
            let text = payload.text ?? ""
            return .openNewDocument(markdown: SharePayloadNormalizer.normalizeToMarkdown(.plainText(text)))

        case .markdown:
            let text = payload.text ?? ""
            return .openNewDocument(markdown: SharePayloadNormalizer.normalizeToMarkdown(.markdown(text)))

        case .html:
            let html = payload.text ?? ""
            return .openNewDocument(markdown: SharePayloadNormalizer.normalizeToMarkdown(.html(html)))

        case .rtfBase64:
            guard let rtfData = payload.decodedRTFData else {
                throw ShareHandoffError.unreadablePayload("Missing RTF payload data.")
            }
            let markdown = convertRTFDataToMarkdown(rtfData)
            return .openNewDocument(markdown: markdown)

        case .webURL:
            guard let url = payload.resolvedURL else {
                throw ShareHandoffError.unreadablePayload("Missing web URL in share payload.")
            }
            let md = SharePayloadNormalizer.normalizeToMarkdown(
                .webURL(url: url, title: payload.title, excerpt: payload.text)
            )
            return .openNewDocument(markdown: md)

        case .fileURL:
            guard let fileURL = payload.resolvedFileURL else {
                throw ShareHandoffError.unreadablePayload("Missing file path in share payload.")
            }
            let route = IncomingFileClassifier.classify(
                fileURL: fileURL,
                isStagedCopy: payload.isStagedFileCopy
            )
            switch route {
            case .openExistingFile(let url):
                return .openExistingFile(url)

            case .openNewDocumentFromFile(let url):
                let text = try documentStore.readText(at: url)
                return .openNewDocument(markdown: text)

            case .importDirectlyViaPDFKit(let url):
                let request = DocumentImportRequest(
                    sourceURL: url,
                    destinationMarkdownURL: nil,
                    extractMediaToAttachments: false
                )
                let result = try await pdfImporter.importDocumentAsync(request)
                return .openNewDocument(markdown: result.markdown)

            case .importWithSaveDialog(let url, let format):
                return .importWithSaveDialog(sourceURL: url, format: format)

            case .unsupported(let ext, let filename):
                return .unsupportedFile(fileExtension: ext, filename: filename)
            }
        }
    }

    /// Consumes a handoff URL (`antimark://share?file=...`) and performs the resulting UI action.
    func handleIncomingURL(
        _ url: URL,
        store: ShareHandoffStore = ShareHandoffStore()
    ) {
        let payload: ShareHandoffPayload
        do {
            payload = try store.consumePayload(from: url)
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            ImportExportCoordinator.presentErrorAlert(
                title: L10n.string("share.incoming.failed.title"),
                message: error.localizedDescription
            )
            return
        }

        Task { @MainActor in
            do {
                let action = try await resolveAction(for: payload)
                NSApp.activate(ignoringOtherApps: true)

                switch action {
                case .openNewDocument(let markdown):
                    store.cleanupStagedCopyIfNeeded(for: payload)
                    openNewUntitledDocument(with: markdown)

                case .openExistingFile(let fileURL):
                    NSDocumentController.shared.openDocument(
                        withContentsOf: fileURL,
                        display: true
                    ) { _, _, error in
                        if let error {
                            Task { @MainActor in
                                ImportExportCoordinator.presentErrorAlert(
                                    title: L10n.string("share.incoming.failed.title"),
                                    message: error.localizedDescription
                                )
                            }
                        }
                    }

                case .importWithSaveDialog(let sourceURL, _):
                    ImportExportCoordinator.shared.runImportFlow(
                        forSourceURL: sourceURL,
                        onFinished: {
                            store.cleanupStagedCopyIfNeeded(for: payload)
                        }
                    )

                case .unsupportedFile(let ext, let filename):
                    store.cleanupStagedCopyIfNeeded(for: payload)
                    let displayExt = ext.isEmpty ? filename : ".\(ext)"
                    ImportExportCoordinator.presentErrorAlert(
                        title: L10n.string("share.incoming.unsupported.title"),
                        message: L10n.format("share.incoming.unsupported.format", filename, displayExt)
                    )
                }
            } catch {
                store.cleanupStagedCopyIfNeeded(for: payload)
                NSApp.activate(ignoringOtherApps: true)
                ImportExportCoordinator.presentErrorAlert(
                    title: L10n.string("share.incoming.failed.title"),
                    message: error.localizedDescription
                )
            }
        }
    }

    func openNewUntitledDocument(with markdown: String) {
        PendingDocumentTextQueue.shared.enqueue(markdown)
        do {
            try NSDocumentController.shared.openUntitledDocumentAndDisplay(true)
        } catch {
            PendingDocumentTextQueue.shared.clear()
            ImportExportCoordinator.presentErrorAlert(
                title: L10n.string("share.incoming.failed.title"),
                message: error.localizedDescription
            )
        }
    }

    /// Converts RTF binary data to Markdown via AppKit HTML bridging + `CoreMarkdown`.
    func convertRTFDataToMarkdown(_ rtfData: Data) -> String {
        guard let attributed = try? NSAttributedString(
            data: rtfData,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        ) else {
            return ""
        }

        if let htmlData = try? attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.html]
        ), let htmlString = String(data: htmlData, encoding: .utf8) {
            let converted = engine.convertHTMLToMarkdown(htmlString)
            if !converted.isEmpty {
                return converted
            }
        }
        return attributed.string
    }
}
