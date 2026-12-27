import CoreMarkdown
import SwiftUI
import UIKit

/// Applies subtle, lossless Markdown syntax-highlighting attributes onto a `UITextView`'s `NSTextStorage`
/// without mutating a single character of the underlying Markdown source.
@MainActor
enum iOSSyntaxHighlightApplier {
    static let baseFontSize: CGFloat = 16

    static func apply(
        to textView: UITextView,
        enabled: Bool,
        engine: MarkdownEngine = MarkdownEngine()
    ) {
        // Never disturb active IME composition (e.g. Japanese/Chinese/dead-key accent input).
        guard textView.markedTextRange == nil else { return }

        let storage = textView.textStorage
        let fullLength = storage.length
        let baseFont = UIFont.monospacedSystemFont(ofSize: baseFontSize, weight: .regular)
        let baseColor = UIColor.label
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineHeightMultiple = 1.38

        let baseAttributes: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: baseColor,
            .paragraphStyle: paragraphStyle
        ]

        textView.typingAttributes = baseAttributes
        guard fullLength > 0 else { return }

        let savedSelection = textView.selectedRange
        let source = storage.string
        let fullRange = NSRange(location: 0, length: fullLength)

        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: fullRange)

        if enabled {
            let tokens = engine.syntaxTokens(in: source)
            for token in tokens {
                let range = token.range
                guard range.location >= 0, range.length > 0, NSMaxRange(range) <= fullLength else {
                    continue
                }
                let attrs = attributes(for: token.kind, baseFont: baseFont)
                if !attrs.isEmpty {
                    storage.addAttributes(attrs, range: range)
                }
            }
        }
        storage.endEditing()

        if textView.selectedRange != savedSelection, NSMaxRange(savedSelection) <= storage.length {
            textView.selectedRange = savedSelection
        }
    }

    private static func attributes(
        for kind: SyntaxHighlightKind,
        baseFont: UIFont
    ) -> [NSAttributedString.Key: Any] {
        switch kind {
        case .heading1:
            return [
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize + 4, weight: .bold),
                .foregroundColor: UIColor.label
            ]
        case .heading2:
            return [
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize + 2, weight: .bold),
                .foregroundColor: UIColor.label
            ]
        case .heading3:
            return [
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize + 1, weight: .semibold),
                .foregroundColor: UIColor.label
            ]
        case .headingOther:
            return [
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize, weight: .semibold),
                .foregroundColor: UIColor.label
            ]
        case .syntaxMarker:
            return [.foregroundColor: UIColor.tertiaryLabel]
        case .bold:
            return [.font: UIFont.monospacedSystemFont(ofSize: baseFontSize, weight: .bold)]
        case .italic:
            if let descriptor = baseFont.fontDescriptor.withSymbolicTraits(.traitItalic) {
                return [.font: UIFont(descriptor: descriptor, size: baseFontSize)]
            }
            return [.foregroundColor: UIColor.secondaryLabel]
        case .strikethrough:
            return [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .foregroundColor: UIColor.secondaryLabel
            ]
        case .inlineCode, .codeBlock:
            return [
                .foregroundColor: UIColor.systemIndigo,
                .backgroundColor: UIColor.secondarySystemFill
            ]
        case .blockquote:
            return [.foregroundColor: UIColor.secondaryLabel]
        case .listMarker:
            return [
                .foregroundColor: UIColor.systemOrange,
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize, weight: .semibold)
            ]
        case .checkboxUnchecked:
            return [.foregroundColor: UIColor.systemOrange]
        case .checkboxChecked:
            return [.foregroundColor: UIColor.systemGreen]
        case .linkText:
            return [.foregroundColor: UIColor.link]
        case .linkURL:
            return [.foregroundColor: UIColor.secondaryLabel]
        case .appleTag:
            return [
                .foregroundColor: UIColor.systemYellow,
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize, weight: .semibold)
            ]
        case .tableDelimiter:
            return [.foregroundColor: UIColor.tertiaryLabel]
        case .yamlFrontmatterDelimiter:
            return [
                .foregroundColor: UIColor.systemTeal,
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize, weight: .semibold)
            ]
        case .yamlKey:
            return [
                .foregroundColor: UIColor.systemBlue,
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize, weight: .semibold)
            ]
        case .yamlValue:
            return [.foregroundColor: UIColor.label]
        case .yamlComment:
            return [.foregroundColor: UIColor.tertiaryLabel]
        case .xmlPromptTag:
            return [
                .foregroundColor: UIColor.systemPurple,
                .font: UIFont.monospacedSystemFont(ofSize: baseFontSize, weight: .medium)
            ]
        }
    }
}

/// Compact keyboard accessory toolbar for iPhone providing quick Undo/Redo and Markdown formatting
/// without crowding the top navigation bar.
@MainActor
final class iOSKeyboardAccessoryToolbar: UIToolbar {
    let undoButton: UIBarButtonItem
    let redoButton: UIBarButtonItem

    init(
        onUndo: @escaping @MainActor () -> Void,
        onRedo: @escaping @MainActor () -> Void,
        onFormat: @escaping @MainActor (MarkdownFormattingCommand) -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.undoButton = UIBarButtonItem(
            image: UIImage(systemName: "arrow.uturn.backward"),
            primaryAction: UIAction(title: iOSL10n.string("toolbar.undo")) { _ in onUndo() }
        )
        self.redoButton = UIBarButtonItem(
            image: UIImage(systemName: "arrow.uturn.forward"),
            primaryAction: UIAction(title: iOSL10n.string("toolbar.redo")) { _ in onRedo() }
        )
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        autoresizingMask = [.flexibleWidth]
        accessibilityIdentifier = "iosKeyboardAccessoryToolbar"

        undoButton.accessibilityLabel = iOSL10n.string("toolbar.undo")
        redoButton.accessibilityLabel = iOSL10n.string("toolbar.redo")

        let boldButton = UIBarButtonItem(
            image: UIImage(systemName: "bold"),
            primaryAction: UIAction(title: iOSL10n.string("toolbar.bold")) { _ in onFormat(.bold) }
        )
        let italicButton = UIBarButtonItem(
            image: UIImage(systemName: "italic"),
            primaryAction: UIAction(title: iOSL10n.string("toolbar.italic")) { _ in onFormat(.italic) }
        )
        let headingButton = UIBarButtonItem(
            image: UIImage(systemName: "textformat.size"),
            primaryAction: UIAction(title: iOSL10n.string("toolbar.heading")) { _ in onFormat(.heading2) }
        )
        let checklistButton = UIBarButtonItem(
            image: UIImage(systemName: "checklist"),
            primaryAction: UIAction(title: iOSL10n.string("toolbar.checklist")) { _ in onFormat(.checklist) }
        )
        let linkButton = UIBarButtonItem(
            image: UIImage(systemName: "link"),
            primaryAction: UIAction(title: iOSL10n.string("toolbar.link")) { _ in onFormat(.link(url: nil)) }
        )
        let dismissButton = UIBarButtonItem(
            image: UIImage(systemName: "keyboard.chevron.compact.down"),
            primaryAction: UIAction(title: iOSL10n.string("toolbar.done")) { _ in onDismiss() }
        )

        items = [
            undoButton,
            redoButton,
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            boldButton,
            italicButton,
            headingButton,
            checklistButton,
            linkButton,
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            dismissButton
        ]
        updateUndoState(canUndo: false, canRedo: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func updateUndoState(canUndo: Bool, canRedo: Bool) {
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
    }
}

/// Lossless `UITextView`-backed Markdown source editor for iPadOS and iOS.
/// Disables smart quotes, smart dashes, and autocorrection so Markdown, YAML frontmatter,
/// and XML prompt tags are never corrupted.
struct iOSMarkdownEditorView: UIViewRepresentable {
    @Binding var text: String
    let isSyntaxHighlightingEnabled: Bool
    let showsKeyboardAccessoryToolbar: Bool
    let controller: iOSEditorSessionController

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView(usingTextLayoutManager: false)
        textView.delegate = context.coordinator
        textView.backgroundColor = .systemBackground
        textView.textColor = .label
        textView.font = UIFont.monospacedSystemFont(ofSize: iOSSyntaxHighlightApplier.baseFontSize, weight: .regular)
        textView.textContainerInset = UIEdgeInsets(top: 18, left: 16, bottom: 32, right: 16)
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive

        // Strict lossless source-editing settings (never mangle Markdown or YAML quotes/dashes)
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.spellCheckingType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no

        textView.accessibilityIdentifier = "iosMarkdownEditor"
        textView.text = text

        controller.textView = textView
        context.coordinator.configureKeyboardAccessory(for: textView, enabled: showsKeyboardAccessoryToolbar)
        iOSSyntaxHighlightApplier.apply(to: textView, enabled: isSyntaxHighlightingEnabled)
        controller.updateMetadata(for: text)

        context.coordinator.lastHighlightingEnabled = isSyntaxHighlightingEnabled
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        if controller.textView !== textView {
            controller.textView = textView
        }
        context.coordinator.configureKeyboardAccessory(for: textView, enabled: showsKeyboardAccessoryToolbar)

        let textChanged = textView.text != text
        let highlightToggleChanged = context.coordinator.lastHighlightingEnabled != isSyntaxHighlightingEnabled

        if textChanged && !context.coordinator.isUpdatingFromDelegate {
            let savedSelection = textView.selectedRange
            textView.text = text
            let newLength = (text as NSString).length
            let clampedLocation = min(savedSelection.location, newLength)
            let clampedLength = min(savedSelection.length, newLength - clampedLocation)
            textView.selectedRange = NSRange(location: clampedLocation, length: clampedLength)
            iOSSyntaxHighlightApplier.apply(to: textView, enabled: isSyntaxHighlightingEnabled)
            controller.updateMetadata(for: text)
        } else if highlightToggleChanged {
            iOSSyntaxHighlightApplier.apply(to: textView, enabled: isSyntaxHighlightingEnabled)
        }

        context.coordinator.syncAccessoryUndoState(for: textView)
        context.coordinator.lastHighlightingEnabled = isSyntaxHighlightingEnabled
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: iOSMarkdownEditorView
        var isUpdatingFromDelegate = false
        var lastHighlightingEnabled: Bool = true
        private var accessoryToolbar: iOSKeyboardAccessoryToolbar?
        private var highlightTask: Task<Void, Never>?

        init(parent: iOSMarkdownEditorView) {
            self.parent = parent
        }

        func configureKeyboardAccessory(for textView: UITextView, enabled: Bool) {
            if enabled {
                if accessoryToolbar == nil {
                    let toolbar = iOSKeyboardAccessoryToolbar(
                        onUndo: { [weak self] in
                            self?.parent.controller.undo()
                            if let tv = self?.parent.controller.textView {
                                self?.syncAccessoryUndoState(for: tv)
                            }
                        },
                        onRedo: { [weak self] in
                            self?.parent.controller.redo()
                            if let tv = self?.parent.controller.textView {
                                self?.syncAccessoryUndoState(for: tv)
                            }
                        },
                        onFormat: { [weak self] command in
                            guard let self else { return }
                            var mutableText = self.parent.text
                            self.parent.controller.applyFormatting(command, documentText: &mutableText)
                            self.parent.text = mutableText
                            if let tv = self.parent.controller.textView {
                                self.syncAccessoryUndoState(for: tv)
                            }
                        },
                        onDismiss: { [weak self] in
                            self?.parent.controller.dismissKeyboard()
                        }
                    )
                    accessoryToolbar = toolbar
                }
                if textView.inputAccessoryView !== accessoryToolbar {
                    textView.inputAccessoryView = accessoryToolbar
                    textView.reloadInputViews()
                }
                syncAccessoryUndoState(for: textView)
            } else if textView.inputAccessoryView != nil {
                textView.inputAccessoryView = nil
                textView.reloadInputViews()
            }
        }

        func syncAccessoryUndoState(for textView: UITextView) {
            accessoryToolbar?.updateUndoState(
                canUndo: textView.undoManager?.canUndo ?? false,
                canRedo: textView.undoManager?.canRedo ?? false
            )
        }

        func textViewDidChange(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            isUpdatingFromDelegate = true
            let currentText = textView.text ?? ""
            parent.text = currentText
            parent.controller.updateMetadata(for: currentText)
            syncAccessoryUndoState(for: textView)
            isUpdatingFromDelegate = false

            highlightTask?.cancel()
            let shouldHighlight = parent.isSyntaxHighlightingEnabled
            highlightTask = Task { [weak textView] in
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let textView else { return }
                iOSSyntaxHighlightApplier.apply(to: textView, enabled: shouldHighlight)
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            parent.controller.refreshUndoState()
            syncAccessoryUndoState(for: textView)
        }
    }
}
