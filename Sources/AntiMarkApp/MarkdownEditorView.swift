import AppKit
import CoreMarkdown
import os
import SwiftUI

/// Thread-safe TextKit 1 `NSLayoutManagerDelegate` that hides collapsed body UTF-16 ranges
/// by marking their glyphs `.null` purely at layout time without mutating `NSTextStorage`.
final class FoldLayoutManagerDelegate: NSObject, NSLayoutManagerDelegate {
    private let collapsedRangesLock = OSAllocatedUnfairLock<[NSRange]>(initialState: [])

    func updateCollapsedRanges(_ ranges: [NSRange]) {
        collapsedRangesLock.withLock { $0 = ranges }
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: NSFont,
        forGlyphRange glyphRange: NSRange
    ) -> Int {
        let ranges = collapsedRangesLock.withLock { $0 }
        guard !ranges.isEmpty, glyphRange.length > 0 else {
            return 0
        }
        let firstChar = charIndexes[0]
        let lastChar = charIndexes[glyphRange.length - 1]
        let overlapsAny = ranges.contains { range in
            range.location <= lastChar && (range.location + range.length) > firstChar
        }
        guard overlapsAny else { return 0 }

        var modifiedProps = Array(UnsafeBufferPointer(start: props, count: glyphRange.length))
        var changed = false
        for i in 0..<glyphRange.length {
            let charIndex = charIndexes[i]
            var isCollapsed = false
            for range in ranges {
                if charIndex < range.location { break }
                if charIndex < range.location + range.length {
                    isCollapsed = true
                    break
                }
            }
            if isCollapsed {
                modifiedProps[i] = .null
                changed = true
            }
        }
        guard changed else { return 0 }

        modifiedProps.withUnsafeBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else { return }
            layoutManager.setGlyphs(
                glyphs,
                properties: baseAddress,
                characterIndexes: charIndexes,
                font: aFont,
                forGlyphRange: glyphRange
            )
        }
        return glyphRange.length
    }
}

/// Custom `NSTextView` subclass that intercepts image-only `⌘V` pastes to persist them
/// into the Apple Notes `Attachments/` folder, handles Find actions, and renders an Apple-Notes-style
/// left fold gutter (`▸`/`▾`) + collapsed ellipsis badge (`⋯`) purely visually without mutating `textStorage`.
final class AntiMarkTextView: NSTextView {
    var onInterceptImagePaste: (() -> Bool)?
    var onFindAction: ((Int) -> Bool)?
    var onToggleFoldLine: ((Int) -> Void)?

    var foldRegions: [FoldRegion] = []
    var collapsedStartLines: Set<Int> = []
    var cursorLine: Int = 1
    var hoveredFoldLine: Int?

    private var foldTrackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = foldTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        foldTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let newHovered = foldableHeaderLine(atViewY: point.y)
        if newHovered != hoveredFoldLine {
            hoveredFoldLine = newHovered
            needsDisplay = true
        }
        super.mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredFoldLine != nil {
            hoveredFoldLine = nil
            needsDisplay = true
        }
        super.mouseExited(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let hitLine = hitTestFoldControl(at: point) {
            onToggleFoldLine?(hitLine)
            return
        }
        super.mouseDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawFoldIndicators(in: dirtyRect)
    }

    /// Returns the 1-based start line if `point` hits either a visible left gutter chevron
    /// or the visual `⋯` badge at the end of a collapsed header line.
    func hitTestFoldControl(at point: NSPoint) -> Int? {
        guard !foldRegions.isEmpty else { return nil }
        let hidden = MarkdownFoldAnalyzer.hiddenLineRanges(in: foldRegions, collapsedStartLines: collapsedStartLines)
        let lineRanges = MarkdownFoldAnalyzer.utf16LineRanges(in: string)

        for region in foldRegions {
            if MarkdownFoldAnalyzer.isLineHidden(region.startLine, in: hidden) { continue }
            guard let rects = headerGeometry(forStartLine: region.startLine, lineRanges: lineRanges) else {
                continue
            }
            if rects.gutterHitRect.contains(point) {
                return region.startLine
            }
            if collapsedStartLines.contains(region.startLine), rects.ellipsisRect.contains(point) {
                return region.startLine
            }
        }
        return nil
    }

    private func foldableHeaderLine(atViewY y: CGFloat) -> Int? {
        guard !foldRegions.isEmpty else { return nil }
        let hidden = MarkdownFoldAnalyzer.hiddenLineRanges(in: foldRegions, collapsedStartLines: collapsedStartLines)
        let lineRanges = MarkdownFoldAnalyzer.utf16LineRanges(in: string)

        for region in foldRegions {
            if MarkdownFoldAnalyzer.isLineHidden(region.startLine, in: hidden) { continue }
            guard let rects = headerGeometry(forStartLine: region.startLine, lineRanges: lineRanges) else {
                continue
            }
            if y >= rects.lineRect.minY - 2 && y <= rects.lineRect.maxY + 2 {
                return region.startLine
            }
        }
        return nil
    }

    private struct HeaderGeometry {
        let lineRect: NSRect
        let gutterHitRect: NSRect
        let chevronCenter: NSPoint
        let ellipsisRect: NSRect
    }

    private func headerGeometry(forStartLine startLine: Int, lineRanges: [NSRange]) -> HeaderGeometry? {
        guard let layoutManager else { return nil }
        let lineIdx = startLine - 1
        guard lineIdx >= 0, lineIdx < lineRanges.count else { return nil }
        let charIndex = lineRanges[lineIdx].location
        let totalUTF16 = (string as NSString).length
        guard charIndex < totalUTF16 else { return nil }

        layoutManager.ensureLayout(forCharacterRange: NSRange(location: charIndex, length: 1))
        let glyphIndex = layoutManager.glyphIndexForCharacter(at: charIndex)
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }

        let usedRect = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        guard usedRect.height > 0 else { return nil }

        let origin = textContainerOrigin
        let lineRect = NSRect(
            x: origin.x + usedRect.minX,
            y: origin.y + usedRect.minY,
            width: usedRect.width,
            height: usedRect.height
        )
        let gutterWidth = max(24, origin.x + 2)
        let gutterHitRect = NSRect(x: 0, y: lineRect.minY - 1, width: gutterWidth, height: lineRect.height + 2)
        let chevronCenter = NSPoint(x: max(12, origin.x - 12), y: lineRect.midY)
        let ellipsisHeight = min(16.0, max(12.0, lineRect.height - 4.0))
        let ellipsisRect = NSRect(
            x: lineRect.maxX + 8,
            y: lineRect.midY - ellipsisHeight / 2.0,
            width: 24,
            height: ellipsisHeight
        )
        return HeaderGeometry(
            lineRect: lineRect,
            gutterHitRect: gutterHitRect,
            chevronCenter: chevronCenter,
            ellipsisRect: ellipsisRect
        )
    }

    private func drawFoldIndicators(in dirtyRect: NSRect) {
        guard !foldRegions.isEmpty else { return }
        let hidden = MarkdownFoldAnalyzer.hiddenLineRanges(in: foldRegions, collapsedStartLines: collapsedStartLines)
        let lineRanges = MarkdownFoldAnalyzer.utf16LineRanges(in: string)

        for region in foldRegions {
            if MarkdownFoldAnalyzer.isLineHidden(region.startLine, in: hidden) { continue }
            guard let geom = headerGeometry(forStartLine: region.startLine, lineRanges: lineRanges) else {
                continue
            }
            let combinedBand = NSRect(
                x: 0,
                y: geom.lineRect.minY - 2,
                width: bounds.width,
                height: geom.lineRect.height + 4
            )
            guard combinedBand.intersects(dirtyRect) else { continue }

            let isCollapsed = collapsedStartLines.contains(region.startLine)
            let isExpandedVisible = (cursorLine == region.startLine || hoveredFoldLine == region.startLine)
            guard isCollapsed || isExpandedVisible else { continue }

            drawChevron(at: geom.chevronCenter, collapsed: isCollapsed)

            if isCollapsed {
                drawCollapsedEllipsis(in: geom.ellipsisRect)
            }
        }
    }

    private func drawChevron(at center: NSPoint, collapsed: Bool) {
        let path = NSBezierPath()
        let halfW: CGFloat = 3.6
        let halfH: CGFloat = 3.2
        if collapsed {
            // Right-pointing triangle (▸)
            path.move(to: NSPoint(x: center.x - halfH + 0.5, y: center.y - halfW))
            path.line(to: NSPoint(x: center.x + halfH + 0.5, y: center.y))
            path.line(to: NSPoint(x: center.x - halfH + 0.5, y: center.y + halfW))
        } else {
            // Down-pointing triangle (▾)
            path.move(to: NSPoint(x: center.x - halfW, y: center.y - halfH + 0.5))
            path.line(to: NSPoint(x: center.x + halfW, y: center.y - halfH + 0.5))
            path.line(to: NSPoint(x: center.x, y: center.y + halfH + 0.5))
        }
        path.close()
        let color: NSColor = collapsed ? .controlAccentColor : .secondaryLabelColor
        color.withAlphaComponent(collapsed ? 0.95 : 0.72).setFill()
        path.fill()
    }

    private func drawCollapsedEllipsis(in rect: NSRect) {
        let pill = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
        NSColor.quaternaryLabelColor.withAlphaComponent(0.35).setFill()
        pill.fill()
        NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
        pill.lineWidth = 0.75
        pill.stroke()

        let dotRadius: CGFloat = 1.25
        let dotColor = NSColor.secondaryLabelColor.withAlphaComponent(0.85)
        dotColor.setFill()
        for offset in [-4.5, 0.0, 4.5] as [CGFloat] {
            let dotRect = NSRect(
                x: rect.midX + offset - dotRadius,
                y: rect.midY - dotRadius,
                width: dotRadius * 2,
                height: dotRadius * 2
            )
            NSBezierPath(ovalIn: dotRect).fill()
        }
    }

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
        textView.textContainerInset = NSSize(width: 28, height: 20)
        textView.font = Coordinator.baseFont
        textView.textColor = .labelColor
        textView.typingAttributes = Coordinator.baseTypingAttributes
        textView.setAccessibilityIdentifier("markdownEditor")
        textView.setAccessibilityLabel("Markdown Source Editor")

        // Force deterministic TextKit 1 layout manager and attach fold delegate
        textView.layoutManager?.delegate = context.coordinator.foldLayoutDelegate

        textView.delegate = context.coordinator
        textView.onToggleFoldLine = { [weak coordinator = context.coordinator] line in
            coordinator?.parent.controller.toggleFold(atStartLine: line)
        }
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
        controller.onRefreshFoldingLayout = { [weak coordinator = context.coordinator, weak textView] in
            guard let coordinator, let textView else { return }
            coordinator.applyFoldState(to: textView)
        }
        textView.string = text
        context.coordinator.applySyntaxHighlighting(to: textView)
        context.coordinator.applyFoldState(to: textView)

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
            context.coordinator.applyFoldState(to: textView)
        } else {
            context.coordinator.syncFoldDecorationsIfNeeded(to: textView)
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

        let foldLayoutDelegate = FoldLayoutManagerDelegate()
        private let engine = MarkdownEngine()
        private var collapsedUTF16Ranges: [NSRange] = []
        private var lastAppliedCollapsedLines: Set<Int> = []
        private var lastAppliedFoldRegions: [FoldRegion] = []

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
            let updatedText = textView.string
            parent.text = updatedText
            parent.controller.syncFoldRegions(for: updatedText)
            applySyntaxHighlighting(to: textView)
            if let amTextView = textView as? AntiMarkTextView {
                applyFoldState(to: amTextView)
            }
            isEditingFromUser = false
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let amTextView = notification.object as? AntiMarkTextView else { return }
            let source = amTextView.string
            let sel = amTextView.selectedRange()
            let line = MarkdownLineMapper.lineNumber(atUTF16Offset: sel.location, in: source)
            if amTextView.cursorLine != line {
                amTextView.cursorLine = line
                amTextView.needsDisplay = true
            }
            if !parent.controller.collapsedFoldLines.isEmpty {
                parent.controller.revealRangeIfCollapsed(sel, in: source)
            }
        }

        func textView(
            _ textView: NSTextView,
            shouldChangeTextIn affectedCharRange: NSRange,
            replacementString: String?
        ) -> Bool {
            let source = textView.string
            let fullLength = (source as NSString).length
            // Full-document replacements (e.g. Replace All, Clean Up, Formatting) preserve & remap folds cleanly.
            // Partial user edits touching a hidden body auto-reveal the collapsed section to prevent blind deletion.
            let isFullReplace = (affectedCharRange.location == 0 && affectedCharRange.length == fullLength)
            if !isFullReplace && !parent.controller.collapsedFoldLines.isEmpty {
                parent.controller.revealRangeIfCollapsed(affectedCharRange, in: source)
            }
            return true
        }

        // MARK: - TextKit 1 Non-Destructive Glyph Folding

        func applyFoldState(to textView: AntiMarkTextView) {
            let source = textView.string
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

            textView.foldRegions = regions
            textView.collapsedStartLines = collapsed
            textView.cursorLine = MarkdownLineMapper.lineNumber(
                atUTF16Offset: textView.selectedRange().location,
                in: source
            )

            if rangesChanged, let layoutManager = textView.layoutManager {
                let fullRange = NSRange(location: 0, length: (source as NSString).length)
                if fullRange.length > 0 {
                    layoutManager.invalidateGlyphs(forCharacterRange: fullRange, changeInLength: 0, actualCharacterRange: nil)
                    layoutManager.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
                    if let container = textView.textContainer {
                        layoutManager.ensureLayout(for: container)
                    }
                }
            }
            textView.needsDisplay = true
        }

        func syncFoldDecorationsIfNeeded(to textView: AntiMarkTextView) {
            if parent.controller.foldRegions != lastAppliedFoldRegions
                || parent.controller.collapsedFoldLines != lastAppliedCollapsedLines {
                applyFoldState(to: textView)
            }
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
