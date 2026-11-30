import AppKit
import CoreMarkdown
import DocumentIO
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Controls which panes are visible in a document window.
public enum PaneMode: String, CaseIterable, Identifiable, Sendable {
    case editorOnly
    case split
    case previewOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .editorOnly: return "Editor"
        case .split: return "Split"
        case .previewOnly: return "Preview"
        }
    }

    public var systemImage: String {
        switch self {
        case .editorOnly: return "rectangle.lefthalf.filled"
        case .split: return "rectangle.split.2x1"
        case .previewOnly: return "rectangle.righthalf.filled"
        }
    }
}

/// Represents the source editor's exact top visible line position for anchor-based preview scroll sync.
struct ScrollSyncPosition: Equatable, Sendable {
    var exactLine: Double
    var totalLines: Int
    var isAtBottom: Bool

    static let top = ScrollSyncPosition(exactLine: 1.0, totalLines: 1, isAtBottom: false)
}

/// Per-window controller coordinating the source editor (`NSTextView`), offline preview (`WKWebView`),
/// scroll synchronization, formatting actions, and Apple Notes clipboard operations.
@MainActor
@Observable
final class EditorSessionController {
    var paneMode: PaneMode = .split
    var editorScrollPosition: ScrollSyncPosition = .top
    var statusSummary: String = ""
    var attachmentCount: Int = 0
    var alertMessage: String?

    weak var textView: NSTextView?

    private let engine = MarkdownEngine()
    private let store = DocumentStore()
    private let pasteboardBridge = PasteboardBridge()

    func updateMetadata(text: String, fileURL: URL?) {
        let lines = text.isEmpty ? 0 : text.components(separatedBy: "\n").count
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let chars = text.count
        statusSummary = "\(words) words · \(chars) chars · \(lines) lines"

        if let fileURL {
            let bundle = store.inspectBundle(markdownFileURL: fileURL)
            attachmentCount = bundle.attachmentFiles.count
        } else {
            attachmentCount = 0
        }
    }

    func togglePreviewPane() {
        switch paneMode {
        case .split:
            paneMode = .editorOnly
        case .editorOnly, .previewOnly:
            paneMode = .split
        }
    }

    /// Applies a Markdown formatting command cleanly with native NSTextView undo support.
    func applyFormatting(_ command: MarkdownFormattingCommand, documentText: Binding<String>) {
        if let textView {
            let currentText = textView.string
            let currentSelection = textView.selectedRange()
            let result = engine.apply(command: command, to: currentText, selection: currentSelection)
            replaceTextWithUndo(in: textView, newText: result.text, newSelection: result.selection)
            documentText.wrappedValue = result.text
        } else {
            let currentText = documentText.wrappedValue
            let selection = NSRange(location: (currentText as NSString).length, length: 0)
            let result = engine.apply(command: command, to: currentText, selection: selection)
            documentText.wrappedValue = result.text
        }
    }

    var isSuppressingScrollSync: Bool = false

    /// Toggles a checklist item triggered by clicking a checkbox in the preview pane
    /// without scrolling either the editor or the preview pane.
    func toggleCheckbox(at index: Int, documentText: Binding<String>) {
        let currentText = textView?.string ?? documentText.wrappedValue
        let updated = engine.toggleCheckbox(in: currentText, atCheckboxIndex: index)
        guard updated != currentText else { return }

        if let textView {
            let previousSelection = textView.selectedRange()
            let savedScrollOrigin = textView.enclosingScrollView?.contentView.bounds.origin
            let maxLen = (updated as NSString).length
            let safeLoc = min(previousSelection.location, maxLen)
            let safeLen = min(previousSelection.length, maxLen - safeLoc)

            isSuppressingScrollSync = true
            replaceTextWithUndo(
                in: textView,
                newText: updated,
                newSelection: NSRange(location: safeLoc, length: safeLen),
                scrollToSelection: false
            )
            if let savedScrollOrigin, let clipView = textView.enclosingScrollView?.contentView {
                clipView.scroll(to: savedScrollOrigin)
                textView.enclosingScrollView?.reflectScrolledClipView(clipView)
            }
            isSuppressingScrollSync = false
        }
        documentText.wrappedValue = updated
    }

    // MARK: - Clipboard Actions (Apple Notes Interop)

    /// Returns the currently selected Markdown slice in the editor, or the full document if nothing is selected.
    func activeMarkdownSelection(documentText: String) -> String {
        if let textView {
            let range = textView.selectedRange()
            if range.length > 0 {
                return (textView.string as NSString).substring(with: range)
            }
            return textView.string
        }
        return documentText
    }

    func copyAsMarkdown(documentText: String) {
        let slice = activeMarkdownSelection(documentText: documentText)
        pasteboardBridge.copyAsMarkdown(slice)
    }

    func copyFormattedForAppleNotes(documentText: String) {
        let slice = activeMarkdownSelection(documentText: documentText)
        pasteboardBridge.copyFormattedForAppleNotes(slice)
    }

    func saveAs(documentText: String, fileURL: URL?) {
        let panel = NSSavePanel()
        panel.title = "Save As"
        panel.allowedContentTypes = [.markdownDocument, .plainText]
        panel.canCreateDirectories = true

        let defaultName: String
        if let fileURL {
            defaultName = fileURL.lastPathComponent
            panel.directoryURL = fileURL.deletingLastPathComponent()
        } else {
            defaultName = "Untitled.md"
        }
        panel.nameFieldStringValue = defaultName

        var copyAttachmentsCheckbox: NSButton?
        if let fileURL {
            let bundle = store.inspectBundle(markdownFileURL: fileURL)
            if bundle.hasAttachmentsDirectory && !bundle.attachmentFiles.isEmpty {
                let count = bundle.attachmentFiles.count
                let label = count == 1
                    ? "Copy Attachments folder (1 item)"
                    : "Copy Attachments folder (\(count) items)"
                let checkbox = NSButton(checkboxWithTitle: label, target: nil, action: nil)
                checkbox.state = .on
                checkbox.translatesAutoresizingMaskIntoConstraints = false

                let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 34))
                container.addSubview(checkbox)
                NSLayoutConstraint.activate([
                    checkbox.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
                    checkbox.centerYAnchor.constraint(equalTo: container.centerYAnchor)
                ])
                panel.accessoryView = container
                copyAttachmentsCheckbox = checkbox
            }
        }

        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let shouldCopyAttachments = (copyAttachmentsCheckbox?.state == .on)

        do {
            let result = try store.saveAs(
                text: documentText,
                from: fileURL,
                to: destination,
                copyAttachments: shouldCopyAttachments
            )
            // Open the newly saved document so the user continues editing at the new location
            if result.destinationURL.standardizedFileURL != fileURL?.standardizedFileURL {
                NSDocumentController.shared.openDocument(
                    withContentsOf: result.destinationURL,
                    display: true
                ) { _, _, _ in }
            }
        } catch {
            alertMessage = "Could not save document: \(error.localizedDescription)"
        }
    }

    func exportStandaloneHTML(documentText: String, fileURL: URL?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        let defaultName = fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        panel.nameFieldStringValue = "\(defaultName).html"
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let resolver: (@Sendable (String) -> String)? = fileURL.map { docURL in
            let assetResolver = AssetResolver(documentURL: docURL)
            return { raw in assetResolver.resolveForWebPreview(raw) }
        }
        let html = engine.renderPreviewDocument(
            documentText,
            options: HTMLRenderOptions(mode: .preview, assetURLResolver: resolver)
        )
        do {
            try store.writeText(html, to: destination)
        } catch {
            alertMessage = "Could not export HTML: \(error.localizedDescription)"
        }
    }

    func revealAttachmentsFolder(fileURL: URL?) {
        guard let fileURL else {
            alertMessage = "Save this document first to create or inspect its local Attachments folder."
            return
        }
        let info = store.inspectBundle(markdownFileURL: fileURL)
        if info.hasAttachmentsDirectory {
            NSWorkspace.shared.activateFileViewerSelecting([info.attachmentsDirectoryURL])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([info.baseDirectoryURL])
        }
    }

    func pasteAsMarkdown(documentText: Binding<String>, fileURL: URL?) {
        do {
            let result = try pasteboardBridge.readAsMarkdown(documentURL: fileURL)
            switch result {
            case .markdown(let snippet):
                insertTextAtSelection(snippet, documentText: documentText)
            case .requiresSavedDocumentForImage:
                alertMessage = "Please save this document first so pasted images can be stored in its local Attachments folder."
            case .empty:
                break
            }
        } catch {
            alertMessage = "Could not paste clipboard contents: \(error.localizedDescription)"
        }
    }

    /// Handles pasting an image directly during standard `⌘V` inside the source editor.
    func handleImagePasteIfApplicable(documentText: Binding<String>, fileURL: URL?) -> Bool {
        guard pasteboardBridge.hasImageOnlyPayload() else { return false }
        pasteAsMarkdown(documentText: documentText, fileURL: fileURL)
        return true
    }

    func insertTextAtSelection(_ snippet: String, documentText: Binding<String>) {
        if let textView {
            let range = textView.selectedRange()
            if textView.shouldChangeText(in: range, replacementString: snippet) {
                textView.replaceCharacters(in: range, with: snippet)
                textView.didChangeText()
                let caret = NSRange(location: range.location + (snippet as NSString).length, length: 0)
                textView.setSelectedRange(caret)
                textView.scrollRangeToVisible(caret)
                documentText.wrappedValue = textView.string
            }
        } else {
            documentText.wrappedValue.append(snippet)
        }
    }

    /// Replaces text inside `NSTextView` through Cocoa's text-editing hooks so `⌘Z` Undo works natively.
    func replaceTextWithUndo(
        in textView: NSTextView,
        newText: String,
        newSelection: NSRange,
        scrollToSelection: Bool = true
    ) {
        let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
        if textView.shouldChangeText(in: fullRange, replacementString: newText) {
            textView.replaceCharacters(in: fullRange, with: newText)
            textView.didChangeText()
            textView.setSelectedRange(newSelection)
            if scrollToSelection {
                textView.scrollRangeToVisible(newSelection)
            }
        }
    }
}

/// FocusedValue key allowing macOS menu bar commands to target the active document window.
struct ActiveEditorActions {
    let setPaneMode: @MainActor (PaneMode) -> Void
    let togglePreviewPane: @MainActor () -> Void
    let applyFormatting: @MainActor (MarkdownFormattingCommand) -> Void
    let copyAsMarkdown: @MainActor () -> Void
    let copyFormattedForAppleNotes: @MainActor () -> Void
    let pasteAsMarkdown: @MainActor () -> Void
    let saveAs: @MainActor () -> Void
    let exportStandaloneHTML: @MainActor () -> Void
    let revealAttachmentsFolder: @MainActor () -> Void
}

private struct ActiveEditorActionsKey: FocusedValueKey {
    typealias Value = ActiveEditorActions
}

extension FocusedValues {
    var activeEditorActions: ActiveEditorActions? {
        get { self[ActiveEditorActionsKey.self] }
        set { self[ActiveEditorActionsKey.self] = newValue }
    }
}
