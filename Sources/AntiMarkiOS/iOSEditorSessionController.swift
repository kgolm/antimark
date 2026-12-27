import CoreMarkdown
import Foundation
import Observation
import UIKit

/// Supported layout modes on iPadOS (`.editorOnly`, `.split`, `.previewOnly`) and iPhone (`.editorOnly`, `.previewOnly`).
enum iOSPaneMode: String, CaseIterable, Identifiable, Sendable {
    case editorOnly
    case split
    case previewOnly

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .editorOnly: return iOSL10n.string("pane.editor")
        case .split: return iOSL10n.string("pane.split")
        case .previewOnly: return iOSL10n.string("pane.preview")
        }
    }
}

/// Per-document iOS/iPadOS editing state bridging SwiftUI toolbar/menu actions with the active `UITextView`.
@MainActor
@Observable
final class iOSEditorSessionController {
    var paneMode: iOSPaneMode = .split
    var isSyntaxHighlightingEnabled: Bool = true
    var wordCount: Int = 0
    var characterCount: Int = 0
    var lineCount: Int = 1
    var frontmatterDiagnostics: [YAMLFrontmatterDiagnostic] = []
    var activeOperationLabel: String?
    var alertMessage: String?
    var canUndo: Bool = false
    var canRedo: Bool = false
    /// Observable non-empty text selection range so SwiftUI `ShareLink` reacts immediately
    /// when the user selects or clears text in `UITextView` (stays `nil` while moving a zero-length caret).
    var activeSelectionRange: NSRange?

    @ObservationIgnored
    weak var textView: UITextView?

    @ObservationIgnored
    var onExternalTextSync: ((String) -> Void)?

    @ObservationIgnored
    private let engine = MarkdownEngine()

    var statusSummary: String {
        iOSL10n.format("status.summary.format", wordCount, characterCount, lineCount)
    }

    /// Computes word, character, line metrics and non-destructive YAML frontmatter diagnostics.
    func updateMetadata(for text: String) {
        characterCount = text.count
        if text.isEmpty {
            wordCount = 0
            lineCount = 1
        } else {
            wordCount = text.split { $0.isWhitespace || $0.isNewline }.count
            lineCount = text.reduce(into: 1) { count, char in
                if char == "\n" { count += 1 }
            }
        }
        frontmatterDiagnostics = engine.analyzeFrontmatter(in: text).diagnostics
        refreshUndoState()
    }

    func refreshUndoState() {
        canUndo = textView?.undoManager?.canUndo ?? false
        canRedo = textView?.undoManager?.canRedo ?? false
    }

    /// Synchronizes the observable selection state from `UITextView` without triggering redundant
    /// SwiftUI invalidations during normal zero-length caret typing.
    func updateSelection(_ range: NSRange) {
        let nextSelection: NSRange? = range.length > 0 ? range : nil
        if activeSelectionRange != nextSelection {
            activeSelectionRange = nextSelection
        }
        refreshUndoState()
    }

    /// Returns the currently selected Markdown substring (if non-empty) for outgoing selection sharing.
    /// Reads observable `activeSelectionRange` so SwiftUI views (e.g. `ShareLink`) update reactively.
    func selectedMarkdown(in documentText: String) -> String? {
        let range: NSRange
        if let activeSelectionRange {
            range = activeSelectionRange
        } else if let textView, textView.selectedRange.length > 0 {
            range = textView.selectedRange
        } else {
            return nil
        }
        guard range.length > 0 else { return nil }
        let nsText = documentText as NSString
        guard range.location >= 0, NSMaxRange(range) <= nsText.length else { return nil }
        return nsText.substring(with: range)
    }

    /// Returns the active selection slice when non-empty, otherwise the full document text.
    func shareableMarkdownText(for documentText: String) -> String {
        selectedMarkdown(in: documentText) ?? documentText
    }

    /// Applies a pure `CoreMarkdown` formatting command using `UITextView` undo registration when attached.
    @discardableResult
    func applyFormatting(
        _ command: MarkdownFormattingCommand,
        documentText: inout String
    ) -> TextEditResult {
        let currentSelection: NSRange
        if let textView {
            currentSelection = textView.selectedRange
        } else {
            currentSelection = NSRange(location: (documentText as NSString).length, length: 0)
        }

        let result = engine.apply(command: command, to: documentText, selection: currentSelection)
        applyProgrammaticEdit(result, to: &documentText)
        return result
    }

    /// Toggles the checkbox at `index` directly from the live `WKWebView` preview while keeping undo intact.
    func toggleCheckbox(at index: Int, documentText: inout String) {
        let updated = engine.toggleCheckbox(in: documentText, atCheckboxIndex: index)
        guard updated != documentText else { return }
        let preservedSelection = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        let clampedLocation = min(preservedSelection.location, (updated as NSString).length)
        let clampedLength = min(preservedSelection.length, (updated as NSString).length - clampedLocation)
        applyProgrammaticEdit(
            TextEditResult(text: updated, selection: NSRange(location: clampedLocation, length: clampedLength)),
            to: &documentText
        )
    }

    func undo() {
        textView?.undoManager?.undo()
        syncAfterUndoRedo()
    }

    func redo() {
        textView?.undoManager?.redo()
        syncAfterUndoRedo()
    }

    private func syncAfterUndoRedo() {
        guard let textView else {
            refreshUndoState()
            return
        }
        let currentText = textView.text ?? ""
        onExternalTextSync?(currentText)
        updateMetadata(for: currentText)
        updateSelection(textView.selectedRange)
    }

    /// Resigns first responder so keyboard and transient menus dismiss cleanly before leaving the editor.
    func dismissKeyboard() {
        textView?.resignFirstResponder()
    }

    private func applyProgrammaticEdit(_ edit: TextEditResult, to documentText: inout String) {
        guard let textView else {
            documentText = edit.text
            updateMetadata(for: edit.text)
            return
        }

        let fullRange = textView.textRange(
            from: textView.beginningOfDocument,
            to: textView.endOfDocument
        )
        if let fullRange {
            textView.replace(fullRange, withText: edit.text)
        } else {
            textView.text = edit.text
        }

        let clampedLocation = min(max(edit.selection.location, 0), (edit.text as NSString).length)
        let clampedLength = min(max(edit.selection.length, 0), (edit.text as NSString).length - clampedLocation)
        let clampedSelection = NSRange(location: clampedLocation, length: clampedLength)
        textView.selectedRange = clampedSelection

        documentText = edit.text
        updateMetadata(for: edit.text)
        updateSelection(clampedSelection)
    }
}
