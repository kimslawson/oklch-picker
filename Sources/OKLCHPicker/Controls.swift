import AppKit

// Small shared AppKit pieces: color conversion to NSColor, the swatch,
// gamut chips, value fields, and the shade ramp.

enum DisplayColor {
    /// What the picker hands to the color panel: plain sRGB when the color
    /// fits (exact hex round-trips), otherwise Display P3, gamut-mapped if needed.
    static func nsColor(for c: OKLCH, alpha: CGFloat = 1) -> NSColor {
        if ColorMath.appearsInGamut(c, .sRGB) {
            let e = ColorMath.linear(c, in: .sRGB).clipped.encoded
            return NSColor(srgbRed: e[0], green: e[1], blue: e[2], alpha: alpha)
        }
        let e = ColorMath.gamutMap(c, to: .displayP3).encoded.map { min(1, max(0, $0)) }
        return NSColor(displayP3Red: e[0], green: e[1], blue: e[2], alpha: alpha)
    }

    /// Converts any panel color into OKLCH (nil for pattern/catalog colors that can't convert).
    static func oklch(from color: NSColor, fallbackHue: Double) -> OKLCH? {
        guard let c = color.usingColorSpace(.extendedSRGB) else { return nil }
        let linear = LinearRGB(
            r: ColorMath.decode(Double(c.redComponent)),
            g: ColorMath.decode(Double(c.greenComponent)),
            b: ColorMath.decode(Double(c.blueComponent))
        )
        var result = ColorMath.oklch(fromLinear: linear, in: .sRGB, fallbackHue: fallbackHue)
        // Remove AppKit's 32-bit conversion noise (white arrives as L ≈
        // 1.0000001), so neutral colors come in as exact neutrals.
        result.l = min(1, max(0, result.l))
        if result.c < 1e-5 {
            result.c = 0
            result.h = fallbackHue
        }
        return result
    }
}

/// The color chip: a plain square. Click copies the oklch() value;
/// double-click copies the hex value.
final class SwatchView: NSView {
    var color: OKLCH = OKLCH(l: 0.62, c: 0.15, h: 260) { didSet { needsDisplay = true } }

    /// The Colors window's opacity; copied values include it when below 100%.
    var alphaProvider: () -> Double = { 1 }

    /// Brief confirmation drawn over the chip after copying: ✓, then "OKLCH"
    /// or "HEX", then the opacity if one was included ("50%").
    private var copiedLabel: [String]?
    private var clearLabel: DispatchWorkItem?

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Click to copy OKLCH value. Double-click to copy hex value."
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: NSSize { NSSize(width: 40, height: 40) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        DisplayColor.nsColor(for: color).setFill()
        path.fill()
        NSColor.tertiaryLabelColor.setStroke()
        path.lineWidth = 0.5
        path.stroke()

        if let copiedLabel {
            // Dark text on light colors, light text on dark ones. Stacked
            // lines so it fits the 40pt chip.
            let ink: NSColor = color.l > 0.65 ? .black.withAlphaComponent(0.75) : .white
            let lines: [(String, NSFont)] = [("✓", .systemFont(ofSize: copiedLabel.count > 1 ? 10 : 12, weight: .bold))]
                + copiedLabel.map { ($0, NSFont.systemFont(ofSize: 8.5, weight: .semibold)) }
            let sized = lines.map { text, font -> (NSString, [NSAttributedString.Key: Any], NSSize) in
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
                return (text as NSString, attrs, (text as NSString).size(withAttributes: attrs))
            }
            let tighten: CGFloat = 1.5
            let total = sized.reduce(0) { $0 + $1.2.height } - tighten * CGFloat(sized.count - 1)
            var y = bounds.midY + total / 2
            for (text, attrs, size) in sized {
                y -= size.height
                text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: y), withAttributes: attrs)
                y += tighten
            }
        }
    }

    // A single click copies oklch() right away; the second click of a double
    // click then replaces it with hex. No waiting to tell the two apart.
    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 { copyHex() } else { copyOKLCH() }
    }

    private func copyOKLCH() {
        let alpha = alphaProvider()
        copy(ColorFormat.css(color, alpha: alpha), label: label("OKLCH", alpha))
    }

    private func copyHex() {
        let alpha = alphaProvider()
        copy(ColorFormat.hex(color, alpha: alpha), label: label("HEX", alpha))
    }

    func label(_ word: String, _ alpha: Double) -> [String] {
        ColorFormat.isOpaque(alpha) ? [word] : [word, ColorFormat.alphaPercent(alpha)]
    }

    private func copy(_ string: String, label: [String]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
        PickerLog.write("Copied \(string)")
        showConfirmation(label)
    }

    /// Shows the copied confirmation for a moment (also used by the snapshot tool).
    func showConfirmation(_ label: [String]) {
        copiedLabel = label
        needsDisplay = true
        clearLabel?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.copiedLabel = nil
            self?.needsDisplay = true
        }
        clearLabel = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { "Copy \(ColorFormat.css(color, alpha: alphaProvider()))" }
    override func accessibilityPerformPress() -> Bool {
        copyOKLCH()
        return true
    }
}

/// Pill showing whether the color fits a gamut: outlined green when it
/// fits, filled orange/red when it doesn't. Fixed width so nothing shifts.
final class GamutChip: NSView {
    private let name: String
    private let failColor: NSColor
    var fits = true {
        didSet {
            needsDisplay = true
            toolTip = fits ? "Inside \(name)" : "Outside \(name)"
        }
    }

    init(name: String, failColor: NSColor) {
        self.name = name
        self.failColor = failColor
        super.init(frame: .zero)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var font: NSFont { .systemFont(ofSize: 10, weight: .semibold) }

    override var intrinsicContentSize: NSSize {
        let w = (name as NSString).size(withAttributes: [.font: font]).width
        return NSSize(width: ceil(w) + 12, height: 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let pill = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        let textColor: NSColor
        if fits {
            NSColor.systemGreen.withAlphaComponent(0.6).setStroke()
            pill.lineWidth = 0.75
            pill.stroke()
            textColor = .systemGreen
        } else {
            failColor.setFill()
            pill.fill()
            textColor = .white
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        let size = (name as NSString).size(withAttributes: attrs)
        (name as NSString).draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityLabel() -> String? { fits ? "Inside \(name)" : "Outside \(name)" }
}

/// The marking used on the slider tracks: diagonal stripes for colors
/// outside sRGB, cross-hatching (stripes both ways) for colors outside
/// Display P3 too. Either can be switched off with the checkboxes under the
/// shades.
enum GamutPattern {
    enum Marking { case none, stripes, crossHatch }

    /// Pattern opacity (Advanced → Pattern opacity): how strongly the white
    /// stripes show on dark and mid colors. The dark stripes used on light
    /// colors scale with it (12% at the default 35%).
    static let defaultOpacity = 0.35
    static let opacityRange: ClosedRange<Double> = 0.10...0.80
    static let darkStripeRatio = 0.12 / 0.35

    /// What a color gets marked with, given which markings are switched on.
    /// With "Outside P3" off, colors outside P3 still get the sRGB stripes
    /// (they're outside sRGB too); with "Outside sRGB" off, only colors
    /// outside P3 are marked.
    static func marking(outsideSRGB: Bool, outsideP3: Bool, showSRGB: Bool, showP3: Bool) -> Marking {
        if outsideP3 && showP3 { return .crossHatch }
        if outsideSRGB && showSRGB { return .stripes }
        return .none
    }

    static func isMarked(x: Int, y: Int, period: Double, band: Double, _ marking: Marking) -> Bool {
        guard marking != .none else { return false }
        if Double(x + y).truncatingRemainder(dividingBy: period) < band { return true }
        guard marking == .crossHatch else { return false }
        let other = Double(x - y).truncatingRemainder(dividingBy: period)
        return (other < 0 ? other + period : other) < band
    }

    /// A small swatch of a marking, for the checkboxes.
    static func sampleImage(_ marking: Marking, opacity: Double = defaultOpacity) -> NSImage {
        let size = NSSize(width: 14, height: 10)
        return NSImage(size: size, flipped: false) { r in
            let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.25, dy: 0.25), xRadius: 2.5, yRadius: 2.5)
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            NSColor.systemGray.setFill()
            r.fill()
            // A bit stronger than on the tracks so the tiny sample stays legible.
            NSColor.white.withAlphaComponent(min(1, opacity + 0.15)).setFill()
            // Draw in half points so the pattern matches the tracks on Retina.
            let scale: CGFloat = 2
            for px in 0..<Int(r.width * scale) {
                for py in 0..<Int(r.height * scale) where isMarked(x: px, y: py, period: 6 * Double(scale), band: 2 * Double(scale), marking) {
                    NSRect(x: CGFloat(px) / scale, y: CGFloat(py) / scale, width: 1 / scale, height: 1 / scale).fill()
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            NSColor.tertiaryLabelColor.setStroke()
            path.lineWidth = 0.5
            path.stroke()
            return true
        }
    }
}

/// The two checkboxes under the shades, each with a sample of its marking:
/// switch the track stripes (outside sRGB) and cross-hatching (outside P3)
/// on or off, e.g. to see the sliders unobstructed while choosing a color.
final class GamutMarkingToggles: NSView {
    var onChange: ((_ showSRGB: Bool, _ showP3: Bool) -> Void)?

    private lazy var srgbBox = makeBox("Outside sRGB", marking: .stripes,
                                       tip: "Stripe slider areas outside sRGB (standard displays)")
    private lazy var p3Box = makeBox("Outside P3", marking: .crossHatch,
                                     tip: "Cross-hatch slider areas outside Display P3 (wide-gamut displays)")

    var showSRGB: Bool {
        get { srgbBox.state == .on }
        set { srgbBox.state = newValue ? .on : .off }
    }
    var showP3: Bool {
        get { p3Box.state == .on }
        set { p3Box.state = newValue ? .on : .off }
    }

    /// Redraws the samples at the current pattern opacity.
    var opacity = GamutPattern.defaultOpacity {
        didSet {
            guard oldValue != opacity else { return }
            setTitle(srgbBox, "Outside sRGB", .stripes)
            setTitle(p3Box, "Outside P3", .crossHatch)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        let row = hRow([srgbBox, p3Box], spacing: 6)
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func makeBox(_ title: String, marking: GamutPattern.Marking, tip: String) -> NSButton {
        let box = NSButton(checkboxWithTitle: title, target: self, action: #selector(toggled))
        box.controlSize = .small
        box.state = .on
        box.toolTip = tip
        setTitle(box, title, marking)
        box.translatesAutoresizingMaskIntoConstraints = false
        box.setContentHuggingPriority(.required, for: .horizontal)
        return box
    }

    /// Title = pattern sample + label, so the whole thing toggles the box.
    private func setTitle(_ box: NSButton, _ title: String, _ marking: GamutPattern.Marking) {
        let attachment = NSTextAttachment()
        attachment.image = GamutPattern.sampleImage(marking, opacity: opacity)
        attachment.bounds = NSRect(x: 0, y: -1.5, width: 14, height: 10)
        let text = NSMutableAttributedString(attachment: attachment)
        text.append(NSAttributedString(string: " \(title)", attributes: [
            .font: NSFont.systemFont(ofSize: 10),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        box.attributedTitle = text
    }

    @objc private func toggled() {
        onChange?(showSRGB, showP3)
    }
}

/// Compact monospaced numeric field (L, C, H, hex, advanced values).
final class ValueField: NSTextField {
    convenience init(width: CGFloat) {
        self.init(string: "")
        font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        alignment = .right
        controlSize = .small
        bezelStyle = .roundedBezel
        lineBreakMode = .byClipping
        usesSingleLineMode = true
        cell?.isScrollable = true
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: width).isActive = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

}

/// Ten shade cells, 10% or 1% apart; click one to pick it. Once focused,
/// ← and → pick the neighboring shade.
final class RampView: NSView, NSViewToolTipOwner {
    private(set) var steps: [Int] = []
    private(set) var shades: [OKLCH] = []
    var selectedStep = 50 {
        didSet {
            needsDisplay = true
            noteFocusRingMaskChanged()
        }
    }
    /// Called with the step (10, 20… or any 1–100) of the shade to pick.
    var onPick: ((Int) -> Void)?
    /// ← or → (-1 or 1). The neighbor may be outside the ten shown.
    var onMove: ((Int) -> Void)?

    /// Nil when the selected shade isn't among the ten shown.
    private var selectedIndex: Int? { steps.firstIndex(of: selectedStep) }

    func show(_ shades: [OKLCH], steps: [Int]) {
        self.shades = shades
        self.steps = steps
        needsDisplay = true
        noteFocusRingMaskChanged()
        // The tooltip areas stay: the swatches don't move, and the text is
        // looked up when a tooltip shows.
        if shades.count != toolTipCount { updateToolTips() }
    }
    private var toolTipCount = 0

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 22) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Keyboard focus

    override var acceptsFirstResponder: Bool { true }

    /// The focus ring goes around the selected shade, not the whole strip.
    override var focusRingMaskBounds: NSRect {
        guard let i = selectedIndex, shades.indices.contains(i) else { return bounds }
        return cellRect(i).insetBy(dx: -1.5, dy: -1.5)
    }

    override func drawFocusRingMask() {
        guard let i = selectedIndex, shades.indices.contains(i) else {
            bounds.fill()
            return
        }
        NSBezierPath(roundedRect: cellRect(i).insetBy(dx: -1.5, dy: -1.5), xRadius: 4, yRadius: 4).fill()
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow?: onMove?(-1)
        case .rightArrow?: onMove?(1)
        case .home?: pick(0)
        case .end?: pick(shades.count - 1)
        default: super.keyDown(with: event)
        }
    }

    private func pick(_ i: Int) {
        guard steps.indices.contains(i) else { return }
        onPick?(steps[i])
    }

    private func cellRect(_ i: Int) -> NSRect {
        let gap: CGFloat = 2
        let n = CGFloat(max(shades.count, 1))
        let w = (bounds.width - 4 - gap * (n - 1)) / n
        return NSRect(x: 2 + CGFloat(i) * (w + gap), y: 2, width: w, height: bounds.height - 4)
    }

    override func draw(_ dirtyRect: NSRect) {
        for (i, shade) in shades.enumerated() {
            let r = cellRect(i)
            DisplayColor.nsColor(for: shade).setFill()
            NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3).fill()
            if i == selectedIndex {
                let ring = NSBezierPath(roundedRect: r.insetBy(dx: -1.5, dy: -1.5), xRadius: 4, yRadius: 4)
                ring.lineWidth = 1.5
                NSColor.labelColor.setStroke()
                ring.stroke()
            }
        }
    }

    // One tooltip rect per shade. AppKit does NOT retain a tooltip's owner,
    // so the owner must be something that lives as long as the rects do:
    // this view. (Passing the tooltip text itself as the owner let it be
    // freed, and hovering then crashed the picker's helper process.)
    private func updateToolTips() {
        removeAllToolTips()
        toolTipCount = shades.count
        for i in shades.indices {
            addToolTip(cellRect(i), owner: self, userData: nil)
        }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        guard let i = shades.indices.first(where: { cellRect($0).insetBy(dx: -1, dy: -2).contains(point) }) else { return "" }
        return "\(steps[i]): \(ColorFormat.css(shades[i]))"
    }

    override func layout() {
        super.layout()
        updateToolTips()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        for i in shades.indices where cellRect(i).insetBy(dx: -1, dy: -2).contains(p) {
            pick(i)
            return
        }
    }

    // MARK: Accessibility (VoiceOver can step through shades like a slider)

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { "Shades" }
    override func accessibilityValue() -> Any? {
        guard let i = selectedIndex, shades.indices.contains(i) else { return nil }
        return "\(steps[i]): \(ColorFormat.css(shades[i]))"
    }
    override func accessibilityPerformIncrement() -> Bool { onMove?(1); return true }
    override func accessibilityPerformDecrement() -> Bool { onMove?(-1); return true }
}

/// A plain SF Symbol button: the eyedropper, and the ‹ › arrows beside the
/// 1% shades.
final class IconButton: NSButton {
    convenience init(symbol: String, size: CGFloat, weight: NSFont.Weight, label: String, target: AnyObject, action: Selector) {
        self.init(frame: .zero)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight))
        setAccessibilityLabel(label)
        imagePosition = .imageOnly
        isBordered = false
        updateTint()
        self.target = target
        self.action = action
        translatesAutoresizingMaskIntoConstraints = false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Draws this many points right of where layout puts it (negative: left),
    /// without changing the spacing around it.
    var visualShift: CGFloat = 0 { didSet { invalidateIntrinsicContentSize() } }
    override var alignmentRectInsets: NSEdgeInsets {
        let i = super.alignmentRectInsets
        return NSEdgeInsets(top: i.top, left: i.left - visualShift, bottom: i.bottom, right: i.right + visualShift)
    }

    // Full-strength when it can be used, faint when it can't, so the two
    // are easy to tell apart at this size.
    override var isEnabled: Bool { didSet { updateTint() } }
    private func updateTint() { contentTintColor = isEnabled ? .labelColor : .tertiaryLabelColor }

    /// Acts on press, then keeps going while held (the ‹ › arrows).
    var repeatsWhileHeld = false
    private var repeatTimer: Timer?

    override func mouseDown(with event: NSEvent) {
        guard repeatsWhileHeld else { return super.mouseDown(with: event) }
        guard isEnabled else { return }
        highlight(true)
        sendAction(action, to: target)
        let timer = Timer(fire: Date(timeIntervalSinceNow: 0.4), interval: 0.07, repeats: true) { [weak self] timer in
            guard let self, self.isEnabled, self.window != nil else { return timer.invalidate() }
            self.sendAction(self.action, to: self.target)
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer?.invalidate()
        repeatTimer = timer
    }

    override func mouseUp(with event: NSEvent) {
        guard repeatsWhileHeld else { return super.mouseUp(with: event) }
        repeatTimer?.invalidate()
        repeatTimer = nil
        highlight(false)
    }
}

/// The picker's outermost view. In the Colors window the picker runs in a
/// helper process that usually isn't the active app, and windows show no
/// tooltips then unless told to.
final class PickerRootView: NSView {
    /// Called when the width changes, before the new layout.
    var onResize: (() -> Void)?

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize.width != frame.width
        super.setFrameSize(newSize)
        if changed { onResize?() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.allowsToolTipsWhenApplicationIsInactive = true
    }
}

/// Builds horizontal rows quickly.
func hRow(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
    let row = NSStackView(views: views)
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = spacing
    row.distribution = .fill
    row.translatesAutoresizingMaskIntoConstraints = false
    return row
}

/// Flexible empty view for pushing things apart in a stack row.
func flexibleSpace() -> NSView {
    let v = NSView()
    v.translatesAutoresizingMaskIntoConstraints = false
    v.setContentHuggingPriority(.init(1), for: .horizontal)
    v.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    return v
}

func smallLabel(_ text: String, size: CGFloat = 11, color: NSColor = .secondaryLabelColor, weight: NSFont.Weight = .regular) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.font = .systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.lineBreakMode = .byTruncatingTail
    l.translatesAutoresizingMaskIntoConstraints = false
    return l
}

func smallButton(_ title: String, target: AnyObject, action: Selector) -> NSButton {
    let b = NSButton(title: title, target: target, action: action)
    b.bezelStyle = .push
    b.controlSize = .small
    b.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    b.translatesAutoresizingMaskIntoConstraints = false
    b.setContentHuggingPriority(.required, for: .horizontal)
    b.setContentCompressionResistancePriority(.required, for: .horizontal)
    return b
}

func smallSegmented(_ labels: [String], target: AnyObject, action: Selector) -> NSSegmentedControl {
    let s = NSSegmentedControl(labels: labels, trackingMode: .selectOne, target: target, action: action)
    s.controlSize = .small
    s.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    s.translatesAutoresizingMaskIntoConstraints = false
    s.setContentHuggingPriority(.required, for: .horizontal)
    s.setContentCompressionResistancePriority(.required, for: .horizontal)
    return s
}
