import AppKit
import CoreMarkdown
import DocumentIO
import Foundation

/// Supported outgoing formats offered in *File → Share* (*Ablage → Teilen*) and the toolbar Share menu.
enum OutgoingShareFormat: String, CaseIterable, Identifiable, Sendable {
    case markdownText
    case markdownFile
    case richText
    case pdf
    case docx
    case pages
    case agentXML

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .markdownText: return L10n.string("menu.file.share.markdownText")
        case .markdownFile: return L10n.string("menu.file.share.markdownFile")
        case .richText: return L10n.string("menu.file.share.richText")
        case .pdf: return L10n.string("menu.file.share.pdf")
        case .docx: return L10n.string("menu.file.share.docx")
        case .pages: return L10n.string("menu.file.share.pages")
        case .agentXML: return L10n.string("menu.file.share.agentXML")
        }
    }

    var systemImage: String {
        switch self {
        case .markdownText: return "text.alignleft"
        case .markdownFile: return "doc.text"
        case .richText: return "richtext.page"
        case .pdf: return "doc.richtext"
        case .docx: return "doc.badge.gearshape"
        case .pages: return "doc.plaintext"
        case .agentXML: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

/// Prepared payload ready to hand off to `NSSharingServicePicker`.
struct PreparedSharePackage {
    let format: OutgoingShareFormat
    let items: [Any]
    let stagedSession: OutgoingShareStagingStore.StagedSession?
}

/// Generates outgoing share artifacts (raw Markdown, `.md`, Rich Text / HTML `NSAttributedString`,
/// `.pdf`, `.docx`, `.pages`, `.xml`) and presents the native macOS `NSSharingServicePicker`.
///
/// Staged temporary files are deliberately preserved after a sharing service is chosen so
/// asynchronous macOS receivers (Mail, AirDrop, Apple Notes, Messages) never hit missing files.
@MainActor
final class OutgoingShareService: NSObject, NSSharingServicePickerDelegate {
    static let shared = OutgoingShareService()

    private let engine = MarkdownEngine()
    private let documentStore = DocumentStore()
    private let bundleBuilder = AgentContextBundleBuilder()
    private let stagingStore: OutgoingShareStagingStore
    private let pandocExporter: PandocExportAdapter
    private let pagesExporter: PagesExportAdapter
    private let preferencesStore: ExportPreferencesStore

    private var activePicker: NSSharingServicePicker?
    private var activeStagedSession: OutgoingShareStagingStore.StagedSession?

    init(
        stagingStore: OutgoingShareStagingStore = OutgoingShareStagingStore(),
        pandocExporter: PandocExportAdapter = PandocExportAdapter(),
        pagesExporter: PagesExportAdapter = PagesExportAdapter(),
        preferencesStore: ExportPreferencesStore = .shared
    ) {
        self.stagingStore = stagingStore
        self.pandocExporter = pandocExporter
        self.pagesExporter = pagesExporter
        self.preferencesStore = preferencesStore
        super.init()
    }

    /// Generates the exact items to pass to `NSSharingServicePicker` for `format`.
    func prepareSharePackage(
        format: OutgoingShareFormat,
        markdown: String,
        selectionMarkdown: String? = nil,
        sourceDocumentURL: URL? = nil
    ) async throws -> PreparedSharePackage {
        let stem = SharePayloadNormalizer.suggestedFilenameStem(
            for: markdown,
            sourceURL: sourceDocumentURL,
            fallback: "Untitled"
        )
        let activeSlice = (selectionMarkdown?.isEmpty == false) ? (selectionMarkdown ?? markdown) : markdown

        switch format {
        case .markdownText:
            return PreparedSharePackage(format: .markdownText, items: [activeSlice], stagedSession: nil)

        case .markdownFile:
            if let sourceDocumentURL,
               let diskData = try? Data(contentsOf: sourceDocumentURL),
               diskData == Data(markdown.utf8) {
                return PreparedSharePackage(format: .markdownFile, items: [sourceDocumentURL], stagedSession: nil)
            }
            let session = try stagingStore.createSession(filename: "\(stem).md")
            do {
                try documentStore.writeText(markdown, to: session.fileURL)
                return PreparedSharePackage(format: .markdownFile, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }

        case .richText:
            let attributed = buildFormattedAttributedString(for: activeSlice)
            return PreparedSharePackage(format: .richText, items: [attributed], stagedSession: nil)

        case .pdf:
            let session = try stagingStore.createSession(filename: "\(stem).pdf")
            do {
                let exporter = NativePDFExporter()
                try await exporter.exportPDF(
                    markdown: markdown,
                    sourceDocumentURL: sourceDocumentURL,
                    to: session.fileURL,
                    copyAttachments: false
                )
                return PreparedSharePackage(format: .pdf, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }

        case .docx:
            guard pandocExporter.isAvailable() else {
                throw AdapterError.toolUnavailable("pandoc")
            }
            let savedPrefs = preferencesStore.load(for: .docx)
            let session = try stagingStore.createSession(filename: "\(stem).docx")
            do {
                let request = DocumentExportRequest(
                    markdown: markdown,
                    sourceDocumentURL: sourceDocumentURL,
                    destinationURL: session.fileURL,
                    format: .docx,
                    referenceDocumentURL: savedPrefs.referenceDocumentURL,
                    embedResources: true,
                    copyAttachments: false
                )
                try await pandocExporter.exportAsync(request)
                return PreparedSharePackage(format: .docx, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }

        case .pages:
            guard pandocExporter.isAvailable() else {
                throw AdapterError.toolUnavailable("pandoc")
            }
            guard pagesExporter.resolvedPagesInstallation() != nil else {
                throw AdapterError.toolUnavailable("Apple Pages")
            }
            let savedPrefs = preferencesStore.load(for: .pages)
            let session = try stagingStore.createSession(filename: "\(stem).pages")
            do {
                let request = DocumentExportRequest(
                    markdown: markdown,
                    sourceDocumentURL: sourceDocumentURL,
                    destinationURL: session.fileURL,
                    format: .pages,
                    referenceDocumentURL: savedPrefs.referenceDocumentURL,
                    embedResources: true,
                    copyAttachments: false
                )
                try await pagesExporter.exportAsync(request)
                return PreparedSharePackage(format: .pages, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }

        case .agentXML:
            let result = bundleBuilder.buildSingleDocumentBundle(content: markdown, sourceURL: sourceDocumentURL)
            let session = try stagingStore.createSession(filename: "\(stem)-context.xml")
            do {
                try documentStore.writeText(result.xml, to: session.fileURL)
                return PreparedSharePackage(format: .agentXML, items: [session.fileURL], stagedSession: session)
            } catch {
                stagingStore.cancelSession(session)
                throw error
            }
        }
    }

    /// Runs the full outgoing Share Sheet flow (prerequisite checks, async artifact generation,
    /// status progress indicator, and native `NSSharingServicePicker` presentation).
    func runShareFlow(
        format: OutgoingShareFormat,
        markdown: String,
        selectionMarkdown: String?,
        sourceDocumentURL: URL?,
        anchorView: NSView? = nil,
        onProgress: @escaping @MainActor (String?) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) {
        if (format == .docx || format == .pages) && !pandocExporter.isAvailable() {
            ImportExportCoordinator.presentMissingPandocAlert()
            return
        }
        if format == .pages && pagesExporter.resolvedPagesInstallation() == nil {
            ImportExportCoordinator.presentMissingPagesAlert()
            return
        }

        let needsAsyncNotice = (format == .pdf || format == .docx || format == .pages)
        if needsAsyncNotice {
            onProgress(L10n.format("share.outgoing.progress.format", format.localizedTitle))
        }

        Task { @MainActor in
            defer {
                if needsAsyncNotice {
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
                presentPicker(for: package, anchorView: anchorView)
            } catch AdapterError.toolUnavailable(let tool) {
                ImportExportCoordinator.presentMissingToolAlert(tool: tool)
            } catch AdapterError.automationPermissionDenied(let appName) {
                ImportExportCoordinator.presentAutomationPermissionAlert(appName: appName)
            } catch {
                onError(L10n.format("share.outgoing.failed.format", error.localizedDescription))
            }
        }
    }

    /// Builds rich HTML-backed `NSAttributedString` optimized for Apple Notes, Mail, and TextEdit
    /// (omits YAML frontmatter and never leaks internal `antimark-asset://` URLs).
    func buildFormattedAttributedString(for markdown: String) -> NSAttributedString {
        let fragment = engine.renderHTMLFragment(
            markdown,
            options: HTMLRenderOptions(mode: .clipboard)
        )
        let htmlDocument = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; font-size: 14px; }
        code, pre { font-family: "SF Mono", Menlo, monospace; }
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

    private func presentPicker(for package: PreparedSharePackage, anchorView: NSView?) {
        guard let targetView = anchorView ?? NSApp.keyWindow?.contentView ?? NSApp.mainWindow?.contentView else {
            if let session = package.stagedSession {
                stagingStore.cancelSession(session)
            }
            return
        }

        let anchorRect: NSRect
        if let anchorView {
            anchorRect = anchorView.bounds
        } else if let window = targetView.window {
            let screenPoint = NSEvent.mouseLocation
            let windowPoint = window.convertPoint(fromScreen: screenPoint)
            let viewPoint = targetView.convert(windowPoint, from: nil)
            let clampedX = min(max(viewPoint.x, 24), max(24, targetView.bounds.width - 24))
            let clampedY = min(max(viewPoint.y, 24), max(24, targetView.bounds.height - 24))
            anchorRect = NSRect(x: clampedX, y: clampedY, width: 1, height: 1)
        } else {
            anchorRect = NSRect(x: targetView.bounds.midX, y: targetView.bounds.maxY - 24, width: 1, height: 1)
        }

        let picker = NSSharingServicePicker(items: package.items)
        picker.delegate = self
        activePicker = picker
        activeStagedSession = package.stagedSession
        picker.show(relativeTo: anchorRect, of: targetView, preferredEdge: .minY)
    }

    // MARK: - NSSharingServicePickerDelegate

    nonisolated func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        didChoose service: NSSharingService?
    ) {
        let didCancel = (service == nil)
        MainActor.assumeIsolated {
            handlePickerCompletion(didCancel: didCancel, stagedSession: activeStagedSession)
            activePicker = nil
            activeStagedSession = nil
        }
    }

    /// Cleanly separates picker cancellation (immediate temp cleanup) from chosen share handoff
    /// (keeps staged file alive so asynchronous receivers like Mail/AirDrop/Notes can read it).
    func handlePickerCompletion(
        chosenService: NSSharingService?,
        stagedSession: OutgoingShareStagingStore.StagedSession?
    ) {
        handlePickerCompletion(didCancel: chosenService == nil, stagedSession: stagedSession)
    }

    func handlePickerCompletion(
        didCancel: Bool,
        stagedSession: OutgoingShareStagingStore.StagedSession?
    ) {
        if didCancel, let session = stagedSession {
            stagingStore.cancelSession(session)
        }
    }
}
