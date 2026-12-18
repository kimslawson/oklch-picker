import AppKit

/// Saved between launches. macOS runs third-party pickers in one sandboxed
/// helper (LegacyExternalColorPickerService), so these are shared by all apps.
enum SettingsStore {
    private static let defaults = UserDefaults(suiteName: "org.slawson.OKLCHPicker") ?? .standard

    static var rampSettings: RampSettings {
        get {
            guard let data = defaults.data(forKey: "rampSettings"),
                  let s = try? JSONDecoder().decode(RampSettings.self, from: data) else { return .defaults }
            return s
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "rampSettings") }
    }

    static var gamutFit: GamutFit {
        get { GamutFit(rawValue: defaults.string(forKey: "gamutFit") ?? "") ?? .none }
        set { defaults.set(newValue.rawValue, forKey: "gamutFit") }
    }

    /// Track markings (the checkboxes under the shades); on unless turned off.
    static var showsSRGBMarking: Bool {
        get { defaults.object(forKey: "showsSRGBMarking") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showsSRGBMarking") }
    }

    static var showsP3Marking: Bool {
        get { defaults.object(forKey: "showsP3Marking") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showsP3Marking") }
    }

    /// Advanced → Pattern opacity.
    static var markingOpacity: Double {
        get {
            let v = defaults.object(forKey: "markingOpacity") as? Double ?? GamutPattern.defaultOpacity
            return min(GamutPattern.opacityRange.upperBound, max(GamutPattern.opacityRange.lowerBound, v))
        }
        set { defaults.set(newValue, forKey: "markingOpacity") }
    }
}

/// The picker's main view. It knows nothing about NSColorPanel: the color
/// picker class feeds it colors and listens through `onColorChange`.
final class PickerViewController: NSViewController, NSTextFieldDelegate, NSPopoverDelegate {
    /// Called whenever the user changes the color in this view. The opacity
    /// is nil unless the user pasted a color that has one (then the picker
    /// sets the Colors window's Opacity to match).
    var onColorChange: ((OKLCH, Double?) -> Void)?
    /// The Colors window's current opacity (1 when the app hides Opacity).
    var alphaProvider: () -> Double = { 1 }

    /// The color shown on the sliders and sent to the panel.
    private(set) var current = OKLCH(l: 0.62, c: 0.15, h: 260)
    /// The color the shade ramp is built from. Picking a shade changes
    /// `current` but leaves the ramp where it is, so you can pick several
    /// shades from one ramp.
    private var rampBase = OKLCH(l: 0.62, c: 0.15, h: 260)
    private var selectedStep = 50
    private var shades: [OKLCH] = []
    /// 1% shades instead of 10%: ten at a time, starting at `fineStart`.
    private var isFine = false
    private var fineStart = Ramp.fineStart(centeredOn: 50)
    private var rampSteps: [Int] { isFine ? Array(fineStart...fineStart + 9) : Ramp.steps }

    private var settings = SettingsStore.rampSettings {
        didSet { SettingsStore.rampSettings = settings }
    }
    private var fit = SettingsStore.gamutFit {
        didSet { SettingsStore.gamutFit = fit }
    }

    private let swatch = SwatchView()
    private let cssField = NSTextField(string: "")
    private let srgbChip = GamutChip(name: "sRGB", failColor: .systemOrange)
    private let p3Chip = GamutChip(name: "P3", failColor: .systemRed)
    /// Just wide enough for #rrggbb; a pasted #rrggbbaa scrolls.
    private let hexField = ValueField(width: 67)
    private lazy var eyedropper = IconButton(symbol: "eyedropper", size: 11, weight: .medium, label: "Pick a color from the screen",
                                             target: self, action: #selector(sampleScreen))
    /// Kept while the loupe is up.
    private var sampler: NSColorSampler?
    private var history = ColorHistory()
    private lazy var undoButton = IconButton(symbol: "arrow.uturn.backward", size: 8, weight: .semibold, label: "Undo color change",
                                             target: self, action: #selector(undoColor))
    private lazy var redoButton = IconButton(symbol: "arrow.uturn.forward", size: 8, weight: .semibold, label: "Redo color change",
                                             target: self, action: #selector(redoColor))
    private let sliders: [TrackSlider] = [TrackSlider(channel: .lightness), TrackSlider(channel: .chroma), TrackSlider(channel: .hue)]
    private let fields: [ValueField] = [ValueField(width: 56), ValueField(width: 56), ValueField(width: 56)]
    private lazy var fitControl = smallSegmented(["As is", "sRGB", "P3"], target: self, action: #selector(fitChanged))
    private lazy var stepControl = smallSegmented(["10%", "1%"], target: self, action: #selector(stepSizeChanged))
    private let ramp = RampView()
    /// "Fit to gamut", shown only when the picker is wide enough for it.
    private let fitLabel = smallLabel("Fit to gamut", size: 11)
    private let shadesGap = flexibleSpace()
    private let shadesTitle = smallLabel("Shades", size: 11)
    private lazy var scrollLeft = IconButton(symbol: "chevron.left", size: 10, weight: .bold, label: "One shade darker", target: self, action: #selector(scrollShades(_:)))
    private lazy var scrollRight = IconButton(symbol: "chevron.right", size: 10, weight: .bold, label: "One shade lighter", target: self, action: #selector(scrollShades(_:)))
    private let summary = smallLabel("", size: 10, color: .tertiaryLabelColor)
    private lazy var advancedButton = smallButton("Advanced…", target: self, action: #selector(toggleAdvanced))
    private lazy var advanced = AdvancedViewController()
    private var popover: NSPopover?
    /// Ramp settings when the Advanced popover opened, to log what changed.
    private var settingsAtOpen: RampSettings?
    private var markingOpacityAtOpen: Double?
    private let markings = GamutMarkingToggles()
    private var contentStack: NSStackView?
    /// The field being typed in, left alone so its text isn't reformatted
    /// under the cursor. A field that merely has the cursor still follows
    /// the sliders, the shades and colors from the app.
    private weak var typingField: NSTextField?

    /// Height the controls need, for the picker's minContentSize.
    var neededHeight: CGFloat {
        _ = view
        return ceil(contentStack?.fittingSize.height ?? 0)
    }

    /// Width the controls need (the header row is the widest), for the
    /// picker's minContentSize. Reporting less let the Colors window lay the
    /// picker out narrower than its controls on first open.
    var neededWidth: CGFloat {
        _ = view
        return ceil(contentStack?.fittingSize.width ?? 225)
    }

    // MARK: Layout

    override func loadView() {
        let root = PickerRootView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            // Not required: if the Colors window ever gives us less height
            // than we need, the bottom (legend) is cut off, never the top.
            {
                let c = stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor)
                c.priority = .defaultHigh
                return c
            }(),
        ])
        contentStack = stack

        // Header: swatch, CSS value, gamut chips, hex
        swatch.translatesAutoresizingMaskIntoConstraints = false
        swatch.setContentHuggingPriority(.required, for: .horizontal)
        cssField.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        cssField.isBordered = false
        cssField.drawsBackground = false
        cssField.isEditable = true
        cssField.focusRingType = .exterior
        cssField.lineBreakMode = .byClipping
        cssField.usesSingleLineMode = true
        cssField.cell?.isScrollable = true
        cssField.delegate = self
        cssField.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(cssFieldFrameChanged(_:)),
                                               name: NSView.frameDidChangeNotification, object: cssField)
        cssField.toolTip = "Click to edit, or paste an oklch() or hex color"
        cssField.translatesAutoresizingMaskIntoConstraints = false
        cssField.setContentHuggingPriority(.init(1), for: .horizontal)
        cssField.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        hexField.delegate = self
        hexField.toolTip = "Hex (gamut-mapped to sRGB)"

        eyedropper.toolTip = "Pick a color from the screen"
        eyedropper.visualShift = -2  // a little closer to the swatch
        eyedropper.setContentHuggingPriority(.required, for: .horizontal)
        let gap = flexibleSpace()
        let chips = hRow([eyedropper, srgbChip, p3Chip, gap, hexField], spacing: 4)
        chips.setCustomSpacing(3, after: eyedropper)
        chips.setCustomSpacing(3, after: srgbChip)
        chips.setCustomSpacing(0, after: gap)
        let info = NSStackView(views: [cssField, chips])
        info.orientation = .vertical
        info.alignment = .leading
        info.spacing = 4
        info.translatesAutoresizingMaskIntoConstraints = false
        cssField.widthAnchor.constraint(equalTo: info.widthAnchor).isActive = true
        chips.widthAnchor.constraint(equalTo: info.widthAnchor).isActive = true
        let header = hRow([swatch, info], spacing: 8)
        stack.addArrangedSubview(header)
        // In the top margin, above the swatch's corners.
        for (button, tip) in [(undoButton, "Back to the previous color"), (redoButton, "Forward to the next color")] {
            button.toolTip = tip
            root.addSubview(button)
            NSLayoutConstraint.activate([
                button.topAnchor.constraint(equalTo: root.topAnchor),
                button.bottomAnchor.constraint(equalTo: swatch.topAnchor),
                button.widthAnchor.constraint(equalToConstant: 12),
            ])
        }
        undoButton.leadingAnchor.constraint(equalTo: swatch.leadingAnchor, constant: -2).isActive = true
        redoButton.trailingAnchor.constraint(equalTo: swatch.trailingAnchor, constant: 2).isActive = true
        stack.setCustomSpacing(10, after: header)

        // L, C, H rows: fixed label and value columns, the slider takes the rest
        var rows: [NSView] = [header]
        for (i, name) in ["L", "C", "H"].enumerated() {
            let label = smallLabel(name, size: 11, weight: .semibold)
            // As narrow as the widest letter, so the gap to the track
            // matches the one between the P3 pill and the hex field.
            label.widthAnchor.constraint(equalToConstant: letterColumnWidth).isActive = true
            sliders[i].onChange = { [weak self] v in
                self?.typingField = nil
                self?.setChannel(i, v, source: "slider \(i)")
            }
            fields[i].delegate = self
            fields[i].toolTip = ["Lightness (%)", "Chroma", "Hue (°)"][i]
            // Same gaps as between the P3 pill and the hex field.
            let row = hRow([label, sliders[i], fields[i]], spacing: 4)
            stack.addArrangedSubview(row)
            stack.setCustomSpacing(6, after: row)
            rows.append(row)
        }

        let shadesRow = hRow([shadesTitle, stepControl, shadesGap, fitLabel, fitControl], spacing: 4)
        // Never squeezed or truncated, and never widens the picker: it's
        // shown or hidden before each layout (see updateFitLabel).
        fitLabel.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        fitLabel.setContentHuggingPriority(.required, for: .horizontal)
        fitLabel.isHidden = true
        root.onResize = { [weak self] in self?.updateFitLabel() }
        // Tight enough that this row doesn't widen the picker.
        shadesRow.setCustomSpacing(0, after: stepControl)
        stepControl.setWidth(28, forSegment: 0)
        stepControl.setWidth(23, forSegment: 1)
        stepControl.toolTip = "Shades in steps of 10%, or 1% around the selected shade"
        fitControl.toolTip = "Fit the shades into a gamut without changing the source color"
        stack.addArrangedSubview(shadesRow)
        stack.setCustomSpacing(2, after: shadesRow)
        swatch.alphaProvider = { [weak self] in self?.alphaProvider() ?? 1 }
        ramp.translatesAutoresizingMaskIntoConstraints = false
        ramp.onPick = { [weak self] step in self?.pickShade(step) }
        ramp.onMove = { [weak self] delta in self?.moveShade(delta) }
        stack.addArrangedSubview(ramp)
        // In the margins, so the shades don't move when the arrows appear.
        for arrow in [scrollLeft, scrollRight] {
            arrow.refusesFirstResponder = true  // leave ← → with the shades
            arrow.toolTip = "Move by 1% (hold to keep going)"
            arrow.repeatsWhileHeld = true
            root.addSubview(arrow)
        }
        NSLayoutConstraint.activate([
            scrollLeft.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollLeft.trailingAnchor.constraint(equalTo: ramp.leadingAnchor),
            scrollRight.leadingAnchor.constraint(equalTo: ramp.trailingAnchor),
            scrollRight.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ] + [scrollLeft, scrollRight].flatMap {
            [$0.topAnchor.constraint(equalTo: ramp.topAnchor), $0.bottomAnchor.constraint(equalTo: ramp.bottomAnchor)]
        })
        summary.setContentCompressionResistancePriority(.init(10), for: .horizontal)
        let advancedRow = hRow([summary, flexibleSpace(), advancedButton])
        stack.addArrangedSubview(advancedRow)
        stack.setCustomSpacing(4, after: advancedRow)
        markings.showSRGB = SettingsStore.showsSRGBMarking
        markings.showP3 = SettingsStore.showsP3Marking
        markings.onChange = { [weak self] showSRGB, showP3 in
            SettingsStore.showsSRGBMarking = showSRGB
            SettingsStore.showsP3Marking = showP3
            PickerLog.write("Track markings: outside sRGB \(showSRGB ? "on" : "off"), outside P3 \(showP3 ? "on" : "off")")
            self?.applyMarkings(showSRGB: showSRGB, showP3: showP3)
        }
        applyMarkings(showSRGB: markings.showSRGB, showP3: markings.showP3)
        applyMarkingOpacity(SettingsStore.markingOpacity)
        stack.addArrangedSubview(markings)
        rows += [shadesRow, ramp, advancedRow, markings]

        for row in rows {
            row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -20).isActive = true
        }
        view = root
        refresh()
    }

    private func applyMarkingOpacity(_ opacity: Double) {
        for slider in sliders { slider.markingOpacity = opacity }
        markings.opacity = opacity
    }

    private func applyMarkings(showSRGB: Bool, showP3: Bool) {
        for slider in sliders {
            slider.showsSRGBMarking = showSRGB
            slider.showsP3Marking = showP3
        }
    }

    // MARK: State changes

    /// A color coming from outside (the panel, another picker, an eyedropper).
    func setColorFromHost(_ c: OKLCH) {
        current = c
        resetRamp(to: c)
        if isViewLoaded { refresh() }
    }

    /// The user edited the color here: it becomes the new ramp base too.
    /// `source` names the control, so a drag or typing is one undo step;
    /// nil for one-off changes.
    private func userSetColor(_ c: OKLCH, alpha: Double? = nil, source: String? = nil) {
        let before = state
        var c = c
        c.l = min(1, max(0, c.l))
        c.c = min(0.4, max(0, c.c))
        // Keep exactly 360 as 360 (same hue as 0) so a slider dragged to its
        // right end stays there instead of jumping back to the left.
        if c.h > 360 || c.h < 0 {
            c.h = c.h.truncatingRemainder(dividingBy: 360)
            if c.h < 0 { c.h += 360 }
        }
        current = c
        resetRamp(to: c)
        history.record(from: before, to: state, source: source)
        refresh()
        onColorChange?(c, alpha)
    }

    // MARK: Undo / redo

    private var state: ColorHistory.State { .init(color: current, rampBase: rampBase, step: selectedStep) }

    @objc private func undoColor() { restore(history.undo(), "Undo") }
    @objc private func redoColor() { restore(history.redo(), "Redo") }

    private func restore(_ s: ColorHistory.State?, _ what: String) {
        guard let s else { return }
        typingField = nil
        current = s.color
        rampBase = s.rampBase
        selectedStep = s.step
        fineStart = Ramp.clampedFineStart(min(s.step, max(fineStart, s.step - 9)))
        refresh()
        PickerLog.write("\(what): \(ColorFormat.css(current))")
        onColorChange?(current, nil)
    }

    private func resetRamp(to c: OKLCH) {
        rampBase = c
        selectedStep = 50
        fineStart = Ramp.fineStart(centeredOn: selectedStep)
    }

    /// The system loupe, as from the Colors window's own eyedropper. It runs
    /// in a system service, so it needs no screen recording permission.
    @objc private func sampleScreen() {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            guard let self else { return }
            self.sampler = nil
            if let color { self.useSampled(color) }  // nil: Esc was pressed
        }
    }

    /// A color from the loupe counts as the user's edit: it goes to the app,
    /// and the current opacity stays.
    func useSampled(_ color: NSColor) {
        guard let c = DisplayColor.oklch(from: color, fallbackHue: current.h) else {
            PickerLog.write("Couldn't convert the color from the screen: \(color)")
            return
        }
        PickerLog.write("Picked from the screen: \(ColorFormat.css(c))")
        typingField = nil
        userSetColor(c)
    }

    private func setChannel(_ i: Int, _ v: Double, source: String) {
        var c = current
        switch i {
        case 0: c.l = v
        case 1: c.c = v
        default: c.h = v
        }
        userSetColor(c, source: source)
    }

    private func pickShade(_ step: Int) {
        typingField = nil
        if isFine {
            // Reached with ← or → past the ends: scroll just far enough.
            fineStart = Ramp.clampedFineStart(min(step, max(fineStart, step - 9)))
        }
        if ramp.steps != rampSteps { rebuildShades() }
        guard let i = rampSteps.firstIndex(of: step) else { return }
        let before = state
        // Round to slider precision (0.1%, 0.001, 1°): visually identical,
        // and it keeps the CSS line short enough for the narrow Colors window.
        let shade = shades[i]
        current = OKLCH(l: (shade.l * 1000).rounded() / 1000,
                        c: (shade.c * 1000).rounded() / 1000,
                        h: shade.h.rounded().truncatingRemainder(dividingBy: 360))
        selectedStep = step
        history.record(from: before, to: state, source: nil)
        refresh(rebuildRamp: false)
        PickerLog.write("Picked shade \(step): \(ColorFormat.css(current))")
        onColorChange?(current, nil)
    }

    /// ← or → from the selected shade, stopping at the ends of the ramp.
    private func moveShade(_ delta: Int) {
        let next = selectedStep + delta * (isFine ? 1 : 10)
        if (isFine ? Ramp.fineRange : 10...100).contains(next) { pickShade(next) }
    }

    @objc private func stepSizeChanged() {
        let fine = stepControl.selectedSegment == 1
        guard fine != isFine else { return }
        isFine = fine
        PickerLog.write("Shade steps: \(fine ? "1%" : "10%")")
        if fine {
            fineStart = Ramp.fineStart(centeredOn: selectedStep)
        } else if case let nearest = Ramp.coarseStep(nearest: selectedStep), nearest != selectedStep {
            pickShade(nearest)
            return
        }
        refresh()
    }

    /// ‹ › beside the 1% shades: moves them along by one, without changing
    /// the color.
    @objc private func scrollShades(_ sender: NSButton) {
        fineStart = Ramp.clampedFineStart(fineStart + (sender === scrollLeft ? -1 : 1))
        refresh()
    }

    private func rebuildShades() {
        let steps = rampSteps
        shades = Ramp.shades(base: rampBase, settings: settings, fit: fit, steps: steps)
        ramp.show(shades, steps: steps)
        for (arrow, next) in [(scrollLeft, fineStart - 1), (scrollRight, fineStart + 1)] {
            arrow.isHidden = !isFine
            arrow.isEnabled = Ramp.clampedFineStart(next) == next
        }
    }

    @objc private func fitChanged() {
        fit = [GamutFit.none, .sRGB, .displayP3][max(0, fitControl.selectedSegment)]
        PickerLog.write("Shades fit: \(["As is", "sRGB", "P3"][max(0, fitControl.selectedSegment)])")
        refresh()
    }

    /// Uses the largest size from 11pt down to 9pt at which the whole
    /// oklch() value fits, so long values (two decimals each, from a hex or
    /// another app) shrink a little instead of being cut off. Left alone
    /// while typing, so the text doesn't change size under the cursor.
    private func fitCSSFont() {
        guard typingField !== cssField else { return }
        let available = cssField.bounds.width - 4  // the cell's own padding
        guard available > 0 else { return }
        let text = cssField.stringValue as NSString
        let sizes: [CGFloat] = [11, 10.5, 10, 9.5, 9]
        let size = sizes.first { size in
            text.size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .regular)]).width <= available
        } ?? sizes.last!
        if cssField.font?.pointSize != size {
            log.notice("oklch() text \(size, privacy: .public)pt for \(available + 4, privacy: .public)pt field: \(self.cssField.stringValue, privacy: .public)")
            cssField.font = .monospacedSystemFont(ofSize: size, weight: .regular)
        }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        fitCSSFont()  // the field's width is only known after layout
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        updateFitLabel()
    }

    /// Shows "Fit to gamut" when the Shades row has room for all of it.
    /// Worked out from the picker's width before layout, so the label is
    /// never drawn squeezed for a moment while the window shrinks.
    private func updateFitLabel() {
        guard isViewLoaded else { return }
        let row = view.bounds.width - 20
        let others = [shadesTitle, stepControl, fitControl].reduce(0) { $0 + $1.intrinsicContentSize.width } + 4 + 0 + 4
        let fits = row - others >= ceil(fitLabel.intrinsicContentSize.width) + 4
        if fitLabel.isHidden == fits { fitLabel.isHidden = !fits }
    }

    private var letterColumnWidth: CGFloat {
        ceil(["L", "C", "H"].map { smallLabel($0, size: 11, weight: .semibold).intrinsicContentSize.width }.max() ?? 12)
    }

    /// Refit whenever the field itself changes width. Inside the Colors
    /// window, viewDidLayout alone missed a resize on first open, leaving the
    /// text shrunk for a narrower width until the next color change.
    @objc private func cssFieldFrameChanged(_ note: Notification) {
        fitCSSFont()
    }

    private func refresh(rebuildRamp: Bool = true) {
        swatch.color = current
        if typingField !== cssField {
            cssField.stringValue = ColorFormat.css(current)
            fitCSSFont()
        }
        cssField.toolTip = "\(ColorFormat.css(current)) — click to edit, or paste an oklch() or hex color"
        if typingField !== hexField { hexField.stringValue = ColorFormat.hex(current) }
        srgbChip.fits = ColorMath.appearsInGamut(current, .sRGB)
        p3Chip.fits = ColorMath.appearsInGamut(current, .displayP3)

        let values = [
            ColorFormat.component(current.l * 100, minDecimals: 1, maxDecimals: 2),
            ColorFormat.component(current.c, minDecimals: 3, maxDecimals: 4),
            ColorFormat.component(current.h, minDecimals: 0, maxDecimals: 2),
        ]
        for i in 0..<3 {
            sliders[i].color = current
            if typingField !== fields[i] { fields[i].stringValue = values[i] }
        }

        fitControl.selectedSegment = [GamutFit.none, .sRGB, .displayP3].firstIndex(of: fit) ?? 0
        stepControl.selectedSegment = isFine ? 1 : 0
        if rebuildRamp { rebuildShades() }
        ramp.selectedStep = selectedStep
        undoButton.isEnabled = history.canUndo
        redoButton.isEnabled = history.canRedo

        summary.stringValue = settingsSummary
        summary.toolTip = "Chroma curve · chroma floor · hue shift"
        summary.textColor = settings.isDefault ? .tertiaryLabelColor : .controlAccentColor
    }

    /// "Linear · 0.015 · +20°": chroma curve, chroma floor, hue shift.
    private var settingsSummary: String {
        let curveName: String
        switch settings.curve {
        case .linear: curveName = "Linear"
        case .easeOut: curveName = "Ease out"
        case .custom: curveName = "Custom"
        }
        return "\(curveName) · \(String(format: "%.3f", settings.chromaFloor)) · \(String(format: "%+d", Int(settings.hueShift.rounded())))°"
    }

    // MARK: Advanced popover

    @objc private func toggleAdvanced() {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        // Option-click shows the "Show log" button too.
        let optionHeld = (NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags).contains(.option)
        let p = NSPopover()
        p.behavior = .transient
        p.animates = true
        p.delegate = self
        advanced.settings = settings
        advanced.onChange = { [weak self] s in
            self?.settings = s
            self?.refresh()
        }
        advanced.onDone = { [weak self] in self?.popover?.performClose(nil) }
        advanced.showsLogButton = optionHeld
        advanced.onShowLog = { PickerLog.open() }
        settingsAtOpen = settings
        advanced.markingOpacity = SettingsStore.markingOpacity
        advanced.onMarkingOpacityChange = { [weak self] opacity in
            SettingsStore.markingOpacity = opacity
            self?.applyMarkingOpacity(opacity)
        }
        markingOpacityAtOpen = SettingsStore.markingOpacity
        p.contentViewController = advanced
        popover = p
        p.show(relativeTo: advancedButton.bounds, of: advancedButton, preferredEdge: .minY)
        advancedButton.title = "Hide advanced"
    }

    func popoverDidClose(_ notification: Notification) {
        advancedButton.title = "Advanced…"
        popover = nil
        if let before = settingsAtOpen, before != settings {
            PickerLog.write("Ramp settings: \(settingsSummary)")
        }
        settingsAtOpen = nil
        if let before = markingOpacityAtOpen, before != SettingsStore.markingOpacity {
            PickerLog.write("Pattern opacity: \(Int((SettingsStore.markingOpacity * 100).rounded()))%")
        }
        markingOpacityAtOpen = nil
    }

    // MARK: Text fields

    func controlTextDidChange(_ note: Notification) {
        guard let field = note.object as? NSTextField else { return }
        typingField = field
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)

        // Both fields take an opacity too (oklch(… / 50%) or #rrggbbaa); it
        // sets the Colors window's Opacity slider.
        if field === cssField {
            if let parsed = ColorFormat.parseWithAlpha(text, fallbackHue: current.h) {
                userSetColor(parsed.color, alpha: parsed.alpha, source: "oklch()")
            }
            return
        }
        if field === hexField {
            // Only full 6- or 8-digit values, so typing #4d8… doesn't jump to #44dd88.
            let digits = text.filter(\.isHexDigit).count
            if digits == 6 || digits == 8, let parsed = ColorFormat.parseHexWithAlpha(text, fallbackHue: current.h) {
                userSetColor(parsed.color, alpha: parsed.alpha, source: "hex")
            }
            return
        }
        guard let i = fields.firstIndex(where: { $0 === field }) else { return }
        let cleaned = text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "%", with: "").replacingOccurrences(of: "°", with: "")
        guard let n = Double(cleaned) else { return }
        switch i {
        case 0: setChannel(0, min(100, max(0, n)) / 100, source: "field 0")
        case 1: setChannel(1, min(0.4, max(0, n)), source: "field 1")
        default: setChannel(2, min(360, max(0, n)), source: "field 2")
        }
    }

    func controlTextDidEndEditing(_ note: Notification) {
        typingField = nil
        refresh(rebuildRamp: false)
    }
}
