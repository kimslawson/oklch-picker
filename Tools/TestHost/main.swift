// "OKLCH Test Host": a tiny app with a text view and the Colors window, for
// trying the installed picker by hand without disturbing other apps.
//   scripts/test-host.sh
import AppKit

final class Delegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let textView = NSTextView()

    func applicationDidFinishLaunching(_ note: Notification) {
        window = NSWindow(contentRect: NSRect(x: 360, y: 420, width: 420, height: 160),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "OKLCH Test Host"
        textView.frame = window.contentView!.bounds.insetBy(dx: 16, dy: 16)
        textView.autoresizingMask = [.width, .height]
        textView.font = .boldSystemFont(ofSize: 36)
        textView.string = "OKLCH picker test"
        textView.isRichText = true
        window.contentView!.addSubview(textView)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(textView)
        textView.selectAll(nil)

        let panel = NSColorPanel.shared
        panel.mode = NSColorPanel.Mode(rawValue: 4248) ?? .wheel
        panel.setFrameTopLeftPoint(NSPoint(x: 800, y: 700))
        panel.orderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
