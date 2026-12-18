import AppKit

/// Contents of the "Advanced…" popover: the ramp settings Oklchroma exposes
/// in its Scale Behaviour / Scale Modifier cards, then the track pattern
/// opacity.
final class AdvancedViewController: NSViewController, NSTextFieldDelegate {
    var settings = RampSettings.defaults {
        didSet { if isViewLoaded { refresh() } }
    }
    var onChange: ((RampSettings) -> Void)?
    /// Opacity of the out-of-gamut patterns on the sliders.
    var markingOpacity = GamutPattern.defaultOpacity {
        didSet { if isViewLoaded { refresh() } }
    }
    var onMarkingOpacityChange: ((Double) -> Void)?
    var onDone: (() -> Void)?
    var onShowLog: (() -> Void)?
    /// Shown only when Advanced… was Option-clicked.
    var showsLogButton = false {
        didSet { if isViewLoaded { logButton.isHidden = !showsLogButton } }
    }
    private lazy var logButton = smallButton("Show log", target: self, action: #selector(showLog))

    private let hueShiftField = ValueField(width: 64)
    private let floorField = ValueField(width: 64)
    private lazy var hueShiftSlider = makeSlider(-90, 90)
    private lazy var floorSlider = makeSlider(0, 0.1)
    private let opacityField = ValueField(width: 64)
    private lazy var opacitySlider = makeSlider(GamutPattern.opacityRange.lowerBound, GamutPattern.opacityRange.upperBound)
    private lazy var curveControl = smallSegmented(["Linear", "Ease out", "Custom"], target: self, action: #selector(curveChanged))
    private let curveEditor = CurveEditorView()
    /// The field being typed in, left alone so its text isn't reformatted
    /// under the cursor. Having the cursor isn't enough: the popover opens
    /// with it in the first field, and sliders don't take it away.
    private weak var typingField: NSTextField?

    private func makeSlider(_ min: Double, _ max: Double) -> NSSlider {
        let s = NSSlider(value: min, minValue: min, maxValue: max, target: self, action: #selector(sliderChanged(_:)))
        s.controlSize = .small
        s.isContinuous = true
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    override func loadView() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false

        hueShiftField.delegate = self
        floorField.delegate = self
        opacityField.delegate = self
        opacityField.toolTip = "How strongly the out-of-gamut stripes and cross-hatching show on the sliders"
        hueShiftField.toolTip = "Rotates hue from the lightest to the darkest shade"
        floorField.toolTip = "Keeps the lightest and darkest shades from going fully gray"
        curveEditor.translatesAutoresizingMaskIntoConstraints = false
        curveEditor.toolTip = "Custom: click to add a point, drag to move, double-click to remove"
        curveEditor.onPointsChange = { [weak self] points, _ in
            guard let self else { return }
            var s = self.settings
            s.curve = .custom(points)
            s.customPoints = points
            self.apply(s)
        }

        let reset = smallButton("Reset to defaults", target: self, action: #selector(resetDefaults))
        let done = smallButton("Done", target: self, action: #selector(done))
        done.keyEquivalent = "\r"

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        let hueRow = hRow([smallLabel("Hue shift", size: 12, color: .labelColor), flexibleSpace(), hueShiftField])
        let floorRow = hRow([smallLabel("Chroma floor", size: 12, color: .labelColor), flexibleSpace(), floorField])
        let curveRow = hRow([smallLabel("Chroma", size: 12, color: .labelColor), flexibleSpace(), curveControl])
        let opacityRow = hRow([smallLabel("Pattern opacity", size: 12, color: .labelColor), flexibleSpace(), opacityField])
        let rows: [NSView] = [
            hueRow, hueShiftSlider,
            floorRow, floorSlider,
            curveRow, curveEditor,
            separator,
            opacityRow, opacitySlider,
            buttonRow(reset, done),
        ]
        for row in rows {
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        }
        // Label rows sit close to their sliders; groups get more room.
        for slider in [hueShiftSlider, floorSlider, opacitySlider] { stack.setCustomSpacing(10, after: slider) }
        stack.setCustomSpacing(4, after: curveRow)
        stack.setCustomSpacing(10, after: curveEditor)
        stack.setCustomSpacing(8, after: separator)
        stack.widthAnchor.constraint(equalToConstant: 264).isActive = true
        view = stack
        refresh()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.allowsToolTipsWhenApplicationIsInactive = true  // see PickerRootView
    }

    private func refresh() {
        if typingField !== hueShiftField { hueShiftField.stringValue = "\(Int(settings.hueShift.rounded()))°" }
        if typingField !== floorField { floorField.stringValue = String(format: "%.3f", settings.chromaFloor) }
        hueShiftSlider.doubleValue = settings.hueShift
        floorSlider.doubleValue = settings.chromaFloor
        if typingField !== opacityField { opacityField.stringValue = "\(Int((markingOpacity * 100).rounded()))%" }
        opacitySlider.doubleValue = markingOpacity
        switch settings.curve {
        case .linear: curveControl.selectedSegment = 0
        case .easeOut: curveControl.selectedSegment = 1
        case .custom: curveControl.selectedSegment = 2
        }
        curveEditor.curve = settings.curve
    }

    private func apply(_ s: RampSettings) {
        settings = s
        onChange?(s)
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        typingField = nil
        if sender === opacitySlider {
            applyOpacity((sender.doubleValue * 100).rounded() / 100)
            return
        }
        var s = settings
        if sender === hueShiftSlider {
            s.hueShift = sender.doubleValue.rounded()
        } else {
            s.chromaFloor = (sender.doubleValue * 1000).rounded() / 1000
        }
        apply(s)
    }

    @objc private func curveChanged() {
        typingField = nil
        var s = settings
        switch curveControl.selectedSegment {
        case 0: s.curve = .linear
        case 1: s.curve = .easeOut
        default:
            // Start from the previous custom points, or from whichever preset was showing.
            let points = s.customPoints ?? s.curve.sampledPoints()
            s.customPoints = points
            s.curve = .custom(points)
        }
        apply(s)
    }

    @objc private func resetDefaults() {
        typingField = nil
        apply(.defaults)
        applyOpacity(GamutPattern.defaultOpacity)
    }

    private func applyOpacity(_ value: Double) {
        markingOpacity = min(GamutPattern.opacityRange.upperBound, max(GamutPattern.opacityRange.lowerBound, value))
        onMarkingOpacityChange?(markingOpacity)
    }

    /// Reset … Show log … Done, with "Show log" centered exactly in the gap
    /// between the other two: a layout guide spans the gap and the button's
    /// center is pinned to the guide's center.
    private func buttonRow(_ reset: NSButton, _ done: NSButton) -> NSStackView {
        let row = hRow([reset, flexibleSpace(), done])
        logButton.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(logButton)
        let gap = NSLayoutGuide()
        row.addLayoutGuide(gap)
        NSLayoutConstraint.activate([
            gap.leadingAnchor.constraint(equalTo: reset.trailingAnchor),
            gap.trailingAnchor.constraint(equalTo: done.leadingAnchor),
            logButton.centerXAnchor.constraint(equalTo: gap.centerXAnchor),
            logButton.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        logButton.isHidden = !showsLogButton
        logButton.toolTip = PickerLog.displayPath
        return row
    }

    @objc private func showLog() {
        onShowLog?()
    }

    @objc private func done() {
        view.window?.makeFirstResponder(nil)
        onDone?()
    }

    func controlTextDidChange(_ note: Notification) {
        guard let field = note.object as? NSTextField else { return }
        typingField = field
        let text = field.stringValue.replacingOccurrences(of: "°", with: "").replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let n = Double(text) else { return }
        if field === opacityField {
            applyOpacity(n / 100)
            return
        }
        var s = settings
        if field === hueShiftField { s.hueShift = min(90, max(-90, n)) } else { s.chromaFloor = min(0.1, max(0, n)) }
        apply(s)
    }

    func controlTextDidEndEditing(_ note: Notification) {
        typingField = nil
        refresh()
    }
}
