import CoreMarkdown
import SwiftUI
import UIKit

/// Applies subtle, lossless Markdown syntax-highlighting and search-match attributes onto a
/// `UITextView`'s `NSTextStorage` without mutating a single character of the underlying Markdown source.
@MainActor
enum iOSSyntaxHighlightApplier {
    static let baseFontSize: CGFloat = 16

    static func apply(
        to textView: UITextView,
        enabled: Bool,
        searchMatches: [NSRange] = [],
        activeSearchMatchIndex: Int? = nil,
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

        if !searchMatches.isEmpty {
            let matchBg = UIColor.systemYellow.withAlphaComponent(0.30)
            let activeBg = UIColor.systemOrange.withAlphaComponent(0.45)
            for (idx, range) in searchMatches.enumerated()
            where range.location >= 0 && range.length > 0 && NSMaxRange(range) <= fullLength {
                let bg = (activeSearchMatchIndex == idx) ? activeBg : matchBg
                storage.addAttribute(.backgroundColor, value: bg, range: range)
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

/// Lossless TextKit-1 `UITextView`-backed Markdown source editor for iPadOS and iOS.
/// Disables smart quotes, smart dashes, and autocorrection, supports non-destructive section/XML
/// folding via `iOSFoldLayoutManagerDelegate`, and reports exact visible line anchors for Split View scroll sync.
struct iOSMarkdownEditorView: UIViewRepresentable {
    @Binding var text: String
    let isSyntaxHighlightingEnabled: Bool
    let showsKeyboardAccessoryToolbar: Bool
    var isVisible: Bool = true
    let controller: iOSEditorSessionController
    var onScrollPositionChange: ((iOSScrollSyncPosition) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> AntiMarkiOSTextView {
        let textView = AntiMarkiOSTextView.makeTextKit1()
        textView.delegate = context.coordinator
        textView.layoutManager.delegate = context.coordinator.foldLayoutDelegate
        textView.backgroundColor = .systemBackground
        textView.textColor = .label
        textView.font = UIFont.monospacedSystemFont(ofSize: iOSSyntaxHighlightApplier.baseFontSize, weight: .regular)
        textView.textContainerInset = UIEdgeInsets(top: 18, left: 32, bottom: 32, right: 16)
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
        textView.accessibilityElementsHidden = !isVisible
        textView.text = text

        textView.onToggleFoldLine = { [weak coordinator = context.coordinator] line in
            coordinator?.parent.controller.toggleFold(atStartLine: line)
        }

        controller.textView = textView
        context.coordinator.textView = textView
        context.coordinator.bindControllerSync()
        context.coordinator.configureKeyboardAccessory(for: textView, enabled: showsKeyboardAccessoryToolbar)
        context.coordinator.applyHighlights(to: textView)
        controller.updateMetadata(for: text)
        controller.updateSelection(textView.selectedRange)
        context.coordinator.applyFoldState(to: textView)

        context.coordinator.lastHighlightingEnabled = isSyntaxHighlightingEnabled
        return textView
    }

    func updateUIView(_ textView: AntiMarkiOSTextView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.textView = textView
        if controller.textView !== textView {
            controller.textView = textView
        }
        context.coordinator.bindControllerSync()
        if textView.isHidden != !isVisible {
            textView.isHidden = !isVisible
        }
        if textView.accessibilityElementsHidden != !isVisible {
            textView.accessibilityElementsHidden = !isVisible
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
            context.coordinator.applyHighlights(to: textView)
            controller.updateMetadata(for: text)
            controller.updateSelection(textView.selectedRange)
            context.coordinator.applyFoldState(to: textView)
        } else if highlightToggleChanged {
            context.coordinator.applyHighlights(to: textView)
        } else {
            context.coordinator.syncFoldDecorationsIfNeeded(to: textView)
        }

        // Apply preview-initiated scroll sync if a new request arrived
        if let targetLine = controller.previewRequestedScrollLine,
           controller.previewScrollRequestToken != context.coordinator.lastHandledPreviewScrollToken {
            context.coordinator.lastHandledPreviewScrollToken = controller.previewScrollRequestToken
            context.coordinator.scrollEditor(toLine: targetLine, in: textView)
        }

        context.coordinator.syncAccessoryUndoState(for: textView)
        context.coordinator.lastHighlightingEnabled = isSyntaxHighlightingEnabled
    }

    static func dismantleUIView(_ uiView: AntiMarkiOSTextView, coordinator: Coordinator) {
        coordinator.cancelPendingTasks()
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: iOSMarkdownEditorView
        weak var textView: AntiMarkiOSTextView?
        var isUpdatingFromDelegate = false
        var lastHighlightingEnabled: Bool = true
        var lastHandledPreviewScrollToken: Int = 0

        let foldLayoutDelegate = iOSFoldLayoutManagerDelegate()
        private var collapsedUTF16Ranges: [NSRange] = []
        private var lastAppliedCollapsedLines: Set<Int> = []
        private var lastAppliedFoldRegions: [FoldRegion] = []
        private var cachedLineIndex: iOSLineRangeIndex?

        private var accessoryToolbar: iOSKeyboardAccessoryToolbar?
        private var highlightTask: Task<Void, Never>?
        private var clearPreviewScrollGuardTask: Task<Void, Never>?
        private(set) var isApplyingPreviewScroll = false
        private var lastReportedScrollLine: Double = 1.0

        init(parent: iOSMarkdownEditorView) {
            self.parent = parent
        }

        func cancelPendingTasks() {
            highlightTask?.cancel()
            highlightTask = nil
            clearPreviewScrollGuardTask?.cancel()
            clearPreviewScrollGuardTask = nil
            isApplyingPreviewScroll = false
        }

        private func resolvedLineIndex(for source: String) -> iOSLineRangeIndex {
            if let cachedLineIndex, cachedLineIndex.source == source {
                return cachedLineIndex
            }
            let fresh = iOSLineRangeIndex(source: source)
            cachedLineIndex = fresh
            textView?.updateCachedLineIndex(fresh)
            return fresh
        }

        func bindControllerSync() {
            parent.controller.onExternalTextSync = { [weak self] updatedText in
                guard let self else { return }
                if self.parent.text != updatedText {
                    self.isUpdatingFromDelegate = true
                    self.parent.text = updatedText
                    self.isUpdatingFromDelegate = false
                }
                if let tv = self.textView {
                    _ = self.resolvedLineIndex(for: updatedText)
                    self.applyHighlights(to: tv)
                    self.applyFoldState(to: tv)
                    self.syncAccessoryUndoState(for: tv)
                }
            }
            parent.controller.onRefreshEditorVisuals = { [weak self] in
                guard let self, let tv = self.textView else { return }
                _ = self.resolvedLineIndex(for: tv.text ?? "")
                self.applyHighlights(to: tv)
                self.applyFoldState(to: tv)
                self.syncAccessoryUndoState(for: tv)
            }
            parent.controller.onRefreshFoldingLayout = { [weak self] in
                guard let self, let tv = self.textView else { return }
                self.applyFoldState(to: tv)
            }
            parent.controller.onRefreshSearchHighlights = { [weak self] in
                guard let self, let tv = self.textView else { return }
                self.applyHighlights(to: tv)
            }
            parent.controller.onPreviewScrollLineRequested = { [weak self] targetLine in
                guard let self, let tv = self.textView else { return }
                self.lastHandledPreviewScrollToken = self.parent.controller.previewScrollRequestToken
                self.scrollEditor(toLine: targetLine, in: tv)
            }
        }

        func applyHighlights(to textView: UITextView) {
            iOSSyntaxHighlightApplier.apply(
                to: textView,
                enabled: parent.isSyntaxHighlightingEnabled,
                searchMatches: parent.controller.isSearchBarVisible ? parent.controller.searchMatches : [],
                activeSearchMatchIndex: parent.controller.activeSearchMatchIndex
            )
        }

        // MARK: - Non-Destructive Glyph Folding (TextKit 1)

        func applyFoldState(to textView: AntiMarkiOSTextView) {
            let source = textView.text ?? ""
            let regions = parent.controller.foldRegions
            let collapsed = parent.controller.collapsedFoldLines
            let newRanges = MarkdownFoldAnalyzer.collapsedUTF16Ranges(
                in: source,
                regions: regions,
                collapsedStartLines: collapsed
            )
            let rangesChanged = (newRanges != collapsedUTF16Ranges)
            collapsedUTF16Ranges = newRanges
            foldLayoutDelegate.updateCollapsedRanges(newRanges)
            lastAppliedFoldRegions = regions
            lastAppliedCollapsedLines = collapsed

            let lineIndex = resolvedLineIndex(for: source)
            textView.foldRegions = regions
            textView.collapsedStartLines = collapsed
            textView.cursorLine = lineIndex.lineNumber(atUTF16Offset: textView.selectedRange.location)

            if rangesChanged {
                let fullRange = NSRange(location: 0, length: (source as NSString).length)
                if fullRange.length > 0 {
                    textView.layoutManager.invalidateGlyphs(
                        forCharacterRange: fullRange,
                        changeInLength: 0,
                        actualCharacterRange: nil
                    )
                    textView.layoutManager.invalidateLayout(
                        forCharacterRange: fullRange,
                        actualCharacterRange: nil
                    )
                    textView.layoutManager.ensureLayout(for: textView.textContainer)
                }
            }
            textView.refreshFoldOverlayDisplay()
        }

        func syncFoldDecorationsIfNeeded(to textView: AntiMarkiOSTextView) {
            if parent.controller.foldRegions != lastAppliedFoldRegions
                || parent.controller.collapsedFoldLines != lastAppliedCollapsedLines {
                applyFoldState(to: textView)
            }
        }

        // MARK: - Keyboard Accessory Bar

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

        // MARK: - Scroll-Sync Geometry

        static func computeScrollPosition(
            for textView: UITextView,
            lineIndex: iOSLineRangeIndex? = nil
        ) -> iOSScrollSyncPosition {
            let source = textView.text ?? ""
            let index = (lineIndex?.source == source ? lineIndex : nil) ?? iOSLineRangeIndex(source: source)
            let totalLines = index.totalLines
            let visibleHeight = textView.bounds.height
            let maxOffset = max(0, textView.contentSize.height - visibleHeight)
            let offsetY = textView.contentOffset.y

            guard !source.isEmpty else {
                return iOSScrollSyncPosition(exactLine: 1.0, totalLines: totalLines, isAtBottom: false)
            }
            if offsetY <= 1.0 {
                return iOSScrollSyncPosition(exactLine: 1.0, totalLines: totalLines, isAtBottom: false)
            }

            let isAtBottom = maxOffset > 0 && offsetY >= maxOffset - 2.0
            let layoutManager = textView.layoutManager
            let textContainer = textView.textContainer
            layoutManager.ensureLayout(for: textContainer)

            let visiblePoint = CGPoint(
                x: 0,
                y: max(0, offsetY - textView.textContainerInset.top)
            )
            let glyphIndex = layoutManager.glyphIndex(
                for: visiblePoint,
                in: textContainer,
                fractionOfDistanceThroughGlyph: nil
            )
            let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            let lineNum = index.lineNumber(atUTF16Offset: charIndex)

            var fraction = 0.0
            if glyphIndex < layoutManager.numberOfGlyphs {
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
                if lineRect.height > 0 {
                    fraction = min(max(Double((visiblePoint.y - lineRect.minY) / lineRect.height), 0.0), 0.999)
                }
            }

            return iOSScrollSyncPosition(
                exactLine: Double(lineNum) + fraction,
                totalLines: totalLines,
                isAtBottom: isAtBottom
            )
        }

        static func computeTargetOffsetY(
            forLine exactLine: Double,
            in textView: UITextView,
            lineIndex: iOSLineRangeIndex? = nil
        ) -> CGFloat {
            let source = textView.text ?? ""
            let maxOffset = max(0, textView.contentSize.height - textView.bounds.height)
            guard !source.isEmpty, maxOffset > 0 else { return 0 }
            if exactLine <= 1.02 { return 0 }

            let index = (lineIndex?.source == source ? lineIndex : nil) ?? iOSLineRangeIndex(source: source)
            guard !index.lineRanges.isEmpty else { return 0 }

            let wholeLine = max(1, Int(floor(exactLine)))
            let fraction = min(max(exactLine - Double(wholeLine), 0), 0.999)
            let clampedLine = min(wholeLine, index.lineRanges.count)
            guard let charRange = index.range(forLine: clampedLine) else { return 0 }

            let layoutManager = textView.layoutManager
            layoutManager.ensureLayout(for: textView.textContainer)
            let glyphRange = layoutManager.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
            guard glyphRange.location < layoutManager.numberOfGlyphs else {
                return maxOffset
            }

            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let targetY = textView.textContainerInset.top + lineRect.minY + (lineRect.height * CGFloat(fraction))
            return min(max(0, targetY), maxOffset)
        }

        func scrollEditor(toLine line: Double, in textView: UITextView) {
            guard !textView.isDragging, !textView.isDecelerating, !isUpdatingFromDelegate else { return }
            let index = resolvedLineIndex(for: textView.text ?? "")
            let targetY = Self.computeTargetOffsetY(forLine: line, in: textView, lineIndex: index)
            guard abs(textView.contentOffset.y - targetY) > 2.0 else { return }

            clearPreviewScrollGuardTask?.cancel()
            isApplyingPreviewScroll = true
            textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: targetY), animated: false)
            lastReportedScrollLine = line
            clearPreviewScrollGuardTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled else { return }
                self?.isApplyingPreviewScroll = false
            }
        }

        // MARK: - UIScrollViewDelegate & UITextViewDelegate

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let textView = scrollView as? UITextView else { return }
            guard !isApplyingPreviewScroll, !isUpdatingFromDelegate, !parent.controller.isSuppressingScrollSync else {
                return
            }
            // Only drive preview scroll when the user is actively scrolling the editor
            guard scrollView.isDragging || scrollView.isDecelerating || scrollView.isTracking else {
                return
            }
            let index = resolvedLineIndex(for: textView.text ?? "")
            let pos = Self.computeScrollPosition(for: textView, lineIndex: index)
            if abs(pos.exactLine - lastReportedScrollLine) >= 0.08 || pos.isAtBottom {
                lastReportedScrollLine = pos.exactLine
                parent.controller.notifyEditorScrolled(to: pos)
                parent.onScrollPositionChange?(pos)
            }
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            let source = textView.text ?? ""
            let fullLength = (source as NSString).length
            let isFullReplace = (range.location == 0 && range.length == fullLength)
            if !isFullReplace && !parent.controller.collapsedFoldLines.isEmpty {
                parent.controller.revealRangeIfCollapsed(range, in: source)
            }
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            guard textView.markedTextRange == nil,
                  !parent.controller.isApplyingProgrammaticEdit else { return }
            isUpdatingFromDelegate = true
            let currentText = textView.text ?? ""
            parent.text = currentText
            parent.controller.updateMetadata(for: currentText)
            parent.controller.updateSelection(textView.selectedRange)
            if let amTextView = textView as? AntiMarkiOSTextView {
                applyFoldState(to: amTextView)
            }
            syncAccessoryUndoState(for: textView)
            isUpdatingFromDelegate = false

            highlightTask?.cancel()
            highlightTask = Task { [weak self, weak textView] in
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, let self, let textView else { return }
                self.applyHighlights(to: textView)
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            let source = textView.text ?? ""
            let sel = textView.selectedRange
            if let amTextView = textView as? AntiMarkiOSTextView {
                let line = resolvedLineIndex(for: source).lineNumber(atUTF16Offset: sel.location)
                if amTextView.cursorLine != line {
                    amTextView.cursorLine = line
                    amTextView.refreshFoldOverlayDisplay()
                }
            }
            if !parent.controller.collapsedFoldLines.isEmpty {
                parent.controller.revealRangeIfCollapsed(sel, in: source)
            }
            parent.controller.updateSelection(sel)
            syncAccessoryUndoState(for: textView)
        }
    }
}
