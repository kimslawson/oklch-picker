import AppKit
import os

/// Unified-log handle for detailed debugging (`log show --debug --predicate
/// 'subsystem == "org.slawson.OKLCHPicker"'`).
let log = Logger(subsystem: "org.slawson.OKLCHPicker", category: "picker")

/// A plain-text log of notable picker events, kept in a file so it survives
/// a crash of the picker's helper process (macOS doesn't keep debug-level
/// unified-log messages). Opened by Option-clicking Advanced… → Show log.
///
/// macOS runs pickers in a sandboxed helper, so the file lives in that
/// helper's container:
/// ~/Library/Containers/com.apple.appkit.xpc.LegacyExternalColorPickerService.<arch>/Data/Library/Logs/OKLCHPicker.log
enum PickerLog {
    static let fileURL: URL = {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return library.appendingPathComponent("Logs/OKLCHPicker.log")
    }()

    /// The log's path as you'd find it in Finder, with your real home folder
    /// shortened to "~". Inside the sandbox NSHomeDirectory() is the helper's
    /// container, so the real home comes from the user database instead.
    static var displayPath: String {
        let path = fileURL.path
        guard let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir else { return path }
        let home = String(cString: dir)
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// Keep the file small: past this size, only the newest half is kept.
    private static let maxBytes = 256 * 1024
    private static let queue = DispatchQueue(label: "org.slawson.OKLCHPicker.log")
    private static let timestamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// Writes a line to the file and to the unified log.
    static func write(_ message: String) {
        log.notice("\(message, privacy: .public)")
        let line = "\(timestamp.string(from: Date()))  \(message)\n"
        queue.async { append(line) }
    }

    /// First line of each helper launch: versions and where the log lives.
    static func session() {
        let picker = Bundle(for: OKLCHColorPicker.self).infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        write("—— OKLCH Picker \(picker) loaded · macOS \(os) · \(arch) · pid \(ProcessInfo.processInfo.processIdentifier) · log: \(displayPath)")
    }

    private static func append(_ line: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            if size > UInt64(maxBytes) {
                try? handle.close()
                trim()
                append(line)
                return
            }
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL)
        }
    }

    private static func trim() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        var tail = data.suffix(maxBytes / 2)
        // Start at a line boundary.
        if let newline = tail.firstIndex(of: 0x0A) { tail = tail[(newline + 1)...] }
        try? Data("(older entries trimmed)\n".utf8 + tail).write(to: fileURL)
    }

    /// Opens the log in the default app for .log files (Console).
    static func open() {
        queue.sync {}  // finish pending writes
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            write("(log started)")
            queue.sync {}
        }
        if !NSWorkspace.shared.open(fileURL) {
            log.error("Couldn't open \(fileURL.path, privacy: .public)")
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        }
    }
}
