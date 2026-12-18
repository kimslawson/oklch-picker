import AppKit

/// One L, C, or H slider whose track shows the real colors at the current
/// values of the other two channels. Colors outside sRGB are striped.
final class TrackSlider: NSView {
    enum Channel {
        case lightness, chroma, hue

        var range: ClosedRange<Double> {
            switch self {
            case .lightness: return 0...1
            case .chroma: return 0...0.4
            case .hue: return 0...360
            }
        }

        /// Slider resolution, matching Oklchroma's range inputs (0.1%, 0.001, 1°).
        var resolution: Double {
            switch self {
            case .lightness: return 0.001
            case .chroma: return 0.001
            case .hue: return 1
            }
        }

        /// Arrow-key step (shift multiplies by 10).
        var step: Double {
            switch self {
            case .lightness: return 0.001
            case .chroma: return 0.001
            case .hue: return 1
            }
        }

        var name: String {
            switch self {
            case .lightness: return "Lightness"
            case .chroma: return "Chroma"
            case .hue: return "Hue"
            }
        }
    }

    let channel: Channel
    /// The full color; the slider reads its own channel from it and varies only that one.
    var color = OKLCH(l: 0.62, c: 0.15, h: 260) {
        didSet {
            if oldValue != color {
                trackImage = nil
                needsDisplay = true
            }
        }
    }
    var onChange: ((Double) -> Void)?

    /// Whether to stripe areas outside sRGB / cross-hatch areas outside P3
    /// (the checkboxes under the shades).
    var showsSRGBMarking = true {
        didSet { if oldValue != showsSRGBMarking { trackImage = nil; needsDisplay = true } }
    }
    var showsP3Marking = true {
        didSet { if oldValue != showsP3Marking { trackImage = nil; needsDisplay = true } }
    }
    /// Advanced → Pattern opacity.
    var markingOpacity = GamutPattern.defaultOpacity {
        didSet { if oldValue != markingOpacity { trackImage = nil; needsDisplay = true } }
    }

    private var trackImage: CGImage?
    private let thumbDiameter: CGFloat = 16
    private let trackHeight: CGFloat = 20

    init(channel: Channel) {
        self.channel = channel
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.init(1), for: .horizontal)
        setContentCompressionResistancePriority(.init(100), for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var value: Double {
        switch channel {
        case .lightness: return color.l
        case .chroma: return color.c
        case .hue: return color.h
        }
    }

    private func color(withValue v: Double) -> OKLCH {
        var c = color
        switch channel {
        case .lightness: c.l = v
        case .chroma: c.c = v
        case .hue: c.h = v
        }
        return c
    }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: trackHeight) }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { trackRect }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: trackRect, xRadius: trackRect.height / 2, yRadius: trackRect.height / 2).fill()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        trackImage = nil
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize.width != frame.width { trackImage = nil }
        super.setFrameSize(newSize)
    }

    private var trackRect: NSRect {
        NSRect(x: 0, y: (bounds.height - trackHeight) / 2, width: bounds.width, height: trackHeight)
    }

    private var fraction: Double {
        let r = channel.range
        return (value - r.lowerBound) / (r.upperBound - r.lowerBound)
    }

    private func thumbCenterX(_ f: Double) -> CGFloat {
        let inset = thumbDiameter / 2
        return inset + CGFloat(min(1, max(0, f))) * (trackRect.width - thumbDiameter)
    }

    var thumbRect: NSRect {
        let cx = thumbCenterX(fraction)
        return NSRect(x: cx - thumbDiameter / 2, y: trackRect.midY - thumbDiameter / 2, width: thumbDiameter, height: thumbDiameter)
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = trackRect
        let radius = r.height / 2
        let clip = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)

        if trackImage == nil { trackImage = renderTrack(size: r.size) }
        if let image = trackImage, let ctx = NSGraphicsContext.current?.cgContext {
            ctx.saveGState()
            clip.addClip()
            ctx.interpolationQuality = .none
            ctx.draw(image, in: r)
            ctx.restoreGState()
        }
        NSColor.tertiaryLabelColor.setStroke()
        let border = NSBezierPath(roundedRect: r.insetBy(dx: 0.25, dy: 0.25), xRadius: radius, yRadius: radius)
        border.lineWidth = 0.5
        border.stroke()

        let thumb = thumbRect
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = 2.5
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        shadow.set()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: thumb).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.withAlphaComponent(0.2).setStroke()
        let ring = NSBezierPath(ovalIn: thumb.insetBy(dx: 0.25, dy: 0.25))
        ring.lineWidth = 0.5
        ring.stroke()
    }

    /// Renders the track into a Display P3 bitmap so wide-gamut colors show
    /// correctly on P3 screens. Each point shows the color that value would
    /// actually produce. Outside sRGB gets diagonal stripes; outside P3 as
    /// well gets cross-hatching (see GamutPattern), each if switched on.
    private func renderTrack(size: NSSize) -> CGImage? {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let w = max(2, Int((size.width * scale).rounded()))
        let h = max(2, Int((size.height * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.displayP3) else { return nil }
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        let range = channel.range
        let period = 6 * scale
        let band = 2 * scale
        // Map pixels so the thumb center sits exactly on its value.
        let inset = Double(thumbDiameter / 2 * scale)
        let usable = Double(w) - 2 * inset

        for x in 0..<w {
            let f = min(1, max(0, (Double(x) + 0.5 - inset) / usable))
            let c = color(withValue: range.lowerBound + f * (range.upperBound - range.lowerBound))
            // The color you'd actually get there: gamut-mapped exactly like
            // the chip and the color handed to the app (colors inside P3 are
            // unchanged). Clipping each channel instead showed colors, like
            // pale cyan at 100% lightness, that can never be output.
            let p3 = ColorMath.gamutMap(c, to: .displayP3).encoded
            let outsideSRGB = !ColorMath.appearsInGamut(c, .sRGB)
            let outsideP3 = outsideSRGB && !ColorMath.appearsInGamut(c, .displayP3)
            let marking = GamutPattern.marking(outsideSRGB: outsideSRGB, outsideP3: outsideP3,
                                               showSRGB: showsSRGBMarking, showP3: showsP3Marking)
            let base = p3.map { UInt8((min(1, max(0, $0)) * 255).rounded()) }
            // Stripes are a white overlay on dark and mid colors, a dark one on
            // light colors (white stripes vanish on white, e.g. at L 100%).
            let isLight = c.l > 0.85  // gamut mapping keeps lightness
            let (ink, amount): (Double, Double) = isLight
                ? (0, markingOpacity * GamutPattern.darkStripeRatio)
                : (255, markingOpacity)
            for y in 0..<h {
                let i = (y * w + x) * 4
                if GamutPattern.isMarked(x: x, y: y, period: period, band: band, marking) {
                    for k in 0..<3 { pixels[i + k] = UInt8((Double(base[k]) * (1 - amount) + ink * amount).rounded()) }
                } else {
                    pixels[i] = base[0]
                    pixels[i + 1] = base[1]
                    pixels[i + 2] = base[2]
                }
                pixels[i + 3] = 255
            }
        }
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    // MARK: Interaction

    /// Set while the thumb is held: where on the thumb it was grabbed, so
    /// dragging moves it without a jump.
    private var grabOffset: CGFloat?
    private var grabX: CGFloat = 0
    private var isDraggingThumb = false

    private func setValue(fromX x: CGFloat) {
        let usable = trackRect.width - thumbDiameter
        let f = Double(min(1, max(0, (x - thumbDiameter / 2) / max(usable, 1))))
        let r = channel.range
        let raw = r.lowerBound + f * (r.upperBound - r.lowerBound)
        onChange?((raw / channel.resolution).rounded() * channel.resolution)
    }

    // Clicking the thumb only focuses the slider (for fine changes with the
    // arrow keys); dragging it, or clicking the track, changes the value.
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        if thumbRect.insetBy(dx: -2, dy: -2).contains(p) {
            grabOffset = p.x - thumbRect.midX
            grabX = p.x
            isDraggingThumb = false
        } else {
            grabOffset = nil
            setValue(fromX: p.x)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        if let grabOffset {
            // A little slack, so a click that wobbles doesn't nudge the value.
            if !isDraggingThumb && abs(x - grabX) < 2 { return }
            isDraggingThumb = true
            setValue(fromX: x - grabOffset)
        } else {
            setValue(fromX: x)
        }
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        grabOffset = nil
        isDraggingThumb = false
    }

    override func keyDown(with event: NSEvent) {
        let step = channel.step * (event.modifierFlags.contains(.shift) ? 10 : 1)
        switch event.specialKey {
        case .leftArrow?, .downArrow?: nudge(-step)
        case .rightArrow?, .upArrow?: nudge(step)
        default: super.keyDown(with: event)
        }
    }

    private func nudge(_ delta: Double) {
        let r = channel.range
        var v = value + delta
        if channel == .hue {
            v = v.truncatingRemainder(dividingBy: 360)
            if v < 0 { v += 360 }
        } else {
            v = min(r.upperBound, max(r.lowerBound, v))
        }
        onChange?(v)
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { channel.name }
    override func accessibilityValue() -> Any? { NSNumber(value: value) }
    override func accessibilityPerformIncrement() -> Bool { nudge(channel.step * 10); return true }
    override func accessibilityPerformDecrement() -> Bool { nudge(-channel.step * 10); return true }
}
