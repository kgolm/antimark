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
            let attributed = buildFormattedAttributedString(for: activeSlice)
            return iOSPreparedSharePackage(format: .richText, items: [attributed], stagedSession: nil)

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

    /// Builds rich HTML-backed `NSAttributedString` optimized for Apple Notes, Mail, and Pages
    /// (omits YAML frontmatter and never leaks internal `antimark-asset://` URLs).
    func buildFormattedAttributedString(for markdown: String) -> NSAttributedString {
        let fragment = engine.renderHTMLFragment(
            markdown,
            options: HTMLRenderOptions(mode: .clipboard)
        )
        let htmlDocument = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; font-size: 15px; }
        code, pre { font-family: ui-monospace, Menlo, monospace; }
        table { border-collapse: collapse; }
        th, td { border: 1px solid #ccc; padding: 4px 8px; }
        </style></head><body>\(fragment)</body></html>
        """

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
                presentActivityController(for: package)
            } catch {
                onError(iOSL10n.format("share.failed.format", error.localizedDescription))
            }
        }
    }

    private func presentActivityController(for package: iOSPreparedSharePackage) {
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
        let stagedSession = package.stagedSession
        controller.completionWithItemsHandler = { [weak self] _, completed, _, _ in
            Task { @MainActor in
                self?.handleActivityCompletion(completed: completed, stagedSession: stagedSession)
            }
        }

        // Prevent iPadOS popover crash by anchoring cleanly to the top-right toolbar region.
        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: max(24, presenter.view.bounds.maxX - 48),
                y: presenter.view.safeAreaInsets.top + 24,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = [.up, .right]
        }

        presenter.present(controller, animated: true)
    }

    private static func topmostViewController() -> UIViewController? {
        let activeScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }

        let keyWindow = activeScenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? activeScenes.flatMap(\.windows).first

        var current = keyWindow?.rootViewController
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }
}
