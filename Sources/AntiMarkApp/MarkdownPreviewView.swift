import AppKit
import CoreMarkdown
import DocumentIO
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Custom offline `WKURLSchemeHandler` that resolves local relative assets (`Attachments/...`)
/// through `DocumentIO.AssetResolver` with full NFC/NFD Unicode support and zero temp files.
final class LocalAssetSchemeHandler: NSObject, WKURLSchemeHandler {
    nonisolated static let scheme = "antimark-asset"
    var documentURL: URL?

    nonisolated static func assetURLString(for rawRelativePath: String) -> String {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "local"
        components.queryItems = [URLQueryItem(name: "path", value: rawRelativePath)]
        return components.string ?? rawRelativePath
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let requestURL = urlSchemeTask.request.url,
              let components = URLComponents(url: requestURL, resolvingAgainstBaseURL: false),
              let rawPath = components.queryItems?.first(where: { $0.name == "path" })?.value,
              let documentURL else {
            urlSchemeTask.didFailWithError(CocoaError(.fileNoSuchFile))
            return
        }

        let resolver = AssetResolver(documentURL: documentURL)
        guard let fileURL = resolver.resolveLocalFileURL(for: rawPath),
              let data = try? Data(contentsOf: fileURL) else {
            urlSchemeTask.didFailWithError(CocoaError(.fileReadNoSuchFile))
            return
        }

        let mimeType = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType
            ?? "application/octet-stream"
        let response = URLResponse(
            url: requestURL,
            mimeType: mimeType,
            expectedContentLength: data.count,
            textEncodingName: nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}

/// Offline `WKWebView` live preview pane supporting macOS Light/Dark Mode, Apple Notes attachments
/// (images, PDF cards, audio, Office/Pages files), clickable checkboxes, and scroll synchronization.
struct MarkdownPreviewView: NSViewRepresentable {
    let markdown: String
    let documentURL: URL?
    let scrollPosition: ScrollSyncPosition
    var collapsedStartLines: Set<Int> = []
    var isVisible: Bool = true
    var onToggleCheckbox: (Int) -> Void
    var onToggleFold: ((Int) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let schemeHandler = LocalAssetSchemeHandler()
        schemeHandler.documentURL = documentURL
        config.setURLSchemeHandler(schemeHandler, forURLScheme: LocalAssetSchemeHandler.scheme)

        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: "antimark")
        config.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.setAccessibilityIdentifier("markdownPreview")
        webView.setAccessibilityLabel("Markdown Live Preview")
        webView.isHidden = !isVisible

        context.coordinator.webView = webView
        context.coordinator.schemeHandler = schemeHandler
        context.coordinator.renderImmediately(
            markdown: markdown,
            documentURL: documentURL,
            collapsedStartLines: collapsedStartLines
        )
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if webView.isHidden != !isVisible {
            webView.isHidden = !isVisible
        }
        context.coordinator.schemeHandler?.documentURL = documentURL
        context.coordinator.scheduleRender(
            markdown: markdown,
            documentURL: documentURL,
            collapsedStartLines: collapsedStartLines
        )
        context.coordinator.syncScroll(to: scrollPosition)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "antimark")
        coordinator.cancelPendingRender()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: MarkdownPreviewView
        weak var webView: WKWebView?
        var schemeHandler: LocalAssetSchemeHandler?

        private let engine = MarkdownEngine()
        private var lastRenderedMarkdown: String?
        private var lastRenderedDocumentURL: URL?
        private var lastRenderedCollapsedLines: Set<Int>?
        private var lastScrollPosition: ScrollSyncPosition?
        private var isShellLoaded: Bool = false
        private var pendingRenderTask: Task<Void, Never>?

        init(parent: MarkdownPreviewView) {
            self.parent = parent
        }

        func cancelPendingRender() {
            pendingRenderTask?.cancel()
            pendingRenderTask = nil
        }

        func scheduleRender(markdown: String, documentURL: URL?, collapsedStartLines: Set<Int>) {
            let textOrDocChanged = (markdown != lastRenderedMarkdown || documentURL != lastRenderedDocumentURL)
            let foldsChanged = (collapsedStartLines != lastRenderedCollapsedLines)
            guard textOrDocChanged || foldsChanged else {
                return
            }
            pendingRenderTask?.cancel()
            // Pure fold toggles render immediately without debounce for crisp Apple-Notes-like responsiveness
            if foldsChanged && !textOrDocChanged {
                renderImmediately(
                    markdown: markdown,
                    documentURL: documentURL,
                    collapsedStartLines: collapsedStartLines
                )
                return
            }
            pendingRenderTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(75))
                guard !Task.isCancelled else { return }
                self?.renderImmediately(
                    markdown: markdown,
                    documentURL: documentURL,
                    collapsedStartLines: collapsedStartLines
                )
            }
        }

        func renderImmediately(markdown: String, documentURL: URL?, collapsedStartLines: Set<Int>) {
            guard let webView else { return }
            let documentChanged = (documentURL != lastRenderedDocumentURL)
            lastRenderedMarkdown = markdown
            lastRenderedDocumentURL = documentURL
            lastRenderedCollapsedLines = collapsedStartLines

            let options = HTMLRenderOptions(
                mode: .preview,
                assetURLResolver: { rawDestination in
                    if AssetResolver.isExternalDestination(rawDestination) || rawDestination.hasPrefix("#") {
                        return rawDestination
                    }
                    guard documentURL != nil else { return rawDestination }
                    return LocalAssetSchemeHandler.assetURLString(for: rawDestination)
                },
                collapsedStartLines: collapsedStartLines,
                enableFoldingControls: parent.onToggleFold != nil
            )

            if isShellLoaded && !documentChanged {
                let fragment = engine.renderHTMLFragment(markdown, options: options)
                webView.callAsyncJavaScript(
                    "window.antimarkUpdateBody(html);",
                    arguments: ["html": fragment],
                    in: nil,
                    in: .page,
                    completionHandler: nil
                )
            } else {
                isShellLoaded = false
                let html = engine.renderPreviewDocument(markdown, options: options)
                webView.loadHTMLString(html, baseURL: nil)
            }
        }

        func syncScroll(to position: ScrollSyncPosition) {
            if let last = lastScrollPosition,
               abs(position.exactLine - last.exactLine) < 0.05,
               position.isAtBottom == last.isAtBottom,
               position.totalLines == last.totalLines {
                return
            }
            lastScrollPosition = position
            guard isShellLoaded else { return }
            applyScrollPosition(position, in: webView)
        }

        private func applyScrollPosition(_ position: ScrollSyncPosition, in webView: WKWebView?) {
            let atBottomLiteral = position.isAtBottom ? "true" : "false"
            webView?.evaluateJavaScript(
                "window.antimarkScrollToLine(\(position.exactLine), \(position.totalLines), \(atBottomLiteral));",
                completionHandler: nil
            )
        }

        // MARK: - WKNavigationDelegate

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isShellLoaded = true
            if let lastScrollPosition, lastScrollPosition.exactLine > 1.02 || lastScrollPosition.isAtBottom {
                applyScrollPosition(lastScrollPosition, in: webView)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated,
                  let targetURL = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            if targetURL.scheme == LocalAssetSchemeHandler.scheme,
               let components = URLComponents(url: targetURL, resolvingAgainstBaseURL: false),
               let rawPath = components.queryItems?.first(where: { $0.name == "path" })?.value,
               let docURL = parent.documentURL {
                let resolver = AssetResolver(documentURL: docURL)
                if let localFileURL = resolver.resolveLocalFileURL(for: rawPath),
                   FileManager.default.fileExists(atPath: localFileURL.path) {
                    NSWorkspace.shared.open(localFileURL)
                }
                decisionHandler(.cancel)
                return
            }

            if targetURL.scheme == "http" || targetURL.scheme == "https" || targetURL.scheme == "mailto" {
                NSWorkspace.shared.open(targetURL)
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.cancel)
        }

        // MARK: - WKScriptMessageHandler

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "antimark",
                  let payload = message.body as? [String: Any],
                  let type = payload["type"] as? String else {
                return
            }
            switch type {
            case "toggleCheckbox":
                if let index = payload["index"] as? Int {
                    parent.onToggleCheckbox(index)
                }
            case "toggleFold":
                if let line = payload["line"] as? Int {
                    parent.onToggleFold?(line)
                }
            default:
                break
            }
        }
    }
}
