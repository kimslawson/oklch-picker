// OKLCH Panel: the OKLCH picker in a floating window that drives Affinity.
//
// The picker view is the same one the Colors window uses. Changes go to the
// OKLCH Live helper script running inside Affinity (see affinity/src/live.js)
// through a tiny server on 127.0.0.1: the script previews each change on the
// selection and commits it as one undo step once you pause; when you select
// something else in Affinity, its color comes back here.
import AppKit

// MARK: - State shared with the helper script

final class PanelModel {
    static let port: UInt16 = 6768
    /// Pause after the last change before it's committed (one undo step per gesture).
    static let commitDelay: TimeInterval = 0.35

    private(set) var seq = 0
    private(set) var color: OKLCH?
    var alpha = 1.0
    var target = "fill"
    private var commit = false
    private var commitWork: DispatchWorkItem?
    private(set) var lastLocalChange = Date.distantPast
    private(set) var lastPoll = Date.distantPast
    var quitting = false

    var onSelection: ((OKLCH?, Double, Int) -> Void)?
    var onHello: ((String) -> Void)?

    var isConnected: Bool { Date().timeIntervalSince(lastPoll) < 1.5 }

    /// A change made in the panel: preview now, commit after a pause.
    func localChange(_ c: OKLCH) {
        color = c
        commit = false
        seq += 1
        lastLocalChange = Date()
        commitWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.commit = true
            self.seq += 1
        }
        commitWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.commitDelay, execute: work)
    }

    /// Answers the helper script (called on the main thread).
    func handle(_ path: String, _ query: [String: String]) -> String {
        switch path {
        case "/poll":
            lastPoll = Date()
            if quitting { return #"{"quit":true}"# }
            guard let color, Int(query["seq"] ?? "") != seq else { return #"{"seq":\#(seq)}"# }
            return #"{"seq":\#(seq),"color":{"l":\#(color.l),"c":\#(color.c),"h":\#(color.h)},"alpha":\#(alpha),"target":"\#(target)","commit":\#(commit)}"#
        case "/selection":
            // Ignore selection reports while (or just after) the panel is the one changing things.
            if Date().timeIntervalSince(lastLocalChange) > 1.0 {
                let n = Int(query["n"] ?? "") ?? 0
                if query["has"] == "1", let l = Double(query["l"] ?? ""), let c = Double(query["c"] ?? ""), let h = Double(query["h"] ?? "") {
                    onSelection?(OKLCH(l: l, c: c, h: h), Double(query["a"] ?? "") ?? 1, n)
                } else {
                    onSelection?(nil, alpha, n)
                }
            }
            return "{}"
        case "/hello":
            lastPoll = Date()
            onHello?(query["profile"] ?? "")
            return "{}"
        default:
            return "{}"
        }
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = PanelModel()
    private let picker = PickerViewController()
    private var panel: NSPanel!
    private var server: LocalServer?
    private var helperRunning = false

    private lazy var targetControl = smallSegmented(["Fill", "Stroke", "Both"], target: self, action: #selector(targetChanged))
    private lazy var opacitySlider: NSSlider = {
        let s = NSSlider(value: 100, minValue: 0, maxValue: 100, target: self, action: #selector(opacityChanged))
        s.controlSize = .small
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }()
    private let opacityLabel = smallLabel("100%", size: 11, color: .secondaryLabelColor)
    private let statusDot = smallLabel("●", size: 11, color: .tertiaryLabelColor)
    private let statusText = smallLabel("Not connected", size: 10, color: .secondaryLabelColor)
    private lazy var connectButton = smallButton("Connect", target: self, action: #selector(connect))

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        buildPanel()
        wireModel()
        startServer()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refreshStatus() }
        connect()
    }

    // MARK: Window

    private func buildPanel() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 225, height: 320),
                        styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.title = "OKLCH"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        opacityLabel.alignment = .right
        opacityLabel.widthAnchor.constraint(equalToConstant: 36).isActive = true
        statusText.setContentCompressionResistancePriority(.init(10), for: .horizontal)
        targetControl.selectedSegment = 0

        let rows: [NSView] = [
            hRow([smallLabel("Apply to", size: 11), flexibleSpace(), targetControl]),
            hRow([smallLabel("Opacity", size: 11), opacitySlider, opacityLabel], spacing: 6),
            hRow([statusDot, statusText, flexibleSpace(), connectButton], spacing: 4),
        ]
        let controls = NSStackView(views: rows)
        controls.orientation = .vertical
        controls.alignment = .leading
        controls.spacing = 8
        controls.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 10, right: 10)
        controls.translatesAutoresizingMaskIntoConstraints = false
        for row in rows { row.widthAnchor.constraint(equalTo: controls.widthAnchor, constant: -20).isActive = true }

        let content = NSView()
        let pickerView = picker.view
        pickerView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(pickerView)
        content.addSubview(separator)
        content.addSubview(controls)
        NSLayoutConstraint.activate([
            pickerView.topAnchor.constraint(equalTo: content.topAnchor),
            pickerView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            pickerView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            pickerView.heightAnchor.constraint(equalToConstant: picker.neededHeight),
            separator.topAnchor.constraint(equalTo: pickerView.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            separator.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            controls.topAnchor.constraint(equalTo: separator.bottomAnchor),
            controls.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            controls.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            content.widthAnchor.constraint(equalToConstant: max(225, picker.neededWidth)),
        ])
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 24, y: screen.maxY - 24))
        }
        panel.orderFrontRegardless()
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit OKLCH Panel", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        // Edit menu, so ⌘C / ⌘V / ⌘A work in the text fields.
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    // MARK: Model wiring

    private func wireModel() {
        picker.alphaProvider = { [weak self] in self?.model.alpha ?? 1 }
        picker.onColorChange = { [weak self] color, alpha in
            guard let self else { return }
            if let alpha { self.setOpacity(alpha) }
            self.model.localChange(color)
        }
        model.onSelection = { [weak self] color, alpha, count in
            guard let self else { return }
            if let color {
                self.picker.setColorFromHost(color)
                self.setOpacity(alpha)
            }
            self.selectionCount = count
        }
        model.onHello = { [weak self] profile in self?.documentProfile = profile }
    }

    private var selectionCount = 0
    private var documentProfile = ""

    private func setOpacity(_ alpha: Double) {
        model.alpha = min(1, max(0, alpha))
        opacitySlider.doubleValue = model.alpha * 100
        opacityLabel.stringValue = "\(Int((model.alpha * 100).rounded()))%"
    }

    @objc private func opacityChanged() {
        setOpacity(opacitySlider.doubleValue / 100)
        model.localChange(picker.current)
    }

    @objc private func targetChanged() {
        model.target = ["fill", "stroke", "both"][max(0, targetControl.selectedSegment)]
    }

    // MARK: Connection

    private func startServer() {
        do {
            let server = try LocalServer(port: PanelModel.port) { [weak self] path, query in
                DispatchQueue.main.sync { self?.model.handle(path, query) ?? "{}" }
            }
            server.start()
            self.server = server
        } catch {
            statusText.stringValue = "Port \(PanelModel.port) is busy (another OKLCH Panel?)"
        }
    }

    @objc private func connect() {
        guard !helperRunning, !model.isConnected else { return }
        guard let url = Bundle.main.url(forResource: "OKLCHLive", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            statusText.stringValue = "OKLCHLive.js is missing from the app"
            return
        }
        helperRunning = true
        statusText.stringValue = "Starting OKLCH Live in Affinity…"
        let script = "const OKLCH_LIVE_PORT = \(PanelModel.port);\n" + source
        Task {
            var message = ""
            do {
                message = try await AffinityMCP().run(script: script)
            } catch AffinityMCP.MCPError.notRunning {
                message = "Turn on Affinity's MCP server, or run OKLCH Live from the Scripts panel"
            } catch {
                message = error.localizedDescription
            }
            let finalMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
            await MainActor.run {
                self.helperRunning = false
                if !self.model.isConnected { self.statusText.stringValue = finalMessage }
            }
        }
    }

    private func refreshStatus() {
        let connected = model.isConnected
        statusDot.textColor = connected ? .systemGreen : .tertiaryLabelColor
        connectButton.isHidden = connected || helperRunning
        if connected {
            let selection = selectionCount == 0 ? "nothing selected" : selectionCount == 1 ? "1 object" : "\(selectionCount) objects"
            statusText.stringValue = "Affinity · \(selection)"
            statusText.toolTip = documentProfile.isEmpty ? nil : "Document profile: \(documentProfile)"
        } else if !helperRunning, statusText.stringValue.hasPrefix("Affinity ·") {
            statusText.stringValue = "Not connected"
        }
    }

    // MARK: Quit

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.isConnected else { return .terminateNow }
        // Let the helper script see "quit" and stop cleanly first.
        model.quitting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
