import CoreMarkdown
import DocumentIO
import Foundation
import os
import PDFKit
import SwiftUI
import UIKit

/// Resolved action for an incoming `AntiMarkiOSShareExtension` handoff payload.
enum iOSResolvedIncomingShareAction: Equatable, Sendable {
    case createDocument(markdown: String, suggestedFilename: String)
    case unsupportedFile(fileExtension: String, filename: String)
}

/// User-facing errors emitted when an incoming iOS Share Extension handoff cannot be imported.
enum iOSIncomingShareError: Error, Sendable, Equatable, LocalizedError {
    case unsupportedFile(filename: String, fileExtension: String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFile(let filename, let fileExtension):
            let displayExt = fileExtension.isEmpty ? filename : ".\(fileExtension)"
            return iOSL10n.format("share.incoming.unsupported.format", filename, displayExt)
        }
    }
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

    /// Active SwiftUI `EnvironmentValues.dismiss` bridge registered while an editor view is mounted
    /// so an incoming share can cleanly close an already-open document before opening the new one.
    private var dismissHandlerID: UUID?
    private var dismissCurrentDocumentHandler: (@MainActor () -> Void)?

    /// Per-document editor mount counts used as the post-open stability probe. Cold-start Files
    /// shares can mount the editor and then immediately tear it down while DocumentManager is
    /// still transitioning. Tracking is keyed by standardized file path so a second iPadOS window
    /// cannot keep the settle check true after the target document unmounts.
    private var documentEditorMountCounts: [String: Int] = [:]
    private var awaitingMountKeys: Set<String> = []
    private(set) var documentEditorMountGeneration = 0

    func isDocumentEditorMounted(for url: URL) -> Bool {
        (documentEditorMountCounts[Self.mountKey(for: url)] ?? 0) > 0
    }

    var isAwaitingDocumentEditorMounted: Bool {
        awaitingMountKeys.contains { (documentEditorMountCounts[$0] ?? 0) > 0 }
    }

    func noteDocumentEditorAppeared(fileURL: URL?) {
        guard let fileURL else { return }
        let key = Self.mountKey(for: fileURL)
        documentEditorMountCounts[key, default: 0] += 1
        documentEditorMountGeneration += 1
    }

    func noteDocumentEditorDisappeared(fileURL: URL?) {
        guard let fileURL else { return }
        let key = Self.mountKey(for: fileURL)
        let next = max(0, (documentEditorMountCounts[key] ?? 0) - 1)
        if next == 0 {
            documentEditorMountCounts.removeValue(forKey: key)
        } else {
            documentEditorMountCounts[key] = next
        }
    }

    func beginAwaitingDocumentEditorMount(for url: URL) {
        for key in awaitingMountKeys {
            documentEditorMountCounts.removeValue(forKey: key)
        }
        let key = Self.mountKey(for: url)
        awaitingMountKeys = [key]
        documentEditorMountCounts.removeValue(forKey: key)
    }

    func noteRevealedDocumentURL(_ url: URL) {
        awaitingMountKeys.insert(Self.mountKey(for: url))
    }

    func resetDocumentEditorMountStateForTesting() {
        documentEditorMountCounts.removeAll()
        awaitingMountKeys.removeAll()
        documentEditorMountGeneration = 0
    }

    private static func mountKey(for url: URL) -> String {
        url.standardizedFileURL.path
    }

    func registerDismissCurrentDocumentHandler(
        id: UUID,
        handler: @escaping @MainActor () -> Void
    ) {
        dismissHandlerID = id
        dismissCurrentDocumentHandler = handler
    }

    func unregisterDismissCurrentDocumentHandler(id: UUID) {
        if dismissHandlerID == id {
            dismissHandlerID = nil
            dismissCurrentDocumentHandler = nil
        }
    }

    /// Optional error alert hook for deterministic testing; defaults to presenting a `UIAlertController`.
    var onPresentErrorAlert: (@MainActor (String) -> Void)?

    /// Most recent user-visible incoming share error message (cleared when a subsequent handoff starts).
    private(set) var lastIncomingErrorMessage: String?

    /// Deduplicates repeated `onOpenURL` / `UISceneDelegate` deliveries for the exact same handoff URL.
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
        lastIncomingErrorMessage = nil
    }

    /// Unified entry point invoked from `AntiMarkiOSSceneDelegate` (cold start & warm foreground),
    /// `AntiMarkiOSAppDelegate`, and SwiftUI `.onOpenURL`. Deduplicates repeated deliveries and
    /// surfaces any failure to the user via an alert instead of silently swallowing errors.
    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == ShareHandoffStore.urlScheme else { return }
        guard claimIncomingURL(url) else {
            Self.logger.debug("incoming URL skipped as duplicate")
            return
        }
        Self.logger.debug("incoming URL claimed scheme=\(url.scheme ?? "nil", privacy: .public) host=\(url.host ?? "nil", privacy: .public)")

        Task { @MainActor in
            _ = await self.processIncomingURL(url)
        }
    }

    /// Consumes an incoming `antimark://` URL, persists the resulting Markdown document, opens it in
    /// `DocumentGroup`, or surfaces a localized user-visible error alert on failure.
    @discardableResult
    func processIncomingURL(
        _ url: URL,
        store: ShareHandoffStore = ShareHandoffStore.forAppGroup(),
        destinationDirectory: URL? = nil,
        locale: AppLocale = .current,
        openDocument: (@MainActor (URL) async -> Bool)? = nil
    ) async -> Result<URL, Error> {
        lastIncomingErrorMessage = nil
        Self.logger.debug("processIncomingURL start scheme=\(url.scheme ?? "nil", privacy: .public) host=\(url.host ?? "nil", privacy: .public)")
        do {
            guard let createdURL = try await consumeAndPersistSharedDocument(
                from: url,
                store: store,
                destinationDirectory: destinationDirectory,
                locale: locale
            ) else {
                let error = ShareHandoffError.unreadablePayload("No document created.")
                let message = iOSL10n.format("share.incoming.failed.format", error.localizedDescription)
                lastIncomingErrorMessage = message
                await presentErrorAlert(message: message)
                return .failure(error)
            }

            let persistedBytes = (try? Data(contentsOf: createdURL))?.count ?? -1
            let persistedChars = (try? documentStore.readText(at: createdURL))?.count ?? -1
            Self.logger.debug(
                "Incoming share persisted: file=\(createdURL.lastPathComponent, privacy: .public) bytes=\(persistedBytes, privacy: .public) chars=\(persistedChars, privacy: .public)"
            )

            let opened: Bool
            if let openDocument {
                opened = await openDocument(createdURL)
            } else {
                opened = await openPersistedDocument(at: createdURL)
                Self.logger.debug(
                    "openPersistedDocument file=\(createdURL.lastPathComponent, privacy: .public) opened=\(opened, privacy: .public)"
                )
            }
            if !opened {
                let message = iOSL10n.format(
                    "share.incoming.failed.format",
                    iOSL10n.string("share.incoming.openUnstable")
                )
                lastIncomingErrorMessage = message
                await presentErrorAlert(message: message)
                return .failure(ShareHandoffError.unreadablePayload("Document editor did not remain open."))
            }
            return .success(createdURL)
        } catch {
            let message: String
            if let incomingError = error as? iOSIncomingShareError {
                message = incomingError.localizedDescription
            } else {
                message = iOSL10n.format("share.incoming.failed.format", error.localizedDescription)
            }
            Self.logger.error("Incoming iOS share failed: \(message, privacy: .public)")
            lastIncomingErrorMessage = message
            await presentErrorAlert(message: message)
            return .failure(error)
        }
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
        Self.logger.debug(
            "consumePayload kind=\(payload.kind.rawValue, privacy: .public) textChars=\(payload.text?.count ?? -1, privacy: .public) originalFilename=\(payload.originalFilename ?? "nil", privacy: .public)"
        )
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
            Self.logger.debug(
                "Persisted incoming shared document: file=\(uniqueURL.lastPathComponent, privacy: .public) markdownChars=\(markdown.count, privacy: .public)"
            )
            return uniqueURL

        case .unsupportedFile(let ext, let filename):
            Self.logger.warning("Unsupported incoming iOS share file: \(filename, privacy: .public) (.\(ext, privacy: .public))")
            throw iOSIncomingShareError.unsupportedFile(filename: filename, fileExtension: ext)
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
    /// Works reliably during cold start, from the Document Browser, and when another document is already open
    /// (without ever calling `UIApplication.shared.open(file://)` which is a no-op on iOS).
    @discardableResult
    func openPersistedDocument(at url: URL) async -> Bool {
        // 0. On cold start (`scene(_:willConnectTo:options:)`), wait until a `UIWindowScene` has actually
        //    transitioned to `.foregroundActive` with a laid-out key window before driving `DocumentGroup`
        //    or modal presentation — otherwise opening mid-scene-connection leaves an unrendered SwiftUI host.
        let sceneReady = await waitForForegroundSceneReady(timeoutSeconds: 4.0)
        Self.logger.debug("waitForForegroundSceneReady result=\(sceneReady, privacy: .public)")
        await Task.yield()

        // 1. If a document editor is currently open, cleanly dismiss it first so SwiftUI autosaves
        //    its changes and returns control to the Document Browser before opening the new file.
        if let dismissCurrentDocumentHandler {
            Self.logger.debug("dismissing current document before opening shared file")
            dismissCurrentDocumentHandler()
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(50))
                if self.dismissCurrentDocumentHandler == nil {
                    break
                }
            }
            Self.logger.debug(
                "dismiss wait finished handlerStillRegistered=\(self.dismissCurrentDocumentHandler != nil, privacy: .public)"
            )
        } else {
            Self.logger.debug("no current document dismiss handler registered")
        }

        // 2. Locate `UIDocumentBrowserViewController` (waiting briefly on cold start until SwiftUI mounts the root scene).
        if let browser = await waitForActiveDocumentBrowser(timeoutSeconds: 1.5) {
            Self.logger.debug("active document browser found; revealing \(url.lastPathComponent, privacy: .public)")
            await uncoverDocumentBrowserIfNeeded(browser)
            _ = await waitForDocumentBrowserPresentationReady(timeoutSeconds: 1.5)

            let canPickDocuments = browser.delegate?.responds(
                to: #selector(UIDocumentBrowserViewControllerDelegate.documentBrowser(_:didPickDocumentsAt:))
            ) == true
            if !canPickDocuments {
                let revealedURL = await revealDocument(url, in: browser)
                Self.logger.debug(
                    "Revealed shared document \(revealedURL.lastPathComponent, privacy: .public) in UIDocumentBrowserViewController without didPickDocumentsAt."
                )
                return true
            }

            beginAwaitingDocumentEditorMount(for: url)
            let opened = await ensureDocumentEditorRemainsMounted(
                present: { [weak self] in
                    guard let self else { return false }
                    let revealedURL = await self.revealDocument(url, in: browser)
                    self.noteRevealedDocumentURL(revealedURL)
                    Self.logger.debug(
                        "revealDocument requested=\(url.lastPathComponent, privacy: .public) revealed=\(revealedURL.lastPathComponent, privacy: .public)"
                    )
                    browser.delegate?.documentBrowser?(browser, didPickDocumentsAt: [revealedURL])
                    Self.logger.debug(
                        "didPickDocumentsAt invoked file=\(revealedURL.lastPathComponent, privacy: .public)"
                    )
                    return true
                },
                recoverBrowser: { [weak self] in
                    guard let self else { return }
                    await self.uncoverDocumentBrowserIfNeeded(browser)
                    _ = await self.waitForDocumentBrowserPresentationReady(timeoutSeconds: 1.5)
                    self.beginAwaitingDocumentEditorMount(for: url)
                },
                isMounted: { [weak self] in
                    self?.isAwaitingDocumentEditorMounted ?? false
                }
            )
            awaitingMountKeys.removeAll()
            return opened
        }

        Self.logger.debug("no active document browser after wait; using standalone fallback")

        // 3. Fallback: if no UIDocumentBrowserViewController is reachable, present the persisted document
        //    directly in an embedded modal editor rather than calling broken `UIApplication.shared.open(file://)`.
        guard let presenter = findTopmostPresenter() else {
            Self.logger.error("Could not locate a presenter to open \(url.lastPathComponent, privacy: .public)")
            return false
        }
        let initialText = (try? documentStore.readText(at: url)) ?? ""
        let fallbackRoot = iOSStandaloneSharedDocumentView(
            fileURL: url,
            initialText: initialText,
            onDismiss: { [weak presenter] in
                presenter?.dismiss(animated: true)
            }
        )
        let hosting = UIHostingController(rootView: fallbackRoot)
        hosting.modalPresentationStyle = .fullScreen
        presenter.present(hosting, animated: true)
        return true
    }

    /// Waits until at least one `UIWindowScene` reaches `.foregroundActive` with a mounted, non-zero-sized
    /// root window so cold-start incoming shares never trigger document presentation mid-scene-connection.
    @discardableResult
    func waitForForegroundSceneReady(
        timeoutSeconds: Double = 3.0,
        pollIntervalMilliseconds: Int = 40,
        isSceneReady: (@MainActor () -> Bool)? = nil
    ) async -> Bool {
        let check = isSceneReady ?? { [weak self] in
            self?.hasReadyForegroundWindowScene() ?? false
        }
        if check() {
            return true
        }
        let stepSeconds = max(0.005, Double(pollIntervalMilliseconds) / 1000.0)
        let maxAttempts = max(1, Int(ceil(timeoutSeconds / stepSeconds)))
        for _ in 0..<maxAttempts {
            try? await Task.sleep(for: .milliseconds(pollIntervalMilliseconds))
            if check() {
                return true
            }
        }
        let ready = check()
        if !ready {
            Self.logger.debug("waitForForegroundSceneReady timed out after \(timeoutSeconds, privacy: .public)s")
        }
        return ready
    }

    /// Waits until the editor has mounted and then remains mounted through the DocumentManager
    /// settle window. A teardown during that window returns `false` so the caller can reopen once.
    @discardableResult
    func waitForStableDocumentEditorMount(
        timeoutSeconds: Double = 2.5,
        settleSeconds: Double = 0.7,
        pollIntervalMilliseconds: Int = 40,
        isMounted: (@MainActor () -> Bool)? = nil
    ) async -> Bool {
        let check = isMounted ?? { [weak self] in
            self?.isAwaitingDocumentEditorMounted ?? false
        }
        let stepMilliseconds = max(5, pollIntervalMilliseconds)
        if !check() {
            let maxAttempts = max(1, Int(ceil(timeoutSeconds / (Double(stepMilliseconds) / 1000.0))))
            for _ in 0..<maxAttempts {
                try? await Task.sleep(for: .milliseconds(stepMilliseconds))
                if check() {
                    break
                }
            }
        }
        guard check() else {
            Self.logger.debug("editor mount wait timed out after \(timeoutSeconds, privacy: .public)s")
            return false
        }

        let settleAttempts = max(1, Int(ceil(settleSeconds / (Double(stepMilliseconds) / 1000.0))))
        for _ in 0..<settleAttempts {
            try? await Task.sleep(for: .milliseconds(stepMilliseconds))
            if !check() {
                Self.logger.debug("editor unmounted during DocumentManager settle window")
                return false
            }
        }
        let stable = check()
        Self.logger.debug("editor stable mount result=\(stable, privacy: .public)")
        return stable
    }

    /// Presents a document, waits for a stable editor mount, and retries exactly once if the
    /// first presentation is torn down while DocumentManager is still appearing/disappearing.
    @discardableResult
    func ensureDocumentEditorRemainsMounted(
        timeoutSeconds: Double = 2.5,
        settleSeconds: Double = 0.7,
        pollIntervalMilliseconds: Int = 40,
        present: @escaping @MainActor () async -> Bool,
        recoverBrowser: @escaping @MainActor () async -> Void,
        isMounted: (@MainActor () -> Bool)? = nil
    ) async -> Bool {
        guard await present() else { return false }
        if await waitForStableDocumentEditorMount(
            timeoutSeconds: timeoutSeconds,
            settleSeconds: settleSeconds,
            pollIntervalMilliseconds: pollIntervalMilliseconds,
            isMounted: isMounted
        ) {
            return true
        }

        Self.logger.debug("editor did not remain mounted after open; retrying once")
        await recoverBrowser()
        guard await present() else { return false }
        return await waitForStableDocumentEditorMount(
            timeoutSeconds: timeoutSeconds,
            settleSeconds: settleSeconds,
            pollIntervalMilliseconds: pollIntervalMilliseconds,
            isMounted: isMounted
        )
    }

    /// Waits until the document browser is in a window, laid out, and not mid-transition.
    @discardableResult
    func waitForDocumentBrowserPresentationReady(
        timeoutSeconds: Double = 1.5,
        pollIntervalMilliseconds: Int = 40,
        isReady: (@MainActor () -> Bool)? = nil
    ) async -> Bool {
        let check = isReady ?? { [weak self] in
            self?.isDocumentBrowserPresentationReady() ?? false
        }
        if check() {
            return true
        }
        let stepSeconds = max(0.005, Double(pollIntervalMilliseconds) / 1000.0)
        let maxAttempts = max(1, Int(ceil(timeoutSeconds / stepSeconds)))
        for _ in 0..<maxAttempts {
            try? await Task.sleep(for: .milliseconds(pollIntervalMilliseconds))
            if check() {
                return true
            }
        }
        let ready = check()
        if !ready {
            Self.logger.debug("waitForDocumentBrowserPresentationReady timed out after \(timeoutSeconds, privacy: .public)s")
        }
        return ready
    }

    private func isDocumentBrowserPresentationReady() -> Bool {
        guard let browser = findActiveDocumentBrowser(),
              browser.isViewLoaded,
              browser.view.window != nil,
              browser.view.bounds.width > 2,
              browser.view.bounds.height > 2 else {
            return false
        }
        if browser.transitionCoordinator != nil || browser.isBeingPresented || browser.isBeingDismissed {
            return false
        }
        if let nav = browser.navigationController,
           nav.transitionCoordinator != nil || nav.isBeingPresented || nav.isBeingDismissed {
            return false
        }
        return true
    }

    private func hasReadyForegroundWindowScene() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes where scene.activationState == .foregroundActive {
            for window in scene.windows where !window.isHidden && window.bounds.width > 2 && window.bounds.height > 2 {
                if let root = window.rootViewController, root.isViewLoaded, root.view.window != nil {
                    return true
                }
            }
        }
        return false
    }

    private func waitForActiveDocumentBrowser(timeoutSeconds: Double) async -> UIDocumentBrowserViewController? {
        if let existing = findActiveDocumentBrowser() {
            return existing
        }
        let maxAttempts = max(1, Int(timeoutSeconds / 0.05))
        for _ in 0..<maxAttempts {
            try? await Task.sleep(for: .milliseconds(50))
            if let found = findActiveDocumentBrowser() {
                return found
            }
        }
        return nil
    }

    private func uncoverDocumentBrowserIfNeeded(_ browser: UIDocumentBrowserViewController) async {
        if browser.presentedViewController != nil {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                browser.dismiss(animated: false) {
                    continuation.resume()
                }
            }
        }
        if let nav = browser.navigationController, nav.topViewController !== browser {
            nav.popToViewController(browser, animated: false)
        }
    }

    private func revealDocument(_ url: URL, in browser: UIDocumentBrowserViewController) async -> URL {
        await withCheckedContinuation { continuation in
            browser.revealDocument(at: url, importIfNeeded: false) { revealedURL, error in
                if let error {
                    Self.logger.warning("revealDocument fallback for \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
                continuation.resume(returning: revealedURL ?? url)
            }
        }
    }

    private func presentErrorAlert(message: String) async {
        if let onPresentErrorAlert {
            onPresentErrorAlert(message)
            return
        }

        // On cold start, wait until a foreground-active window scene has a root view controller ready for presentation.
        _ = await waitForForegroundSceneReady(timeoutSeconds: 4.0)
        var presenter = findTopmostPresenter()
        if presenter == nil {
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(50))
                if let found = findTopmostPresenter() {
                    presenter = found
                    break
                }
            }
        }
        guard let presenter else { return }

        let alert = UIAlertController(title: "AntiMark", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: iOSL10n.string("common.ok"), style: .default))
        presenter.present(alert, animated: true)
    }

    private func findTopmostPresenter() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let orderedScenes = scenes.sorted { lhs, rhs in
            (lhs.activationState == .foregroundActive ? 0 : 1) < (rhs.activationState == .foregroundActive ? 0 : 1)
        }
        for scene in orderedScenes {
            let keyWindow = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first
            guard var top = keyWindow?.rootViewController, top.isViewLoaded, top.view.window != nil else { continue }
            while let presented = top.presentedViewController, !presented.isBeingDismissed {
                top = presented
            }
            return top
        }
        return nil
    }

    private func findActiveDocumentBrowser() -> UIDocumentBrowserViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes where scene.activationState == .foregroundActive {
            for window in scene.windows where !window.isHidden && window.bounds.width > 2 && window.bounds.height > 2 {
                if let root = window.rootViewController,
                   let found = searchDocumentBrowser(in: root),
                   found.isViewLoaded,
                   found.view.window != nil {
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

/// Lightweight fallback container presenting a persisted incoming shared document if `UIDocumentBrowserViewController`
/// is unavailable, persisting edits straight back to disk via `DocumentStore`.
private struct iOSStandaloneSharedDocumentView: View {
    let fileURL: URL
    @State private var document: MarkdownDocument
    let onDismiss: () -> Void
    private let store = DocumentStore()

    init(fileURL: URL, initialText: String, onDismiss: @escaping () -> Void) {
        self.fileURL = fileURL
        self._document = State(initialValue: MarkdownDocument(text: initialText))
        self.onDismiss = onDismiss
    }

    private var fullFilename: String {
        iOSSaveAsHelper.displayFilename(for: fileURL) ?? fileURL.lastPathComponent
    }

    private var titleStem: String {
        let stem = (fullFilename as NSString).deletingPathExtension
        return stem.isEmpty ? fullFilename : stem
    }

    var body: some View {
        NavigationStack {
            iOSDocumentEditorView(document: $document, fileURL: fileURL)
                .navigationTitle(titleStem)
                .navigationBarBackButtonHidden(true)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            try? store.writeText(document.text, to: fileURL)
                            onDismiss()
                        } label: {
                            Image(systemName: "chevron.backward")
                        }
                        .accessibilityIdentifier("BackButton")
                    }
                }
        }
        .onChange(of: document.text) { _, newValue in
            try? store.writeText(newValue, to: fileURL)
        }
        .onDisappear {
            try? store.writeText(document.text, to: fileURL)
        }
    }
}
