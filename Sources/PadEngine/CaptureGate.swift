import Foundation

/// What the app keeps away from the rest of the Mac at this moment.
public enum CaptureMode: Int, Sendable, Comparable {
    /// Nothing. The trackpad is a normal trackpad.
    case none
    /// Pointer movement, while a shape is drawn. Clicks still pass.
    case movement
    /// Pointer movement and clicks, while a finger is on an edge or a button.
    case everything
    /// Pointer movement, clicks and scrolling, for the guided check.
    case sealed
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// The only place that says "keep this event" or "change this event". Every yes carries an end time, so a frozen app
/// cannot keep the trackpad: whoever asks after that time is told to let everything through as it is.
public final class CaptureGate: @unchecked Sendable {
    /// The time from the landing to the lift of a finger that tapped a button or an edge.
    typealias Tap = ClosedRange<Double>

    private let lock = NSLock()
    private var current = CaptureMode.none
    private var end = -Double.infinity
    private var holdEnd = -Double.infinity
    /// Taps whose click may still come, the oldest first.
    private var taps: [Tap] = []
    /// Until then a finger that is still down may become one of these taps.
    private var tapEnd = -Double.infinity
    /// With Tap to Click on, macOS sends the click of a tap a moment after the finger lifted.
    public static let clickEcho = 0.35
    /// No opening lasts longer than this. A question from before that is from another clock and is answered with no.
    static let longestOpening = 1.0
    static let mostTaps = 8
    public init() {}

    /// Everything a step of the pad changes here, at once: nobody can ask in between.
    /// `lifted` are taps that just ended. The one click each may still cause is ours, for a short time.
    func update(_ mode: CaptureMode, until deadline: Double, heldUntil: Double, lifted: [Tap] = [], mayTapUntil: Double = -.infinity, forgetsTaps: Bool = false) {
        lock.withLock {
            current = mode; end = deadline; holdEnd = heldUntil; tapEnd = mayTapUntil
            if forgetsTaps { taps = [] }
            taps = (taps + lifted).suffix(Self.mostTaps)
        }
    }
    public func set(_ mode: CaptureMode, until deadline: Double) { lock.withLock { current = mode; end = deadline } }
    public func close() { set(.none, until: -.infinity) }
    func expectClick(from lift: Double, landed: Double) {
        guard lift.isFinite else { return }
        lock.withLock { taps = (taps + [min(landed, lift)...lift]).suffix(Self.mostTaps) }
    }

    /// Answers once per tap, the oldest first.
    func takeClick(at time: Double) -> Tap? {
        lock.withLock {
            taps.removeAll { !Self.waits($0, at: time) }
            return taps.isEmpty ? nil : taps.removeFirst()
        }
    }
    /// Whether a click may still come that is ours. A guard stays until this says no.
    public func awaitsClick(at time: Double) -> Bool { lock.withLock { Self.isOpen(tapEnd, at: time) || taps.contains { Self.waits($0, at: time) } } }
    private static func waits(_ tap: Tap, at time: Double) -> Bool { time < tap.upperBound + clickEcho && time > tap.upperBound - 1 }

    public func mode(at time: Double) -> CaptureMode { lock.withLock { Self.isOpen(end, at: time) ? current : .none } }
    /// Whether the key is held and somebody saw that a moment ago. Without this nobody may change an event.
    public func isHeld(at time: Double) -> Bool { lock.withLock { Self.isOpen(holdEnd, at: time) } }
    private static func isOpen(_ end: Double, at time: Double) -> Bool { time < end && time > end - longestOpening }
}

/// Decides about single mouse events. Whatever happens, a button that went down for the Mac also comes up.
/// Each button is followed on its own.
public struct EventFilter: Sendable {
    public enum Button: Hashable, Sendable { case left, right, other(Int) }
    public enum Kind: Hashable, Sendable { case move, scroll, down(Button), drag(Button), up(Button) }
    private enum Fate { case kept, passed }
    private let gate: CaptureGate
    private var downs: [Button: Fate] = [:]
    /// The last left click that was not made out of a tap.
    private var early: Double?
    public init(gate: CaptureGate) { self.gate = gate }

    /// Whether an event that passes may lose the mark of the held key, so that a click stays a plain click.
    public func mayUnmark(at time: Double) -> Bool { gate.isHeld(at: time) }

    public mutating func keeps(_ kind: Kind, at time: Double) -> Bool {
        switch kind {
        case .scroll: return gate.mode(at: time) == .sealed
        case .move: return gate.mode(at: time) != .none
        case .drag(let button):
            // A drag shares the fate of its click. Without one it began before anybody was looking.
            if let fate = downs[button] { return fate == .kept }
            return gate.mode(at: time) >= .everything
        case .down(let button):
            let keep = downs[button] != .passed && keepsDown(button, at: time)
            downs[button] = keep ? .kept : .passed
            return keep
        case .up(let button): return downs.removeValue(forKey: button) == .kept
        }
    }

    private mutating func keepsDown(_ button: Button, at time: Double) -> Bool {
        // The click macOS makes out of a tap is always a left one.
        let isTap = button == .left && isClickOfATap(at: time)
        if button == .left, !isTap { early = time }
        return isTap || gate.mode(at: time) >= .everything
    }
    private mutating func isClickOfATap(at time: Double) -> Bool {
        while let tap = gate.takeClick(at: time) {
            // The finger of this tap clicked already while it was down, so macOS sends no other click for it.
            // A click from before that finger landed says nothing about its tap.
            guard let first = early, tap.contains(first) else { return true }
            early = nil
        }
        return false
    }
}
