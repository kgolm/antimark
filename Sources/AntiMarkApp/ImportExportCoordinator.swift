import AppKit
import DocumentIO
import Foundation
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let docxDocument = UTType(filenameExtension: "docx")
        ?? UTType(importedAs: "org.openxmlformats.wordprocessingml.document")
    nonisolated static let pagesDocument = UTType(filenameExtension: "pages")
        ?? UTType(importedAs: "com.apple.iwork.pages.sffpages")
}

/// Configurable accessory view embedded inside Export `NSSavePanel` dialogs,
/// offering optional `--reference-doc` selection (for DOCX) and `Copy Attachments folder`
/// when exporting a document with sibling attachments into another directory.
@MainActor
final class ExportAccessoryController: NSObject {
    var selectedReferenceURL: URL?
    var shouldCopyAttachments: Bool {
        copyAttachmentsCheckbox?.state == .on
    }

    let containerView: NSView
    private var valueLabel: NSTextField?
    private var clearButton: NSButton?
    private var copyAttachmentsCheckbox: NSButton?

    init(
        showReferenceDoc: Bool,
        attachmentCount: Int,
        showPDFPreviewSandboxHint: Bool = false,
        initialCopyAttachments: Bool = true,
        initialReferenceURL: URL? = nil,
        staleReferenceFilename: String? = nil
    ) {
        let showAttachments = attachmentCount > 0
        let showStaleNotice = showReferenceDoc && (staleReferenceFilename != nil)
        var height: CGFloat = 40
        if showReferenceDoc && showAttachments {
            height = showStaleNotice ? 104 : 74
        } else if showReferenceDoc && showStaleNotice {
            height = 72
        } else if showAttachments && showPDFPreviewSandboxHint {
            height = 78
        }
        containerView = NSView(frame: NSRect(x: 0, y: 0, width: 510, height: height))

        super.init()

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: containerView.centerYAnchor)
        ])

        if showAttachments {
            let label = attachmentCount == 1
                ? L10n.string("export.copyAttachments.one")
                : L10n.format("export.copyAttachments.many.format", attachmentCount)
            let checkbox = NSButton(checkboxWithTitle: label, target: nil, action: nil)
            checkbox.state = initialCopyAttachments ? .on : .off
            checkbox.controlSize = .small
            stack.addArrangedSubview(checkbox)
            copyAttachmentsCheckbox = checkbox
        }

        if showPDFPreviewSandboxHint {
            let hintLabel = NSTextField(
                wrappingLabelWithString: L10n.string("export.pdfSandboxHint")
            )
            hintLabel.font = .systemFont(ofSize: 11)
            hintLabel.textColor = .secondaryLabelColor
            hintLabel.maximumNumberOfLines = 2
            stack.addArrangedSubview(hintLabel)
        }

        if showReferenceDoc {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8

            let titleLabel = NSTextField(labelWithString: L10n.string("export.referenceDoc.label"))
            titleLabel.font = .systemFont(ofSize: 12, weight: .medium)

            let valLabel = NSTextField(labelWithString: initialReferenceURL?.lastPathComponent ?? L10n.string("export.referenceDoc.none"))
            valLabel.font = .systemFont(ofSize: 12)
            valLabel.textColor = initialReferenceURL != nil ? .labelColor : .secondaryLabelColor
            valLabel.lineBreakMode = .byTruncatingMiddle
            valLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

            let chooseButton = NSButton(title: L10n.string("export.referenceDoc.choose"), target: self, action: #selector(chooseReferenceDoc))
            chooseButton.controlSize = .small
            chooseButton.bezelStyle = .rounded

            let clrButton = NSButton(title: L10n.string("export.referenceDoc.clear"), target: self, action: #selector(clearReferenceDoc))
            clrButton.controlSize = .small
            clrButton.bezelStyle = .rounded
            clrButton.isEnabled = (initialReferenceURL != nil)

            row.addArrangedSubview(titleLabel)
            row.addArrangedSubview(valLabel)
            row.addArrangedSubview(chooseButton)
            row.addArrangedSubview(clrButton)
            stack.addArrangedSubview(row)

            selectedReferenceURL = initialReferenceURL
            valueLabel = valLabel
            clearButton = clrButton

            if let staleReferenceFilename {
                let staleLabel = NSTextField(
                    wrappingLabelWithString: L10n.format("export.referenceDoc.staleNotice.format", staleReferenceFilename)
                )
                staleLabel.font = .systemFont(ofSize: 11)
                staleLabel.textColor = .systemOrange
                staleLabel.maximumNumberOfLines = 2
                stack.addArrangedSubview(staleLabel)
            }
        }
    }

    @objc private func chooseReferenceDoc() {
        let openPanel = NSOpenPanel()
        openPanel.title = L10n.string("export.referenceDoc.selectTitle")
        openPanel.allowedContentTypes = [.docxDocument]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false
        if openPanel.runModal() == .OK, let url = openPanel.url {
            selectedReferenceURL = url
            valueLabel?.stringValue = url.lastPathComponent
            valueLabel?.textColor = .labelColor
            clearButton?.isEnabled = true
        }
    }

    @objc private func clearReferenceDoc() {
        selectedReferenceURL = nil
        valueLabel?.stringValue = L10n.string("export.referenceDoc.none")
        valueLabel?.textColor = .secondaryLabelColor
        clearButton?.isEnabled = false
    }
}

/// Coordinates macOS panels, async background execution, and user feedback for V1.1 Import & Export.
@MainActor
final class ImportExportCoordinator {
    static let shared = ImportExportCoordinator()

    private let pandocExporter = PandocExportAdapter()
    private let pandocImporter = PandocImportAdapter()
    private let pagesExporter = PagesExportAdapter()
    private let pagesImporter = PagesImportAdapter()
    private let pdfImporter = PDFKitImportAdapter()
    private let store = DocumentStore()
    private let preferencesStore = ExportPreferencesStore.shared

    // MARK: - Import (DOCX / Pages / HTML / RTF via Pandoc + Apple Pages, PDF via PDFKit)

    func runImportFlow(
        onProgress: @escaping @MainActor (String?) -> Void = { _ in },
        onError: @escaping @MainActor (String) -> Void = { ImportExportCoordinator.presentErrorAlert(title: L10n.string("import.failed.title"), message: $0) }
    ) {
        let openPanel = NSOpenPanel()
        openPanel.title = L10n.string("import.panel.title")
        openPanel.message = L10n.string("import.panel.message")
        openPanel.allowedContentTypes = [.docxDocument, .pagesDocument, .html, .rtf, .pdf]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false

        guard openPanel.runModal() == .OK, let sourceURL = openPanel.url else { return }
        runImportFlow(forSourceURL: sourceURL, onProgress: onProgress, onError: onError)
    }

    func runImportFlow(
        forSourceURL sourceURL: URL,
        onProgress: @escaping @MainActor (String?) -> Void = { _ in },
        onError: @escaping @MainActor (String) -> Void = { ImportExportCoordinator.presentErrorAlert(title: L10n.string("import.failed.title"), message: $0) },
        onFinished: @escaping @MainActor () -> Void = {}
    ) {
        guard let format = DocumentFormat.fromFileExtension(sourceURL.pathExtension) else {
            onFinished()
            onError(L10n.format("import.unsupported.format", sourceURL.pathExtension))
            return
        }

        let requiresPandoc = (format == .docx || format == .html || format == .rtf || format == .pages)
        if requiresPandoc && !pandocImporter.isAvailable() {
            onFinished()
            Self.presentMissingPandocAlert()
            return
        }
        if format == .pages && pagesImporter.resolvedPagesInstallation() == nil {
            onFinished()
            Self.presentMissingPagesAlert()
            return
        }

        let savePanel = NSSavePanel()
        savePanel.title = L10n.string("import.save.title")
        savePanel.message = requiresPandoc
            ? L10n.string("import.save.message.pandoc")
            : L10n.string("import.save.message.pdf")
        savePanel.allowedContentTypes = [.markdownDocument, .plainText]
        savePanel.canCreateDirectories = true
        savePanel.directoryURL = sourceURL.deletingLastPathComponent()
        savePanel.nameFieldStringValue = "\(sourceURL.deletingPathExtension().lastPathComponent).md"

        NSApp.activate(ignoringOtherApps: true)
        guard savePanel.runModal() == .OK, let destinationMDURL = savePanel.url else {
            onFinished()
            return
        }

        let request = DocumentImportRequest(
            sourceURL: sourceURL,
            destinationMarkdownURL: destinationMDURL,
            extractMediaToAttachments: requiresPandoc
        )

        onProgress(L10n.format("import.progress.format", sourceURL.lastPathComponent))
        Task { @MainActor in
            defer {
                onProgress(nil)
                onFinished()
            }
            do {
                let result: DocumentImportResult
                switch format {
                case .pdf:
                    result = try await self.pdfImporter.importDocumentAsync(request)
                case .pages:
                    result = try await self.pagesImporter.importDocumentAsync(request)
                default:
                    result = try await self.pandocImporter.importDocumentAsync(request)
                }
                try self.store.writeText(result.markdown, to: destinationMDURL)
                NSDocumentController.shared.openDocument(
                    withContentsOf: destinationMDURL,
                    display: true
                ) { _, _, _ in }
            } catch AdapterError.toolUnavailable(let tool) {
                Self.presentMissingToolAlert(tool: tool)
            } catch AdapterError.automationPermissionDenied(let appName) {
                Self.presentAutomationPermissionAlert(appName: appName)
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    // MARK: - Export (Native PDF via WKWebView, DOCX / Pages / Self-Contained HTML / RTF)

    func runExportFlow(
        format: DocumentFormat,
        markdown: String,
        sourceDocumentURL: URL?,
        onProgress: @escaping @MainActor (String?) -> Void,
        onError: @escaping @MainActor (String) -> Void
    ) {
        if format != .pdf && !pandocExporter.isAvailable() {
            Self.presentMissingPandocAlert()
            return
        }
        if format == .pages && pagesExporter.resolvedPagesInstallation() == nil {
            Self.presentMissingPagesAlert()
            return
        }

        let panel = NSSavePanel()
        panel.title = L10n.format("export.panel.title.format", format.displayName)
        panel.canCreateDirectories = true
        let baseName = sourceDocumentURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        panel.nameFieldStringValue = "\(baseName).\(format.fileExtension)"
        if let sourceDir = sourceDocumentURL?.deletingLastPathComponent() {
            panel.directoryURL = sourceDir
        }

        let attachmentCount: Int
        if let sourceDocumentURL {
            attachmentCount = store.inspectBundle(markdownFileURL: sourceDocumentURL).attachmentFiles.count
        } else {
            attachmentCount = 0
        }

        let showReferenceDoc = (format == .docx || format == .pages)
        let showPDFSandboxHint = (format == .pdf && attachmentCount > 0)
        let savedPrefs = preferencesStore.load(for: format)

        var accessoryController: ExportAccessoryController?
        if showReferenceDoc || attachmentCount > 0 {
            let controller = ExportAccessoryController(
                showReferenceDoc: showReferenceDoc,
                attachmentCount: attachmentCount,
                showPDFPreviewSandboxHint: showPDFSandboxHint,
                initialCopyAttachments: savedPrefs.copyAttachments,
                initialReferenceURL: savedPrefs.referenceDocumentURL,
                staleReferenceFilename: savedPrefs.staleReferenceFilename
            )
            panel.accessoryView = controller.containerView
            accessoryController = controller
        }

        switch format {
        case .pdf:
            panel.allowedContentTypes = [.pdf]
        case .docx:
            panel.allowedContentTypes = [.docxDocument]
        case .pages:
            panel.allowedContentTypes = [.pagesDocument]
        case .html:
            panel.allowedContentTypes = [.html]
        case .rtf:
            panel.allowedContentTypes = [.rtf]
        default:
            panel.allowedContentTypes = [.plainText]
        }

        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }
        let referenceDocURL = accessoryController?.selectedReferenceURL
        let copyAttachments = accessoryController?.shouldCopyAttachments ?? false

        preferencesStore.save(
            copyAttachments: attachmentCount > 0 ? copyAttachments : nil,
            referenceDocumentURL: referenceDocURL,
            updateReferenceDocument: showReferenceDoc,
            for: format
        )

        onProgress(L10n.format("export.progress.format", format.displayName))
        Task { @MainActor in
            defer { onProgress(nil) }
            do {
                if format == .pdf {
                    let pdfExporter = NativePDFExporter()
                    try await pdfExporter.exportPDF(
                        markdown: markdown,
                        sourceDocumentURL: sourceDocumentURL,
                        to: destinationURL,
                        copyAttachments: copyAttachments
                    )
                } else if format == .pages {
                    let request = DocumentExportRequest(
                        markdown: markdown,
                        sourceDocumentURL: sourceDocumentURL,
                        destinationURL: destinationURL,
                        format: .pages,
                        referenceDocumentURL: referenceDocURL,
                        embedResources: true,
                        copyAttachments: copyAttachments
                    )
                    try await self.pagesExporter.exportAsync(request)
                } else {
                    let request = DocumentExportRequest(
                        markdown: markdown,
                        sourceDocumentURL: sourceDocumentURL,
                        destinationURL: destinationURL,
                        format: format,
                        referenceDocumentURL: referenceDocURL,
                        embedResources: (format == .html),
                        copyAttachments: copyAttachments
                    )
                    try await self.pandocExporter.exportAsync(request)
                }
            } catch AdapterError.toolUnavailable(let tool) {
                Self.presentMissingToolAlert(tool: tool)
            } catch AdapterError.automationPermissionDenied(let appName) {
                Self.presentAutomationPermissionAlert(appName: appName)
            } catch {
                onError(L10n.format("export.failed.format", error.localizedDescription))
            }
        }
    }

    // MARK: - Agent Context Bundle Export (.xml) with Preview & Token Estimation

    func runAgentContextBundleExportFlow(
        initialDirectoryURL: URL?,
        onProgress: @escaping @MainActor (String?) -> Void = { _ in },
        onStatusFeedback: @escaping @MainActor (String) -> Void = { _ in },
        onError: @escaping @MainActor (String) -> Void = { ImportExportCoordinator.presentErrorAlert(title: L10n.string("bundle.failed.title"), message: $0) }
    ) {
        let openPanel = NSOpenPanel()
        openPanel.title = L10n.string("bundle.open.title")
        openPanel.message = L10n.string("bundle.open.message")
        openPanel.allowsMultipleSelection = true
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = true
        if let initialDirectoryURL {
            openPanel.directoryURL = initialDirectoryURL
        }

        guard openPanel.runModal() == .OK, !openPanel.urls.isEmpty else { return }
        let selectedURLs = openPanel.urls
        let defaultSaveDir = selectedURLs.first?.deletingLastPathComponent() ?? initialDirectoryURL

        onProgress(L10n.string("bundle.progress.analyzing"))
        Task { @MainActor [weak self] in
            defer { onProgress(nil) }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try AgentContextBundleBuilder().buildBundle(from: selectedURLs)
                }.value

                AgentContextPreviewWindowController.shared.present(
                    result: result,
                    onCopyXML: {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(result.xml, forType: .string)
                        let metrics = L10n.compactBundleMetrics(chars: result.stats.totalCharacters, tokens: result.stats.estimatedTokens)
                        onStatusFeedback(L10n.format("status.copiedXMLBundle.format", result.stats.includedFileCount, metrics))
                    },
                    onSaveXML: {
                        guard let self else { return }
                        let savePanel = NSSavePanel()
                        savePanel.title = L10n.string("bundle.save.title")
                        savePanel.allowedContentTypes = [.xml]
                        savePanel.canCreateDirectories = true
                        savePanel.directoryURL = defaultSaveDir
                        savePanel.nameFieldStringValue = "agent-context.xml"

                        guard savePanel.runModal() == .OK, let destinationURL = savePanel.url else { return }
                        do {
                            try self.store.writeText(result.xml, to: destinationURL)
                            let metrics = L10n.compactBundleMetrics(chars: result.stats.totalCharacters, tokens: result.stats.estimatedTokens)
                            onStatusFeedback(L10n.format("status.savedXMLBundle.format", result.stats.includedFileCount, metrics))
                        } catch {
                            onError(L10n.format("bundle.failed.save.format", error.localizedDescription))
                        }
                    }
                )
            } catch {
                onError(L10n.format("bundle.failed.analyze.format", error.localizedDescription))
            }
        }
    }

    // MARK: - User Alerts

    static func presentMissingToolAlert(tool: String) {
        if tool.lowercased().contains("pages") {
            presentMissingPagesAlert()
        } else {
            presentMissingPandocAlert()
        }
    }

    static func presentMissingPandocAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.string("alert.missingPandoc.title")
        alert.informativeText = L10n.format("alert.missingPandoc.message.format", PandocLocator.installCommand)
        alert.addButton(withTitle: L10n.string("alert.missingPandoc.copyButton"))
        alert.addButton(withTitle: L10n.string("common.ok"))

        if alert.runModal() == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(PandocLocator.installCommand, forType: .string)
        }
    }

    static func presentMissingPagesAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.string("alert.missingPages.title")
        alert.informativeText = L10n.string("alert.missingPages.message")
        alert.addButton(withTitle: L10n.string("common.ok"))
        alert.runModal()
    }

    static func presentAutomationPermissionAlert(appName: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string("alert.automation.title")
        alert.informativeText = L10n.format("alert.automation.message.format", appName, appName)
        alert.addButton(withTitle: L10n.string("alert.automation.openSettings"))
        alert.addButton(withTitle: L10n.string("common.ok"))

        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    static func presentErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.string("common.ok"))
        alert.runModal()
    }
}
