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
        return owner.hitTestFoldControl(at: point) != nil ? self : nil
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard let owner else { return }
        let pt = recognizer.location(in: self)
        if let hitLine = owner.hitTestFoldControl(at: pt) {
            owner.onToggleFoldLine?(hitLine)
        }
    }

    override func draw(_ rect: CGRect) {
        owner?.drawFoldIndicators(in: rect)
    }
}

/// Lossless TextKit-1 `UITextView` subclass supporting touch-interactive Markdown section & XML prompt
/// folding purely at the visual/layout layer without mutating underlying text, Undo stack, or dirty state.
final class AntiMarkiOSTextView: UITextView {
    var onToggleFoldLine: ((Int) -> Void)?

    var foldRegions: [FoldRegion] = []
    var collapsedStartLines: Set<Int> = []
    var cursorLine: Int = 1

    let foldOverlayView = iOSFoldIndicatorOverlayView(frame: .zero)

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

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !isHidden, isUserInteractionEnabled, alpha > 0.01,
           hitTestFoldControl(at: point) != nil {
            return foldOverlayView
        }
        return super.hitTest(point, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        syncFoldOverlayFrame()
    }

    func refreshFoldOverlayDisplay() {
        syncFoldOverlayFrame()
        foldOverlayView.setNeedsDisplay()
    }

    private func syncFoldOverlayFrame() {
        if foldOverlayView.superview !== self {
            addSubview(foldOverlayView)
        }
        let targetHeight = max(bounds.height, contentSize.height).rounded(.up)
        let targetWidth = max(bounds.width, contentSize.width).rounded(.up)
        let targetFrame = CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        if abs(foldOverlayView.frame.width - targetFrame.width) > 0.5
            || abs(foldOverlayView.frame.height - targetFrame.height) > 0.5
            || foldOverlayView.frame.origin != .zero {
            foldOverlayView.frame = targetFrame
        }
    }

    // MARK: - Fold Geometry & Drawing

    private struct RenderedFoldControl {
        let startLine: Int
        let chevronHitRect: CGRect
        let chevronDrawRect: CGRect
        let ellipsisPillRect: CGRect?
        let isCollapsed: Bool
    }

    func hitTestFoldControl(at point: CGPoint) -> Int? {
        for control in visibleFoldControls() {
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
        let controls = visibleFoldControls()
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

    private func visibleFoldControls() -> [RenderedFoldControl] {
        guard !foldRegions.isEmpty else { return [] }
        let source = text ?? ""
        guard !source.isEmpty else { return [] }

        let lm = layoutManager
        let lineRanges = MarkdownFoldAnalyzer.utf16LineRanges(in: source)
        let hiddenRanges = MarkdownFoldAnalyzer.hiddenLineRanges(
            in: foldRegions,
            collapsedStartLines: collapsedStartLines
        )

        let inset = textContainerInset
        let viewportWidth = bounds.width
        var controls: [RenderedFoldControl] = []
        controls.reserveCapacity(foldRegions.count)

        for region in foldRegions {
            if MarkdownFoldAnalyzer.isLineHidden(region.startLine, in: hiddenRanges) {
                continue
            }
            let idx = region.startLine - 1
            guard idx >= 0, idx < lineRanges.count else { continue }
            let charRange = lineRanges[idx]
            guard charRange.length > 0 else { continue }

            let glyphRange = lm.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }

            let lineRect = lm.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let usedRect = lm.lineFragmentUsedRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let midY = inset.top + lineRect.midY

            let chevronSize: CGFloat = 12
            let chevronX = max(4, (inset.left - chevronSize) / 2)
            let chevronDrawRect = CGRect(
                x: chevronX,
                y: midY - chevronSize / 2,
                width: chevronSize,
                height: chevronSize
            )
            // Touch-friendly 30x28 hit target in the left gutter
            let chevronHitRect = CGRect(
                x: 0,
                y: midY - 14,
                width: max(28, inset.left + 4),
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
