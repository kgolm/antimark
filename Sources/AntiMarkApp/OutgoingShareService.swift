import AppKit
import CoreMarkdown
import DocumentIO
import Foundation
import UniformTypeIdentifiers

/// Exported artifact formats supporting direct *Open in Default App* and *Save to iCloud Drive…* actions
/// alongside the native `NSSharingServicePicker`.
enum ExportedArtifactFormat: String, CaseIterable, Identifiable, Sendable {
    case pdf
    case docx
    case pages
    case agentXML

    var id: String { rawValue }

    var shareFormat: OutgoingShareFormat {
        switch self {
        case .pdf: return .pdf
        case .docx: return .docx
        case .pages: return .pages
        case .agentXML: return .agentXML
        }
    }

    var fileExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .docx: return "docx"
        case .pages: return "pages"
        case .agentXML: return "xml"
        }
    }

    var utType: UTType {
        switch self {
        case .pdf: return .pdf
        case .docx: return .docxDocument
        case .pages: return .pagesDocument
        case .agentXML: return .xml
        }
    }

    var localizedTitle: String {
        switch self {
        case .pdf: return L10n.string("menu.file.share.artifact.pdf")
        case .docx: return L10n.string("menu.file.share.artifact.docx")
        case .pages: return L10n.string("menu.file.share.artifact.pages")
        case .agentXML: return L10n.string("menu.file.share.artifact.agentXML")
        }
    }

    var localizedSaveTitle: String {
        switch self {
        case .pdf: return L10n.string("menu.file.share.pdf")
        case .docx: return L10n.string("menu.file.share.docx")
        case .pages: return L10n.string("menu.file.share.pages")
        case .agentXML: return L10n.string("menu.file.share.agentXML")
        }
    }

    var systemImage: String { shareFormat.systemImage }

    func suggestedFilename(for markdown: String, sourceDocumentURL: URL?) -> String {
        let stem = SharePayloadNormalizer.suggestedFilenameStem(
            for: markdown,
            sourceURL: sourceDocumentURL,
            fallback: "Untitled"
        )
        if self == .agentXML {
            return "\(stem)-context.xml"
        }
        return "\(stem).\(fileExtension)"
    }
}

/// Errors specific to opening an exported artifact in its default macOS app.
enum OutgoingArtifactActionError: Error, LocalizedError, Equatable {
    case noDefaultApplication(fileExtension: String)
    case openFailed(appName: String?, underlyingDescription: String)

    var errorDescription: String? {
        switch self {
        case .noDefaultApplication(let ext):
            return L10n.format("share.openDefaultApp.noApp.format", ".\(ext)")
        case .openFailed(let appName, let detail):
            if let appName, !appName.isEmpty {
                return L10n.format("share.openDefaultApp.failedApp.format", appName, detail)
            }
            return L10n.format("share.openDefaultApp.failed.format", detail)
        }
    }
}

/// Result returned after opening a staged artifact in its default macOS application.
struct OpenedArtifactResult: Equatable, Sendable {
    let stagedSession: OutgoingShareStagingStore.StagedSession
    let defaultApplicationURL: URL
    let defaultApplicationName: String
}

/// Configuration for the *Save to iCloud Drive…* `NSSavePanel` (with automatic local fallback).
struct ICloudSavePanelConfiguration: Equatable, Sendable {
    let initialDirectoryURL: URL
    let isUsingICloudDrive: Bool
    let suggestedFilename: String
    let title: String
    let message: String
}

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

    /// Tracks each active `NSSharingServicePicker` independently by identity so overlapping shares
    /// never overwrite or leak another picker's staged session.
    private var activePickerSessions: [ObjectIdentifier: (picker: NSSharingServicePicker, session: OutgoingShareStagingStore.StagedSession?)] = [:]

    var activePickerCountForTesting: Int { activePickerSessions.count }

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
        registerPicker(picker, stagedSession: package.stagedSession)
        picker.show(relativeTo: anchorRect, of: targetView, preferredEdge: .minY)
    }

    func registerPicker(
        _ picker: NSSharingServicePicker,
        stagedSession: OutgoingShareStagingStore.StagedSession?
    ) {
        picker.delegate = self
        activePickerSessions[ObjectIdentifier(picker)] = (picker: picker, session: stagedSession)
    }

    // MARK: - NSSharingServicePickerDelegate

    nonisolated func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        didChoose service: NSSharingService?
    ) {
        let didCancel = (service == nil)
        let pickerKey = ObjectIdentifier(sharingServicePicker)
        MainActor.assumeIsolated {
            let entry = activePickerSessions.removeValue(forKey: pickerKey)
            handlePickerCompletion(didCancel: didCancel, stagedSession: entry?.session)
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

    // MARK: - Open Exported Artifact in Default App

    /// Generates an exported artifact into `OutgoingShareStagingStore`, verifies a default handler app
    /// exists, and opens it via `NSWorkspace.shared.open(_:configuration:)`.
    /// The staged file is intentionally preserved on disk after opening so the target application
    /// can read and keep the file open safely until the age-based staging cleanup runs.
    func openArtifactInDefaultApp(
        format: ExportedArtifactFormat,
        markdown: String,
        sourceDocumentURL: URL? = nil,
        defaultAppResolver: @MainActor (URL) -> URL? = { NSWorkspace.shared.urlForApplication(toOpen: $0) },
        workspaceOpener: @MainActor (URL) async throws -> Void = { fileURL in
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            _ = try await NSWorkspace.shared.open(fileURL, configuration: config)
        }
    ) async throws -> OpenedArtifactResult {
        let package = try await prepareSharePackage(
            format: format.shareFormat,
            markdown: markdown,
            selectionMarkdown: nil,
            sourceDocumentURL: sourceDocumentURL
        )
        guard let session = package.stagedSession else {
            throw OutgoingArtifactActionError.openFailed(appName: nil, underlyingDescription: "Missing staged artifact.")
        }

        guard let appURL = defaultAppResolver(session.fileURL) else {
            stagingStore.cancelSession(session)
            throw OutgoingArtifactActionError.noDefaultApplication(fileExtension: format.fileExtension)
        }

        let appName = appURL.deletingPathExtension().lastPathComponent
        do {
            try await workspaceOpener(session.fileURL)
            // Keep `session` alive on disk so the launched app can read/keep the document open;
            // expired sessions are cleaned up by `OutgoingShareStagingStore.purgeStaleSessions()`.
            return OpenedArtifactResult(
                stagedSession: session,
                defaultApplicationURL: appURL,
                defaultApplicationName: appName
            )
        } catch {
            stagingStore.cancelSession(session)
            throw OutgoingArtifactActionError.openFailed(
                appName: appName,
                underlyingDescription: error.localizedDescription
            )
        }
    }

    /// UI workflow for *Open in Default App* with prerequisite tool checks, status progress, and localized feedback.
    func runOpenInDefaultAppFlow(
        format: ExportedArtifactFormat,
        markdown: String,
        sourceDocumentURL: URL?,
        onProgress: @escaping @MainActor (String?) -> Void,
        onStatusFeedback: @escaping @MainActor (String) -> Void,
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

        onProgress(L10n.format("share.openDefaultApp.progress.format", format.localizedTitle))
        Task { @MainActor in
            defer { onProgress(nil) }
            do {
                let result = try await openArtifactInDefaultApp(
                    format: format,
                    markdown: markdown,
                    sourceDocumentURL: sourceDocumentURL
                )
                onStatusFeedback(L10n.format("status.openedInApp.format", result.defaultApplicationName))
            } catch AdapterError.toolUnavailable(let tool) {
                ImportExportCoordinator.presentMissingToolAlert(tool: tool)
            } catch AdapterError.automationPermissionDenied(let appName) {
                ImportExportCoordinator.presentAutomationPermissionAlert(appName: appName)
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    // MARK: - Save Exported Artifact to iCloud Drive (with Local Fallback)

    /// Computes initial directory, filename, title, and fallback messaging for the iCloud Drive save panel.
    func resolveICloudSaveConfiguration(
        format: ExportedArtifactFormat,
        markdown: String,
        sourceDocumentURL: URL?,
        iCloudDriveURL: URL? = nil
    ) -> ICloudSavePanelConfiguration {
        let resolution = ICloudDriveLocator.resolveDirectory(
            iCloudDriveURL: iCloudDriveURL,
            fallbackDirectoryURL: sourceDocumentURL?.deletingLastPathComponent()
        )
        let filename = format.suggestedFilename(for: markdown, sourceDocumentURL: sourceDocumentURL)
        switch resolution {
        case .available(let dir):
            return ICloudSavePanelConfiguration(
                initialDirectoryURL: dir,
                isUsingICloudDrive: true,
                suggestedFilename: filename,
                title: L10n.format("share.iCloud.saveTitle.format", format.localizedTitle),
                message: L10n.string("share.iCloud.saveMessage")
            )
        case .unavailable(let fallbackDir):
            return ICloudSavePanelConfiguration(
                initialDirectoryURL: fallbackDir,
                isUsingICloudDrive: false,
                suggestedFilename: filename,
                title: L10n.format("share.iCloud.fallbackTitle.format", format.localizedTitle),
                message: L10n.string("share.iCloud.fallbackMessage")
            )
        }
    }

    /// Generates an exported artifact in staging first (avoiding iCloud coordination locks during
    /// Pandoc/Pages/WKWebView generation), copies it cleanly to `destinationURL`, and removes the
    /// temporary staging session only after the copy completes.
    func saveArtifactToDestination(
        format: ExportedArtifactFormat,
        markdown: String,
        sourceDocumentURL: URL? = nil,
        destinationURL: URL
    ) async throws -> URL {
        let package = try await prepareSharePackage(
            format: format.shareFormat,
            markdown: markdown,
            selectionMarkdown: nil,
            sourceDocumentURL: sourceDocumentURL
        )
        guard let session = package.stagedSession else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer {
            stagingStore.cancelSession(session)
        }

        let destDir = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        // Stage inside the destination directory first, then replace atomically via `replaceItemAt`
        // (or `moveItem` for brand-new files) so an I/O failure never destroys an existing destination file.
        let tempDestURL = destDir.appendingPathComponent(
            ".\(destinationURL.lastPathComponent).antimark-tmp-\(UUID().uuidString)",
            isDirectory: false
        )
        do {
            try FileManager.default.copyItem(at: session.fileURL, to: tempDestURL)
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                _ = try FileManager.default.replaceItemAt(
                    destinationURL,
                    withItemAt: tempDestURL,
                    backupItemName: nil,
                    options: [.usingNewMetadataOnly]
                )
            } else {
                try FileManager.default.moveItem(at: tempDestURL, to: destinationURL)
            }
            return destinationURL
        } catch {
            try? FileManager.default.removeItem(at: tempDestURL)
            throw error
        }
    }

    /// UI workflow for *Save to iCloud Drive…* (with automatic local fallback when iCloud Drive is unavailable).
    func runSaveToICloudDriveFlow(
        format: ExportedArtifactFormat,
        markdown: String,
        sourceDocumentURL: URL?,
        onProgress: @escaping @MainActor (String?) -> Void,
        onStatusFeedback: @escaping @MainActor (String) -> Void,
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

        let config = resolveICloudSaveConfiguration(
            format: format,
            markdown: markdown,
            sourceDocumentURL: sourceDocumentURL
        )

        let panel = NSSavePanel()
        panel.title = config.title
        panel.message = config.message
        panel.allowedContentTypes = [format.utType]
        panel.canCreateDirectories = true
        panel.directoryURL = config.initialDirectoryURL
        panel.nameFieldStringValue = config.suggestedFilename

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        onProgress(L10n.format("share.iCloud.progress.format", format.localizedTitle))
        Task { @MainActor in
            defer { onProgress(nil) }
            do {
                let savedURL = try await saveArtifactToDestination(
                    format: format,
                    markdown: markdown,
                    sourceDocumentURL: sourceDocumentURL,
                    destinationURL: destinationURL
                )
                let feedbackKey = config.isUsingICloudDrive
                    ? "status.savedToICloud.format"
                    : "status.savedLocally.format"
                onStatusFeedback(L10n.format(feedbackKey, savedURL.lastPathComponent))
            } catch AdapterError.toolUnavailable(let tool) {
                ImportExportCoordinator.presentMissingToolAlert(tool: tool)
            } catch AdapterError.automationPermissionDenied(let appName) {
                ImportExportCoordinator.presentAutomationPermissionAlert(appName: appName)
            } catch {
                onError(L10n.format("share.iCloud.failed.format", error.localizedDescription))
            }
        }
    }
}
