import AppKit
import DocumentIO
import Foundation
import UniformTypeIdentifiers

extension UTType {
    nonisolated static let docxDocument = UTType(filenameExtension: "docx")
        ?? UTType(importedAs: "org.openxmlformats.wordprocessingml.document")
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

    init(showReferenceDoc: Bool, attachmentCount: Int) {
        let showAttachments = attachmentCount > 0
        let height: CGFloat = (showReferenceDoc && showAttachments) ? 74 : 40
        containerView = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: height))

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
                ? "Copy Attachments folder (1 item) when saving to another folder"
                : "Copy Attachments folder (\(attachmentCount) items) when saving to another folder"
            let checkbox = NSButton(checkboxWithTitle: label, target: nil, action: nil)
            checkbox.state = .on
            checkbox.controlSize = .small
            stack.addArrangedSubview(checkbox)
            copyAttachmentsCheckbox = checkbox
        }

        if showReferenceDoc {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8

            let titleLabel = NSTextField(labelWithString: "Reference DOCX:")
            titleLabel.font = .systemFont(ofSize: 12, weight: .medium)

            let valLabel = NSTextField(labelWithString: "None (Pandoc default)")
            valLabel.font = .systemFont(ofSize: 12)
            valLabel.textColor = .secondaryLabelColor
            valLabel.lineBreakMode = .byTruncatingMiddle
            valLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

            let chooseButton = NSButton(title: "Choose…", target: self, action: #selector(chooseReferenceDoc))
            chooseButton.controlSize = .small
            chooseButton.bezelStyle = .rounded

            let clrButton = NSButton(title: "Clear", target: self, action: #selector(clearReferenceDoc))
            clrButton.controlSize = .small
            clrButton.bezelStyle = .rounded
            clrButton.isEnabled = false

            row.addArrangedSubview(titleLabel)
            row.addArrangedSubview(valLabel)
            row.addArrangedSubview(chooseButton)
            row.addArrangedSubview(clrButton)
            stack.addArrangedSubview(row)

            valueLabel = valLabel
            clearButton = clrButton
        }
    }

    @objc private func chooseReferenceDoc() {
        let openPanel = NSOpenPanel()
        openPanel.title = "Select Reference DOCX Template"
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
        valueLabel?.stringValue = "None (Pandoc default)"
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
    private let pdfImporter = PDFKitImportAdapter()
    private let store = DocumentStore()

    // MARK: - Import (DOCX / HTML / RTF via Pandoc, PDF via PDFKit)

    func runImportFlow(
        onProgress: @escaping @MainActor (String?) -> Void = { _ in },
        onError: @escaping @MainActor (String) -> Void = { ImportExportCoordinator.presentErrorAlert(title: "Import Failed", message: $0) }
    ) {
        let openPanel = NSOpenPanel()
        openPanel.title = "Import Document to Markdown"
        openPanel.message = "Choose a DOCX, HTML, RTF, or PDF file to import into AntiMark."
        openPanel.allowedContentTypes = [.docxDocument, .html, .rtf, .pdf]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false

        guard openPanel.runModal() == .OK, let sourceURL = openPanel.url else { return }
        guard let format = DocumentFormat.fromFileExtension(sourceURL.pathExtension) else {
            onError("Unsupported file type: .\(sourceURL.pathExtension)")
            return
        }

        let requiresPandoc = (format == .docx || format == .html || format == .rtf)
        if requiresPandoc && !pandocImporter.isAvailable() {
            Self.presentMissingPandocAlert()
            return
        }

        let savePanel = NSSavePanel()
        savePanel.title = "Save Imported Markdown"
        savePanel.message = requiresPandoc
            ? "Choose where to save the Markdown file. Extracted images will be stored in an adjacent Attachments folder."
            : "Choose where to save the extracted Markdown text."
        savePanel.allowedContentTypes = [.markdownDocument, .plainText]
        savePanel.canCreateDirectories = true
        savePanel.directoryURL = sourceURL.deletingLastPathComponent()
        savePanel.nameFieldStringValue = "\(sourceURL.deletingPathExtension().lastPathComponent).md"

        guard savePanel.runModal() == .OK, let destinationMDURL = savePanel.url else { return }

        let request = DocumentImportRequest(
            sourceURL: sourceURL,
            destinationMarkdownURL: destinationMDURL,
            extractMediaToAttachments: requiresPandoc
        )

        onProgress("Importing \(sourceURL.lastPathComponent)…")
        Task { @MainActor in
            defer { onProgress(nil) }
            do {
                let result: DocumentImportResult
                if format == .pdf {
                    result = try await self.pdfImporter.importDocumentAsync(request)
                } else {
                    result = try await self.pandocImporter.importDocumentAsync(request)
                }
                try self.store.writeText(result.markdown, to: destinationMDURL)
                NSDocumentController.shared.openDocument(
                    withContentsOf: destinationMDURL,
                    display: true
                ) { _, _, _ in }
            } catch AdapterError.toolUnavailable {
                Self.presentMissingPandocAlert()
            } catch {
                onError(error.localizedDescription)
            }
        }
    }

    // MARK: - Export (Native PDF via WKWebView, DOCX / Self-Contained HTML / RTF via Pandoc)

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

        let panel = NSSavePanel()
        panel.title = "Export as \(format.displayName)"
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

        let showReferenceDoc = (format == .docx)
        var accessoryController: ExportAccessoryController?
        if showReferenceDoc || attachmentCount > 0 {
            let controller = ExportAccessoryController(
                showReferenceDoc: showReferenceDoc,
                attachmentCount: attachmentCount
            )
            panel.accessoryView = controller.containerView
            accessoryController = controller
        }

        switch format {
        case .pdf:
            panel.allowedContentTypes = [.pdf]
        case .docx:
            panel.allowedContentTypes = [.docxDocument]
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

        onProgress("Exporting \(format.displayName)…")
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
            } catch AdapterError.toolUnavailable {
                Self.presentMissingPandocAlert()
            } catch {
                onError("Export failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - User Alerts

    static func presentMissingPandocAlert() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Pandoc is not installed"
        alert.informativeText = """
        AntiMark uses Pandoc to convert DOCX, HTML, and RTF documents.

        Install Pandoc via Homebrew in Terminal:
        \(PandocLocator.installCommand)
        """
        alert.addButton(withTitle: "Copy Install Command")
        alert.addButton(withTitle: "OK")

        if alert.runModal() == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(PandocLocator.installCommand, forType: .string)
        }
    }

    static func presentErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
