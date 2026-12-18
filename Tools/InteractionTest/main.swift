// Drives the picker's real controls in an offscreen window and checks that
// every slider and its field stay connected, both ways, including while the
// field has the cursor:
//   scripts/interaction-test.sh
import AppKit

_ = NSApplication.shared
NSApp.setActivationPolicy(.accessory)

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print("\(ok ? "  ok  " : " FAIL ") \(what)")
    if !ok { failures += 1 }
}

extension NSView {
    func all<T: NSView>(_ type: T.Type) -> [T] {
        subviews.flatMap { v in ((v as? T).map { [$0] } ?? []) + v.all(type) }
    }
}

func host(_ vc: NSViewController, width: CGFloat) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: width, height: 400),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.contentViewController = vc
    window.setContentSize(NSSize(width: width, height: vc.view.fittingSize.height))
    window.orderFrontRegardless()
    vc.view.layoutSubtreeIfNeeded()
    return window
}

/// Types into a field through the window's field editor, like a person would.
func type(_ text: String, into field: NSTextField) {
    if field.currentEditor() == nil { field.window?.makeFirstResponder(field) }
    let editor = field.currentEditor() as! NSTextView
    editor.selectAll(nil)
    editor.insertText(text, replacementRange: editor.selectedRange())
}

/// What the user sees: the field editor's text while the cursor is there.
func shown(_ field: NSTextField) -> String { field.currentEditor()?.string ?? field.stringValue }

func slide(_ slider: NSSlider, to v: Double) {
    slider.doubleValue = v
    slider.sendAction(slider.action, to: slider.target)
}

func mouse(_ type: NSEvent.EventType, at p: NSPoint, in view: NSView) -> NSEvent {
    NSEvent.mouseEvent(with: type, location: view.convert(p, to: nil), modifierFlags: [], timestamp: 0,
                       windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
}

// MARK: Advanced popover

print("Advanced popover")
do {
    let adv = AdvancedViewController()
    adv.settings = .defaults
    var settings = RampSettings.defaults
    var opacity = 0.35
    adv.onChange = { settings = $0 }
    adv.onMarkingOpacityChange = { opacity = $0 }
    let window = host(adv, width: 264)
    let fields = adv.view.all(ValueField.self), sliders = adv.view.all(NSSlider.self)
    let names = ["Hue shift", "Chroma floor", "Pattern opacity"]
    let slideTo = [-40.0, 0.05, 0.6], slideText = ["-40°", "0.050", "60%"], minText = ["-90°", "0.000", "10%"]
    let typed = ["33", "0.07", "20"], typedValue = [33.0, 0.07, 0.2], settled = ["33°", "0.070", "20%"]
    func model(_ i: Int) -> Double { [settings.hueShift, settings.chromaFloor, opacity][i] }
    check(fields.count == 3 && sliders.count == 3, "three sliders, three fields")

    // The cursor in any field must not stop any slider from updating its own.
    for focus in 0..<3 {
        for i in 0..<3 {
            window.makeFirstResponder(fields[focus])
            slide(sliders[i], to: sliders[i].minValue)
            check(shown(fields[i]) == minText[i], "slide \(names[i]) to its left end with the cursor in \(names[focus]): field shows \(shown(fields[i]))")
            slide(sliders[i], to: slideTo[i])
            check(shown(fields[i]) == slideText[i] && abs(model(i) - slideTo[i]) < 1e-9,
                  "slide \(names[i]) with the cursor in \(names[focus]): field shows \(shown(fields[i]))")
        }
    }
    for i in 0..<3 {
        type(typed[i], into: fields[i])
        check(abs(sliders[i].doubleValue - typedValue[i]) < 1e-9 && abs(model(i) - typedValue[i]) < 1e-9, "type \(typed[i]) in \(names[i]): slider follows")
        check(shown(fields[i]) == typed[i], "typing in \(names[i]) isn't reformatted under the cursor")
        window.makeFirstResponder(nil)
        check(fields[i].stringValue == settled[i], "leaving \(names[i]) shows \(fields[i].stringValue)")
        type(typed[i], into: fields[i])
        slide(sliders[i], to: slideTo[i])
        check(shown(fields[i]) == slideText[i], "slide \(names[i]) right after typing in it: field shows \(shown(fields[i]))")
        window.makeFirstResponder(nil)
        check(fields[i].stringValue == slideText[i] && abs(model(i) - slideTo[i]) < 1e-9, "…and the slider's value survives leaving the field")
    }
    window.makeFirstResponder(fields[0])
    adv.view.all(NSButton.self).first { $0.title == "Reset to defaults" }!.performClick(nil)
    check(shown(fields[0]) == "20°" && sliders[0].doubleValue == 20, "Reset updates the focused field too: \(shown(fields[0]))")
}

// MARK: Main view

print("L, C, H")
do {
    let picker = PickerViewController()
    var sent: OKLCH?
    picker.onColorChange = { c, _ in sent = c }
    let window = host(picker, width: max(225, picker.neededWidth))
    let start = OKLCH(l: 0.62, c: 0.15, h: 260)
    picker.setColorFromHost(start)
    let sliders = picker.view.all(TrackSlider.self)
    let values = picker.view.all(ValueField.self)  // hex, L, C, H
    let hex = values[0], fields = Array(values[1...])
    let css = picker.view.all(NSTextField.self).first { $0.isEditable && !($0 is ValueField) }!
    let names = ["L", "C", "H"], typed = ["40", "0.1", "90"], typedValue = [0.4, 0.1, 90]

    for i in 0..<3 {
        let s = sliders[i]
        for p in [s.bounds.width * 0.3, s.bounds.width * 0.7] {
            window.makeFirstResponder(fields[i])
            s.mouseDown(with: mouse(.leftMouseDown, at: NSPoint(x: p - 10, y: s.bounds.midY), in: s))
            s.mouseDragged(with: mouse(.leftMouseDragged, at: NSPoint(x: p, y: s.bounds.midY), in: s))
            s.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: p, y: s.bounds.midY), in: s))
            let n = Double(shown(fields[i])) ?? -1
            check(abs(n - s.value * (i == 0 ? 100 : 1)) < 1e-6 && sent == picker.current, "drag \(names[i]): field shows \(shown(fields[i]))")
        }
        // Clicking the thumb focuses without changing; arrows then nudge it.
        let before = s.value, thumb = NSPoint(x: s.thumbRect.midX + 3, y: s.bounds.midY)
        window.makeFirstResponder(fields[i])
        s.mouseDown(with: mouse(.leftMouseDown, at: thumb, in: s))
        s.mouseDragged(with: mouse(.leftMouseDragged, at: NSPoint(x: thumb.x + 1, y: thumb.y), in: s))
        s.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: thumb.x + 1, y: thumb.y), in: s))
        check(s.value == before && window.firstResponder === s, "click \(names[i])'s thumb: focused, value stays \(before)")
        let arrow = String(NSEvent.SpecialKey.rightArrow.unicodeScalar)
        s.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                         context: nil, characters: arrow, charactersIgnoringModifiers: arrow, isARepeat: false, keyCode: 124)!)
        check(abs(s.value - before - s.channel.step) < 1e-9, "…then → nudges it by one step: \(shown(fields[i]))")
        // Dragging the thumb moves it from where it was grabbed, no jump.
        let start = s.value, from = NSPoint(x: s.thumbRect.midX + 5, y: s.bounds.midY)
        s.mouseDown(with: mouse(.leftMouseDown, at: from, in: s))
        s.mouseDragged(with: mouse(.leftMouseDragged, at: NSPoint(x: from.x - 20, y: from.y), in: s))
        let perPoint = (s.channel.range.upperBound - s.channel.range.lowerBound) / Double(s.bounds.width - 16)
        check(abs((start - s.value) - 20 * perPoint) < 2 * s.channel.resolution, "drag \(names[i])'s thumb 20pt left: \(start) → \(s.value)")
        s.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: from.x - 20, y: from.y), in: s))
        // VoiceOver moves the slider without moving the cursor out of the field.
        window.makeFirstResponder(fields[i])
        _ = s.accessibilityPerformIncrement()
        check(abs((Double(shown(fields[i])) ?? -1) - s.value * (i == 0 ? 100 : 1)) < 1e-6, "adjust \(names[i]) with the cursor in its field: \(shown(fields[i]))")
        type(typed[i], into: fields[i])
        check(abs(s.value - typedValue[i]) < 1e-9, "type \(typed[i]) in \(names[i]): slider follows")
        check(shown(fields[i]) == typed[i], "typing in \(names[i]) isn't reformatted under the cursor")
    }
    for (field, name) in [(css, "oklch()"), (hex, "hex")] + zip(fields, names) {
        picker.setColorFromHost(OKLCH(l: 0.3, c: 0.05, h: 10))
        window.makeFirstResponder(nil)
        window.makeFirstResponder(field)
        let before = shown(field)
        picker.setColorFromHost(start)
        check(shown(field) != before, "a color from the app shows in the \(name) field while it has the cursor: \(shown(field))")
    }
    type("#4d8", into: hex)
    picker.setColorFromHost(OKLCH(l: 0.3, c: 0.05, h: 10))
    check(shown(hex) == "#4d8", "a color from the app doesn't wipe half-typed text")
}

// MARK: Eyedropper and header

print("Header")
do {
    let picker = PickerViewController()
    var sent: OKLCH?, sentAlpha: Double?
    picker.onColorChange = { c, a in sent = c; sentAlpha = a }
    let window = host(picker, width: picker.neededWidth)
    check(picker.neededWidth <= 225, "the picker still fits 225pt: \(picker.neededWidth)")
    let hex = picker.view.all(ValueField.self)[0]
    let dropper = picker.view.all(IconButton.self).first { $0.accessibilityLabel() == "Pick a color from the screen" }!
    let chips = picker.view.all(GamutChip.self)
    check(dropper.frame.maxX <= chips[0].frame.minX && chips[0].frame.maxX <= chips[1].frame.minX && chips[1].frame.maxX <= hex.frame.minX,
          "eyedropper, sRGB, P3, hex, left to right")
    func f(_ v: NSView) -> NSRect { v.convert(v.bounds, to: picker.view) }
    let row = dropper.superview!
    check(abs(f(dropper).minX - (f(row).minX - 2)) < 0.5 && f(dropper).minX > f(picker.view.all(SwatchView.self)[0]).maxX,
          "the eyedropper sits 2pt left of its row, clear of the swatch: \(f(dropper).minX) vs \(f(row).minX)")
    // Digits are the widest characters in this font.
    hex.stringValue = "#888888"
    check(hex.cell!.cellSize.width <= hex.frame.width, "the widest hex value fits: \(hex.cell!.cellSize.width) of \(hex.frame.width)")
    window.makeFirstResponder(hex)
    for c in [NSColor(srgbRed: 1, green: 0.4, blue: 0, alpha: 1), NSColor(displayP3Red: 0, green: 1, blue: 0.2, alpha: 1)] {
        picker.useSampled(c)
        let back = DisplayColor.nsColor(for: sent!).usingColorSpace(c.colorSpace)!
        check(abs(back.redComponent - c.redComponent) < 0.002 && abs(back.greenComponent - c.greenComponent) < 0.002
              && abs(back.blueComponent - c.blueComponent) < 0.002 && sentAlpha == nil, "a color from the loupe reaches the app unchanged: \(ColorFormat.css(sent!))")
        check(shown(hex) == ColorFormat.hex(sent!), "…and shows in the hex field: \(shown(hex))")
    }
}

// MARK: Layout

print("Layout")
do {
    let picker = PickerViewController()
    let window = host(picker, width: 225)
    func f(_ v: NSView) -> NSRect { v.convert(v.bounds, to: picker.view) }
    let fitLabel = picker.view.all(NSTextField.self).first { $0.stringValue == "Fit to gamut" }!
    let fit = picker.view.all(NSSegmentedControl.self).first { $0.label(forSegment: 0) == "As is" }!
    let swatchRow = picker.view.all(GamutChip.self)[1], hex = picker.view.all(ValueField.self)[0]
    let chipGap = f(hex).minX - f(swatchRow).maxX
    for (i, s) in picker.view.all(TrackSlider.self).enumerated() {
        let label = s.superview!.subviews[0] as! NSTextField, field = picker.view.all(ValueField.self)[i + 1]
        // What you see: from the end of the letter (drawn 2pt into its frame) to the track.
        let letterEnd = f(label).minX + 2 + (label.stringValue as NSString).size(withAttributes: [.font: label.font!]).width
        let gap = f(s).minX - letterEnd
        check(gap >= chipGap - 0.5 && gap <= chipGap + (label.stringValue == "L" ? 3 : 1) && abs((f(field).minX - f(s).maxX) - chipGap) < 0.5,
              "\(label.stringValue) row gaps match the P3–hex gap (\(chipGap)): \(gap), \(f(field).minX - f(s).maxX)")
    }
    check(picker.neededWidth <= 225, "still fits 225pt: \(picker.neededWidth)")
    check(fitLabel.isHidden, "no “Fit to gamut” at 225pt")
    for width: CGFloat in [260, 300, 240, 225, 320] {
        window.setContentSize(NSSize(width: width, height: window.contentView!.frame.height))
        // One layout pass only: the label must be right on the first one.
        picker.view.layoutSubtreeIfNeeded()
        let shown = !fitLabel.isHidden
        let whole = shown ? fitLabel.frame.width >= ceil(fitLabel.intrinsicContentSize.width) && f(fitLabel).maxX <= f(fit).minX : true
        check(whole, "at \(Int(width))pt: “Fit to gamut” \(shown ? "shown in full" : "hidden")")
    }
}

// MARK: Undo / redo

print("Undo / redo")
do {
    let picker = PickerViewController()
    var sent: OKLCH?
    picker.onColorChange = { c, _ in sent = c }
    let window = host(picker, width: picker.neededWidth)
    let base = OKLCH(l: 0.62, c: 0.15, h: 260)
    picker.setColorFromHost(base)
    let buttons = picker.view.all(IconButton.self)
    let undo = buttons.first { $0.accessibilityLabel() == "Undo color change" }!, redo = buttons.first { $0.accessibilityLabel() == "Redo color change" }!
    let swatch = picker.view.all(SwatchView.self)[0]
    let L = picker.view.all(TrackSlider.self)[0], ramp = picker.view.all(RampView.self)[0]
    let cField = picker.view.all(ValueField.self)[2]
    func f(_ v: NSView) -> NSRect { v.convert(v.bounds, to: picker.view) }
    check(!undo.isEnabled && !redo.isEnabled, "nothing to undo or redo at first")
    check([undo, redo].allSatisfy { f($0).midY > f(swatch).maxY && f($0).midY < picker.view.bounds.maxY }, "the buttons sit in the margin above the swatch: \(f(undo)) \(f(swatch))")
    check(abs(f(undo).minX - f(swatch).minX) < 3 && abs(f(redo).maxX - f(swatch).maxX) < 3 && f(undo).minX >= 0, "…at its left and right corners")
    func drag(_ s: TrackSlider, _ xs: [CGFloat]) {
        s.mouseDown(with: mouse(.leftMouseDown, at: NSPoint(x: xs[0], y: s.bounds.midY), in: s))
        for x in xs.dropFirst() { s.mouseDragged(with: mouse(.leftMouseDragged, at: NSPoint(x: x, y: s.bounds.midY), in: s)) }
        s.mouseUp(with: mouse(.leftMouseUp, at: NSPoint(x: xs.last!, y: s.bounds.midY), in: s))
    }
    func wait() { RunLoop.main.run(until: Date(timeIntervalSinceNow: ColorHistory.gestureGap + 0.1)) }
    drag(L, [40, 50, 60, 70])
    let a = picker.current
    check(undo.isEnabled && !redo.isEnabled, "a drag can be undone")
    wait()
    let p = NSPoint(x: (7.5) * ramp.bounds.width / 10, y: ramp.bounds.midY)
    ramp.mouseDown(with: mouse(.leftMouseDown, at: p, in: ramp))
    let shade = picker.current
    undo.performClick(nil)
    check(picker.current == a && sent == a && ramp.selectedStep == 50, "undo the shade: back to the dragged color, which reaches the app")
    undo.performClick(nil)
    check(picker.current == base && sent == base && !undo.isEnabled && redo.isEnabled, "undo the whole drag in one step: \(ColorFormat.css(picker.current))")
    redo.performClick(nil); redo.performClick(nil)
    check(picker.current == shade && ramp.selectedStep == 80 && sent == shade && !redo.isEnabled, "redo twice: the shade again, ring on 80")
    undo.performClick(nil)
    type("0.05", into: cField); type("0.051", into: cField)
    check(!redo.isEnabled && picker.current.c == 0.051, "changing the color after undo drops redo")
    window.makeFirstResponder(nil)
    undo.performClick(nil)
    check(picker.current == a, "typing in a field is one step: \(ColorFormat.css(picker.current))")
    redo.performClick(nil)
    let x = OKLCH(l: 0.4, c: 0.1, h: 30)
    picker.setColorFromHost(x)
    wait()
    drag(L, [100, 120])
    undo.performClick(nil)
    check(picker.current == x, "a color from the app is a step too, once you change it")
    undo.performClick(nil)
    check(picker.current.c == 0.051, "…and before it, your last edit")
}

// MARK: Shades

print("Shades")
do {
    let picker = PickerViewController()
    var sent: OKLCH?
    picker.onColorChange = { c, _ in sent = c }
    let window = host(picker, width: max(225, picker.neededWidth))
    let base = OKLCH(l: 0.62, c: 0.15, h: 260)
    picker.setColorFromHost(base)
    let ramp = picker.view.all(RampView.self)[0]
    let buttons = picker.view.all(IconButton.self)
    let left = buttons.first { $0.accessibilityLabel() == "One shade darker" }!, right = buttons.first { $0.accessibilityLabel() == "One shade lighter" }!
    let control = picker.view.all(NSSegmentedControl.self).first { $0.label(forSegment: 0) == "10%" }!
    func setFine(_ fine: Bool) {
        control.selectedSegment = fine ? 1 : 0
        control.sendAction(control.action, to: control.target)
        picker.view.layoutSubtreeIfNeeded()
    }
    func click(_ i: Int) {
        let p = NSPoint(x: (CGFloat(i) + 0.5) * ramp.bounds.width / 10, y: ramp.bounds.midY)
        ramp.mouseDown(with: mouse(.leftMouseDown, at: p, in: ramp))
    }
    func key(_ k: NSEvent.SpecialKey) {
        let s = String(k.unicodeScalar)
        ramp.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                            context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: 0)!)
    }
    var range: String { "\(ramp.steps.first!)–\(ramp.steps.last!)" }

    check(control.selectedSegment == 0 && ramp.steps == Ramp.steps && left.isHidden && right.isHidden, "starts at 10%, no arrows")
    click(7)
    let eighty = picker.current
    check(ramp.selectedStep == 80 && sent == eighty, "click the eighth shade: 80")
    let frame = ramp.frame
    sent = nil
    setFine(true)
    check(range == "76–85" && ramp.selectedStep == 80 && ramp.shades.count == 10, "1% centers on it: \(range)")
    check(sent == nil && picker.current == eighty, "switching to 1% keeps the color")
    check(ramp.frame == frame && !left.isHidden && !right.isHidden, "arrows appear and the shades don't move")
    check(left.frame.minX >= 0 && left.frame.maxX <= ramp.frame.minX && right.frame.minX >= ramp.frame.maxX && right.frame.maxX <= picker.view.bounds.maxX,
          "arrows are in the margins: \(left.frame), \(right.frame)")
    check(window.allowsToolTipsWhenApplicationIsInactive, "tooltips show when the app isn't active (as in the Colors window's helper)")
    left.performClick(nil)
    check(range == "75–84" && ramp.selectedStep == 80 && sent == nil && picker.current == eighty, "‹ moves by one: \(range)")
    for _ in 0..<9 { left.performClick(nil) }
    check(range == "66–75" && sent == nil && picker.current == eighty, "‹ shows \(range) and keeps the color")
    click(7)
    check(ramp.selectedStep == 73 && range == "66–75" && sent == picker.current && picker.current != eighty, "click 73")
    key(.rightArrow); key(.rightArrow); key(.rightArrow)
    check(ramp.selectedStep == 76 && range == "67–76", "→ past the end moves by one: \(ramp.selectedStep) in \(range)")
    key(.leftArrow)
    check(ramp.selectedStep == 75 && range == "67–76", "← goes back: \(ramp.selectedStep) in \(range)")
    setFine(false)
    check(ramp.selectedStep == 80 && picker.current == eighty && sent == eighty, "back to 10%: 75 rounds up to 80")
    check(ramp.steps == Ramp.steps && left.isHidden && right.isHidden && ramp.frame == frame, "arrows gone, shades haven't moved")

    setFine(true)
    func hold(_ b: NSButton, _ seconds: Double) {
        let p = NSPoint(x: b.bounds.midX, y: b.bounds.midY)
        b.mouseDown(with: mouse(.leftMouseDown, at: p, in: b))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
        b.mouseUp(with: mouse(.leftMouseUp, at: p, in: b))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    }
    hold(left, 0.1)
    check(range == "75–84", "a quick press of ‹ moves one: \(range)")
    hold(left, 1.2)
    check((55...70).contains(ramp.steps[0]), "holding ‹ keeps going, and stops on release: \(range)")
    hold(right, 4)
    check(range == "91–100" && !right.isEnabled, "holding › stops at the end: \(range)")
    for _ in 0..<120 { right.performClick(nil) }
    check(range == "91–100" && !right.isEnabled && left.isEnabled, "› stops at \(range)")
    for _ in 0..<120 { left.performClick(nil) }
    check(range == "1–10" && !left.isEnabled && right.isEnabled, "‹ stops at \(range)")
    click(0)
    key(.leftArrow)
    check(ramp.selectedStep == 1, "← stops at 1")
    setFine(false)
    check(ramp.selectedStep == 10, "back to 10%: 1 becomes 10")

    picker.setColorFromHost(base)
    sent = nil
    setFine(true)
    check(range == "46–55" && ramp.selectedStep == 50, "a new color starts at 50: \(range)")
    setFine(false)
    check(sent == nil && picker.current == base, "there and back without picking changes nothing")
}

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
