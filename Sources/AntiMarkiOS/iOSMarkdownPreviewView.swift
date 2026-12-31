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
/// Supports Light/Dark Mode, Apple Notes tags/attachments, interactive checkboxes, lossless folding controls,
/// in-place DOM updates, and bidirectional Split View scroll synchronization.
struct iOSMarkdownPreviewView: UIViewRepresentable {
    let markdown: String
    let documentURL: URL?
    var controller: iOSEditorSessionController? = nil
    var collapsedStartLines: Set<Int> = []
    var isVisible: Bool = true
    var onToggleCheckbox: (Int) -> Void
    var onToggleFold: ((Int) -> Void)? = nil
    var onPreviewScrollLineChange: ((Double) -> Void)? = nil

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
        webView.scrollView.delegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.accessibilityIdentifier = "iosMarkdownPreview"
        webView.isHidden = !isVisible
        webView.accessibilityElementsHidden = !isVisible

        context.coordinator.webView = webView
        context.coordinator.schemeHandler = schemeHandler
        context.coordinator.bindScrollSync()
        context.coordinator.renderImmediately(
            markdown: markdown,
            documentURL: documentURL,
            collapsedStartLines: collapsedStartLines
        )
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.bindScrollSync()
        if webView.isHidden != !isVisible {
            webView.isHidden = !isVisible
        }
        if webView.accessibilityElementsHidden != !isVisible {
            webView.accessibilityElementsHidden = !isVisible
        }
        context.coordinator.schemeHandler?.documentURL = documentURL
        context.coordinator.scheduleRender(
            markdown: markdown,
            documentURL: documentURL,
            collapsedStartLines: collapsedStartLines
        )
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.scrollView.delegate = nil
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "antimark")
        coordinator.cancelPendingRender()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, UIScrollViewDelegate {
        var parent: iOSMarkdownPreviewView
        weak var webView: WKWebView?
        var schemeHandler: iOSLocalAssetSchemeHandler?

        private let engine = MarkdownEngine()
        private var lastRenderedMarkdown: String?
        private var lastRenderedDocumentURL: URL?
        private var lastRenderedCollapsedLines: Set<Int>?
        private var cachedTotalLines: Int = 1
        private var lastScrollPosition: iOSScrollSyncPosition?
        private var isShellLoaded = false
        private(set) var isApplyingEditorScroll = false
        private var isQueryingPreviewLine = false
        private var pendingRenderTask: Task<Void, Never>?
        private var clearEditorScrollGuardTask: Task<Void, Never>?

        init(parent: iOSMarkdownPreviewView) {
            self.parent = parent
        }

        func bindScrollSync() {
            parent.controller?.onEditorScrollPositionChanged = { [weak self] position in
                self?.syncScroll(to: position)
            }
        }

        func cancelPendingRender() {
            pendingRenderTask?.cancel()
            pendingRenderTask = nil
            clearEditorScrollGuardTask?.cancel()
            clearEditorScrollGuardTask = nil
            isApplyingEditorScroll = false
        }

        func scheduleRender(markdown: String, documentURL: URL?, collapsedStartLines: Set<Int>) {
            let textOrDocChanged = (markdown != lastRenderedMarkdown || documentURL != lastRenderedDocumentURL)
            let foldsChanged = (collapsedStartLines != lastRenderedCollapsedLines)
            guard textOrDocChanged || foldsChanged else {
                return
            }
            pendingRenderTask?.cancel()
            // Pure fold toggles render immediately without debounce for crisp responsiveness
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
            cachedTotalLines = max(1, MarkdownLineMapper.totalLineCount(in: markdown))

            let options = HTMLRenderOptions(
                mode: .preview,
                assetURLResolver: { rawDestination in
                    if AssetResolver.isExternalDestination(rawDestination) || rawDestination.hasPrefix("#") {
                        return rawDestination
                    }
                    guard documentURL != nil else { return rawDestination }
                    return iOSLocalAssetSchemeHandler.assetURLString(for: rawDestination)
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

        // MARK: - Bidirectional Scroll Sync

        func syncScroll(to position: iOSScrollSyncPosition) {
            if let last = lastScrollPosition,
               abs(position.exactLine - last.exactLine) < 0.05,
               position.isAtBottom == last.isAtBottom,
               position.totalLines == last.totalLines {
                return
            }
            lastScrollPosition = position
            guard isShellLoaded else { return }
            guard let webView, !webView.scrollView.isDragging, !webView.scrollView.isDecelerating else {
                return
            }
            applyScrollPosition(position, in: webView)
        }

        private func applyScrollPosition(_ position: iOSScrollSyncPosition, in webView: WKWebView?) {
            guard let webView else { return }
            clearEditorScrollGuardTask?.cancel()
            isApplyingEditorScroll = true
            let atBottomLiteral = position.isAtBottom ? "true" : "false"
            webView.evaluateJavaScript(
                "window.antimarkScrollToLine(\(position.exactLine), \(position.totalLines), \(atBottomLiteral));"
            ) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.clearEditorScrollGuardTask?.cancel()
                    self.clearEditorScrollGuardTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(90))
                        guard !Task.isCancelled else { return }
                        self?.isApplyingEditorScroll = false
                    }
                }
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isApplyingEditorScroll, isShellLoaded, !isQueryingPreviewLine else { return }
            guard scrollView.isDragging || scrollView.isDecelerating else { return }
            guard let webView,
                  parent.controller != nil || parent.onPreviewScrollLineChange != nil else { return }

            let totalLines = cachedTotalLines
            isQueryingPreviewLine = true
            let topLineJS = """
            (function(totalLines) {
                const maxScroll = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
                if (maxScroll <= 0 || window.scrollY <= 1) return 1.0;
                if (window.scrollY >= maxScroll - 2) return totalLines;
                const nodes = document.querySelectorAll('[data-line]');
                let bestLine = 1.0;
                for (const node of nodes) {
                    const rect = node.getBoundingClientRect();
                    if (rect.height === 0 && rect.width === 0) continue;
                    const line = parseInt(node.getAttribute('data-line'), 10);
                    if (isNaN(line)) continue;
                    if (rect.top <= 24) {
                        bestLine = line;
                    } else {
                        break;
                    }
                }
                return bestLine;
            })(\(totalLines));
            """
            webView.evaluateJavaScript(topLineJS) { [weak self] value, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isQueryingPreviewLine = false
                    let resolvedLine: Double?
                    if let lineNum = value as? Double {
                        resolvedLine = lineNum
                    } else if let lineInt = value as? Int {
                        resolvedLine = Double(lineInt)
                    } else {
                        resolvedLine = nil
                    }
                    if let resolvedLine {
                        self.parent.controller?.requestEditorScroll(toPreviewLine: resolvedLine)
                        self.parent.onPreviewScrollLineChange?(resolvedLine)
                    }
                }
            }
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
