/// Why the trackpad went back to the Mac.
public enum ReleaseReason: String, CaseIterable, Sendable, Codable {
    case keyUp, keySilent, otherKey, otherApp, inactive, tooLong
    case sleep, lock, userSwitch
    case deviceLost, badFrame, tapDisabled, clockFault
    case paused, settingsChanged, quit

    /// After these no click of a tap is waited for any more.
    var meansNobodyIsThere: Bool {
        switch self {
        case .sleep, .lock, .userSwitch, .paused, .quit: true
        default: false
        }
    }
}

/// Decides whether the pad is on. The key does not switch the pad on and off: it lends the trackpad to the
/// app for a moment, and the loan has to be renewed by seeing the key down again and again. When the renewals
/// stop, for any reason, the loan runs out by itself.
///
/// After any release except a normal key up, the key has to be seen up before a new loan can begin.
public struct HoldLease: Sendable {
    public struct Limits: Sendable {
        /// Longest time without seeing that the key is still down.
        public var evidence = 0.5
        /// Longest time without a moving finger.
        public var inactivity = 12.0
        /// Longest hold, whatever happens.
        public var longest = 90.0
        public init() {}
    }
    public enum Change: Equatable, Sendable { case began, ended(ReleaseReason) }

    private enum State { case idle, held(since: Double, evidence: Double, activity: Double), waitingForKeyUp }

    public var limits: Limits
    private var state = State.idle
    public private(set) var now = -Double.infinity
    /// When the key was last looked at. A look that arrives late never overrules a newer one.
    private var lastLook = -Double.infinity

    public init(limits: Limits = .init()) { self.limits = limits }

    public var isHeld: Bool { if case .held = state { true } else { false } }

    /// The moment the loan ends if nothing renews it.
    public var deadline: Double? {
        guard case .held(let since, let evidence, let activity) = state else { return nil }
        return min(evidence + limits.evidence, activity + limits.inactivity, since + limits.longest)
    }

    /// One look at the key, with the time at which it was taken. Call it often while the key is down.
    public mutating func key(down: Bool, at time: Double) -> Change? {
        guard time.isFinite else { return end(.clockFault) }
        if let ended = check(at: time) {
            lastLook = max(lastLook, time)
            if !down, !isHeld { state = .idle }
            return ended
        }
        guard time >= lastLook else { return nil }
        lastLook = time
        switch (state, down) {
        case (.idle, true):
            state = .held(since: now, evidence: time, activity: now)
            return .began
        case (.held(let since, _, let activity), true):
            state = .held(since: since, evidence: time, activity: activity)
            return nil
        case (.held, false):
            state = .idle
            return .ended(.keyUp)
        case (.waitingForKeyUp, false):
            state = .idle
            return nil
        case (.idle, false), (.waitingForKeyUp, true):
            return nil
        }
    }

    public mutating func activity(at time: Double) {
        guard case .held(let since, let evidence, _) = state else { return }
        state = .held(since: since, evidence: evidence, activity: max(now, time.isFinite ? time : now))
    }

    public mutating func force(_ reason: ReleaseReason, at time: Double) -> Change? {
        if time.isFinite { now = max(now, time) }
        let wasHeld = isHeld
        state = .waitingForKeyUp
        return wasHeld ? .ended(reason) : nil
    }

    /// Moves the clock on and ends the loan when it has run out.
    public mutating func check(at time: Double) -> Change? {
        guard time.isFinite else { return end(.clockFault) }
        // Threads may report a few milliseconds out of order. A real step back is a fault.
        if time < now - 1 { now = time; lastLook = time; return end(.clockFault) }
        now = max(now, time)
        guard case .held(let since, let evidence, let activity) = state else { return nil }
        if now - evidence > limits.evidence { return end(.keySilent) }
        if now - activity > limits.inactivity { return end(.inactive) }
        if now - since > limits.longest { return end(.tooLong) }
        return nil
    }

    private mutating func end(_ reason: ReleaseReason) -> Change? {
        guard isHeld else { return nil }
        state = .waitingForKeyUp
        return .ended(reason)
    }
}
