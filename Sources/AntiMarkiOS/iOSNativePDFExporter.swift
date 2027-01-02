import CoreMarkdown
import DocumentIO
import Foundation
import WebKit

/// Renders Markdown into a native vector+image PDF on iPadOS/iOS using an offscreen `WKWebView`
/// (`pdf(configuration:)`), matching macOS forced-light print CSS and ensuring zero internal
/// `antimark-asset://` link leaks.
@MainActor
final class iOSNativePDFExporter: NSObject, WKNavigationDelegate {
    private let engine = MarkdownEngine()
    private var webView: WKWebView?
    private var schemeHandler: iOSLocalAssetSchemeHandler?
    private var loadContinuation: CheckedContinuation<Void, any Error>?

    func exportPDF(
        markdown: String,
        sourceDocumentURL: URL?,
        to destinationURL: URL
    ) async throws {
        let destDir = destinationURL.deletingLastPathComponent().standardizedFileURL
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        let config = WKWebViewConfiguration()
        let handler = iOSLocalAssetSchemeHandler()
        handler.documentURL = sourceDocumentURL
        config.setURLSchemeHandler(handler, forURLScheme: iOSLocalAssetSchemeHandler.scheme)

        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 612, height: 792), configuration: config)
        view.navigationDelegate = self
        self.webView = view
        self.schemeHandler = handler

        defer {
            view.navigationDelegate = nil
            self.webView = nil
            self.schemeHandler = nil
        }

        let options = HTMLRenderOptions(
            mode: .printPDF,
            assetURLResolver: { rawDestination in
                if AssetResolver.isExternalDestination(rawDestination) || rawDestination.hasPrefix("#") {
                    return rawDestination
                }
                guard sourceDocumentURL != nil else { return rawDestination }
                return iOSLocalAssetSchemeHandler.assetURLString(for: rawDestination)
            },
            linkURLResolver: { rawDestination in
                let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
                if AssetResolver.isExternalDestination(trimmed) || trimmed.hasPrefix("#") {
                    return trimmed
                }
                // Never resolve relative or local file links to absolute iOS sandbox `file:///` paths in PDFs.
                return ""
            }
        )
        let html = engine.renderPreviewDocument(markdown, options: options)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            self.loadContinuation = continuation
            view.loadHTMLString(html, baseURL: nil)
        }

        let prepareForPDFJS = """
        for (const anchor of document.querySelectorAll('a[href]')) {
            const rawHref = (anchor.getAttribute('href') || '').trim();
            const lower = rawHref.toLowerCase();
            if (!rawHref || lower.startsWith('file:') || lower.startsWith('antimark-asset:')) {
                anchor.removeAttribute('href');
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
            view.callAsyncJavaScript(prepareForPDFJS, arguments: [:], in: nil, in: .page) { _ in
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
}
