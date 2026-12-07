import AppKit

/// Menu bar icon: the sync arrows (in the menu bar's text colour) plus a
/// coloured status dot with a glyph, so the state is clear at a glance and
/// without relying on colour alone:
///
/// green ✓ in sync · violet … syncing (arrows turn) · orange ❙❙ paused ·
/// orange ! other Mac unreachable · red ! conflict · red ✕ stopped / not set up
enum MenuIcon {
    /// Animation frames per turn while syncing (0.1 s each → 1.2 s per turn).
    static let frames = 12

    private struct Badge {
        let color: NSColor
        let glyph: String
    }

    private static var cache: [String: NSImage] = [:]

    static func image(for state: SyncState, frame: Int = 0) -> NSImage {
        let badge: Badge = switch state {
        case .inSync, .pending: Badge(color: .systemGreen, glyph: "checkmark")
        case .syncing, .starting: Badge(color: Brand.accentNS, glyph: "ellipsis")
        case .paused: Badge(color: .systemOrange, glyph: "pause.fill")
        case .offline: Badge(color: .systemOrange, glyph: "exclamationmark")
        case .conflict: Badge(color: .systemRed, glyph: "exclamationmark")
        case .stopped, .notConfigured: Badge(color: .systemRed, glyph: "xmark")
        }
        let angle = state == .syncing ? -CGFloat(frame % frames) * 360 / CGFloat(frames) : 0
        let key = "\(badge.color)-\(badge.glyph)-\(angle)"
        if let img = cache[key] { return img }
        let img = render(badge, angle: angle)
        cache[key] = img
        return img
    }

    private static func render(_ badge: Badge, angle: CGFloat) -> NSImage {
        let d: CGFloat = 10 // dot diameter
        let side: CGFloat = 16 // square, so the turning arrows never clip
        let size = NSSize(width: side + 1 + d, height: side)
        // Drawn on demand, so the glyph follows light/dark menu bars.
        let img = NSImage(size: size, flipped: false) { rect in
            glyph(in: NSRect(x: 0, y: (rect.height - side) / 2, width: side, height: side),
                  angle: angle, color: .headerTextColor)
            let dot = NSRect(x: rect.maxX - d, y: (rect.height - d) / 2 - 2, width: d, height: d)
            badge.color.setFill()
            NSBezierPath(ovalIn: dot).fill()
            let glyphCfg = NSImage.SymbolConfiguration(pointSize: 6, weight: .black)
                .applying(.init(paletteColors: [.white]))
            if let g = NSImage(systemSymbolName: badge.glyph, accessibilityDescription: nil)?.withSymbolConfiguration(glyphCfg) {
                let gs = g.size
                g.draw(in: NSRect(x: dot.midX - gs.width / 2, y: dot.midY - gs.height / 2, width: gs.width, height: gs.height))
            }
            return true
        }
        img.isTemplate = false // keep the colours
        img.accessibilityDescription = "Alpine Sync"
        return img
    }

    /// The app icon as a line drawing in one colour: two arrows in a circle
    /// (the sync, turning by `angle` while syncing) around the mountain ridge
    /// with its data point – the mark of the Alpine Perspective apps.
    static func glyph(in r: NSRect, angle: CGFloat, color: NSColor) {
        let c = NSPoint(x: r.midX, y: r.midY)
        let u = r.width / 16 // drawn on a 16-point grid
        let radius = 6.4 * u
        color.setStroke()
        color.setFill()

        NSGraphicsContext.saveGraphicsState()
        if angle != 0 { // clockwise turn around the centre
            let t = NSAffineTransform()
            t.translateX(by: c.x, yBy: c.y)
            t.rotate(byDegrees: angle)
            t.translateX(by: -c.x, yBy: -c.y)
            t.concat()
        }
        // Two arcs, each ending in an arrow head pointing clockwise.
        for (from, to) in [(CGFloat(162), CGFloat(32)), (CGFloat(342), CGFloat(212))] {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: c, radius: radius, startAngle: from, endAngle: to, clockwise: true)
            arc.lineWidth = 1.6 * u
            arc.lineCapStyle = .round
            arc.stroke()
            let a = to * .pi / 180
            let end = NSPoint(x: c.x + radius * cos(a), y: c.y + radius * sin(a))
            let tangent = NSPoint(x: sin(a), y: -cos(a)) // clockwise
            let normal = NSPoint(x: cos(a), y: sin(a))
            let (w, l) = (2.3 * u, 2.9 * u)
            let head = NSBezierPath()
            head.move(to: NSPoint(x: end.x + normal.x * w, y: end.y + normal.y * w))
            head.line(to: NSPoint(x: end.x + tangent.x * l, y: end.y + tangent.y * l))
            head.line(to: NSPoint(x: end.x - normal.x * w, y: end.y - normal.y * w))
            head.close()
            head.fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        // The ridge stays still; its peak carries the data point.
        let ridge = NSBezierPath()
        let pts: [(CGFloat, CGFloat)] = [(4.4, 6.6), (6.4, 8.7), (7.6, 7.6), (9.7, 9.9), (11.6, 6.6)]
        for (i, p) in pts.enumerated() {
            let q = NSPoint(x: r.minX + p.0 * u, y: r.minY + p.1 * u)
            if i == 0 { ridge.move(to: q) } else { ridge.line(to: q) }
        }
        ridge.lineWidth = 1.4 * u
        ridge.lineCapStyle = .round
        ridge.lineJoinStyle = .round
        ridge.stroke()
        NSBezierPath(ovalIn: NSRect(x: r.minX + 9.7 * u - 1.3 * u, y: r.minY + 9.9 * u - 1.3 * u,
                                    width: 2.6 * u, height: 2.6 * u)).fill()
    }
}
