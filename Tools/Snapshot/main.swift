// Renders the picker's views to PNGs without installing anything, for
// checking layout in light and dark mode:
//   scripts/snapshot.sh <output-dir>
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)

extension NSView {
    func firstSubview<T: NSView>(of type: T.Type) -> T? {
        for v in subviews {
            if let t = v as? T { return t }
            if let t = v.firstSubview(of: type) { return t }
        }
        return nil
    }
}

func snapshot(_ vc: NSViewController, width: CGFloat, appearance: NSAppearance.Name, name: String) {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 400),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: appearance)
    window.contentViewController = vc
    let view = vc.view
    view.frame.size.width = width
    window.setContentSize(NSSize(width: width, height: view.fittingSize.height))
    view.layoutSubtreeIfNeeded()
    window.displayIfNeeded()

    let size = view.bounds.size
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        (appearance == .darkAqua ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSRect(origin: .zero, size: size).fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
    }
    let url = outDir.appendingPathComponent("\(name).png")
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    print("wrote \(url.path) (\(Int(size.width))×\(Int(size.height)))")
}

for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
    let picker = PickerViewController()
    _ = picker.view
    picker.setColorFromHost(OKLCH(l: 0.62, c: 0.15, h: 260))
    snapshot(picker, width: 225, appearance: appearance, name: "picker-\(suffix)")

    // 1% shades, with the paging arrows in the margins.
    let fine = PickerViewController()
    _ = fine.view
    fine.setColorFromHost(OKLCH(l: 0.62, c: 0.15, h: 260))
    func allSegmented(_ v: NSView) -> [NSSegmentedControl] { v.subviews.flatMap { ($0 as? NSSegmentedControl).map { [$0] } ?? allSegmented($0) } }
    if let control = allSegmented(fine.view).first(where: { $0.label(forSegment: 1) == "1%" }) {
        control.selectedSegment = 1
        control.sendAction(control.action, to: control.target)
    }
    print("needs \(fine.neededWidth)×\(fine.neededHeight)")
    snapshot(fine, width: 225, appearance: appearance, name: "picker-fine-\(suffix)")

    // Undo enabled, redo not; 1% at the dark end (‹ disabled, › enabled).
    let edited = PickerViewController()
    _ = edited.view
    edited.setColorFromHost(OKLCH(l: 0.62, c: 0.15, h: 260))
    if let control = allSegmented(edited.view).first(where: { $0.label(forSegment: 1) == "1%" }) {
        control.selectedSegment = 1
        control.sendAction(control.action, to: control.target)
    }
    func allIcons(_ v: NSView) -> [IconButton] { v.subviews.flatMap { ($0 as? IconButton).map { [$0] } ?? allIcons($0) } }
    let icons = allIcons(edited.view)
    for _ in 0..<50 { icons.first { $0.accessibilityLabel() == "One shade darker" }?.performClick(nil) }
    // An edit, so Undo is enabled (a click on the ramp picks a shade).
    if let ramp = edited.view.firstSubview(of: RampView.self) {
        edited.view.layoutSubtreeIfNeeded()
        ramp.onPick?(5)
    }
    snapshot(edited, width: 225, appearance: appearance, name: "picker-undo-\(suffix)")

    // Widened: room for "Fit to gamut".
    let widened = PickerViewController()
    _ = widened.view
    widened.setColorFromHost(OKLCH(l: 0.62, c: 0.15, h: 260))
    snapshot(widened, width: 320, appearance: appearance, name: "picker-wide-\(suffix)")

    // Chip confirmation with opacity, as after clicking at 50% Opacity.
    let translucent = PickerViewController()
    translucent.alphaProvider = { 0.5 }
    _ = translucent.view
    translucent.setColorFromHost(OKLCH(l: 0.62, c: 0.15, h: 260))
    if let chip = translucent.view.firstSubview(of: SwatchView.self) {
        chip.showConfirmation(chip.label("OKLCH", 0.5))  // without touching the clipboard
    }
    snapshot(translucent, width: 225, appearance: appearance, name: "picker-copied-alpha-\(suffix)")

    let wide = PickerViewController()
    _ = wide.view
    wide.setColorFromHost(OKLCH(l: 0.7, c: 0.3, h: 145))
    snapshot(wide, width: 225, appearance: appearance, name: "picker-wide-gamut-\(suffix)")

    // White as it arrives from an app (via NSColor), which used to carry
    // float noise that made the gamut pills show it as out of gamut.
    let white = PickerViewController()
    _ = white.view
    white.setColorFromHost(DisplayColor.oklch(from: .white, fallbackHue: 260)!)
    snapshot(white, width: 225, appearance: appearance, name: "picker-white-\(suffix)")

    // Both track markings switched off (set on the views directly, so the
    // snapshot tool doesn't write the picker's saved settings).
    let clean = PickerViewController()
    _ = clean.view
    clean.setColorFromHost(OKLCH(l: 0.7, c: 0.3, h: 145))
    if let toggles = clean.view.firstSubview(of: GamutMarkingToggles.self) {
        toggles.showSRGB = false
        toggles.showP3 = false
    }
    func allSliders(_ v: NSView) -> [TrackSlider] { v.subviews.flatMap { ($0 as? TrackSlider).map { [$0] } ?? allSliders($0) } }
    for slider in allSliders(clean.view) {
        slider.showsSRGBMarking = false
        slider.showsP3Marking = false
    }
    snapshot(clean, width: 225, appearance: appearance, name: "picker-no-markings-\(suffix)")

    // Pattern opacity at both ends of a useful range.
    for opacity in [0.15, 0.70] {
        let vc = PickerViewController()
        _ = vc.view
        vc.setColorFromHost(OKLCH(l: 0.7, c: 0.3, h: 145))
        for slider in allSliders(vc.view) { slider.markingOpacity = opacity }
        vc.view.firstSubview(of: GamutMarkingToggles.self)?.opacity = opacity
        snapshot(vc, width: 225, appearance: appearance, name: "picker-pattern-\(Int(opacity * 100))-\(suffix)")
    }

    // 100% lightness: the C and H tracks should be plain (striped) white,
    // since no chroma is possible there.
    let top = PickerViewController()
    _ = top.view
    top.setColorFromHost(OKLCH(l: 1, c: 0.2, h: 260))
    snapshot(top, width: 225, appearance: appearance, name: "picker-l100-\(suffix)")

    // Long two-decimal values, as from a hex or another app: should shrink to fit.
    let long = PickerViewController()
    _ = long.view
    long.setColorFromHost(ColorFormat.parseHex("#4d84df")!)
    snapshot(long, width: 225, appearance: appearance, name: "picker-long-value-\(suffix)")

    let adv = AdvancedViewController()
    var s = RampSettings.defaults
    s.curve = .custom([CurvePoint(x: 0, y: 0.1), CurvePoint(x: 0.35, y: 0.8), CurvePoint(x: 0.7, y: 0.6), CurvePoint(x: 1, y: 1)])
    s.hueShift = -45
    s.chromaFloor = 0.04
    adv.settings = s
    adv.showsLogButton = true
    adv.markingOpacity = 0.35
    snapshot(adv, width: 264, appearance: appearance, name: "advanced-\(suffix)")
}
