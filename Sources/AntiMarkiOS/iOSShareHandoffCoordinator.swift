import CoreMarkdown
import DocumentIO
import Foundation
import os
import PDFKit
import UIKit

/// Resolved action for an incoming `AntiMarkiOSShareExtension` handoff payload.
enum iOSResolvedIncomingShareAction: Equatable, Sendable {
    case createDocument(markdown: String, suggestedFilename: String)
    case unsupportedFile(fileExtension: String, filename: String)
}

/// Receives `antimark://share?file=...` handoff URLs from `AntiMarkiOSShareExtension` via the shared
/// App Group (`group.de.antimark.shared`), validates paths against traversal, converts shared text,
/// Markdown, HTML, Web URLs, `.md` files, and `.pdf` files into lossless Markdown, persists a fresh
/// non-colliding `.md` document into the app's Documents directory, and cleans up all staged artifacts.
@MainActor
final class iOSShareHandoffCoordinator {
    static let shared = iOSShareHandoffCoordinator()
    private static let logger = Logger(subsystem: "de.antimark.ios", category: "ShareHandoff")

    private let engine = MarkdownEngine()
    private let documentStore = DocumentStore()
    private let pdfImporter = PDFKitImportAdapter()

    private var handledURLKeys: Set<String> = []
    private var handledURLOrder: [String] = []

    /// Deduplicates repeated `onOpenURL` deliveries for the exact same handoff URL.
    func claimIncomingURL(_ url: URL) -> Bool {
        let key = url.absoluteString
        guard handledURLKeys.insert(key).inserted else {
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

    /// Resolves a consumed `ShareHandoffPayload` into normalized Markdown and a safe filename.
    func resolveAction(
        for payload: ShareHandoffPayload,
        locale: AppLocale = .current
    ) async throws -> iOSResolvedIncomingShareAction {
        switch payload.kind {
        case .plainText:
            let md = SharePayloadNormalizer.normalizeToMarkdown(.plainText(payload.text ?? ""), locale: locale)
            return .createDocument(markdown: md, suggestedFilename: suggestedFilename(for: md, title: payload.title, originalFilename: nil))

        case .markdown:
            let md = SharePayloadNormalizer.normalizeToMarkdown(.markdown(payload.text ?? ""), locale: locale)
            return .createDocument(markdown: md, suggestedFilename: suggestedFilename(for: md, title: payload.title, originalFilename: nil))

        case .html:
            let md = SharePayloadNormalizer.normalizeToMarkdown(.html(payload.text ?? ""), locale: locale)
            return .createDocument(markdown: md, suggestedFilename: suggestedFilename(for: md, title: payload.title, originalFilename: nil))

        case .rtfBase64, .rtfdBase64:
            guard let data = payload.decodedRTFData else {
                throw ShareHandoffError.unreadablePayload("Missing RTF payload data.")
            }
            let md = convertRTFDataToMarkdown(data)
            return .createDocument(markdown: md, suggestedFilename: suggestedFilename(for: md, title: payload.title, originalFilename: nil))

        case .webURL:
            guard let url = payload.resolvedURL else {
                throw ShareHandoffError.unreadablePayload("Missing web URL in share payload.")
            }
            let md = SharePayloadNormalizer.normalizeToMarkdown(
                .webURL(url: url, title: payload.title, excerpt: payload.text),
                locale: locale
            )
            return .createDocument(markdown: md, suggestedFilename: suggestedFilename(for: md, title: payload.title, originalFilename: nil))

        case .fileURL:
            guard let fileURL = payload.resolvedFileURL else {
                throw ShareHandoffError.unreadablePayload("Missing file path in share payload.")
            }
            let route = IncomingFileClassifier.classify(fileURL: fileURL, isStagedCopy: true)
            switch route {
            case .openExistingFile(let url), .openNewDocumentFromFile(let url):
                let text = try documentStore.readText(at: url)
                let filename = safeMarkdownFilename(fromOriginal: payload.originalFilename ?? url.lastPathComponent, markdown: text)
                return .createDocument(markdown: text, suggestedFilename: filename)

            case .importDirectlyViaPDFKit(let url):
                let request = DocumentImportRequest(
                    sourceURL: url,
                    destinationMarkdownURL: nil,
                    extractMediaToAttachments: false
                )
                let result = try await pdfImporter.importDocumentAsync(request)
                let stem = ((payload.originalFilename ?? url.lastPathComponent) as NSString).deletingPathExtension
                let filename = suggestedFilename(for: result.markdown, title: stem, originalFilename: nil)
                return .createDocument(markdown: result.markdown, suggestedFilename: filename)

            case .importWithSaveDialog(let url, .html):
                let rawHTML = try documentStore.readText(at: url)
                let md = SharePayloadNormalizer.normalizeToMarkdown(.html(rawHTML), locale: locale)
                let stem = ((payload.originalFilename ?? url.lastPathComponent) as NSString).deletingPathExtension
                return .createDocument(markdown: md, suggestedFilename: suggestedFilename(for: md, title: stem, originalFilename: nil))

            case .importWithSaveDialog(let url, .rtf):
                let data = try Data(contentsOf: url)
                let md = convertRTFDataToMarkdown(data)
                let stem = ((payload.originalFilename ?? url.lastPathComponent) as NSString).deletingPathExtension
                return .createDocument(markdown: md, suggestedFilename: suggestedFilename(for: md, title: stem, originalFilename: nil))

            case .importWithSaveDialog(let url, let format):
                return .unsupportedFile(fileExtension: format.fileExtension, filename: payload.originalFilename ?? url.lastPathComponent)

            case .unsupported(let ext, let filename):
                return .unsupportedFile(fileExtension: ext, filename: payload.originalFilename ?? filename)
            }
        }
    }

    /// Consumes `incomingURL`, resolves & writes a non-colliding `.md` document into `destinationDirectory`,
    /// and cleans up all staged handoff files. Returns the newly created document URL (or `nil` if unsupported).
    func consumeAndPersistSharedDocument(
        from incomingURL: URL,
        store: ShareHandoffStore = ShareHandoffStore.forAppGroup(),
        destinationDirectory: URL? = nil,
        locale: AppLocale = .current
    ) async throws -> URL? {
        let payload = try store.consumePayload(from: incomingURL)
        defer {
            store.cleanupStagedCopyIfNeeded(for: payload)
        }

        let action = try await resolveAction(for: payload, locale: locale)
        switch action {
        case .createDocument(let markdown, let filename):
            let docsDir = destinationDirectory ?? defaultDocumentsDirectory()
            try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
            let uniqueURL = makeUniqueDestinationURL(filename: filename, in: docsDir)
            try documentStore.writeText(markdown, to: uniqueURL)
            Self.logger.info("Persisted incoming shared document: \(uniqueURL.lastPathComponent, privacy: .public)")
            return uniqueURL

        case .unsupportedFile(let ext, let filename):
            Self.logger.warning("Unsupported incoming iOS share file: \(filename, privacy: .public) (.\(ext, privacy: .public))")
            throw ShareHandoffError.unreadablePayload(
                iOSL10n.format("share.incoming.unsupported.format", filename, ext.isEmpty ? filename : ".\(ext)")
            )
        }
    }

    /// Creates a non-colliding file URL in `directory` (e.g. `Note.md`, `Note 2.md`, `Note 3.md`).
    func makeUniqueDestinationURL(filename: String, in directory: URL) -> URL {
        let nsName = filename as NSString
        let ext = nsName.pathExtension.isEmpty ? "md" : nsName.pathExtension
        let stem = nsName.deletingPathExtension.isEmpty ? "SharedNote" : nsName.deletingPathExtension

        var candidate = directory.appendingPathComponent("\(stem).\(ext)", isDirectory: false)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(stem) \(counter).\(ext)", isDirectory: false)
            counter += 1
        }
        return candidate
    }

    /// Opens a newly persisted shared document inside the active `DocumentGroup` scene on iOS/iPadOS.
    func openPersistedDocument(at url: URL) {
        if let browser = findActiveDocumentBrowser() {
            browser.revealDocument(at: url, importIfNeeded: false) { revealedURL, error in
                Task { @MainActor in
                    let targetURL = revealedURL ?? url
                    if let error {
                        Self.logger.warning("revealDocument fallback for \(targetURL.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                    }
                    if let delegate = browser.delegate,
                       delegate.responds(to: #selector(UIDocumentBrowserViewControllerDelegate.documentBrowser(_:didPickDocumentsAt:))) {
                        delegate.documentBrowser?(browser, didPickDocumentsAt: [targetURL])
                    } else {
                        UIApplication.shared.open(targetURL, options: [:], completionHandler: nil)
                    }
                }
            }
            return
        }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func findActiveDocumentBrowser() -> UIDocumentBrowserViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let orderedScenes = scenes.sorted { lhs, rhs in
            (lhs.activationState == .foregroundActive ? 0 : 1) < (rhs.activationState == .foregroundActive ? 0 : 1)
        }
        for scene in orderedScenes {
            for window in scene.windows {
                if let root = window.rootViewController,
                   let found = searchDocumentBrowser(in: root) {
                    return found
                }
            }
        }
        return nil
    }

    private func searchDocumentBrowser(in viewController: UIViewController) -> UIDocumentBrowserViewController? {
        if let browser = viewController as? UIDocumentBrowserViewController {
            return browser
        }
        for child in viewController.children {
            if let found = searchDocumentBrowser(in: child) {
                return found
            }
        }
        if let presented = viewController.presentedViewController,
           let found = searchDocumentBrowser(in: presented) {
            return found
        }
        return nil
    }

    private func defaultDocumentsDirectory() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    private func suggestedFilename(for markdown: String, title: String?, originalFilename: String?) -> String {
        if let originalFilename, !originalFilename.isEmpty {
            return safeMarkdownFilename(fromOriginal: originalFilename, markdown: markdown)
        }
        if let title {
            let sanitizedTitle = SharePayloadNormalizer.sanitizeFilenameComponent(title)
            if !sanitizedTitle.isEmpty {
                return "\(sanitizedTitle).md"
            }
        }
        let stem = SharePayloadNormalizer.suggestedFilenameStem(
            for: markdown,
            sourceURL: nil,
            fallback: "SharedNote"
        )
        return "\(stem).md"
    }

    private func safeMarkdownFilename(fromOriginal original: String, markdown: String) -> String {
        let ns = original as NSString
        let ext = ns.pathExtension.lowercased()
        let allowedExts: Set<String> = ["md", "markdown", "mdown", "mdc", "prompt", "txt"]
        let finalExt = allowedExts.contains(ext) ? ext : "md"
        let sanitizedStem = SharePayloadNormalizer.sanitizeFilenameComponent(ns.deletingPathExtension)
        let stem = sanitizedStem.isEmpty
            ? SharePayloadNormalizer.suggestedFilenameStem(for: markdown, sourceURL: nil, fallback: "SharedNote")
            : sanitizedStem
        return "\(stem).\(finalExt)"
    }

    private func convertRTFDataToMarkdown(_ rtfData: Data) -> String {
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
