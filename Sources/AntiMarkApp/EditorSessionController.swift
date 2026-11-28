import AppKit
import CoreMarkdown
import DocumentIO
import Foundation
import Observation
import SwiftUI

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

/// Per-window controller coordinating the source editor (`NSTextView`), offline preview (`WKWebView`),
/// scroll synchronization, and formatting / checkbox actions.
@MainActor
@Observable
final class EditorSessionController {
    var paneMode: PaneMode = .split
    var editorScrollRatio: Double = 0.0
    var statusSummary: String = ""
    var attachmentCount: Int = 0

    weak var textView: NSTextView?

    private let engine = MarkdownEngine()
    private let store = DocumentStore()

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

    /// Toggles a checklist item triggered by clicking a checkbox in the preview pane.
    func toggleCheckbox(at index: Int, documentText: Binding<String>) {
        let currentText = textView?.string ?? documentText.wrappedValue
        let updated = engine.toggleCheckbox(in: currentText, atCheckboxIndex: index)
        guard updated != currentText else { return }

        if let textView {
            let previousSelection = textView.selectedRange()
            let maxLen = (updated as NSString).length
            let safeLoc = min(previousSelection.location, maxLen)
            let safeLen = min(previousSelection.length, maxLen - safeLoc)
            replaceTextWithUndo(
                in: textView,
                newText: updated,
                newSelection: NSRange(location: safeLoc, length: safeLen)
            )
        }
        documentText.wrappedValue = updated
    }

    /// Replaces text inside `NSTextView` through Cocoa's text-editing hooks so `⌘Z` Undo works natively.
    func replaceTextWithUndo(in textView: NSTextView, newText: String, newSelection: NSRange) {
        let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
        if textView.shouldChangeText(in: fullRange, replacementString: newText) {
            textView.replaceCharacters(in: fullRange, with: newText)
            textView.didChangeText()
            textView.setSelectedRange(newSelection)
            textView.scrollRangeToVisible(newSelection)
        }
    }
}

/// FocusedValue key allowing macOS menu bar commands to target the active document window.
struct ActiveEditorActions {
    let setPaneMode: @MainActor (PaneMode) -> Void
    let togglePreviewPane: @MainActor () -> Void
    let applyFormatting: @MainActor (MarkdownFormattingCommand) -> Void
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
