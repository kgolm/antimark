import CoreMarkdown
import os
import UIKit

/// Represents the source editor's exact top visible line position for anchor-based Split View scroll sync.
struct iOSScrollSyncPosition: Equatable, Sendable {
    var exactLine: Double
    var totalLines: Int
    var isAtBottom: Bool

    static let top = iOSScrollSyncPosition(exactLine: 1.0, totalLines: 1, isAtBottom: false)
}

/// Cached UTF-16 line-range index providing `O(1)` total-line / line-range lookups and
/// `O(log N)` UTF-16 offset -> 1-based line-number resolution without full-document scans on scroll ticks.
struct iOSLineRangeIndex: Equatable, Sendable {
    let source: String
    let lineRanges: [NSRange]

    init(source: String) {
        self.source = source
        self.lineRanges = MarkdownFoldAnalyzer.utf16LineRanges(in: source)
    }

    var totalLines: Int {
        max(1, lineRanges.count)
    }

    func range(forLine lineNumber: Int) -> NSRange? {
        let idx = lineNumber - 1
        guard idx >= 0, idx < lineRanges.count else { return nil }
        return lineRanges[idx]
    }

    func lineNumber(atUTF16Offset offset: Int) -> Int {
        guard !lineRanges.isEmpty else { return 1 }
        let clamped = max(0, offset)
        var low = 0
        var high = lineRanges.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let range = lineRanges[mid]
            let end = range.location + range.length
            if clamped < range.location {
                high = mid - 1
            } else if clamped >= end {
                low = mid + 1
            } else {
                return mid + 1
            }
        }
        return lineRanges.count
    }
}

/// Thread-safe TextKit 1 `NSLayoutManagerDelegate` for `AntiMarkiOS` that hides collapsed body
/// UTF-16 ranges by marking their glyphs `.null` purely at layout time without mutating `NSTextStorage`.
final class iOSFoldLayoutManagerDelegate: NSObject, NSLayoutManagerDelegate {
    private let collapsedRangesLock = OSAllocatedUnfairLock<[NSRange]>(initialState: [])

    func updateCollapsedRanges(_ ranges: [NSRange]) {
        collapsedRangesLock.withLock { $0 = ranges }
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
        characterIndexes charIndexes: UnsafePointer<Int>,
        font aFont: UIFont,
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

/// Transparent touch overlay mounted inside `AntiMarkiOSTextView` that renders fold chevrons (`⌄`/`›`)
/// in the left gutter and clamped ellipsis pills (`⋯`) on collapsed headers without ever touching
/// `NSTextStorage`. Passes all non-chevron touches straight through to native text selection/scrolling.
final class iOSFoldIndicatorOverlayView: UIView {
    weak var owner: AntiMarkiOSTextView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let owner, !isHidden, alpha > 0.01 else { return nil }
        let ownerPoint = convert(point, to: owner)
        return owner.hitTestFoldControl(at: ownerPoint) != nil ? self : nil
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard let owner else { return }
        let ownerPoint = recognizer.location(in: owner)
        if let hitLine = owner.hitTestFoldControl(at: ownerPoint) {
            owner.onToggleFoldLine?(hitLine)
        }
    }

    override func draw(_ rect: CGRect) {
        guard let owner, let ctx = UIGraphicsGetCurrentContext() else { return }
        let origin = frame.origin
        ctx.saveGState()
        ctx.translateBy(x: -origin.x, y: -origin.y)
        let contentDirtyRect = rect.offsetBy(dx: origin.x, dy: origin.y)
        owner.drawFoldIndicators(in: contentDirtyRect)
        ctx.restoreGState()
    }
}

/// Lossless TextKit-1 `UITextView` subclass supporting touch-interactive Markdown section & XML prompt
/// folding purely at the visual/layout layer without mutating underlying text, Undo stack, or dirty state.
final class AntiMarkiOSTextView: UITextView {
    private static let layoutLogger = Logger(subsystem: "de.antimark.ios", category: "ShareEditor")

    var onToggleFoldLine: ((Int) -> Void)?

    var foldRegions: [FoldRegion] = [] {
        didSet {
            if foldRegions != oldValue {
                invalidateFoldCache()
            }
        }
    }
    var collapsedStartLines: Set<Int> = [] {
        didSet {
            if collapsedStartLines != oldValue {
                invalidateFoldCache()
            }
        }
    }
    var cursorLine: Int = 1

    let foldOverlayView = iOSFoldIndicatorOverlayView(frame: .zero)

    private var cachedLineIndex: iOSLineRangeIndex?
    private var cachedHiddenLineRanges: [ClosedRange<Int>]?
    private var lastLaidOutBoundsSize: CGSize = .zero

    init() {
        super.init(frame: .zero, textContainer: nil)
        // Force TextKit 1 (`layoutManager`) by touching `self.layoutManager` during init?
        // Note: use `AntiMarkiOSTextView.makeTextKit1()` factory so TextKit 1 is guaranteed on iOS 16–26.
        configureFoldOverlay()
    }

    private init(textKit1Container: NSTextContainer) {
        super.init(frame: .zero, textContainer: textKit1Container)
        configureFoldOverlay()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Creates a `AntiMarkiOSTextView` backed explicitly by TextKit 1 (`NSLayoutManager`) so
    /// `iOSFoldLayoutManagerDelegate` can hide folded body glyphs non-destructively.
    static func makeTextKit1() -> AntiMarkiOSTextView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let textContainer = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)
        storage.addLayoutManager(layoutManager)
        return AntiMarkiOSTextView(textKit1Container: textContainer)
    }

    private func configureFoldOverlay() {
        foldOverlayView.owner = self
        foldOverlayView.layer.zPosition = 10
        addSubview(foldOverlayView)
    }

    private func invalidateFoldCache() {
        cachedHiddenLineRanges = nil
    }

    func updateCachedLineIndex(_ lineIndex: iOSLineRangeIndex) {
        cachedLineIndex = lineIndex
    }

    private func resolvedLineIndex(for source: String) -> iOSLineRangeIndex {
        if let cachedLineIndex, cachedLineIndex.source == source {
            return cachedLineIndex
        }
        let fresh = iOSLineRangeIndex(source: source)
        cachedLineIndex = fresh
        return fresh
    }

    private func resolvedHiddenLineRanges() -> [ClosedRange<Int>] {
        if let cachedHiddenLineRanges {
            return cachedHiddenLineRanges
        }
        let computed = MarkdownFoldAnalyzer.hiddenLineRanges(
            in: foldRegions,
            collapsedStartLines: collapsedStartLines
        )
        cachedHiddenLineRanges = computed
        return computed
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !isHidden, isUserInteractionEnabled, alpha > 0.01,
           hitTestFoldControl(at: point) != nil {
            return foldOverlayView
        }
        return super.hitTest(point, with: event)
    }

    override func layoutSubviews() {
        let previousSize = lastLaidOutBoundsSize
        super.layoutSubviews()
        let currentSize = bounds.size
        if currentSize.width > 2, currentSize.height > 2,
           abs(currentSize.width - previousSize.width) > 0.5 || abs(currentSize.height - previousSize.height) > 0.5 {
            lastLaidOutBoundsSize = currentSize
            // When transitioning out of an initial 0x0 / 1x1 cold-start GeometryReader mount
            // (e.g. iPadOS Windowed Mode), force TextKit 1 to recompute line wrapping at full width.
            if previousSize.width <= 2, textStorage.length > 0 {
                let fullRange = NSRange(location: 0, length: textStorage.length)
                layoutManager.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
                layoutManager.ensureLayout(for: textContainer)
            }
            if previousSize.width <= 2 || previousSize.height <= 2 {
                Self.layoutLogger.debug(
                    "editor layout recovered from tiny bounds previous=\(previousSize.width, privacy: .public)x\(previousSize.height, privacy: .public) current=\(currentSize.width, privacy: .public)x\(currentSize.height, privacy: .public) textStorage=\(self.textStorage.length, privacy: .public) hidden=\(self.isHidden, privacy: .public)"
                )
            }
            syncFoldOverlayFrame(forceRedraw: true)
        } else {
            syncFoldOverlayFrame()
        }
    }

    func refreshFoldOverlayDisplay() {
        syncFoldOverlayFrame(forceRedraw: true)
    }

    private func syncFoldOverlayFrame(forceRedraw: Bool = false) {
        if foldOverlayView.superview !== self {
            addSubview(foldOverlayView)
        }
        let shouldHide = foldRegions.isEmpty || bounds.width <= 0 || bounds.height <= 0
        if foldOverlayView.isHidden != shouldHide {
            foldOverlayView.isHidden = shouldHide
        }
        guard !shouldHide else { return }

        // Scope the overlay strictly to the visible viewport (`bounds` + `contentOffset`) so the
        // CALayer backing store stays bounded by screen dimensions and never exceeds Metal's
        // texture limit on long documents at @3x scale.
        let targetFrame = CGRect(
            x: contentOffset.x.rounded(.down),
            y: contentOffset.y.rounded(.down),
            width: bounds.width.rounded(.up),
            height: bounds.height.rounded(.up)
        )
        let frameChanged = abs(foldOverlayView.frame.origin.x - targetFrame.origin.x) > 0.5
            || abs(foldOverlayView.frame.origin.y - targetFrame.origin.y) > 0.5
            || abs(foldOverlayView.frame.width - targetFrame.width) > 0.5
            || abs(foldOverlayView.frame.height - targetFrame.height) > 0.5
        if frameChanged {
            foldOverlayView.frame = targetFrame
        }
        if frameChanged || forceRedraw {
            foldOverlayView.setNeedsDisplay()
        }
    }

    // MARK: - Fold Geometry & Drawing

    struct RenderedFoldControl {
        let startLine: Int
        let chevronHitRect: CGRect
        let chevronDrawRect: CGRect
        let ellipsisPillRect: CGRect?
        let isCollapsed: Bool
    }

    func hitTestFoldControl(at point: CGPoint) -> Int? {
        let hitBand = CGRect(x: bounds.minX, y: point.y - 32, width: max(bounds.width, 1), height: 64)
        for control in visibleFoldControls(inVisibleRect: hitBand) {
            if control.chevronHitRect.contains(point) {
                return control.startLine
            }
            if let pill = control.ellipsisPillRect, pill.contains(point) {
                return control.startLine
            }
        }
        return nil
    }

    func drawFoldIndicators(in dirtyRect: CGRect) {
        guard !foldRegions.isEmpty, let ctx = UIGraphicsGetCurrentContext() else { return }
        let controls = visibleFoldControls(inVisibleRect: dirtyRect)
        guard !controls.isEmpty else { return }

        ctx.saveGState()
        for control in controls {
            let color: UIColor = control.isCollapsed
                ? UIColor.tintColor
                : UIColor.tertiaryLabel

            // Draw crisp vector chevron (`⌄` expanded, `›` collapsed)
            let box = control.chevronDrawRect
            let path = UIBezierPath()
            path.lineWidth = 1.65
            path.lineCapStyle = .round
            path.lineJoinStyle = .round

            if control.isCollapsed {
                path.move(to: CGPoint(x: box.minX + 3.5, y: box.minY + 2.0))
                path.addLine(to: CGPoint(x: box.maxX - 3.0, y: box.midY))
                path.addLine(to: CGPoint(x: box.minX + 3.5, y: box.maxY - 2.0))
            } else {
                path.move(to: CGPoint(x: box.minX + 2.0, y: box.minY + 3.5))
                path.addLine(to: CGPoint(x: box.midX, y: box.maxY - 3.0))
                path.addLine(to: CGPoint(x: box.maxX - 2.0, y: box.minY + 3.5))
            }
            color.setStroke()
            path.stroke()

            if let pillRect = control.ellipsisPillRect {
                // Opaque backdrop prevents visual overlap with long header text
                let backdrop = UIBezierPath(roundedRect: pillRect.insetBy(dx: -1.5, dy: -1), cornerRadius: 5)
                UIColor.systemBackground.setFill()
                backdrop.fill()

                let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: 4.5)
                UIColor.secondarySystemFill.setFill()
                pillPath.fill()

                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 12, weight: .semibold),
                    .foregroundColor: UIColor.secondaryLabel
                ]
                let ellipsis: NSString = "⋯"
                let textSize = ellipsis.size(withAttributes: attrs)
                let drawPoint = CGPoint(
                    x: pillRect.midX - textSize.width / 2,
                    y: pillRect.midY - textSize.height / 2
                )
                ellipsis.draw(at: drawPoint, withAttributes: attrs)
            }
        }
        ctx.restoreGState()
    }

    func visibleFoldControls(inVisibleRect visibleRect: CGRect? = nil) -> [RenderedFoldControl] {
        guard !foldRegions.isEmpty else { return [] }
        let source = text ?? ""
        guard !source.isEmpty else { return [] }

        let lm = layoutManager
        let lineIndex = resolvedLineIndex(for: source)
        let hiddenRanges = resolvedHiddenLineRanges()

        let inset = textContainerInset
        let viewportWidth = bounds.width
        let effectiveRect = visibleRect ?? CGRect(origin: contentOffset, size: bounds.size)
        let minVisibleY = effectiveRect.minY - 48
        let maxVisibleY = effectiveRect.maxY + 48

        var controls: [RenderedFoldControl] = []
        controls.reserveCapacity(min(foldRegions.count, 32))

        for region in foldRegions {
            if MarkdownFoldAnalyzer.isLineHidden(region.startLine, in: hiddenRanges) {
                continue
            }
            guard let charRange = lineIndex.range(forLine: region.startLine),
                  charRange.length > 0 else { continue }

            let glyphRange = lm.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }

            let lineRect = lm.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let midY = inset.top + lineRect.midY
            if midY < minVisibleY {
                continue
            }
            if midY > maxVisibleY {
                break
            }

            let usedRect = lm.lineFragmentUsedRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let chevronSize: CGFloat = 12
            let chevronX = max(5, (inset.left - chevronSize) / 2 - 1)
            let chevronDrawRect = CGRect(
                x: chevronX,
                y: midY - chevronSize / 2,
                width: chevronSize,
                height: chevronSize
            )
            // Keep a clean horizontal buffer between the left-gutter hit target and the first text glyph
            // (text begins at `inset.left + textContainer.lineFragmentPadding`, ~37 pt when inset.left == 32).
            let hitWidth = max(24, min(inset.left - 2, inset.left + textContainer.lineFragmentPadding - 6))
            let chevronHitRect = CGRect(
                x: 0,
                y: midY - 14,
                width: hitWidth,
                height: 28
            )

            let isCollapsed = collapsedStartLines.contains(region.startLine)
            var pillRect: CGRect?
            if isCollapsed {
                let pillWidth: CGFloat = 24
                let pillHeight: CGFloat = 16
                let desiredX = inset.left + usedRect.maxX + 6
                let maxX = max(inset.left + 20, viewportWidth - inset.right - pillWidth)
                let clampedX = min(desiredX, maxX)
                pillRect = CGRect(
                    x: clampedX,
                    y: midY - pillHeight / 2,
                    width: pillWidth,
                    height: pillHeight
                )
            }

            controls.append(
                RenderedFoldControl(
                    startLine: region.startLine,
                    chevronHitRect: chevronHitRect,
                    chevronDrawRect: chevronDrawRect,
                    ellipsisPillRect: pillRect,
                    isCollapsed: isCollapsed
                )
            )
        }
        return controls
    }
}
