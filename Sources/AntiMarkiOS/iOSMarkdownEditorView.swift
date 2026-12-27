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

    /// High-contrast amber matching `MarkdownHTMLRenderer`'s `--tag-fg` (`#A16C00` light / `#FFD60A` dark).
    static let appleTagColor = UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 1.0, green: 0.839, blue: 0.039, alpha: 1.0)
        }
        return UIColor(red: 0.631, green: 0.424, blue: 0.0, alpha: 1.0)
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
                .foregroundColor: appleTagColor,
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

/// Compact keyboard accessory bar for iPhone providing quick Undo/Redo and Markdown formatting
/// without triggering iOS 26 `UIToolbar` Liquid Glass `•••` overflow on compact 375–390 pt widths.
/// Action buttons live in a horizontal scroll strip while `Done` stays pinned to the trailing edge.
@MainActor
final class iOSKeyboardAccessoryToolbar: UIInputView {
    let undoButton: UIButton
    let redoButton: UIButton
    let boldButton: UIButton
    let italicButton: UIButton
    let headingButton: UIButton
    let checklistButton: UIButton
    let linkButton: UIButton
    let doneButton: UIButton

    var allActionButtons: [UIButton] {
        [undoButton, redoButton, boldButton, italicButton, headingButton, checklistButton, linkButton, doneButton]
    }

    init(
        onUndo: @escaping @MainActor () -> Void,
        onRedo: @escaping @MainActor () -> Void,
        onFormat: @escaping @MainActor (MarkdownFormattingCommand) -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.undoButton = Self.makeActionButton(
            systemName: "arrow.uturn.backward",
            accessibilityLabel: iOSL10n.string("toolbar.undo"),
            accessibilityIdentifier: "iosKeyboardUndoButton",
            action: onUndo
        )
        self.redoButton = Self.makeActionButton(
            systemName: "arrow.uturn.forward",
            accessibilityLabel: iOSL10n.string("toolbar.redo"),
            accessibilityIdentifier: "iosKeyboardRedoButton",
            action: onRedo
        )
        self.boldButton = Self.makeActionButton(
            systemName: "bold",
            accessibilityLabel: iOSL10n.string("toolbar.bold"),
            accessibilityIdentifier: "iosKeyboardBoldButton",
            action: { onFormat(.bold) }
        )
        self.italicButton = Self.makeActionButton(
            systemName: "italic",
            accessibilityLabel: iOSL10n.string("toolbar.italic"),
            accessibilityIdentifier: "iosKeyboardItalicButton",
            action: { onFormat(.italic) }
        )
        self.headingButton = Self.makeActionButton(
            systemName: "textformat.size",
            accessibilityLabel: iOSL10n.string("toolbar.heading"),
            accessibilityIdentifier: "iosKeyboardHeadingButton",
            action: { onFormat(.heading2) }
        )
        self.checklistButton = Self.makeActionButton(
            systemName: "checklist",
            accessibilityLabel: iOSL10n.string("toolbar.checklist"),
            accessibilityIdentifier: "iosKeyboardChecklistButton",
            action: { onFormat(.checklist) }
        )
        self.linkButton = Self.makeActionButton(
            systemName: "link",
            accessibilityLabel: iOSL10n.string("toolbar.link"),
            accessibilityIdentifier: "iosKeyboardLinkButton",
            action: { onFormat(.link(url: nil)) }
        )
        self.doneButton = Self.makeActionButton(
            systemName: "keyboard.chevron.compact.down",
            accessibilityLabel: iOSL10n.string("toolbar.done"),
            accessibilityIdentifier: "iosKeyboardDoneButton",
            width: 44,
            action: onDismiss
        )

        super.init(frame: CGRect(x: 0, y: 0, width: 375, height: 44), inputViewStyle: .keyboard)
        autoresizingMask = [.flexibleWidth]
        allowsSelfSizing = false
        accessibilityIdentifier = "iosKeyboardAccessoryToolbar"

        let topHairline = UIView()
        topHairline.backgroundColor = .separator
        topHairline.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topHairline)

        let scrollView = UIScrollView()
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.delaysContentTouches = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        let groupDivider = Self.makeVerticalDivider()
        let actionStack = UIStackView(arrangedSubviews: [
            undoButton,
            redoButton,
            groupDivider,
            boldButton,
            italicButton,
            headingButton,
            checklistButton,
            linkButton
        ])
        actionStack.axis = .horizontal
        actionStack.alignment = .center
        actionStack.spacing = 4
        actionStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(actionStack)

        let trailingDivider = Self.makeVerticalDivider()
        addSubview(trailingDivider)
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(doneButton)

        NSLayoutConstraint.activate([
            topHairline.topAnchor.constraint(equalTo: topAnchor),
            topHairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            topHairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            topHairline.heightAnchor.constraint(equalToConstant: 0.5),

            doneButton.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),
            doneButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            doneButton.widthAnchor.constraint(equalToConstant: 44),
            doneButton.heightAnchor.constraint(equalToConstant: 36),

            trailingDivider.trailingAnchor.constraint(equalTo: doneButton.leadingAnchor, constant: -4),
            trailingDivider.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailingDivider.widthAnchor.constraint(equalToConstant: 1),
            trailingDivider.heightAnchor.constraint(equalToConstant: 20),

            scrollView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            scrollView.trailingAnchor.constraint(equalTo: trailingDivider.leadingAnchor, constant: -4),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),

            actionStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            actionStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            actionStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            actionStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            actionStack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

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

    private static func makeActionButton(
        systemName: String,
        accessibilityLabel: String,
        accessibilityIdentifier: String,
        width: CGFloat = 38,
        action: @escaping @MainActor () -> Void
    ) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(
            systemName: systemName,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        )
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)

        let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = accessibilityLabel
        button.accessibilityIdentifier = accessibilityIdentifier
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: width),
            button.heightAnchor.constraint(equalToConstant: 36)
        ])
        return button
    }

    private static func makeVerticalDivider() -> UIView {
        let divider = UIView()
        divider.backgroundColor = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 20)
        ])
        return divider
    }
}

/// Lossless `UITextView`-backed Markdown source editor for iPadOS and iOS.
/// Disables smart quotes, smart dashes, and autocorrection so Markdown, YAML frontmatter,
/// and XML prompt tags are never corrupted.
struct iOSMarkdownEditorView: UIViewRepresentable {
    @Binding var text: String
    let isSyntaxHighlightingEnabled: Bool
    let showsKeyboardAccessoryToolbar: Bool
    var isVisible: Bool = true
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
        textView.isHidden = !isVisible
        textView.text = text

        controller.textView = textView
        context.coordinator.bindControllerSync()
        context.coordinator.configureKeyboardAccessory(for: textView, enabled: showsKeyboardAccessoryToolbar)
        iOSSyntaxHighlightApplier.apply(to: textView, enabled: isSyntaxHighlightingEnabled)
        controller.updateMetadata(for: text)
        controller.updateSelection(textView.selectedRange)

        context.coordinator.lastHighlightingEnabled = isSyntaxHighlightingEnabled
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        context.coordinator.parent = self
        if controller.textView !== textView {
            controller.textView = textView
        }
        context.coordinator.bindControllerSync()
        if textView.isHidden != !isVisible {
            textView.isHidden = !isVisible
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
            controller.updateSelection(textView.selectedRange)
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

        func bindControllerSync() {
            parent.controller.onExternalTextSync = { [weak self] updatedText in
                guard let self else { return }
                if self.parent.text != updatedText {
                    self.isUpdatingFromDelegate = true
                    self.parent.text = updatedText
                    self.isUpdatingFromDelegate = false
                }
                if let tv = self.parent.controller.textView {
                    iOSSyntaxHighlightApplier.apply(to: tv, enabled: self.parent.isSyntaxHighlightingEnabled)
                    self.syncAccessoryUndoState(for: tv)
                }
            }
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
            parent.controller.updateSelection(textView.selectedRange)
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
            parent.controller.updateSelection(textView.selectedRange)
            syncAccessoryUndoState(for: textView)
        }
    }
}
