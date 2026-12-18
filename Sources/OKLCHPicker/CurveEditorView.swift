import AppKit

/// Shows the chroma curve. In Custom mode you can click to add a point,
/// drag points, and double-click an inner point to remove it.
final class CurveEditorView: NSView {
    var curve: ChromaCurve = .linear {
        didSet {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }
    /// Called with the new points while dragging (isFinal = false) and on mouse up (true).
    var onPointsChange: (([CurvePoint], Bool) -> Void)?

    private var dragIndex: Int?
    private let hitRadius: CGFloat = 9
    private let minGap = 0.02

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 110) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var isCustom: Bool { if case .custom = curve { return true } else { return false } }
    private var points: [CurvePoint] { if case .custom(let p) = curve { return p } else { return [] } }

    private var plot: NSRect { NSRect(x: 8, y: 6, width: bounds.width - 16, height: bounds.height - 22) }
    private func sx(_ x: Double) -> CGFloat { plot.minX + CGFloat(x) * plot.width }
    private func sy(_ y: Double) -> CGFloat { plot.maxY - CGFloat(y) * plot.height }
    private func curvePoint(_ p: NSPoint) -> CurvePoint {
        CurvePoint(x: Double((p.x - plot.minX) / plot.width), y: Double((plot.maxY - p.y) / plot.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        let frame = NSBezierPath(roundedRect: plot, xRadius: 4, yRadius: 4)
        NSColor.controlBackgroundColor.setFill()
        frame.fill()
        NSColor.tertiaryLabelColor.setStroke()
        frame.lineWidth = 0.5
        frame.stroke()

        let diagonal = NSBezierPath()
        diagonal.move(to: NSPoint(x: sx(0), y: sy(0)))
        diagonal.line(to: NSPoint(x: sx(1), y: sy(1)))
        diagonal.setLineDash([3, 3], count: 2, phase: 0)
        diagonal.lineWidth = 0.75
        NSColor.tertiaryLabelColor.setStroke()
        diagonal.stroke()

        let path = NSBezierPath()
        let samples = 100
        for i in 0...samples {
            let x = Double(i) / Double(samples)
            let p = NSPoint(x: sx(x), y: sy(curve.y(at: x)))
            if i == 0 { path.move(to: p) } else { path.line(to: p) }
        }
        path.lineWidth = 1.75
        path.lineJoinStyle = .round
        NSColor.labelColor.setStroke()
        path.stroke()

        for p in points {
            let r = NSRect(x: sx(p.x) - 4.5, y: sy(p.y) - 4.5, width: 9, height: 9)
            let dot = NSBezierPath(ovalIn: r)
            NSColor.controlBackgroundColor.setFill()
            dot.fill()
            dot.lineWidth = 1.75
            NSColor.controlAccentColor.setStroke()
            dot.stroke()
        }

        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.tertiaryLabelColor]
        ("light" as NSString).draw(at: NSPoint(x: plot.minX, y: plot.maxY + 2), withAttributes: attrs)
        let dark = "dark" as NSString
        dark.draw(at: NSPoint(x: plot.maxX - dark.size(withAttributes: attrs).width, y: plot.maxY + 2), withAttributes: attrs)
    }

    override func resetCursorRects() {
        if isCustom { addCursorRect(plot, cursor: .crosshair) }
    }

    private func nearestPoint(to p: NSPoint) -> Int? {
        var best: Int?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for (i, pt) in points.enumerated() {
            let d = hypot(sx(pt.x) - p.x, sy(pt.y) - p.y)
            if d < bestDistance { bestDistance = d; best = i }
        }
        return bestDistance <= hitRadius ? best : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard isCustom else { return }
        let loc = convert(event.locationInWindow, from: nil)
        var pts = points

        if let i = nearestPoint(to: loc) {
            if event.clickCount == 2, i > 0, i < pts.count - 1 {
                pts.remove(at: i)
                dragIndex = nil
                onPointsChange?(pts, true)
                return
            }
            dragIndex = i
            return
        }

        let c = curvePoint(loc)
        guard c.x > minGap, c.x < 1 - minGap else { return }
        guard let insertAt = pts.firstIndex(where: { $0.x > c.x }) else { return }
        if pts[insertAt].x - c.x < minGap || c.x - pts[insertAt - 1].x < minGap { return }
        pts.insert(CurvePoint(x: c.x, y: min(1, max(0, c.y))), at: insertAt)
        dragIndex = insertAt
        onPointsChange?(pts, false)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let i = dragIndex else { return }
        var pts = points
        guard i < pts.count else { return }
        let c = curvePoint(convert(event.locationInWindow, from: nil))
        pts[i].y = min(1, max(0, c.y))
        if i > 0 && i < pts.count - 1 {
            pts[i].x = min(pts[i + 1].x - minGap, max(pts[i - 1].x + minGap, c.x))
        }
        onPointsChange?(pts, false)
    }

    override func mouseUp(with event: NSEvent) {
        if dragIndex != nil {
            dragIndex = nil
            onPointsChange?(points, true)
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .image }
    override func accessibilityLabel() -> String? { "Chroma curve" }
}
