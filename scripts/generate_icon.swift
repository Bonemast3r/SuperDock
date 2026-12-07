#!/usr/bin/env swift
import Cocoa
import CoreImage

// ============================================================================
// SuperDock — Parametric Studio macOS Icon Generator (100% Code)
// Edit any constant in IconConfig and re-run to tweak the icon in seconds.
// ============================================================================

struct IconConfig {
    enum Theme: String { case amber, cyan }

    static let defaultTheme: Theme = .amber
    static let squircleInsetRatio: CGFloat = 0.082
    static let slabWidthRatio: CGFloat = 0.31
    static let slabHeightRatio: CGFloat = 0.56
    static let portalGapRatio: CGFloat = 0.036
    static let dockWidthRatio: CGFloat = 0.56
    static let dockHeightRatio: CGFloat = 0.20
    static let dockYOffsetRatio: CGFloat = -0.02
}

struct AccentPalette {
    let hotCore: NSColor
    let bright: NSColor
    let deep: NSColor
}

func palette(for theme: IconConfig.Theme) -> AccentPalette {
    switch theme {
    case .amber:
        return AccentPalette(
            hotCore: NSColor(srgbRed: 1.00, green: 0.96, blue: 0.80, alpha: 1.0),
            bright:  NSColor(srgbRed: 1.00, green: 0.52, blue: 0.12, alpha: 1.0),
            deep:    NSColor(srgbRed: 0.90, green: 0.24, blue: 0.04, alpha: 1.0)
        )
    case .cyan:
        return AccentPalette(
            hotCore: NSColor(srgbRed: 0.90, green: 0.99, blue: 1.00, alpha: 1.0),
            bright:  NSColor(srgbRed: 0.16, green: 0.80, blue: 1.00, alpha: 1.0),
            deep:    NSColor(srgbRed: 0.08, green: 0.34, blue: 0.95, alpha: 1.0)
        )
    }
}

/// Draws a completely silky, edge-free radial optical bloom using CGContext.drawRadialGradient.
func drawSmoothRadialGlow(
    cg: CGContext,
    center: CGPoint,
    radiusX: CGFloat,
    radiusY: CGFloat,
    color: NSColor,
    peakAlpha: CGFloat
) {
    let cs = CGColorSpaceCreateDeviceRGB()
    let colors: [CGColor] = [
        color.withAlphaComponent(peakAlpha).cgColor,
        color.withAlphaComponent(peakAlpha * 0.42).cgColor,
        color.withAlphaComponent(peakAlpha * 0.12).cgColor,
        color.withAlphaComponent(0.0).cgColor
    ]
    let locs: [CGFloat] = [0.0, 0.32, 0.68, 1.0]
    guard let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs) else { return }

    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)
    cg.scaleBy(x: 1.0, y: radiusY / max(1.0, radiusX))
    cg.drawRadialGradient(
        grad,
        startCenter: .zero,
        startRadius: 0,
        endCenter: .zero,
        endRadius: radiusX,
        options: []
    )
    cg.restoreGState()
}

func renderIcon(px: Int, theme: IconConfig.Theme) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    let s = CGFloat(px)
    let inset = s * IconConfig.squircleInsetRatio
    let bgRect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerR = bgRect.width * 0.225
    let squircle = NSBezierPath(roundedRect: bgRect, xRadius: cornerR, yRadius: cornerR)
    let accent = palette(for: theme)

    // 1. Outer macOS Drop Shadow
    cg.saveGState()
    let outerShadow = NSShadow()
    outerShadow.shadowColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.42)
    outerShadow.shadowOffset = NSSize(width: 0, height: -s * 0.020)
    outerShadow.shadowBlurRadius = s * 0.042
    outerShadow.set()
    NSColor(srgbRed: 0.05, green: 0.055, blue: 0.07, alpha: 1.0).setFill()
    squircle.fill()
    cg.restoreGState()

    // Clip inside macOS Squircle
    cg.saveGState()
    squircle.addClip()

    // 2. Deep Matte Obsidian Background (studio dark)
    let bgGrad = NSGradient(colorsAndLocations:
        (NSColor(srgbRed: 0.145, green: 0.155, blue: 0.175, alpha: 1.0), 0.0),
        (NSColor(srgbRed: 0.085, green: 0.090, blue: 0.105, alpha: 1.0), 0.46),
        (NSColor(srgbRed: 0.040, green: 0.043, blue: 0.052, alpha: 1.0), 1.0)
    )!
    bgGrad.draw(in: bgRect, angle: -55)

    // Subtle top-left studio ambient falloff (zero hard edge)
    drawSmoothRadialGlow(
        cg: cg,
        center: CGPoint(x: s * 0.28, y: s * 0.78),
        radiusX: s * 0.55,
        radiusY: s * 0.45,
        color: .white,
        peakAlpha: 0.07
    )

    // 3. Silky Ambient Portal Light radiating behind the slabs
    drawSmoothRadialGlow(
        cg: cg,
        center: CGPoint(x: s * 0.50, y: s * 0.50),
        radiusX: s * 0.34,
        radiusY: s * 0.44,
        color: accent.deep,
        peakAlpha: 0.48
    )
    drawSmoothRadialGlow(
        cg: cg,
        center: CGPoint(x: s * 0.50, y: s * 0.50),
        radiusX: s * 0.14,
        radiusY: s * 0.36,
        color: accent.bright,
        peakAlpha: 0.65
    )

    // 4. Two Sculpted Anodized-Titanium Display Slabs
    let gap = s * IconConfig.portalGapRatio
    let slabW = s * IconConfig.slabWidthRatio
    let slabH = s * IconConfig.slabHeightRatio
    let slabY = s * 0.50 - slabH / 2
    let leftSlab = NSRect(x: s * 0.50 - gap / 2 - slabW, y: slabY, width: slabW, height: slabH)
    let rightSlab = NSRect(x: s * 0.50 + gap / 2, y: slabY, width: slabW, height: slabH)

    func drawSlab(_ rect: NSRect, isLeft: Bool) {
        let r = s * 0.034
        let path = NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)

        cg.saveGState()
        let sh = NSShadow()
        sh.shadowColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.68)
        sh.shadowOffset = NSSize(width: isLeft ? -s * 0.010 : s * 0.010, height: -s * 0.022)
        sh.shadowBlurRadius = s * 0.045
        sh.set()
        NSColor(srgbRed: 0.10, green: 0.105, blue: 0.12, alpha: 1.0).setFill()
        path.fill()
        cg.restoreGState()

        cg.saveGState()
        path.addClip()

        // Brushed dark titanium surface
        let metal = NSGradient(colorsAndLocations:
            (NSColor(srgbRed: 0.27, green: 0.28, blue: 0.31, alpha: 1.0), 0.0),
            (NSColor(srgbRed: 0.15, green: 0.155, blue: 0.175, alpha: 1.0), 0.45),
            (NSColor(srgbRed: 0.095, green: 0.10, blue: 0.115, alpha: 1.0), 1.0)
        )!
        metal.draw(in: rect, angle: isLeft ? -52 : -128)

        // Silky reflected portal glow spilling onto the inner face of each slab
        drawSmoothRadialGlow(
            cg: cg,
            center: CGPoint(x: isLeft ? rect.maxX : rect.minX, y: rect.midY),
            radiusX: rect.width * 0.72,
            radiusY: rect.height * 0.62,
            color: accent.bright,
            peakAlpha: 0.34
        )

        // Subtle crisp top metallic bevel
        let bevelH = max(1.0, s * 0.004)
        NSColor.white.withAlphaComponent(0.24).setFill()
        NSRect(x: rect.minX, y: rect.maxY - bevelH, width: rect.width, height: bevelH).fill()
        cg.restoreGState()

        // Outer hairline metallic stroke
        path.lineWidth = max(0.8, s * 0.004)
        NSColor.white.withAlphaComponent(0.14).setStroke()
        path.stroke()

        // Incandescent inner edge catchlight facing the portal
        let edgeX = isLeft ? rect.maxX - max(0.6, s * 0.0025) : rect.minX + max(0.6, s * 0.0025)
        let edgeLine = NSBezierPath()
        edgeLine.move(to: NSPoint(x: edgeX, y: rect.minY + r * 0.7))
        edgeLine.line(to: NSPoint(x: edgeX, y: rect.maxY - r * 0.7))
        edgeLine.lineWidth = max(1.0, s * 0.0055)
        accent.hotCore.withAlphaComponent(0.75).setStroke()
        edgeLine.stroke()
    }

    drawSlab(leftSlab, isLeft: true)
    drawSlab(rightSlab, isLeft: false)

    // 5. Incandescent Portal Seam (silky multi-layer optical glow + bright core)
    drawSmoothRadialGlow(
        cg: cg,
        center: CGPoint(x: s * 0.50, y: s * 0.50),
        radiusX: gap * 1.45,
        radiusY: slabH * 0.58,
        color: accent.bright,
        peakAlpha: 0.85
    )

    let coreW = max(1.8, gap * 0.34)
    let coreRect = NSRect(x: s * 0.50 - coreW / 2, y: slabY + s * 0.015, width: coreW, height: slabH - s * 0.03)
    let corePath = NSBezierPath(roundedRect: coreRect, xRadius: coreW / 2, yRadius: coreW / 2)
    NSGradient(colorsAndLocations:
        (accent.bright.withAlphaComponent(0.0), 0.0),
        (accent.hotCore, 0.22),
        (NSColor.white, 0.50),
        (accent.hotCore, 0.78),
        (accent.bright.withAlphaComponent(0.0), 1.0)
    )!.draw(in: corePath, angle: 90)

    // 6. Floating Liquid-Glass Dock Capsule bridging both displays
    let dockW = s * IconConfig.dockWidthRatio
    let dockH = s * IconConfig.dockHeightRatio
    let dockRect = NSRect(
        x: s * 0.50 - dockW / 2,
        y: s * 0.50 - dockH / 2 + s * IconConfig.dockYOffsetRatio,
        width: dockW,
        height: dockH
    )
    let dockR = dockH * 0.48
    let dockPath = NSBezierPath(roundedRect: dockRect, xRadius: dockR, yRadius: dockR)

    // Deep floating shadow beneath the glass pill
    cg.saveGState()
    let dShadow = NSShadow()
    dShadow.shadowColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.65)
    dShadow.shadowOffset = NSSize(width: 0, height: -s * 0.024)
    dShadow.shadowBlurRadius = s * 0.050
    dShadow.set()
    NSColor(srgbRed: 0.08, green: 0.085, blue: 0.10, alpha: 0.70).setFill()
    dockPath.fill()
    cg.restoreGState()

    // Frosted dark-smoke Liquid Glass fill + silky refracted portal light
    cg.saveGState()
    dockPath.addClip()

    let glassFill = NSGradient(colorsAndLocations:
        (NSColor(srgbRed: 0.34, green: 0.36, blue: 0.40, alpha: 0.62), 0.0),
        (NSColor(srgbRed: 0.18, green: 0.19, blue: 0.22, alpha: 0.56), 0.48),
        (NSColor(srgbRed: 0.11, green: 0.12, blue: 0.14, alpha: 0.64), 1.0)
    )!
    glassFill.draw(in: dockRect, angle: -90)

    // Silky refracted glow diffusing through the frosted glass center (no hard edges!)
    drawSmoothRadialGlow(
        cg: cg,
        center: CGPoint(x: dockRect.midX, y: dockRect.midY),
        radiusX: dockW * 0.34,
        radiusY: dockH * 0.95,
        color: accent.bright,
        peakAlpha: 0.62
    )
    drawSmoothRadialGlow(
        cg: cg,
        center: CGPoint(x: dockRect.midX, y: dockRect.midY),
        radiusX: dockW * 0.14,
        radiusY: dockH * 0.65,
        color: accent.hotCore,
        peakAlpha: 0.55
    )

    // Three sleek sculpted app tiles inside the Dock capsule
    let tileSz = dockH * 0.52
    let tileGap = tileSz * 0.54
    let totalW = 3 * tileSz + 2 * tileGap
    let startX = dockRect.midX - totalW / 2
    let tileY = dockRect.midY - tileSz / 2

    for i in 0..<3 {
        let tx = startX + CGFloat(i) * (tileSz + tileGap)
        let tRect = NSRect(x: tx, y: tileY, width: tileSz, height: tileSz)
        let tPath = NSBezierPath(roundedRect: tRect, xRadius: tileSz * 0.28, yRadius: tileSz * 0.28)
        let isCenter = (i == 1)

        cg.saveGState()
        let tSh = NSShadow()
        tSh.shadowColor = isCenter ? accent.bright.withAlphaComponent(0.65) : NSColor.black.withAlphaComponent(0.42)
        tSh.shadowOffset = NSSize(width: 0, height: isCenter ? 0 : -s * 0.008)
        tSh.shadowBlurRadius = isCenter ? s * 0.028 : s * 0.016
        tSh.set()
        NSColor.clear.setFill()
        if isCenter {
            accent.bright.setFill()
        } else {
            NSColor(srgbRed: 0.80, green: 0.82, blue: 0.86, alpha: 0.90).setFill()
        }
        tPath.fill()
        cg.restoreGState()

        if isCenter {
            NSGradient(colorsAndLocations:
                (accent.hotCore, 0.0),
                (accent.bright, 0.55),
                (accent.deep, 1.0)
            )!.draw(in: tPath, angle: -60)
        } else {
            NSGradient(colorsAndLocations:
                (NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.92), 0.0),
                (NSColor(srgbRed: 0.72, green: 0.75, blue: 0.80, alpha: 0.78), 1.0)
            )!.draw(in: tPath, angle: -65)
        }

        tPath.lineWidth = max(0.7, s * 0.0032)
        NSColor.white.withAlphaComponent(isCenter ? 0.82 : 0.55).setStroke()
        tPath.stroke()
    }

    cg.restoreGState()

    // Crisp Liquid Glass outer rim (bright top catchlight, soft bottom rim)
    dockPath.lineWidth = max(1.0, s * 0.006)
    NSColor.white.withAlphaComponent(0.46).setStroke()
    dockPath.stroke()

    // Inner squircle subtle rim
    cg.restoreGState()
    squircle.lineWidth = max(1.0, s * 0.006)
    NSColor.white.withAlphaComponent(0.16).setStroke()
    squircle.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

// CLI:
//   generate_icon.swift --preview <out.png> [amber|cyan]
//   generate_icon.swift <iconset_dir> [amber|cyan]
let args = CommandLine.arguments
let themeArg = (args.count >= 4 && args[1] == "--preview") ? args[3] : (args.count >= 3 && args[1] != "--preview" ? args[2] : IconConfig.defaultTheme.rawValue)
let theme = IconConfig.Theme(rawValue: themeArg) ?? IconConfig.defaultTheme

if args.count >= 3 && args[1] == "--preview" {
    let rep = renderIcon(px: 1024, theme: theme)
    if let png = rep.representation(using: .png, properties: [:]) {
        try! png.write(to: URL(fileURLWithPath: args[2]))
        print("Preview (\(theme.rawValue)) written to \(args[2])")
    }
} else if args.count >= 2 {
    let outDir = args[1]
    let sizes: [(String, Int)] = [
        ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
    ]
    for (name, px) in sizes {
        let rep = renderIcon(px: px, theme: theme)
        if let png = rep.representation(using: .png, properties: [:]) {
            try! png.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
        }
    }
}
