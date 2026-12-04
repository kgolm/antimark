import AppKit
import CoreMarkdown
import SwiftUI

/// Custom `NSTextView` subclass that intercepts image-only `⌘V` pastes to persist them
/// into the Apple Notes `Attachments/` folder while keeping plain text pastes untouched.
final class AntiMarkTextView: NSTextView {
    var onInterceptImagePaste: (() -> Bool)?
    var onFindAction: ((Int) -> Bool)?

    override func paste(_ sender: Any?) {
        if let onInterceptImagePaste, onInterceptImagePaste() {
            return
        }
        super.paste(sender)
    }

    override func performFindPanelAction(_ sender: Any?) {
        let tag = (sender as? NSMenuItem)?.tag ?? (sender as? NSControl)?.tag ?? 1
        if let onFindAction, onFindAction(tag) {
            return
        }
        super.performFindPanelAction(sender)
    }

    override func performTextFinderAction(_ sender: Any?) {
        let tag = (sender as? NSMenuItem)?.tag ?? (sender as? NSControl)?.tag ?? 1
        if let onFindAction, onFindAction(tag) {
            return
        }
        super.performTextFinderAction(sender)
    }
}

/// Native AppKit `NSTextView` Markdown source editor with subtle syntax highlighting,
/// disabled smart-quote/dash substitutions (safe for Markdown & AI agent files),
/// and proportional scroll reporting for synchronized live preview.
struct MarkdownEditorView: NSViewRepresentable {
    @Binding var text: String
    let fileURL: URL?
    let controller: EditorSessionController
    var onScrollPositionChange: (ScrollSyncPosition) -> Void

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
        textView.usesFindBar = false
        textView.isIncrementalSearchingEnabled = false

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
        textView.onFindAction = { [weak coordinator = context.coordinator] tag in
            guard let coordinator else { return false }
            let ctrl = coordinator.parent.controller
            switch tag {
            case 1: // showFindInterface
                ctrl.presentSearchBar(withReplace: false)
                return true
            case 12: // showReplaceInterface
                ctrl.presentSearchBar(withReplace: true)
                return true
            case 2: // nextMatch
                ctrl.findNextMatch()
                return true
            case 3: // previousMatch
                ctrl.findPreviousMatch()
                return true
            default:
                return false
            }
        }
        controller.onRefreshSearchHighlights = { [weak coordinator = context.coordinator, weak textView] in
            guard let coordinator, let textView else { return }
            coordinator.applySyntaxHighlighting(to: textView)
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
            guard let scrollView, let textView else { return }
            let position = Self.computeScrollPosition(scrollView: scrollView, textView: textView)
            parent.onScrollPositionChange(position)
        }

        static func computeScrollPosition(scrollView: NSScrollView, textView: NSTextView) -> ScrollSyncPosition {
            let source = textView.string
            let totalLines = MarkdownLineMapper.totalLineCount(in: source)
            let clipBounds = scrollView.contentView.bounds
            let maxOffset = max(0, textView.bounds.height - clipBounds.height)

            guard !source.isEmpty,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer else {
                return ScrollSyncPosition(exactLine: 1.0, totalLines: totalLines, isAtBottom: false)
            }

            if clipBounds.origin.y <= 1.0 {
                return ScrollSyncPosition(exactLine: 1.0, totalLines: totalLines, isAtBottom: false)
            }

            let isAtBottom = maxOffset > 0 && clipBounds.origin.y >= maxOffset - 2.0
            let containerOrigin = textView.textContainerOrigin
            let visiblePoint = NSPoint(
                x: 0,
                y: max(0, clipBounds.origin.y - containerOrigin.y)
            )
            let glyphIndex = layoutManager.glyphIndex(
                for: visiblePoint,
                in: textContainer,
                fractionOfDistanceThroughGlyph: nil
            )
            let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            let lineNum = MarkdownLineMapper.lineNumber(atUTF16Offset: charIndex, in: source)

            var fraction = 0.0
            if glyphIndex < layoutManager.numberOfGlyphs {
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
                if lineRect.height > 0 {
                    fraction = min(max(Double((visiblePoint.y - lineRect.minY) / lineRect.height), 0.0), 0.999)
                }
            }

            return ScrollSyncPosition(
                exactLine: Double(lineNum) + fraction,
                totalLines: totalLines,
                isAtBottom: isAtBottom
            )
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
                case .yamlFrontmatterDelimiter:
                    textStorage.addAttributes([
                        .foregroundColor: NSColor.systemPurple,
                        .font: Self.boldFont
                    ], range: token.range)
                case .yamlKey:
                    textStorage.addAttributes([
                        .foregroundColor: NSColor.systemTeal,
                        .font: Self.boldFont
                    ], range: token.range)
                case .yamlValue:
                    textStorage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: token.range)
                case .yamlComment:
                    textStorage.addAttributes([
                        .foregroundColor: NSColor.secondaryLabelColor,
                        .font: italicFont
                    ], range: token.range)
                case .xmlPromptTag:
                    textStorage.addAttributes([
                        .foregroundColor: NSColor.systemIndigo,
                        .font: Self.boldFont
                    ], range: token.range)
                }
            }

            if parent.controller.isSearchBarVisible && !parent.controller.searchMatches.isEmpty {
                let matchBg = NSColor.systemYellow.withAlphaComponent(0.28)
                let activeBg = NSColor.systemOrange.withAlphaComponent(0.45)
                for (idx, matchRange) in parent.controller.searchMatches.enumerated()
                where matchRange.location >= 0 && matchRange.location + matchRange.length <= fullRange.length && matchRange.length > 0 {
                    let bg = (parent.controller.activeSearchMatchIndex == idx) ? activeBg : matchBg
                    textStorage.addAttribute(.backgroundColor, value: bg, range: matchRange)
                }
            }

            textStorage.endEditing()
            textView.typingAttributes = Self.baseTypingAttributes
        }
    }
}
