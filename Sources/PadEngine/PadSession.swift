import Foundation

/// A machine that several threads may feed, together with the gate that the system layer asks.
///
/// Events are handed over in order, one batch at a time, and never while the session is locked. The receiver may
/// ask or feed the session from there.
///
/// Every batch carries the number of its hold. The number changes whenever something ends that hold, except the normal
/// release of the key: a new hold, a shortcut, another layout, another app, sleep, lock. Whoever carries an order out
/// asks `allows` in the moment of doing it.
public final class PadSession: @unchecked Sendable {
    /// The gate is opened for this long at a time. It has to be renewed by the next input.
    public static let captureSlice = 0.25
    /// An order older than this is not carried out any more.
    public static let lateness = 0.3

    public let gate = CaptureGate()
    private let lock = NSLock()
    private var machine: PadMachine
    private let clock: () -> Double
    private let receive: ([PadEvent], Int) -> Void
    private var waiting: [(events: [PadEvent], hold: Int)] = []
    private var isDelivering = false
    private var holds = 0
    private var readers = 0, readerIsOpen = false
    /// The guided check keeps clicks away for a moment longer than its hold.
    private var sealEnd = -Double.infinity

    public convenience init(config: PadMachine.Config, clock: @escaping () -> Double, receive: @escaping ([PadEvent]) -> Void) {
        self.init(config: config, clock: clock, receiveWithHold: { events, _ in receive(events) })
    }
    /// The receiver also gets the number of the hold its events belong to.
    public init(config: PadMachine.Config, clock: @escaping () -> Double, receiveWithHold receive: @escaping ([PadEvent], Int) -> Void) {
        machine = PadMachine(config: config)
        self.clock = clock
        self.receive = receive
    }

    public var isHeld: Bool { lock.withLock { machine.isHeld } }
    public var hold: Int { lock.withLock { holds } }

    /// Whether an order from this hold may still be carried out. `continuing` is for the last value of a slide, which
    /// may come late on a slow Mac, but only while the key is known to be down.
    public func allows(hold: Int, askedAt asked: Double, continuing: Bool = false) -> Bool {
        lock.withLock {
            let now = clock()
            guard hold == holds, now.isFinite, now > asked - 1 else { return false }
            let isLate = now - asked > Self.lateness
            guard machine.isHeld else { return !isLate }
            guard let end = machine.deadline, now <= end else { return false }
            return continuing || !isLate
        }
    }

    /// `seenAt` is the time a look at the key was taken, when that was before this call.
    public func handle(_ input: PadInput, seenAt: Double? = nil) {
        lock.withLock { take(input, at: seenAt ?? clock()) }
        deliver()
    }

    /// Another layout. Nothing that was asked for with the old one is carried out any more.
    public func reconfigure(_ config: PadMachine.Config) {
        lock.withLock {
            let wasSealed = machine.config.isSealed
            let events = machine.reconfigure(config, at: clock())
            holds += 1
            note(events, wasSealed: wasSealed)
        }
        deliver()
    }

    // MARK: Readers

    /// A new reader of the trackpad. Its frames have to carry this number, those of older readers are thrown away.
    public func openReader() -> Int {
        lock.withLock { readers += 1; readerIsOpen = true; machine.forgetFingers(); return readers }
    }
    public func closeReader() { lock.withLock { readerIsOpen = false } }
    /// Input that came through a reader. Answers no, and does nothing, when that reader is not the open one.
    @discardableResult public func handle(_ input: PadInput, from reader: Int) -> Bool {
        let isKnown = lock.withLock { () -> Bool in
            guard readerIsOpen, reader == readers else { return false }
            take(input, at: clock())
            return true
        }
        if isKnown { deliver() }
        return isKnown
    }

    // MARK: Inside

    /// Called with the lock held.
    private func take(_ input: PadInput, at time: Double) {
        let events = machine.handle(input, at: time)
        // Also when the key is up already: an order from a moment ago may still wait.
        var isGone = false
        if case .interrupt(let reason) = input {
            if reason != .keyUp, !events.contains(.hidden(reason)) { holds += 1 }
            isGone = reason.meansNobodyIsThere
        }
        if isGone { machine.forgetFingers(); sealEnd = -.infinity }
        note(events, wasSealed: machine.config.isSealed, forgetsTaps: isGone)
    }

    /// Sets the gate and queues the events. Called with the lock held.
    private func note(_ events: [PadEvent], wasSealed: Bool, forgetsTaps: Bool = false) {
        var lifted: [CaptureGate.Tap] = [], ends = false
        for event in events {
            switch event {
            case .shown: holds += 1
            case .hidden(let reason): ends = true; if reason != .keyUp { holds += 1 }
            case .clickMayFollow(let landed): lifted.append(min(landed, machine.now)...machine.now)
            default: break
            }
        }
        let now = machine.now, end = machine.deadline ?? -.infinity
        var mode = machine.capture, until = min(now + Self.captureSlice, end)
        // Counted from the end of the hold, not from the last look before it.
        if wasSealed, machine.isHeld || ends, !forgetsTaps { sealEnd = now + CaptureGate.clickEcho }
        if machine.isHeld, machine.config.isSealed {
            mode = .sealed
        } else if now < sealEnd {
            mode = .sealed; until = sealEnd
        }
        gate.update(mode, until: mode == .none ? -.infinity : until, heldUntil: end, lifted: lifted,
                    mayTapUntil: machine.mayTapUntil ?? -.infinity, forgetsTaps: forgetsTaps)
        if !events.isEmpty { waiting.append((events, holds)) }
    }

    /// One thread at a time hands events over, the others leave theirs in the queue.
    private func deliver() {
        while true {
            let next = lock.withLock { () -> (events: [PadEvent], hold: Int)? in
                if isDelivering || waiting.isEmpty { return nil }
                isDelivering = true
                return waiting.removeFirst()
            }
            guard let next else { return }
            receive(next.events, next.hold)
            lock.withLock { isDelivering = false }
        }
    }
}
