import CoreMarkdown
import DocumentIO
import Foundation
import WebKit

/// Renders Markdown into a vector+image PDF using an offscreen `WKWebView` (`createPDF`)
/// with forced-light print CSS, embedding local images via `antimark-asset://` while emitting
/// clickable `file://` hyperlinks for attached documents (`.pdf`, `.m4a`, `.pages`, `.docx`).
@MainActor
final class NativePDFExporter: NSObject, WKNavigationDelegate {
    private let engine = MarkdownEngine()
    private var webView: WKWebView?
    private var schemeHandler: LocalAssetSchemeHandler?
    private var loadContinuation: CheckedContinuation<Void, any Error>?

    func exportPDF(
        markdown: String,
        sourceDocumentURL: URL?,
        to destinationURL: URL,
        copyAttachments: Bool = true
    ) async throws {
        let destDir = destinationURL.deletingLastPathComponent().standardizedFileURL
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        var copiedCount = 0
        if copyAttachments {
            copiedCount = try DocumentStore().copySiblingAttachments(
                from: sourceDocumentURL,
                to: destinationURL
            )
        }

        let destAttachmentsPath = destDir.appendingPathComponent(DocumentStore.appleNotesAttachmentsFolderName).path
        // Only emit local `file://` hyperlinks when attachments were explicitly copied alongside the PDF
        // (never leak `/Users/...` source paths into standalone shared PDFs when `copyAttachments == false`).
        let effectiveLinkBaseDir: URL?
        if copyAttachments {
            if copiedCount > 0 || FileManager.default.fileExists(atPath: destAttachmentsPath) {
                effectiveLinkBaseDir = destDir
            } else {
                effectiveLinkBaseDir = sourceDocumentURL?.deletingLastPathComponent().standardizedFileURL
            }
        } else {
            effectiveLinkBaseDir = nil
        }

        let config = WKWebViewConfiguration()
        let handler = LocalAssetSchemeHandler()
        handler.documentURL = sourceDocumentURL
        config.setURLSchemeHandler(handler, forURLScheme: LocalAssetSchemeHandler.scheme)

        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 612, height: 792), configuration: config)
        view.navigationDelegate = self
        self.webView = view
        self.schemeHandler = handler

        defer {
            view.navigationDelegate = nil
            self.webView = nil
            self.schemeHandler = nil
            if let dangling = self.loadContinuation {
                self.loadContinuation = nil
                dangling.resume(throwing: CancellationError())
            }
        }

        let linkResolver = effectiveLinkBaseDir.map { AssetResolver(baseDirectoryURL: $0) }
        let stripLocalFileLinks = !copyAttachments
        let options = HTMLRenderOptions(
            mode: .printPDF,
            assetURLResolver: { rawDestination in
                if AssetResolver.isExternalDestination(rawDestination) || rawDestination.hasPrefix("#") {
                    return rawDestination
                }
                guard sourceDocumentURL != nil else { return rawDestination }
                return LocalAssetSchemeHandler.assetURLString(for: rawDestination)
            },
            linkURLResolver: { rawDestination in
                let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
                if AssetResolver.isExternalDestination(trimmed) || trimmed.hasPrefix("#") {
                    return trimmed
                }
                if let linkResolver {
                    return linkResolver.resolveForWebPreview(trimmed)
                }
                // Never resolve or emit local/relative file:/// paths when sharing standalone PDFs.
                return ""
            }
        )
        let html = engine.renderPreviewDocument(markdown, options: options)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            self.loadContinuation = continuation
            view.loadHTMLString(html, baseURL: nil)
        }

        let prepareForPDFJS = """
        if (stripLocalFileLinks) {
            for (const anchor of document.querySelectorAll('a[href]')) {
                const rawHref = (anchor.getAttribute('href') || '').trim();
                const lower = rawHref.toLowerCase();
                if (!rawHref || lower.startsWith('file:') || lower.startsWith('antimark-asset:')) {
                    anchor.removeAttribute('href');
                }
            }
        }
        await Promise.all(Array.from(document.images).map(img => {
            if (img.complete) return Promise.resolve();
            return new Promise(resolve => {
                img.addEventListener('load', resolve, { once: true });
                img.addEventListener('error', resolve, { once: true });
                setTimeout(resolve, 1500);
            });
        }));
        return true;
        """
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            view.callAsyncJavaScript(
                prepareForPDFJS,
                arguments: ["stripLocalFileLinks": stripLocalFileLinks],
                in: nil,
                in: .page
            ) { _ in
                continuation.resume()
            }
        }

        let pdfConfig = WKPDFConfiguration()
        let pdfData = try await view.pdf(configuration: pdfConfig)
        try pdfData.write(to: destinationURL, options: .atomic)
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadContinuation?.resume()
        loadContinuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let error = NSError(
            domain: WKErrorDomain,
            code: WKError.webContentProcessTerminated.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "WebKit content process terminated while rendering PDF."]
        )
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }
}
