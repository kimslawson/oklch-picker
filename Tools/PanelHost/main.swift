// A minimal app that opens the standard macOS Colors window, switches to
// the installed OKLCH picker, and saves a PNG of the panel. It doesn't
// contain any picker code itself, so it exercises the real bundle loading.
//   scripts/panel-test.sh [output-dir]
//
// --capture FILE saves a picture of the whole window, picker included, with
// macOS's own screencapture (the PNG this tool renders itself leaves the
// picker blank, since it's drawn by another process). It needs Screen
// Recording permission for the terminal. Used by scripts/readme-images.sh.
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
// --dark / --light force the app's appearance (and so the Colors window's).
if CommandLine.arguments.contains("--dark") { app.appearance = NSAppearance(named: .darkAqua) }
if CommandLine.arguments.contains("--light") { app.appearance = NSAppearance(named: .aqua) }

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ note: Notification) {
        let panel = NSColorPanel.shared
        panel.showsAlpha = !CommandLine.arguments.contains("--noalpha")
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.mode = NSColorPanel.Mode(rawValue: 4248)!
        // --white starts on white, whose oklch() text is right at the edge of fitting.
        // --long starts on #4d84df, whose oklch() text has two decimals per value.
        panel.color = CommandLine.arguments.contains("--white") ? .white
            : CommandLine.arguments.contains("--long") ? NSColor(srgbRed: 0x4d / 255.0, green: 0x84 / 255.0, blue: 0xdf / 255.0, alpha: 1)
            : NSColor(srgbRed: 0.85, green: 0.2, blue: 0.45, alpha: 1)
        let startWidth = CommandLine.arguments.firstIndex(of: "--width").flatMap { Double(CommandLine.arguments[$0 + 1]) } ?? 280
        let startHeight = CommandLine.arguments.firstIndex(of: "--height").flatMap { Double(CommandLine.arguments[$0 + 1]) } ?? 420
        panel.setContentSize(NSSize(width: startWidth, height: startHeight))
        panel.orderFront(nil)
        print("panel mode after switching: \(panel.mode.rawValue) (4248 = OKLCH)")

        print("window number: \(panel.windowNumber)")
        let hold = CommandLine.arguments.firstIndex(of: "--hold").flatMap { Double(CommandLine.arguments[$0 + 1]) } ?? 1
        DispatchQueue.main.asyncAfter(deadline: .now() + hold) {
            print("panel contentMinSize: \(panel.contentMinSize), content size: \(panel.contentView?.frame.size ?? .zero)")
            if CommandLine.arguments.contains("--min") {
                panel.setContentSize(panel.contentMinSize)
                panel.contentView?.layoutSubtreeIfNeeded()
                func find(_ v: NSView) -> NSView? {
                    if String(describing: type(of: v)) == "NSRemoteView" { return v }
                    for s in v.subviews { if let f = find(s) { return f } }
                    return nil
                }
                if let root = panel.contentView, let remote = find(root) {
                    print("at minimum size: picker area \(remote.frame.size), toolbar-to-content \(panel.frame.height - root.frame.height)")
                }
            }
            if CommandLine.arguments.contains("--dump"), let root = panel.contentView?.superview {
                func dump(_ v: NSView, _ depth: Int) {
                    guard depth < 9 else { return }
                    print(String(repeating: "  ", count: depth) + "\(type(of: v)) \(v.frame) hidden=\(v.isHidden)")
                    v.subviews.forEach { dump($0, depth + 1) }
                }
                dump(root, 0)
            }
            if let i = CommandLine.arguments.firstIndex(of: "--capture") {
                let shot = Process()
                shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                shot.arguments = ["-x", "-o", "-l\(panel.windowNumber)", CommandLine.arguments[i + 1]]
                try? shot.run()
                shot.waitUntilExit()
                print(shot.terminationStatus == 0 ? "captured \(CommandLine.arguments[i + 1])" : "screencapture failed (Screen Recording permission?)")
            }
            self.save(panel, "panel")
            // Give the picker's helper process time to lay out at the new size.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { NSApp.terminate(nil) }
        }
    }

    @objc func colorChanged(_ sender: NSColorPanel) {
        print("panel color changed: \(sender.color)")
    }

    func save(_ panel: NSPanel, _ name: String) {
        guard let view = panel.contentView?.superview ?? panel.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let url = outDir.appendingPathComponent("\(name).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote \(url.path)")
    }
}

let delegate = Delegate()
app.delegate = delegate
app.run()
