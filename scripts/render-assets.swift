#!/usr/bin/env swift

import AppKit

// Generates `assets/AppIcon.icns` and `assets/dmg-background.png` from scratch
// using the same crab geometry that the menu-bar icon uses, dressed up with a
// coral→peach gradient on a squircle background. Run this any time you want
// to refresh the brand assets:
//
//     swift scripts/render-assets.swift
//
// Output goes to `assets/`. The make-dmg.sh script consumes them.

// MARK: - Brand palette

let coral  = NSColor(srgbRed: 1.00, green: 0.40, blue: 0.42, alpha: 1.0)
let peach  = NSColor(srgbRed: 1.00, green: 0.62, blue: 0.51, alpha: 1.0)

// MARK: - Crab drawing
//
// Top-down emoji-style crab — round body dominating the canvas, two big
// chunky pincer claws on the SIDES (not raised above), six small bump-legs
// peeking out below. Designed to read as a crab from a Dock thumbnail.
// Single 22×22 design canvas scaled to fit `rect`.

func drawCrab(in rect: NSRect, color: NSColor) {
    NSGraphicsContext.current?.saveGraphicsState()
    defer { NSGraphicsContext.current?.restoreGraphicsState() }

    color.setFill()

    let xform = NSAffineTransform()
    xform.translateX(by: rect.origin.x, yBy: rect.origin.y)
    let s = min(rect.width, rect.height) / 22.0
    xform.scaleX(by: s, yBy: s)
    xform.concat()

    // 1. Six small bump-legs at the bottom (drawn first; body covers the inner
    //    edge so they look like legs poking out under the carapace).
    let legPositions: [(CGFloat, CGFloat)] = [
        // (cx, cy) — three per side, splaying out from under the body.
        (3.5, 8.5),  (3.0, 6.5),  (4.0, 4.5),
        (18.5, 8.5), (19.0, 6.5), (18.0, 4.5)
    ]
    for (cx, cy) in legPositions {
        NSBezierPath(ovalIn: NSRect(x: cx - 1.4, y: cy - 1.0,
                                    width: 2.8, height: 2.0)).fill()
    }

    // 2. Two big pincer claws on the SIDES — each is a near-circle with a
    //    pacman-style notch cut out, oriented so the notch faces the body.
    drawPincer(centerX: 3.0,  centerY: 14.0, openingAngle: 0)    // notch faces right (toward body)
    drawPincer(centerX: 19.0, centerY: 14.0, openingAngle: 180)  // notch faces left (toward body)

    // 3. Carapace (body) — large, slightly wider than tall, with two eye
    //    cutouts via even-odd. Drawn last so it overlaps the legs and
    //    inner ends of the claws cleanly.
    let body = NSBezierPath()
    body.windingRule = .evenOdd
    body.appendOval(in: NSRect(x: 4.0, y: 6.0, width: 14.0, height: 11.0))
    body.appendOval(in: NSRect(x: 8.0,  y: 12.5, width: 1.8, height: 1.8))
    body.appendOval(in: NSRect(x: 12.2, y: 12.5, width: 1.8, height: 1.8))
    body.fill()
}

/// Pacman-shape claw: a filled circle with a triangular notch cut out so it
/// reads as a pincer that's open. `openingAngle` is the direction the notch
/// faces, in degrees (0 = right, 180 = left).
private func drawPincer(centerX cx: CGFloat, centerY cy: CGFloat, openingAngle: CGFloat) {
    let radius: CGFloat = 3.2
    let halfMouth: CGFloat = 35.0  // half-width of the notch in degrees
    let start = openingAngle + halfMouth
    let end   = openingAngle - halfMouth

    let path = NSBezierPath()
    path.move(to: NSPoint(x: cx, y: cy))
    path.appendArc(
        withCenter: NSPoint(x: cx, y: cy),
        radius: radius,
        startAngle: start,
        endAngle: end + 360,
        clockwise: false
    )
    path.close()
    path.fill()
}

// MARK: - App icon

func renderAppIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    defer { image.unlockFocus() }

    NSGraphicsContext.current?.shouldAntialias = true
    NSGraphicsContext.current?.imageInterpolation = .high

    // Squircle background with vertical gradient.
    let radius = size * 0.225  // matches Apple's macOS app icon corner curve
    let bg = NSBezierPath(
        roundedRect: NSRect(x: 0, y: 0, width: size, height: size),
        xRadius: radius, yRadius: radius
    )
    bg.addClip()
    if let gradient = NSGradient(colors: [peach, coral]) {
        gradient.draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: 270)
    }

    // Subtle inner highlight at the top edge.
    if let highlight = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.25),
        NSColor.white.withAlphaComponent(0.0)
    ]) {
        let band = NSRect(x: 0, y: size * 0.65, width: size, height: size * 0.35)
        highlight.draw(in: band, angle: 270)
    }

    // Crab with a soft drop shadow.
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = size * 0.04
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.012)
    shadow.set()

    let crabSide = size * 0.70
    let crabRect = NSRect(
        x: (size - crabSide) / 2,
        y: (size - crabSide) / 2 - size * 0.02,
        width: crabSide, height: crabSide
    )
    drawCrab(in: crabRect, color: .white)

    return image
}

// MARK: - DMG background

func renderDMGBackground(width: CGFloat, height: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: width, height: height))
    image.lockFocus()
    defer { image.unlockFocus() }

    NSGraphicsContext.current?.shouldAntialias = true
    NSGraphicsContext.current?.imageInterpolation = .high

    // Coral → peach gradient backdrop.
    if let gradient = NSGradient(colors: [peach, coral]) {
        gradient.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 270)
    }

    // Big translucent crab as a watermark behind the icons.
    let watermarkSide = height * 0.85
    let watermarkRect = NSRect(
        x: (width - watermarkSide) / 2,
        y: -watermarkSide * 0.05,
        width: watermarkSide, height: watermarkSide
    )
    drawCrab(in: watermarkRect, color: NSColor.white.withAlphaComponent(0.07))

    // "Shelfish" wordmark
    let title = NSAttributedString(
        string: "Shelfish",
        attributes: [
            .font: NSFont.systemFont(ofSize: 32, weight: .semibold),
            .foregroundColor: NSColor.white,
            .kern: 0.5
        ]
    )
    let titleSize = title.size()
    title.draw(at: NSPoint(x: (width - titleSize.width) / 2, y: height - 56))

    let tagline = NSAttributedString(
        string: "Drag to your Applications folder",
        attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.85),
            .kern: 0.2
        ]
    )
    let tagSize = tagline.size()
    tagline.draw(at: NSPoint(x: (width - tagSize.width) / 2, y: height - 80))

    // Arrow between the two icon slots.
    drawArrow(
        from: NSPoint(x: width * 0.36, y: height * 0.50),
        to:   NSPoint(x: width * 0.64, y: height * 0.50),
        color: NSColor.white.withAlphaComponent(0.92),
        thickness: 3.5
    )

    return image
}

func drawArrow(from start: NSPoint, to end: NSPoint, color: NSColor, thickness: CGFloat) {
    color.setStroke()
    color.setFill()

    let arrowHead: CGFloat = 18
    let dx = end.x - start.x
    let dy = end.y - start.y
    let angle = atan2(dy, dx)

    let bodyEnd = NSPoint(
        x: end.x - cos(angle) * arrowHead * 0.6,
        y: end.y - sin(angle) * arrowHead * 0.6
    )

    let line = NSBezierPath()
    line.move(to: start)
    line.line(to: bodyEnd)
    line.lineWidth = thickness
    line.lineCapStyle = .round
    line.stroke()

    let head = NSBezierPath()
    head.move(to: end)
    head.line(to: NSPoint(
        x: end.x - cos(angle - .pi / 6) * arrowHead,
        y: end.y - sin(angle - .pi / 6) * arrowHead
    ))
    head.line(to: NSPoint(
        x: end.x - cos(angle + .pi / 6) * arrowHead,
        y: end.y - sin(angle + .pi / 6) * arrowHead
    ))
    head.close()
    head.fill()
}

// MARK: - PNG / iconset / icns helpers

func savePNG(_ image: NSImage, to url: URL) throws {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "render-assets", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encoding failed"])
    }
    try png.write(to: url)
}

func runShell(_ cmd: String) throws {
    let process = Process()
    process.launchPath = "/bin/zsh"
    process.arguments = ["-c", cmd]
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
        throw NSError(domain: "render-assets", code: Int(process.terminationStatus),
                      userInfo: [NSLocalizedDescriptionKey: "Command failed: \(cmd)"])
    }
}

// MARK: - Main

let fm = FileManager.default
let assets = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("assets")
try? fm.createDirectory(at: assets, withIntermediateDirectories: true)

print("==> Rendering AppIcon iconset")
let iconset = assets.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)

// Each iconset entry: (logical pt size, scale)
let entries: [(Int, Int)] = [
    (16,  1), (16,  2),
    (32,  1), (32,  2),
    (128, 1), (128, 2),
    (256, 1), (256, 2),
    (512, 1), (512, 2)
]
for (pt, scale) in entries {
    let pixels = pt * scale
    let img = renderAppIcon(size: CGFloat(pixels))
    let suffix = scale == 1 ? "" : "@2x"
    let fileURL = iconset.appendingPathComponent("icon_\(pt)x\(pt)\(suffix).png")
    try savePNG(img, to: fileURL)
    print("  \(fileURL.lastPathComponent) (\(pixels)px)")
}

// Save a standalone 1024 too for previews / README badges.
let preview = assets.appendingPathComponent("AppIcon-1024.png")
try savePNG(renderAppIcon(size: 1024), to: preview)
print("  AppIcon-1024.png (preview)")

print("==> Building AppIcon.icns")
let icnsPath = assets.appendingPathComponent("AppIcon.icns")
try? fm.removeItem(at: icnsPath)
try runShell("iconutil -c icns \"\(iconset.path)\" -o \"\(icnsPath.path)\"")
print("  \(icnsPath.lastPathComponent)")

print("==> Rendering DMG background (660×400)")
let dmgBg = assets.appendingPathComponent("dmg-background.png")
try savePNG(renderDMGBackground(width: 660, height: 400), to: dmgBg)
print("  \(dmgBg.lastPathComponent)")

print("\nAll assets generated under \(assets.path)")
