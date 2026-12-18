import AppKit

/// The class macOS loads from the .colorPicker bundle (NSPrincipalClass).
/// It shows up as an extra page in the standard Colors window of any app
/// that uses it.
@objc(OKLCHColorPicker)
final class OKLCHColorPicker: NSColorPicker, NSColorPickingCustom {
    /// A mode number that doesn't clash with the built-in pickers (0–9).
    static let mode = NSColorPanel.Mode(rawValue: 4248) ?? .wheel

    private lazy var controller: PickerViewController = {
        let vc = PickerViewController()
        vc.onColorChange = { [weak self] c, alpha in self?.send(c, alpha: alpha) }
        vc.alphaProvider = { [weak self] in
            guard let self, self.colorPanel.showsAlpha else { return 1 }
            return Double(self.colorPanel.alpha)
        }
        return vc
    }()

    /// Colors we recently handed the panel. The panel echoes each one back
    /// through setColor, asynchronously and possibly late (the picker runs in
    /// a separate process), so an old echo must not overwrite a newer edit.
    private var recentlySent: [(lab: OKLab, time: Date)] = []

    required init?(pickerMask mask: Int, colorPanel owningColorPanel: NSColorPanel) {
        super.init(pickerMask: mask, colorPanel: owningColorPanel)
        PickerLog.session()
    }

    func supportsMode(_ mode: NSColorPanel.Mode) -> Bool { mode == Self.mode }
    func currentMode() -> NSColorPanel.Mode { Self.mode }

    func provideNewView(_ initialRequest: Bool) -> NSView {
        if initialRequest {
            if let c = DisplayColor.oklch(from: colorPanel.color, fallbackHue: controller.current.h) {
                PickerLog.write("Opened in the Colors window with \(ColorFormat.css(c))")
                controller.setColorFromHost(c)
            } else {
                PickerLog.write("Opened in the Colors window; couldn't convert its color \(colorPanel.color)")
            }
        }
        return controller.view
    }

    func setColor(_ newColor: NSColor) {
        guard let c = DisplayColor.oklch(from: newColor, fallbackHue: controller.current.h) else {
            PickerLog.write("Couldn't convert color from the app: \(newColor)")
            return
        }
        // Ignore echoes of what we sent (possibly gamut-mapped or converted),
        // so dragging into out-of-gamut territory doesn't snap the sliders back.
        let now = Date()
        recentlySent.removeAll { now.timeIntervalSince($0.time) > 2 }
        if recentlySent.contains(where: { ColorMath.deltaEOK($0.lab, c.lab) < 0.002 }) { return }
        // Only component-based colors have a color space; asking a catalog
        // or pattern color for one throws.
        let space = newColor.type == .componentBased ? (newColor.colorSpace.localizedName ?? "unnamed space") : "catalog color"
        PickerLog.write("Color from the app: \(ColorFormat.css(c)) (\(space))")
        controller.setColorFromHost(c)
    }

    /// Hands a color to the Colors window. `newAlpha` (from a pasted color)
    /// sets the Opacity slider; otherwise the current opacity is kept. Apps
    /// that hide Opacity get fully opaque colors.
    private func send(_ c: OKLCH, alpha newAlpha: Double? = nil) {
        let alpha: CGFloat
        if !colorPanel.showsAlpha {
            alpha = 1
            if newAlpha != nil { PickerLog.write("Ignored pasted opacity: this app hides the Opacity slider") }
        } else if let newAlpha {
            alpha = CGFloat(newAlpha)
            PickerLog.write("Opacity set from pasted color: \(ColorFormat.alphaPercent(newAlpha))")
        } else {
            alpha = colorPanel.alpha
        }
        let ns = DisplayColor.nsColor(for: c, alpha: alpha)
        if let lab = DisplayColor.oklch(from: ns, fallbackHue: c.h)?.lab {
            recentlySent.append((lab, Date()))
            if recentlySent.count > 200 { recentlySent.removeFirst(recentlySent.count - 200) }
        }
        log.debug("send \(ColorFormat.css(c), privacy: .public)")
        colorPanel.color = ns
    }

    override func provideNewButtonImage() -> NSImage { ToolbarIcon.image }
    override var buttonToolTip: String { "OKLCH" }
    /// The Colors window won't shrink below this, so it's sized to what the
    /// controls need: no dead space above the Opacity slider, no clipping.
    ///
    /// NSColorPanel undercounts its own chrome when turning this into the
    /// window's minimum: at minimum size the picker gets 33pt less than
    /// requested with the Opacity slider shown, 26pt less without it
    /// (measured on macOS 15.7 with scripts/panel-test.sh --min). Ask for the
    /// larger difference extra so the controls never get cut off.
    private static let panelUndercount: CGFloat = 33

    override var minContentSize: NSSize {
        NSSize(width: controller.neededWidth, height: controller.neededHeight + Self.panelUndercount)
    }
}

enum ToolbarIcon {
    /// The Colors window toolbar button: a ring of OKLCH hues at even
    /// lightness and chroma, with a dark checkmark on a white center.
    ///
    /// The picker's process draws this once and the Colors window keeps the
    /// picture, so it can't follow Light/Dark mode (a label-colored check
    /// stayed dark and vanished on the dark toolbar). The white center makes
    /// the same picture read on both.
    static let image: NSImage = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
        drawRing(in: rect, checkmarkColor: NSColor(white: 0.15, alpha: 1), centerColor: NSColor(white: 0.98, alpha: 1))
        return true
    }

    /// Draws the hue ring scaled to `rect` (designed on a 32pt grid: outer
    /// radius 13, inner 7). With `checkmarkColor`, a checkmark sits in the
    /// center hole (the toolbar icon uses it; Tools/Icons also renders both
    /// versions as image files).
    static func drawRing(in rect: NSRect, checkmarkColor: NSColor? = nil, centerColor: NSColor? = nil) {
        let unit = min(rect.width, rect.height) / 32
        let center = NSPoint(x: rect.midX, y: rect.midY)
        let outer = 13 * unit, inner = 7 * unit
        let segments = 72
        for i in 0..<segments {
            let a0 = CGFloat(i) / CGFloat(segments) * 360
            let a1 = CGFloat(i + 1) / CGFloat(segments) * 360 + 0.6
            let path = NSBezierPath()
            path.appendArc(withCenter: center, radius: outer, startAngle: a0, endAngle: a1)
            path.appendArc(withCenter: center, radius: inner, startAngle: a1, endAngle: a0, clockwise: true)
            path.close()
            DisplayColor.nsColor(for: OKLCH(l: 0.72, c: 0.13, h: Double(a0))).setFill()
            path.fill()
        }
        let r = inner
        if let centerColor {
            centerColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)).fill()
        }
        guard let checkmarkColor else { return }
        // A checkmark filling most of the hole, with round ends.
        let check = NSBezierPath()
        check.move(to: NSPoint(x: center.x - 0.52 * r, y: center.y + 0.02 * r))
        check.line(to: NSPoint(x: center.x - 0.14 * r, y: center.y - 0.38 * r))
        check.line(to: NSPoint(x: center.x + 0.54 * r, y: center.y + 0.40 * r))
        check.lineWidth = 0.26 * r
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        checkmarkColor.setStroke()
        check.stroke()
    }
}
