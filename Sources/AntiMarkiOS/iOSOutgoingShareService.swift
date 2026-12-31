import CoreMarkdown
import DocumentIO
import Foundation
import UIKit

/// Outgoing share formats supported natively on iPadOS and iOS (without macOS CLI tools).
enum iOSOutgoingShareFormat: String, CaseIterable, Identifiable, Sendable {
    case markdownText
    case markdownFile
    case richText
    case pdf
    case agentXML

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .markdownText: return iOSL10n.string("share.markdownText")
        case .markdownFile: return iOSL10n.string("share.markdownFile")
        case .richText: return iOSL10n.string("share.richText")
        case .pdf: return iOSL10n.string("share.pdf")
        case .agentXML: return iOSL10n.string("share.agentXML")
        }
    }

    var systemImage: String {
        switch self {
        case .markdownText: return "text.alignleft"
        case .markdownFile: return "doc.text"
        case .richText: return "textformat.alt"
        case .pdf: return "doc.richtext"
        case .agentXML: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

/// Prepared payload handed to `UIActivityViewController`.
struct iOSPreparedSharePackage {
    let format: iOSOutgoingShareFormat
    let items: [Any]
    let stagedSession: OutgoingShareStagingStore.StagedSession?
}

/// Generates outgoing iPadOS/iOS share artifacts (raw Markdown, `.md`, Rich Text/HTML `NSAttributedString`,
/// native `.pdf` via `WKWebView.pdf(configuration:)`, and `.xml` AI agent context bundles) and presents
/// `UIActivityViewController` with proper iPad popover anchoring and safe staged-file retention.
@MainActor
final class iOSOutgoingShareService {
    static let shared = iOSOutgoingShareService()

    private let engine = MarkdownEngine()
    private let documentStore = DocumentStore()
    private let bundleBuilder = AgentContextBundleBuilder()
    private let stagingStore: OutgoingShareStagingStore

    init(stagingStore: OutgoingShareStagingStore = OutgoingShareStagingStore()) {
        self.stagingStore = stagingStore
    }

    /// Generates the exact items for `UIActivityViewController` in the requested format.
    func prepareSharePackage(
        format: iOSOutgoingShareFormat,
        markdown: String,
        selectionMarkdown: String? = nil,
        sourceDocumentURL: URL? = nil
    ) async throws -> iOSPreparedSharePackage {
        let stem = SharePayloadNormalizer.suggestedFilenameStem(
            for: markdown,
            sourceURL: sourceDocumentURL,
            fallback: "Untitled"
        )
        let activeSlice = (selectionMarkdown?.isEmpty == false) ? (selectionMarkdown ?? markdown) : markdown

        switch format {
        case .markdownText:
            return iOSPreparedSharePackage(format: .markdownText, items: [activeSlice], stagedSession: nil)

        case .markdownFile:
            let session = try stagingStore.createSession(filename: "\(stem).md")
            do {
                try documentStore.writeText(markdown, to: session.fileURL)
                return iOSPreparedSharePackage(format: .markdownFile, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }

        case .richText:
            let html = buildStandaloneHTMLDocument(for: activeSlice, title: stem)
            let session = try stagingStore.createSession(filename: "\(stem).html")
            do {
                try documentStore.writeText(html, to: session.fileURL)
                return iOSPreparedSharePackage(format: .richText, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }

        case .pdf:
            let session = try stagingStore.createSession(filename: "\(stem).pdf")
            do {
                let exporter = iOSNativePDFExporter()
                try await exporter.exportPDF(
                    markdown: markdown,
                    sourceDocumentURL: sourceDocumentURL,
                    to: session.fileURL
                )
                return iOSPreparedSharePackage(format: .pdf, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }

        case .agentXML:
            let result = bundleBuilder.buildSingleDocumentBundle(content: markdown, sourceURL: sourceDocumentURL)
            let session = try stagingStore.createSession(filename: "\(stem)-context.xml")
            do {
                try documentStore.writeText(result.xml, to: session.fileURL)
                return iOSPreparedSharePackage(format: .agentXML, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }
        }
    }

    /// Builds a valid, self-contained UTF-8 HTML5 document for outgoing `UTType.html` sharing
    /// (Mail, Files, Safari, AirDrop, Pages). Omits YAML frontmatter and never leaks internal
    /// `antimark-asset://` or local `file:///` sandbox links.
    func buildStandaloneHTMLDocument(for markdown: String, title: String) -> String {
        let options = HTMLRenderOptions(
            mode: .clipboard,
            assetURLResolver: { rawDestination in
                let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
                if AssetResolver.isExternalDestination(trimmed) || trimmed.hasPrefix("#") {
                    return trimmed
                }
                return ""
            },
            linkURLResolver: { rawDestination in
                let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
                if AssetResolver.isExternalDestination(trimmed) || trimmed.hasPrefix("#") {
                    return trimmed
                }
                return ""
            }
        )
        let fragment = engine.renderHTMLFragment(markdown, options: options)
        let escapedTitle = Self.escapeHTML(title)
        let lang = Locale.preferredLanguages.first?.lowercased().hasPrefix("de") == true ? "de" : "en"

        return """
        <!DOCTYPE html>
        <html lang="\(lang)">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escapedTitle)</title>
        <style>
        :root { color-scheme: light dark; }
        body { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; font-size: 16px; line-height: 1.55; max-width: 760px; margin: 24px auto; padding: 0 20px; }
        h1, h2, h3, h4 { line-height: 1.25; }
        code, pre { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
        pre { padding: 12px 14px; border-radius: 8px; overflow-x: auto; background: rgba(128, 128, 128, 0.12); }
        code { padding: 2px 5px; border-radius: 4px; background: rgba(128, 128, 128, 0.12); }
        pre code { padding: 0; background: transparent; }
        blockquote { margin: 12px 0; padding-left: 14px; border-left: 3px solid rgba(128, 128, 128, 0.45); opacity: 0.85; }
        table { border-collapse: collapse; width: 100%; margin: 12px 0; }
        th, td { border: 1px solid rgba(128, 128, 128, 0.35); padding: 6px 10px; text-align: left; }
        </style>
        </head>
        <body>
        \(fragment)
        </body>
        </html>
        """
    }

    /// Builds rich HTML-backed `NSAttributedString` optimized for clipboard / pasteboard handoff.
    func buildFormattedAttributedString(for markdown: String) -> NSAttributedString {
        let htmlDocument = buildStandaloneHTMLDocument(for: markdown, title: "AntiMark")
        if let htmlData = htmlDocument.data(using: .utf8),
           let attributed = try? NSAttributedString(
               data: htmlData,
               options: [
                   .documentType: NSAttributedString.DocumentType.html,
                   .characterEncoding: String.Encoding.utf8.rawValue
               ],
               documentAttributes: nil
           ) {
            return attributed
        }
        return NSAttributedString(string: markdown)
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Cleans up staged files immediately when the user cancels the activity sheet, while preserving
    /// staged files on completed shares so asynchronous iOS/iPadOS receivers (Mail, AirDrop, Notes)
    /// can read them safely until age-based cleanup runs.
    func handleActivityCompletion(
        completed: Bool,
        stagedSession: OutgoingShareStagingStore.StagedSession?
    ) {
        if !completed, let session = stagedSession {
            stagingStore.cancelSession(session)
        }
    }

    /// Runs the complete outgoing Share Sheet flow and presents `UIActivityViewController` on the active scene.
    func runShareFlow(
        format: iOSOutgoingShareFormat,
        markdown: String,
        selectionMarkdown: String?,
        sourceDocumentURL: URL?,
        onProgress: @escaping @MainActor (String?) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) {
        let needsProgress = (format == .pdf)
        if needsProgress {
            onProgress(iOSL10n.format("share.progress.format", format.localizedTitle))
        }

        Task { @MainActor in
            defer {
                if needsProgress {
                    onProgress(nil)
                }
            }
            do {
                let package = try await prepareSharePackage(
                    format: format,
                    markdown: markdown,
                    selectionMarkdown: selectionMarkdown,
                    sourceDocumentURL: sourceDocumentURL
                )
                await presentActivityController(for: package)
            } catch {
                onError(iOSL10n.format("share.failed.format", error.localizedDescription))
            }
        }
    }

    private func presentActivityController(for package: iOSPreparedSharePackage) async {
        // Wait briefly if a SwiftUI toolbar Menu popover is mid-dismissal so UIActivityViewController
        // (and downstream sheets such as Mail's MFMailComposeViewController) present from a clean,
        // non-dismissing presenter with intact system navigation bar & Cancel controls.
        for _ in 0..<8 {
            if let root = Self.activeKeyWindow()?.rootViewController,
               Self.hasDismissingViewController(from: root) {
                try? await Task.sleep(for: .milliseconds(40))
            } else {
                break
            }
        }

        guard let presenter = Self.topmostViewController() else {
            if let session = package.stagedSession {
                stagingStore.cancelSession(session)
            }
            return
        }

        let controller = UIActivityViewController(
            activityItems: package.items,
            applicationActivities: nil
        )
        if UIDevice.current.userInterfaceIdiom == .pad {
            controller.modalPresentationStyle = .popover
        }

        let stagedSession = package.stagedSession
        controller.completionWithItemsHandler = { [weak self] _, completed, _, _ in
            Task { @MainActor in
                self?.handleActivityCompletion(completed: completed, stagedSession: stagedSession)
            }
        }

        // Prevent iPadOS popover crash and keep downstream Mail/Files sheets cleanly presented.
        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: max(24, presenter.view.bounds.maxX - 44),
                y: presenter.view.safeAreaInsets.top + 8,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = [.up]
        }

        presenter.present(controller, animated: true)
    }

    private static func activeKeyWindow() -> UIWindow? {
        let activeScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }

        return activeScenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? activeScenes.flatMap(\.windows).first
    }

    private static func hasDismissingViewController(from root: UIViewController) -> Bool {
        var current: UIViewController? = root
        while let vc = current {
            if vc.isBeingDismissed { return true }
            current = vc.presentedViewController
        }
        return false
    }

    private static func topmostViewController() -> UIViewController? {
        var current = activeKeyWindow()?.rootViewController
        while let presented = current?.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }
}
