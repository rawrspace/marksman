import AppKit

/// The menu bar glyph: a small version of the app icon (bookmark in a crosshair ring),
/// drawn as a template image so macOS tints it for light/dark menu bars.
enum MenuGlyph {
    enum Style { case normal, attention, dimmed }

    static func image(_ style: Style, size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let s = rect.width / 18
            let c = CGPoint(x: rect.midX, y: rect.midY)
            // Draw opaque inside a faded layer so overlapping strokes don't darken.
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.setAlpha(style == .dimmed ? 0.45 : 1)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            defer { ctx.endTransparencyLayer() }
            NSColor.black.set()

            // Ring
            let ringRadius = 6.6 * s
            let ring = NSBezierPath(ovalIn: CGRect(x: c.x - ringRadius, y: c.y - ringRadius,
                                                   width: 2 * ringRadius, height: 2 * ringRadius))
            ring.lineWidth = 1.4 * s
            ring.stroke()

            // Crosshair ticks
            let ticks = NSBezierPath()
            ticks.lineWidth = 1.4 * s
            ticks.lineCapStyle = .round
            for (dx, dy) in [(0.0, 1.0), (0.0, -1.0), (1.0, 0.0), (-1.0, 0.0)] {
                ticks.move(to: CGPoint(x: c.x + dx * 6.6 * s, y: c.y + dy * 6.6 * s))
                ticks.line(to: CGPoint(x: c.x + dx * 8.6 * s, y: c.y + dy * 8.6 * s))
            }
            ticks.stroke()

            // Bookmark (filled for attention, outlined otherwise)
            let w = 5.0 * s, h = 6.8 * s, notch = 1.9 * s
            let left = c.x - w / 2, right = c.x + w / 2
            let top = c.y + h / 2, bottom = c.y - h / 2
            let mark = NSBezierPath()
            mark.move(to: CGPoint(x: left, y: bottom))
            mark.line(to: CGPoint(x: left, y: top))
            mark.line(to: CGPoint(x: right, y: top))
            mark.line(to: CGPoint(x: right, y: bottom))
            mark.line(to: CGPoint(x: c.x, y: bottom + notch))
            mark.close()
            mark.lineJoinStyle = .round
            if style == .attention {
                mark.fill()
            } else {
                mark.lineWidth = 1.3 * s
                mark.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Marksman"
        return image
    }
}
