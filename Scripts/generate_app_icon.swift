#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// ============================================================================
// Wublitz-Suite App Icon Generator — AntiMark (1024x1024 px Master PNG)
// Reusable design system tokens documented in DESIGN.md
// ============================================================================

struct WublitzPalette {
    // Deep, calm slate-blue squircle background
    static let squircleTop = CGColor(srgbRed: 0.184, green: 0.263, blue: 0.369, alpha: 1.0)    // #2F435E
    static let squircleMid = CGColor(srgbRed: 0.141, green: 0.208, blue: 0.298, alpha: 1.0)    // #24354C
    static let squircleBottom = CGColor(srgbRed: 0.102, green: 0.153, blue: 0.220, alpha: 1.0) // #1A2738

    // Warm light-gray / ivory document sheet
    static let sheetTop = CGColor(srgbRed: 0.976, green: 0.965, blue: 0.941, alpha: 1.0)       // #F9F6F0
    static let sheetBottom = CGColor(srgbRed: 0.925, green: 0.910, blue: 0.875, alpha: 1.0)    // #ECE8DF

    // Wublitz-Signatur: clear medium blue (S-curve line + serene dog-ear fold tint)
    static let wublitzLineLight = CGColor(srgbRed: 0.290, green: 0.588, blue: 0.855, alpha: 1.0) // #4A96DA
    static let wublitzLineDeep = CGColor(srgbRed: 0.196, green: 0.467, blue: 0.745, alpha: 1.0)  // #3277BE
    static let wublitzFlapTop = CGColor(srgbRed: 0.855, green: 0.910, blue: 0.961, alpha: 1.0)   // #DAE8F5
    static let wublitzFlapBottom = CGColor(srgbRed: 0.765, green: 0.851, blue: 0.933, alpha: 1.0) // #C3D9EE

    // Minimal typographic Markdown hints
    static let markdownHash = CGColor(srgbRed: 0.188, green: 0.275, blue: 0.388, alpha: 1.0)     // #304663
    static let headingBar = CGColor(srgbRed: 0.224, green: 0.310, blue: 0.424, alpha: 1.0)       // #394F6C
    static let bodyLine1 = CGColor(srgbRed: 0.620, green: 0.659, blue: 0.710, alpha: 1.0)        // #9EA8B5
    static let bodyLine2 = CGColor(srgbRed: 0.714, green: 0.745, blue: 0.788, alpha: 1.0)        // #B6BEC9

    // Agent accent dot: warm gold / amber
    static let agentGoldTop = CGColor(srgbRed: 0.949, green: 0.729, blue: 0.255, alpha: 1.0)     // #F2BA41
    static let agentGoldBottom = CGColor(srgbRed: 0.827, green: 0.525, blue: 0.094, alpha: 1.0)  // #D38618
}

/// Uses Apple's official SwiftUI continuous rounded-rectangle curve for pixel-accurate macOS squircles.
func makeAppleSquirclePath(in rect: CGRect, cornerRadius: CGFloat = 185.4) -> CGPath {
    Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous).cgPath
}

/// Reusable Wublitz-Signatur geometry (normalized against any foreground card rect).
///
/// Normalized S-curve coordinates in `[0, 1] x [0, 1]` relative to dog-ear size `d`:
/// - `P0 = (0.00, 0.00)` (top edge fold start)
/// - `C1a = (0.02, 0.44)`, `C1b = (0.18, 0.68)` -> `M = (0.40, 0.74)` (concave bend 1)
/// - `C2a = (0.62, 0.80)`, `C2b = (0.82, 0.90)` -> `P3 = (1.00, 1.00)` (convex bend 2, exact C1 inflection at M)
/// Every point strictly satisfies `v >= u` (zero clipping against the outer diagonal cut `P0 -> P3`).
struct WublitzDogEarGeometry {
    let sheetPath: CGPath
    let flapPath: CGPath
    let sCurvePath: CGPath
    let foldStart: CGPoint
    let foldEnd: CGPoint

    init(cardRect rect: CGRect, cornerRadius r: CGFloat, foldRatio: CGFloat = 0.36) {
        let x0 = rect.minX, x1 = rect.maxX
        let y0 = rect.minY, y1 = rect.maxY
        let d = rect.width * foldRatio

        let p0 = CGPoint(x: x1 - d, y: y0)
        let p3 = CGPoint(x: x1, y: y0 + d)
        self.foldStart = p0
        self.foldEnd = p3

        let mid = CGPoint(x: p0.x + d * 0.40, y: p0.y + d * 0.74)
        let c1a = CGPoint(x: p0.x + d * 0.02, y: p0.y + d * 0.44)
        let c1b = CGPoint(x: p0.x + d * 0.18, y: p0.y + d * 0.68)
        let c2a = CGPoint(x: p0.x + d * 0.62, y: p0.y + d * 0.80)
        let c2b = CGPoint(x: p0.x + d * 0.82, y: p0.y + d * 0.90)

        // 1. Standalone S-curve path ("Wublitz-Linie")
        let curve = CGMutablePath()
        curve.move(to: p0)
        curve.addCurve(to: mid, control1: c1a, control2: c1b)
        curve.addCurve(to: p3, control1: c2a, control2: c2b)
        self.sCurvePath = curve

        // 2. Document sheet silhouette (rounded TL/BL/BR, diagonal dog-ear cut P0 -> P3)
        let sheet = CGMutablePath()
        sheet.move(to: CGPoint(x: x0 + r, y: y0))
        sheet.addLine(to: p0)
        sheet.addLine(to: p3)
        sheet.addLine(to: CGPoint(x: x1, y: y1 - r))
        sheet.addArc(tangent1End: CGPoint(x: x1, y: y1), tangent2End: CGPoint(x: x1 - r, y: y1), radius: r)
        sheet.addLine(to: CGPoint(x: x0 + r, y: y1))
        sheet.addArc(tangent1End: CGPoint(x: x0, y: y1), tangent2End: CGPoint(x: x0, y: y1 - r), radius: r)
        sheet.addLine(to: CGPoint(x: x0, y: y0 + r))
        sheet.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x0 + r, y: y0), radius: r)
        sheet.closeSubpath()
        self.sheetPath = sheet

        // 3. Folded dog-ear flap bounded by S-curve crease (P0 -> M -> P3) and outer cut (P3 -> P0)
        let flap = CGMutablePath()
        flap.move(to: p0)
        flap.addCurve(to: mid, control1: c1a, control2: c1b)
        flap.addCurve(to: p3, control1: c2a, control2: c2b)
        flap.addLine(to: p0)
        flap.closeSubpath()
        self.flapPath = flap
    }
}

func drawMarkdownHash(in ctx: CGContext, origin: CGPoint, size: CGFloat, color: CGColor) {
    ctx.saveGState()
    ctx.setStrokeColor(color)
    ctx.setLineWidth(size * 0.145)
    ctx.setLineCap(.round)

    let slant = size * 0.12
    let v1x = origin.x + size * 0.34
    let v2x = origin.x + size * 0.68
    let h1y = origin.y + size * 0.34
    let h2y = origin.y + size * 0.66

    ctx.move(to: CGPoint(x: v1x + slant * 0.5, y: origin.y + size * 0.09))
    ctx.addLine(to: CGPoint(x: v1x - slant * 0.5, y: origin.y + size * 0.91))

    ctx.move(to: CGPoint(x: v2x + slant * 0.5, y: origin.y + size * 0.09))
    ctx.addLine(to: CGPoint(x: v2x - slant * 0.5, y: origin.y + size * 0.91))

    ctx.move(to: CGPoint(x: origin.x + size * 0.10, y: h1y))
    ctx.addLine(to: CGPoint(x: origin.x + size * 0.94, y: h1y))

    ctx.move(to: CGPoint(x: origin.x + size * 0.06, y: h2y))
    ctx.addLine(to: CGPoint(x: origin.x + size * 0.90, y: h2y))

    ctx.strokePath()
    ctx.restoreGState()
}

func renderAntiMarkIcon(outputURL: URL) throws {
    let canvasSize = 1024
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: canvasSize,
        height: canvasSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Failed to create CGContext")
    }

    // Top-down coordinate space (0,0 = top-left, 1024,1024 = bottom-right)
    ctx.translateBy(x: 0, y: CGFloat(canvasSize))
    ctx.scaleBy(x: 1, y: -1)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // ------------------------------------------------------------------------
    // 1. Background: Standard macOS App Icon Squircle (824x824 in 1024x1024)
    // ------------------------------------------------------------------------
    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squirclePath = makeAppleSquirclePath(in: squircleRect, cornerRadius: 185.4)

    // Soft macOS elevation drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -20),
        blur: 34,
        color: CGColor(srgbRed: 0.03, green: 0.06, blue: 0.11, alpha: 0.36)
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(WublitzPalette.squircleMid)
    ctx.fillPath()
    ctx.restoreGState()

    // Deep calm slate-blue vertical gradient + subtle top-left sheen
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let bgGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [WublitzPalette.squircleTop, WublitzPalette.squircleMid, WublitzPalette.squircleBottom] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: 512, y: squircleRect.minY),
        end: CGPoint(x: 512, y: squircleRect.maxY),
        options: []
    )

    let sheenGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(srgbRed: 0.55, green: 0.72, blue: 0.92, alpha: 0.11),
            CGColor(srgbRed: 0.55, green: 0.72, blue: 0.92, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        sheenGradient,
        startCenter: CGPoint(x: 320, y: 240),
        startRadius: 20,
        endCenter: CGPoint(x: 420, y: 360),
        endRadius: 560,
        options: []
    )

    // Subtle crisp inner glass-rim bevel
    ctx.addPath(squirclePath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(3.0)
    ctx.strokePath()
    ctx.restoreGState()

    // ------------------------------------------------------------------------
    // 2. Foreground: Warm Ivory Document Sheet + Wublitz-Signatur Dog-Ear
    // ------------------------------------------------------------------------
    let docRect = CGRect(x: 244, y: 184, width: 536, height: 656)
    let wublitz = WublitzDogEarGeometry(cardRect: docRect, cornerRadius: 50, foldRatio: 0.36)

    // Document elevation shadow onto squircle
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -20),
        blur: 36,
        color: CGColor(srgbRed: 0.03, green: 0.06, blue: 0.12, alpha: 0.40)
    )
    ctx.addPath(wublitz.sheetPath)
    ctx.setFillColor(WublitzPalette.sheetTop)
    ctx.fillPath()
    ctx.restoreGState()

    // Document warm ivory gradient + Wublitz dog-ear clipped cleanly to sheet silhouette
    ctx.saveGState()
    ctx.addPath(wublitz.sheetPath)
    ctx.clip()

    let sheetGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [WublitzPalette.sheetTop, WublitzPalette.sheetBottom] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        sheetGradient,
        start: CGPoint(x: docRect.midX, y: docRect.minY),
        end: CGPoint(x: docRect.midX, y: docRect.maxY),
        options: []
    )

    // Soft cast shadow from the folded dog-ear flap onto the ivory page
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: -8, height: -14),
        blur: 22,
        color: CGColor(srgbRed: 0.11, green: 0.22, blue: 0.36, alpha: 0.20)
    )
    ctx.addPath(wublitz.flapPath)
    ctx.setFillColor(WublitzPalette.wublitzFlapTop)
    ctx.fillPath()
    ctx.restoreGState()

    // Serene cool-blue folded dog-ear flap
    ctx.saveGState()
    ctx.addPath(wublitz.flapPath)
    ctx.clip()
    let flapGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [WublitzPalette.wublitzFlapTop, WublitzPalette.wublitzFlapBottom] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        flapGradient,
        start: wublitz.foldStart,
        end: wublitz.foldEnd,
        options: []
    )
    ctx.restoreGState()

    // Signature Wublitz-Linie: clear medium-blue S-curve ribbon separating dog-ear from sheet
    ctx.saveGState()
    ctx.addPath(wublitz.sCurvePath)
    ctx.setLineWidth(16.0)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let lineGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [WublitzPalette.wublitzLineLight, WublitzPalette.wublitzLineDeep] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        lineGradient,
        start: wublitz.foldStart,
        end: wublitz.foldEnd,
        options: []
    )
    ctx.restoreGState()

    // Subtle crisp inner highlight on document edge
    ctx.addPath(wublitz.sheetPath)
    ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.65))
    ctx.setLineWidth(2.0)
    ctx.strokePath()

    ctx.restoreGState()

    // ------------------------------------------------------------------------
    // 3. Minimal Typographic Markdown Hints (# Heading + 2 subtle text lines)
    // ------------------------------------------------------------------------
    let marginX: CGFloat = docRect.minX + 74

    let hashSize: CGFloat = 76
    let headingY: CGFloat = 432
    drawMarkdownHash(
        in: ctx,
        origin: CGPoint(x: marginX - 6, y: headingY - hashSize * 0.5),
        size: hashSize,
        color: WublitzPalette.markdownHash
    )

    let headingBarRect = CGRect(x: marginX + 92, y: headingY - 15, width: 242, height: 30)
    ctx.setFillColor(WublitzPalette.headingBar)
    ctx.addPath(CGPath(roundedRect: headingBarRect, cornerWidth: 15, cornerHeight: 15, transform: nil))
    ctx.fillPath()

    // Subtle text line 1
    let line1Rect = CGRect(x: marginX, y: 524, width: 354, height: 20)
    ctx.setFillColor(WublitzPalette.bodyLine1)
    ctx.addPath(CGPath(roundedRect: line1Rect, cornerWidth: 10, cornerHeight: 10, transform: nil))
    ctx.fillPath()

    // Subtle text line 2
    let line2Rect = CGRect(x: marginX, y: 572, width: 246, height: 20)
    ctx.setFillColor(WublitzPalette.bodyLine2)
    ctx.addPath(CGPath(roundedRect: line2Rect, cornerWidth: 10, cornerHeight: 10, transform: nil))
    ctx.fillPath()

    // ------------------------------------------------------------------------
    // 4. Agenten-Symbol: Single precise warm gold / amber accent dot (bottom-left)
    // ------------------------------------------------------------------------
    let dotRadius: CGFloat = 24
    let dotCenter = CGPoint(x: marginX + dotRadius, y: docRect.maxY - 84)
    let dotRect = CGRect(
        x: dotCenter.x - dotRadius,
        y: dotCenter.y - dotRadius,
        width: dotRadius * 2,
        height: dotRadius * 2
    )
    let dotPath = CGPath(ellipseIn: dotRect, transform: nil)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -5),
        blur: 12,
        color: CGColor(srgbRed: 0.78, green: 0.48, blue: 0.06, alpha: 0.34)
    )
    ctx.addPath(dotPath)
    ctx.setFillColor(WublitzPalette.agentGoldBottom)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(dotPath)
    ctx.clip()
    let goldGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: [WublitzPalette.agentGoldTop, WublitzPalette.agentGoldBottom] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        goldGradient,
        start: CGPoint(x: dotRect.minX + 6, y: dotRect.minY),
        end: CGPoint(x: dotRect.maxX - 4, y: dotRect.maxY),
        options: []
    )
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(dotPath)
    ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.94, blue: 0.76, alpha: 0.55))
    ctx.setLineWidth(1.5)
    ctx.strokePath()
    ctx.restoreGState()

    // ------------------------------------------------------------------------
    // Export lossless PNG
    // ------------------------------------------------------------------------
    guard let image = ctx.makeImage() else {
        fatalError("Failed to create CGImage")
    }
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: canvasSize, height: canvasSize)
    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    try FileManager.default.createDirectory(
        at: outputURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try pngData.write(to: outputURL, options: .atomic)
    print("Generated 1024x1024 master icon at \(outputURL.path) (\(pngData.count) bytes)")
}

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Sources/AntiMarkApp/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png"

try renderAntiMarkIcon(outputURL: URL(fileURLWithPath: outputPath))
