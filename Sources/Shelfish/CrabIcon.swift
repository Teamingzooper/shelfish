import AppKit

/// A geometric, minimalist crab silhouette rendered as a template image.
/// Drawn in code instead of shipped as a PDF/SVG asset so it renders crisply
/// at any pixel density and tints automatically with menu-bar appearance.
enum CrabIcon {
    static func makeTemplateImage(size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()

        if let ctx = NSGraphicsContext.current {
            ctx.shouldAntialias = true
            ctx.imageInterpolation = .high
        }

        NSColor.white.setFill()
        NSColor.white.setStroke()

        // Design canvas is 22×22; everything scales from that.
        let s = min(size.width, size.height) / 22.0

        // Carapace (body) with eye cutouts via even-odd rule.
        let body = NSBezierPath()
        body.windingRule = .evenOdd
        body.appendOval(in: NSRect(x: 5*s, y: 6*s, width: 12*s, height: 8*s))
        body.appendOval(in: NSRect(x: 8.5*s, y: 10.2*s, width: 1.4*s, height: 1.4*s))
        body.appendOval(in: NSRect(x: 12.1*s, y: 10.2*s, width: 1.4*s, height: 1.4*s))
        body.fill()

        // Left claw: angled quad rising up-and-left from upper body.
        let leftClaw = NSBezierPath()
        leftClaw.move(to: NSPoint(x: 6.0*s,  y: 12.0*s))
        leftClaw.line(to: NSPoint(x: 2.0*s,  y: 18.0*s))
        leftClaw.line(to: NSPoint(x: 3.5*s,  y: 19.5*s))
        leftClaw.line(to: NSPoint(x: 7.5*s,  y: 13.5*s))
        leftClaw.close()
        leftClaw.fill()

        // Right claw mirrors the left across x = 11.
        let rightClaw = NSBezierPath()
        rightClaw.move(to: NSPoint(x: 16.0*s, y: 12.0*s))
        rightClaw.line(to: NSPoint(x: 20.0*s, y: 18.0*s))
        rightClaw.line(to: NSPoint(x: 18.5*s, y: 19.5*s))
        rightClaw.line(to: NSPoint(x: 14.5*s, y: 13.5*s))
        rightClaw.close()
        rightClaw.fill()

        // Three walking legs per side, fanned downward.
        let legs = NSBezierPath()
        legs.lineWidth = 1.5 * s
        legs.lineCapStyle = .round
        for i in 0..<3 {
            let row = CGFloat(i)
            let yIn  = (9.5 - row)     * s
            let yOut = (7.0 - row*1.6) * s
            legs.move(to: NSPoint(x: 5.5*s,  y: yIn))
            legs.line(to: NSPoint(x: 1.5*s,  y: yOut))
            legs.move(to: NSPoint(x: 16.5*s, y: yIn))
            legs.line(to: NSPoint(x: 20.5*s, y: yOut))
        }
        legs.stroke()

        image.unlockFocus()
        // Non-template: render as drawn (white) regardless of menu bar appearance.
        image.isTemplate = false
        return image
    }
}
