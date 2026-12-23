import AppKit
import CoreMarkdown
import DocumentIO
import Foundation
import os

/// Deterministic host-app resolution for an incoming Share Extension payload.
enum ResolvedIncomingShareAction: Equatable, Sendable {
    case openNewDocument(markdown: String)
    case openExistingFile(URL)
    case importWithSaveDialog(sourceURL: URL, format: DocumentFormat)
    case unsupportedFile(fileExtension: String, filename: String)
}

/// Receives `antimark://share?file=...` handoff URLs from `AntiMarkShareExtension`
/// (via `kAEGetURL`, `application(_:open:)`, or `.onOpenURL`), deduplicates repeated system callbacks,
/// validates and consumes staged payloads via `ShareHandoffStore`, converts HTML/RTF/RTFD/PDF/Web URLs
/// into Markdown, and routes them safely without mutating any existing open document.
@MainActor
final class ShareHandoffCoordinator {
    static let shared = ShareHandoffCoordinator()
    private static let logger = Logger(subsystem: "de.antimark.app", category: "ShareHandoff")

    private let engine = MarkdownEngine()
    private let documentStore = DocumentStore()
    private let pdfImporter = PDFKitImportAdapter()

    /// Deduplicates identical `antimark://share?file=...` URLs when macOS delivers the same launch
    /// event across multiple hooks (`kAEGetURL` + `application(_:open:)` + `.onOpenURL`).
    private var handledURLKeys: Set<String> = []
    private var handledURLOrder: [String] = []

    /// Marks `url` as handled and returns `true` only on its first arrival.
    func claimIncomingURL(_ url: URL) -> Bool {
        let key = url.absoluteString
        guard handledURLKeys.insert(key).inserted else {
            Self.logger.debug("Ignoring duplicate handoff URL callback: \(key, privacy: .public)")
            return false
        }
        handledURLOrder.append(key)
        if handledURLOrder.count > 128 {
            let oldest = handledURLOrder.removeFirst()
            handledURLKeys.remove(oldest)
        }
        return true
    }

    func resetDeduplicationStateForTesting() {
        handledURLKeys.removeAll()
        handledURLOrder.removeAll()
    }

    /// Resolves a consumed `ShareHandoffPayload` into its concrete host-app action.
    func resolveAction(
        for payload: ShareHandoffPayload,
        locale: AppLocale = .current
    ) async throws -> ResolvedIncomingShareAction {
        switch payload.kind {
        case .plainText:
            let text = payload.text ?? ""
            return .openNewDocument(markdown: SharePayloadNormalizer.normalizeToMarkdown(.plainText(text), locale: locale))

        case .markdown:
            let text = payload.text ?? ""
            return .openNewDocument(markdown: SharePayloadNormalizer.normalizeToMarkdown(.markdown(text), locale: locale))

        case .html:
            let html = payload.text ?? ""
            return .openNewDocument(markdown: SharePayloadNormalizer.normalizeToMarkdown(.html(html), locale: locale))

        case .rtfBase64:
            guard let rtfData = payload.decodedRTFData else {
                throw ShareHandoffError.unreadablePayload("Missing RTF payload data.")
            }
            let markdown = convertRTFDataToMarkdown(rtfData)
            return .openNewDocument(markdown: markdown)

        case .rtfdBase64:
            guard let rtfdData = payload.decodedRTFData else {
                throw ShareHandoffError.unreadablePayload("Missing RTFD payload data.")
            }
            let markdown = convertRTFDDataToMarkdown(rtfdData)
            return .openNewDocument(markdown: markdown)

        case .webURL:
            guard let url = payload.resolvedURL else {
                throw ShareHandoffError.unreadablePayload("Missing web URL in share payload.")
            }
            let md = SharePayloadNormalizer.normalizeToMarkdown(
                .webURL(url: url, title: payload.title, excerpt: payload.text),
                locale: locale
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
        guard claimIncomingURL(url) else { return }
        Self.logger.info("Received incoming handoff URL: \(url.absoluteString, privacy: .public)")

        let payload: ShareHandoffPayload
        do {
            payload = try store.consumePayload(from: url)
        } catch {
            Self.logger.error("Failed to consume share payload: \(error.localizedDescription, privacy: .public)")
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
                await Task.yield()

                switch action {
                case .openNewDocument(let markdown):
                    Self.logger.info("Opening shared payload as new unsaved document (\(markdown.count) chars)")
                    store.cleanupStagedCopyIfNeeded(for: payload)
                    openNewUntitledDocument(with: markdown)

                case .openExistingFile(let fileURL):
                    Self.logger.info("Opening shared native file directly: \(fileURL.lastPathComponent, privacy: .public)")
                    NSDocumentController.shared.openDocument(
                        withContentsOf: fileURL,
                        display: true
                    ) { _, _, error in
                        if let error {
                            Self.logger.error("Failed to open shared file: \(error.localizedDescription, privacy: .public)")
                            Task { @MainActor in
                                ImportExportCoordinator.presentErrorAlert(
                                    title: L10n.string("share.incoming.failed.title"),
                                    message: error.localizedDescription
                                )
                            }
                        }
                    }

                case .importWithSaveDialog(let sourceURL, let format):
                    Self.logger.info("Routing shared \(format.fileExtension, privacy: .public) file to import flow: \(sourceURL.lastPathComponent, privacy: .public)")
                    ImportExportCoordinator.shared.runImportFlow(
                        forSourceURL: sourceURL,
                        onFinished: {
                            store.cleanupStagedCopyIfNeeded(for: payload)
                        }
                    )

                case .unsupportedFile(let ext, let filename):
                    Self.logger.warning("Unsupported shared file: \(filename, privacy: .public) (.\(ext, privacy: .public))")
                    store.cleanupStagedCopyIfNeeded(for: payload)
                    let displayExt = ext.isEmpty ? filename : ".\(ext)"
                    ImportExportCoordinator.presentErrorAlert(
                        title: L10n.string("share.incoming.unsupported.title"),
                        message: L10n.format("share.incoming.unsupported.format", filename, displayExt)
                    )
                }
            } catch {
                Self.logger.error("Share handoff resolution failed: \(error.localizedDescription, privacy: .public)")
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
            Self.logger.error("Failed to open untitled document for shared content: \(error.localizedDescription, privacy: .public)")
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
        return convertAttributedStringToMarkdown(attributed)
    }

    /// Converts flat-RTFD / RTFD data (commonly provided by Apple Notes) to Markdown.
    func convertRTFDDataToMarkdown(_ rtfdData: Data) -> String {
        if let attributed = NSAttributedString(rtfd: rtfdData, documentAttributes: nil) {
            return convertAttributedStringToMarkdown(attributed)
        }
        if let attributed = try? NSAttributedString(
            data: rtfdData,
            options: [.documentType: NSAttributedString.DocumentType.rtfd],
            documentAttributes: nil
        ) {
            return convertAttributedStringToMarkdown(attributed)
        }
        return convertRTFDataToMarkdown(rtfdData)
    }

    private func convertAttributedStringToMarkdown(_ attributed: NSAttributedString) -> String {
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
