// Reproduces the "picker disappears from the Colors window" behavior:
// opens the Colors window on a third-party picker, then either replaces the
// installed bundle or kills the picker's helper process, closes and reopens
// the Colors window, and reports what the toolbar shows at each step.
//   scripts/reinstall-repro.sh [replace|changed|kill]
import AppKit

let installed = NSString(string: "~/Library/ColorPickers/OKLCHPicker.colorPicker").expandingTildeInPath
let fresh = CommandLine.arguments.dropFirst().first ?? ""
/// "replace": swap in the bundle at `fresh`. "kill": terminate this app's picker helper instead.
let scenario = CommandLine.arguments.dropFirst(2).first ?? "replace"
let customMode = NSColorPanel.Mode(rawValue: 4248)!

func toolbarItemCount(_ panel: NSPanel) -> Int {
    guard let root = panel.contentView?.superview else { return -1 }
    func count(_ v: NSView) -> Int {
        (String(describing: type(of: v)) == "NSToolbarItemViewer" ? 1 : 0) + v.subviews.map(count).reduce(0, +)
    }
    return count(root)
}

func helperPIDs() -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    p.arguments = ["-f", "LegacyExternalColorPickerService"]
    let pipe = Pipe()
    p.standardOutput = pipe
    try? p.run()
    p.waitUntilExit()
    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return out.split(separator: "\n").joined(separator: ",")
}

func pidList() -> Set<String> { Set(helperPIDs().split(separator: ",").map(String.init)) }
let pidsBeforePanel = pidList()

func report(_ label: String, _ panel: NSColorPanel) {
    print("[\(label)] toolbar items: \(toolbarItemCount(panel)), mode: \(panel.mode.rawValue), helper pids: [\(helperPIDs())]")
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ note: Notification) {
        let panel = NSColorPanel.shared
        panel.mode = customMode
        panel.orderFront(nil)

        after(1.5) {
            report("1. panel open on third-party picker", panel)
            if scenario == "kill" {
                // Simulate the helper crashing: kill the helper this app started.
                for pid in pidList().subtracting(pidsBeforePanel) {
                    kill(pid_t(pid)!, SIGKILL)
                    print("   killed helper pid \(pid)")
                }
            } else {
                // Replace the bundle the same way an installer or `cp` would.
                try? FileManager.default.removeItem(atPath: installed)
                try! FileManager.default.copyItem(atPath: fresh, toPath: installed)
                print("   replaced \(installed) with \(fresh)")
            }
        }
        after(3.0) {
            report("2. after \(scenario == "kill" ? "the helper died" : "replacing the bundle")", panel)
            panel.orderOut(nil)
        }
        after(3.5) {
            panel.orderFront(nil)
            panel.mode = customMode
        }
        after(5.0) {
            report("3. after closing and reopening the Colors window", panel)
            print("   mode request \(customMode.rawValue) -> panel now in mode \(panel.mode.rawValue)")
            NSApp.terminate(nil)
        }
    }

    func after(_ seconds: Double, _ block: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: block)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = Delegate()
app.delegate = delegate
app.run()
