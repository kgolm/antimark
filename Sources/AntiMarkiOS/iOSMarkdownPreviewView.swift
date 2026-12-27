import CoreMarkdown
import DocumentIO
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

/// Offline `WKURLSchemeHandler` resolving local relative assets (e.g. `Attachments/...`) via `AssetResolver`.
final class iOSLocalAssetSchemeHandler: NSObject, WKURLSchemeHandler {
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

        let didStartAccess = documentURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                documentURL.stopAccessingSecurityScopedResource()
            }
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

/// Offline `WKWebView` live preview pane for iPadOS and iOS powered by `CoreMarkdown.MarkdownHTMLRenderer`.
/// Supports Light/Dark Mode, Apple Notes tags/attachments, interactive checkboxes, and in-place DOM updates.
struct iOSMarkdownPreviewView: UIViewRepresentable {
    let markdown: String
    let documentURL: URL?
    var isVisible: Bool = true
    var onToggleCheckbox: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let schemeHandler = iOSLocalAssetSchemeHandler()
        schemeHandler.documentURL = documentURL
        config.setURLSchemeHandler(schemeHandler, forURLScheme: iOSLocalAssetSchemeHandler.scheme)

        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: "antimark")
        config.userContentController = userContentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.accessibilityIdentifier = "iosMarkdownPreview"
        webView.isHidden = !isVisible

        context.coordinator.webView = webView
        context.coordinator.schemeHandler = schemeHandler
        context.coordinator.renderImmediately(markdown: markdown, documentURL: documentURL)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if webView.isHidden != !isVisible {
            webView.isHidden = !isVisible
        }
        context.coordinator.schemeHandler?.documentURL = documentURL
        context.coordinator.scheduleRender(markdown: markdown, documentURL: documentURL)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "antimark")
        coordinator.cancelPendingRender()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: iOSMarkdownPreviewView
        weak var webView: WKWebView?
        var schemeHandler: iOSLocalAssetSchemeHandler?

        private let engine = MarkdownEngine()
        private var lastRenderedMarkdown: String?
        private var lastRenderedDocumentURL: URL?
        private var isShellLoaded = false
        private var pendingRenderTask: Task<Void, Never>?

        init(parent: iOSMarkdownPreviewView) {
            self.parent = parent
        }

        func cancelPendingRender() {
            pendingRenderTask?.cancel()
            pendingRenderTask = nil
        }

        func scheduleRender(markdown: String, documentURL: URL?) {
            guard markdown != lastRenderedMarkdown || documentURL != lastRenderedDocumentURL else {
                return
            }
            pendingRenderTask?.cancel()
            pendingRenderTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(75))
                guard !Task.isCancelled else { return }
                self?.renderImmediately(markdown: markdown, documentURL: documentURL)
            }
        }

        func renderImmediately(markdown: String, documentURL: URL?) {
            guard let webView else { return }
            let documentChanged = (documentURL != lastRenderedDocumentURL)
            lastRenderedMarkdown = markdown
            lastRenderedDocumentURL = documentURL

            let options = HTMLRenderOptions(
                mode: .preview,
                assetURLResolver: { rawDestination in
                    if AssetResolver.isExternalDestination(rawDestination) || rawDestination.hasPrefix("#") {
                        return rawDestination
                    }
                    guard documentURL != nil else { return rawDestination }
                    return iOSLocalAssetSchemeHandler.assetURLString(for: rawDestination)
                },
                enableFoldingControls: false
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

        // MARK: - WKNavigationDelegate

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isShellLoaded = true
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

            if targetURL.scheme == "http" || targetURL.scheme == "https" || targetURL.scheme == "mailto" {
                UIApplication.shared.open(targetURL, options: [:], completionHandler: nil)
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
            if type == "toggleCheckbox", let index = payload["index"] as? Int {
                parent.onToggleCheckbox(index)
            }
        }
    }
}
