import AppKit
import CoreMarkdown
import SwiftUI

/// Custom `NSTextView` subclass that intercepts image-only `⌘V` pastes to persist them
/// into the Apple Notes `Attachments/` folder while keeping plain text pastes untouched.
final class AntiMarkTextView: NSTextView {
    var onInterceptImagePaste: (() -> Bool)?

    override func paste(_ sender: Any?) {
        if let onInterceptImagePaste, onInterceptImagePaste() {
            return
        }
        super.paste(sender)
    }
}

/// Native AppKit `NSTextView` Markdown source editor with subtle syntax highlighting,
/// disabled smart-quote/dash substitutions (safe for Markdown & AI agent files),
/// and proportional scroll reporting for synchronized live preview.
struct MarkdownEditorView: NSViewRepresentable {
    @Binding var text: String
    let fileURL: URL?
    let controller: EditorSessionController
    var onScrollRatioChange: (Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = AntiMarkTextView()
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true

        // Disable macOS smart substitutions that corrupt Markdown syntax and code fences
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false

        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 20, height: 20)
        textView.font = Coordinator.baseFont
        textView.textColor = .labelColor
        textView.typingAttributes = Coordinator.baseTypingAttributes
        textView.setAccessibilityIdentifier("markdownEditor")
        textView.setAccessibilityLabel("Markdown Source Editor")

        textView.delegate = context.coordinator
        textView.onInterceptImagePaste = { [weak coordinator = context.coordinator] in
            guard let coordinator else { return false }
            return coordinator.parent.controller.handleImagePasteIfApplicable(
                documentText: coordinator.parent.$text,
                fileURL: coordinator.parent.fileURL
            )
        }
        textView.string = text
        context.coordinator.applySyntaxHighlighting(to: textView)

        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.scrollBoundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        controller.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        controller.textView = textView

        if !context.coordinator.isEditingFromUser && textView.string != text {
            let previousRange = textView.selectedRange()
            textView.string = text
            let newLength = (text as NSString).length
            let safeLoc = min(previousRange.location, newLength)
            let safeLen = min(previousRange.length, newLength - safeLoc)
            textView.setSelectedRange(NSRange(location: safeLoc, length: safeLen))
            context.coordinator.applySyntaxHighlighting(to: textView)
        }
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditorView
        weak var textView: AntiMarkTextView?
        weak var scrollView: NSScrollView?
        var isEditingFromUser = false

        private let engine = MarkdownEngine()

        static let baseFont = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
        static let boldFont = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .bold)
        static let h1Font = NSFont.monospacedSystemFont(ofSize: 17.5, weight: .bold)
        static let h2Font = NSFont.monospacedSystemFont(ofSize: 15.5, weight: .bold)
        static let h3Font = NSFont.monospacedSystemFont(ofSize: 14.5, weight: .semibold)
        static let codeFont = NSFont.monospacedSystemFont(ofSize: 13.0, weight: .regular)

        static var baseParagraphStyle: NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 4
            return style
        }

        static var baseTypingAttributes: [NSAttributedString.Key: Any] {
            [
                .font: baseFont,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: baseParagraphStyle
            ]
        }

        init(parent: MarkdownEditorView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            isEditingFromUser = true
            parent.text = textView.string
            applySyntaxHighlighting(to: textView)
            isEditingFromUser = false
        }

        @objc func scrollBoundsDidChange(_ notification: Notification) {
            guard !parent.controller.isSuppressingScrollSync else { return }
            guard let scrollView, let documentView = scrollView.documentView else { return }
            let clipBounds = scrollView.contentView.bounds
            let maxOffset = max(0, documentView.bounds.height - clipBounds.height)
            guard maxOffset > 0 else {
                parent.onScrollRatioChange(0)
                return
            }
            let ratio = min(max(Double(clipBounds.origin.y / maxOffset), 0), 1)
            parent.onScrollRatioChange(ratio)
        }

        func applySyntaxHighlighting(to textView: NSTextView) {
            guard let textStorage = textView.textStorage else { return }
            let source = textView.string
            let fullRange = NSRange(location: 0, length: (source as NSString).length)
            guard fullRange.length > 0 else {
                textView.typingAttributes = Self.baseTypingAttributes
                return
            }

            let tokens = engine.syntaxTokens(in: source)
            let italicFont = NSFontManager.shared.convert(Self.baseFont, toHaveTrait: .italicFontMask)
            let codeBackground = NSColor.quaternaryLabelColor.withAlphaComponent(0.28)
            let tagColor = NSColor.systemOrange

            textStorage.beginEditing()
            textStorage.setAttributes(Self.baseTypingAttributes, range: fullRange)

            for token in tokens {
                guard token.range.location >= 0,
                      token.range.location + token.range.length <= fullRange.length,
                      token.range.length > 0 else {
                    continue
                }
                switch token.kind {
                case .heading1:
                    textStorage.addAttributes([.font: Self.h1Font, .foregroundColor: NSColor.labelColor], range: token.range)
                case .heading2:
                    textStorage.addAttributes([.font: Self.h2Font, .foregroundColor: NSColor.labelColor], range: token.range)
                case .heading3:
                    textStorage.addAttributes([.font: Self.h3Font, .foregroundColor: NSColor.labelColor], range: token.range)
                case .headingOther:
                    textStorage.addAttributes([.font: Self.boldFont, .foregroundColor: NSColor.labelColor], range: token.range)
                case .syntaxMarker, .tableDelimiter:
                    textStorage.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: token.range)
                case .bold:
                    textStorage.addAttribute(.font, value: Self.boldFont, range: token.range)
                case .italic:
                    textStorage.addAttribute(.font, value: italicFont, range: token.range)
                case .strikethrough:
                    textStorage.addAttributes([
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .foregroundColor: NSColor.secondaryLabelColor
                    ], range: token.range)
                case .inlineCode:
                    textStorage.addAttributes([
                        .font: Self.codeFont,
                        .backgroundColor: codeBackground
                    ], range: token.range)
                case .codeBlock:
                    textStorage.addAttributes([
                        .font: Self.codeFont,
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .backgroundColor: codeBackground
                    ], range: token.range)
                case .blockquote:
                    textStorage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: token.range)
                case .listMarker:
                    textStorage.addAttribute(.foregroundColor, value: NSColor.systemBlue, range: token.range)
                case .checkboxUnchecked:
                    textStorage.addAttribute(.foregroundColor, value: NSColor.systemOrange, range: token.range)
                case .checkboxChecked:
                    textStorage.addAttribute(.foregroundColor, value: NSColor.systemGreen, range: token.range)
                case .linkText:
                    textStorage.addAttribute(.foregroundColor, value: NSColor.linkColor, range: token.range)
                case .linkURL:
                    textStorage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: token.range)
                case .appleTag:
                    textStorage.addAttributes([
                        .foregroundColor: tagColor,
                        .font: Self.boldFont
                    ], range: token.range)
                }
            }

            textStorage.endEditing()
            textView.typingAttributes = Self.baseTypingAttributes
        }
    }
}
