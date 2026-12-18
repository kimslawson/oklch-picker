import Foundation

/// The picker's undo / redo: a straight line of states, no tree. Changing
/// the color after undoing drops the redo states.
///
/// A drag, or typing in one field, is one step: changes from the same
/// control less than `gestureGap` apart are merged. A color that arrived
/// from the app since the last edit becomes a step of its own when the next
/// edit starts, so undo can go back to it.
struct ColorHistory {
    struct State: Equatable {
        var color: OKLCH
        var rampBase: OKLCH
        var step: Int

        func isSame(as other: State) -> Bool {
            ColorMath.deltaEOK(color.lab, other.color.lab) < 0.0005
                && ColorMath.deltaEOK(rampBase.lab, other.rampBase.lab) < 0.0005 && step == other.step
        }
    }

    static let gestureGap: TimeInterval = 1
    static let limit = 100

    private(set) var states: [State] = []
    private(set) var index = -1
    private var lastSource: String?
    private var lastTime = Date.distantPast

    var canUndo: Bool { index > 0 }
    var canRedo: Bool { index >= 0 && index < states.count - 1 }

    /// `source` names the control; nil for one-off changes (a shade, the
    /// eyedropper, a pasted value) that never merge.
    mutating func record(from before: State, to after: State, source: String?, at now: Date = Date()) {
        defer { lastSource = source; lastTime = now }
        if let source, source == lastSource, now.timeIntervalSince(lastTime) < Self.gestureGap, index == states.count - 1, index > 0 {
            states[index] = after
            return
        }
        states.removeSubrange((index + 1)...)
        if states.last.map({ !$0.isSame(as: before) }) ?? true { states.append(before) }
        if !after.isSame(as: states[states.count - 1]) { states.append(after) }
        if states.count > Self.limit { states.removeFirst(states.count - Self.limit) }
        index = states.count - 1
    }

    mutating func undo() -> State? { move(-1) }
    mutating func redo() -> State? { move(1) }

    private mutating func move(_ delta: Int) -> State? {
        guard states.indices.contains(index + delta) else { return nil }
        index += delta
        lastSource = nil  // the next edit starts a new step
        return states[index]
    }
}
