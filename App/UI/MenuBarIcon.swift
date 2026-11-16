import AppKit

/// Draws the menu bar icon as a template image so macOS colors it for light and dark menu bars.
enum MenuBarIcon {
    static func image(for state: AppModel.IconState) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            let s: CGFloat = 15.5 / 124
            let dx = (18 - 100 * s) / 2, dy: CGFloat = 1.3
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: dx + x * s, y: dy + y * s) }

            func chevron(_ y: CGFloat, alpha: CGFloat) {
                let path = NSBezierPath()
                path.move(to: p(14, y)); path.line(to: p(50, y + 26)); path.line(to: p(86, y))
                path.lineWidth = 17 * s
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                NSColor.black.withAlphaComponent(alpha).setStroke()
                path.stroke()
            }

            let blockRect = NSRect(x: dx + 8 * s, y: dy + 78 * s, width: 84 * s, height: 36 * s)
            let block = NSBezierPath(roundedRect: blockRect, xRadius: 8 * s, yRadius: 8 * s)

            switch state {
            case .idle:
                chevron(14, alpha: 1); chevron(44, alpha: 1)
                let outline = NSBezierPath(roundedRect: blockRect.insetBy(dx: 0.6, dy: 0.6), xRadius: 7 * s, yRadius: 7 * s)
                outline.lineWidth = 1.2
                NSColor.black.setStroke(); outline.stroke()
            case .ready:
                chevron(14, alpha: 1); chevron(44, alpha: 1)
                NSColor.black.setFill(); block.fill()
            case .busy(let fraction):
                chevron(14, alpha: 0.35); chevron(44, alpha: 1)
                let outline = NSBezierPath(roundedRect: blockRect.insetBy(dx: 0.6, dy: 0.6), xRadius: 7 * s, yRadius: 7 * s)
                outline.lineWidth = 1.2
                NSColor.black.setStroke(); outline.stroke()
                var fill = blockRect
                fill.size.width *= CGFloat(max(0.08, min(1, fraction)))
                NSGraphicsContext.saveGraphicsState()
                block.addClip()
                NSColor.black.setFill(); NSBezierPath(rect: fill).fill()
                NSGraphicsContext.restoreGraphicsState()
            case .done:
                let check = NSBezierPath()
                check.move(to: p(20, 40)); check.line(to: p(42, 62)); check.line(to: p(82, 18))
                check.lineWidth = 17 * s
                check.lineCapStyle = .round; check.lineJoinStyle = .round
                NSColor.black.setStroke(); check.stroke()
                NSColor.black.setFill(); block.fill()
            case .attention:
                chevron(14, alpha: 1); chevron(44, alpha: 1)
                NSColor.black.setFill(); block.fill()
                // A small notch in the block signals "needs a look".
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: NSRect(x: 9 - 1.6, y: blockRect.midY - 1.6, width: 3.2, height: 3.2)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Backer"
        return image
    }
}
