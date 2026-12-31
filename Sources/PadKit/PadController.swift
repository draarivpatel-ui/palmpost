import Foundation
import PadEngine

/// Runs the pad: looks at the key, starts the trackpad reader while the key is down, and carries out what the
/// engine says. That happens on a queue of its own, so a busy window can never hold the trackpad. Calls that change
/// something on the Mac run on a second queue: when macOS does not answer one, the trackpad still comes back.
///
/// One rule holds everything together: what a finger asked for belongs to one hold, in front of one app, for a short
/// time. `carry` checks that once more in the moment of doing it. Whatever does not fit any more is dropped.
public final class PadController: @unchecked Sendable {
    public struct Ports: Sendable {
        public var keys: any KeyLooking
        public var touches: any TouchReading
        public var pointer: any PointerGuarding
        public var mac: any MacControlling
        public var frontApp: any FrontAppLooking
        public var clock: @Sendable () -> Double
        public init(keys: any KeyLooking, touches: any TouchReading, pointer: any PointerGuarding, mac: any MacControlling, frontApp: any FrontAppLooking, clock: @escaping @Sendable () -> Double) {
            self.keys = keys; self.touches = touches; self.pointer = pointer; self.mac = mac; self.frontApp = frontApp; self.clock = clock
        }
    }

    /// How often the key is looked at.
    static let idleInterval = 1.0 / 12, heldInterval = 1.0 / 60
    /// The trackpad reader stays ready for a moment after the key came up.
    static let readerLinger = 15.0
    static let stepSize = 0.06
    /// How long the display keeps the last value or message after the finger left.
    static let keepsNews = 1.4

    private let ports: Ports
    private let queue = DispatchQueue(label: "pad", qos: .userInteractive)
    private let effects = DispatchQueue(label: "pad effects", qos: .userInteractive)
    private var session: PadSession!
    private var timer: DispatchSourceTimer?
    private var interval = 0.0

    private var book: PadBook
    private var pad: Pad
    private var scene: PadScene
    private var isOn = true
    private var isChecking = false
    private var recording = false
    /// What the keyboard and the front app looked like when the hold began.
    private struct Start { var key: PadBook.HoldKey, presses: UInt64, front: String? }
    private let beginning = Kept(Start(key: .rightCommand, presses: 0, front: nil))
    /// The count of key presses at the last look with the key up.
    private var idlePresses: UInt64?
    /// Why nobody may be at this Mac. Only the matching way back takes a reason away.
    private let away = Kept(Set<ReleaseReason>())
    /// After a break the key has to be seen up before it counts again.
    private var needsFreshPress = false
    private var keyWasDown = false
    private var guarding = false, guards = 0
    private var releasedAt = -Double.infinity
    private var reader = TouchReaderState.off
    private var badStarts = 0
    private var brokenFrames = 0
    private var brokeInThisHold = false
    /// What is known about the volume or the brightness while a finger is on its edge.
    /// A movement from before the answer waits in `asking`. The turn tells the answers apart.
    private enum Known { case asking(part: Double, Order, turn: Int), value(Double), missing }
    private var levels: [EdgeControl: Known] = [:]
    private var levelTurn = 0
    /// The level that was asked for last. Only its answer is shown.
    private var newestQuestion: EdgeControl?
    /// The newest level somebody asked for and nobody has set yet.
    private let wanted = Kept([Level: Double]())
    /// The newest order. Work that belongs to an older hold is not shown.
    private var order = Order(hold: 0, front: nil, time: -.infinity)
    /// The edge a slide is on, also while its finger rests.
    private var sliding: PadMachine.Edge?
    private var newsAt = -Double.infinity
    private var steps: [PadMachine.Edge: Double] = [:]

    /// Called on the pad queue.
    private let onScene: @Sendable (PadScene) -> Void
    private let onEvents: @Sendable ([PadEvent]) -> Void
    private let onReader: @Sendable (TouchReaderState) -> Void

    public init(book: PadBook, ports: Ports, onScene: @escaping @Sendable (PadScene) -> Void,
                onEvents: @escaping @Sendable ([PadEvent]) -> Void = { _ in }, onReader: @escaping @Sendable (TouchReaderState) -> Void = { _ in }) {
        self.book = book; self.ports = ports
        self.onScene = onScene; self.onEvents = onEvents; self.onReader = onReader
        pad = book.pad(for: nil)
        scene = PadScene(book: book, pad: pad)
        session = PadSession(config: book.machineConfig(for: pad), clock: ports.clock, receiveWithHold: { [weak self] events, hold in
            guard let self else { return }
            let order = Order(hold: hold, front: self.beginning.value.front, time: self.ports.clock())
            self.queue.async { self.carryOut(events, order) }
        })
    }

    // MARK: From outside

    public func start() { queue.async { self.setInterval(Self.idleInterval) } }

    /// Stops everything and gives the trackpad back before it returns.
    public func stop(_ reason: ReleaseReason = .quit) {
        session.handle(.interrupt(reason))
        queue.sync {
            timer?.cancel(); timer = nil; interval = 0
            endGuard(); stopReader()
        }
    }

    /// After a lock or a change of the user nothing starts any more until `comeBack` with the same reason.
    public func interrupt(_ reason: ReleaseReason) {
        if reason == .lock || reason == .userSwitch { away.change { $0.insert(reason) } }
        session.handle(.interrupt(reason))
        queue.async {
            // After sleep or another user's turn the trackpad list may be a different one.
            self.endGuard(); self.stopReader()
        }
    }

    /// The matching unlock. Without a reason: somebody just used the menu of the app, so the Mac cannot be locked.
    public func comeBack(from reason: ReleaseReason? = nil) {
        let wasAway = away.change { reasons in
            defer { if let reason { reasons.remove(reason) } else { reasons = [] } }
            return !reasons.isEmpty
        }
        // The key may have been pressed on the lock screen.
        if wasAway { queue.async { self.needsFreshPress = true } }
    }

    public func setOn(_ on: Bool) {
        queue.async {
            self.isOn = on
            if !on { self.session.handle(.interrupt(.paused)); self.endGuard(); self.stopReader() }
        }
    }

    public func update(_ new: PadBook) {
        queue.async { self.book = new; self.use(new.pads.first { $0.id == self.pad.id } ?? new.pad(for: nil)) }
    }

    /// While checking, everything is shown and nothing is carried out. A hold never goes on from one way of working
    /// into the other. Saying the same thing twice changes nothing.
    public func setChecking(_ on: Bool, pad id: UUID? = nil) {
        queue.async {
            let wanted = self.book.pads.first { $0.id == id } ?? self.pad
            guard on != self.isChecking || wanted != self.pad else { return }
            self.isChecking = on; self.use(wanted)
        }
    }
    /// While teaching, drawings are handed over and nothing is carried out.
    public func setRecording(_ on: Bool) {
        queue.async { if on != self.recording { self.recording = on; self.use(self.pad) } }
    }

    /// Lets tests wait until everything sent so far is done.
    package func settle() { for _ in 0..<2 { queue.sync {}; effects.sync {}; queue.sync {} } }
    /// One look at the key. The timer calls this.
    package func look() { queue.sync { lookAtKey() } }
    var gate: CaptureGate { session.gate }
    var isHeld: Bool { session.isHeld }

    // MARK: Key

    private func setInterval(_ new: Double) {
        guard new != interval else { return }
        interval = new
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + new, repeating: new, leeway: new == Self.idleInterval ? .milliseconds(20) : .milliseconds(2))
        t.setEventHandler { [weak self] in self?.lookAtKey() }
        t.activate()
        timer = t
    }

    private func lookAtKey() {
        // The time is taken before the look, so a slow look counts as an old one.
        let looked = ports.clock()
        let mayLook = isOn && away.value.isEmpty
        let isDown = mayLook && ports.keys.isDown(book.holdKey)
        if !mayLook { needsFreshPress = true } else if !isDown { needsFreshPress = false }
        let down = isDown && !needsFreshPress
        if down, !keyWasDown {
            // A shortcut may have been typed between the last look and this one. It counts as part of this hold.
            beginning.value = Start(key: book.holdKey, presses: idlePresses ?? ports.keys.pressCount(), front: ports.frontApp.identity)
            brokeInThisHold = false
            if !isChecking, !recording {
                let wanted = book.pad(for: ports.frontApp.bundleIdentifier)
                if wanted != pad { use(wanted) }
            }
            startReader()
        }
        if mayLook, !isDown { idlePresses = ports.keys.pressCount() }
        // A hold without a single odd frame clears the count.
        if !down, keyWasDown, !brokeInThisHold { brokenFrames = 0 }
        keyWasDown = down
        session.handle(.key(down: down), seenAt: looked)
        if down, let reason = whatChanged() { session.handle(.interrupt(reason)) }
        if session.isHeld { session.handle(.mouseButton(down: ports.keys.isMouseButtonDown())) }
        if case .running = reader, session.isHeld, !ports.touches.isAlive {
            session.handle(.interrupt(.deviceLost)); endGuard(); stopReader()
        }
        let now = ports.clock()
        if scene.isShown, scene.zone == nil, now - newsAt > Self.keepsNews, scene.reading != nil || scene.pressed != nil || scene.note?.tone == .good || scene.note?.tone == .plain {
            scene.reading = nil; scene.pressed = nil; scene.note = nil
            show()
        }
        // Without a reader there is nothing to guard.
        if session.isHeld, case .running = reader {
            if !guarding { beginGuard() }
            releasedAt = now
        } else if guarding, now - releasedAt > CaptureGate.clickEcho + 0.05, !session.gate.awaitsClick(at: now) {
            endGuard()
        }
        if guarding { ports.pointer.refresh() }
        if !down, reader != .off, now - releasedAt > Self.readerLinger { stopReader() }
        // Only as long as something may still be waiting is the key looked at often.
        if timer != nil { setInterval(down || guarding ? Self.heldInterval : Self.idleInterval) }
    }

    /// Why the hold cannot go on although the key is down: a shortcut was typed, or another app came to the front.
    private func whatChanged() -> ReleaseReason? {
        let start = beginning.value
        if ports.keys.pressCount() != start.presses || ports.keys.otherModifierDown(besides: start.key) { return .otherKey }
        return ports.frontApp.identity == start.front ? nil : .otherApp
    }

    private func beginGuard() {
        guarding = true; guards += 1
        let number = guards
        ports.pointer.begin(gate: session.gate, holdKey: book.holdKey) { [weak self] in
            guard let self else { return }
            self.session.handle(.interrupt(.tapDisabled))
            // A guard that was lost is never used again. The next hold gets a new one.
            self.queue.async { if self.guards == number { self.endGuard() } }
        }
    }
    private func endGuard() {
        guard guarding else { return }
        guarding = false
        ports.pointer.end()
    }

    // MARK: Trackpad

    private func startReader() {
        if case .running = reader { return }
        if case .unavailable = reader { return }
        let number = session.openReader()
        let state = ports.touches.start(frames: { [weak self] in self?.take($0, from: number) }, broken: { [weak self] in
            guard let self, self.session.handle(.interrupt(.badFrame), from: number) else { return }
            self.queue.async { self.countBrokenFrame() }
        })
        if case .running = state {} else { session.closeReader() }
        setReader(state)
    }

    /// Called on the thread of the reader. A lift must not do anything when the key came up a moment before it, so the
    /// key is looked at with every frame. Such a look can only end a hold, never begin or prolong one.
    private func take(_ frame: TouchFrame, from number: Int) {
        if session.isHeld {
            if !ports.keys.isDown(beginning.value.key) { session.handle(.interrupt(.keyUp)) }
            else if let reason = whatChanged() { session.handle(.interrupt(reason)) }
        }
        if session.handle(.frame(frame), from: number) { ports.pointer.refresh() }
    }

    private func countBrokenFrame() {
        brokenFrames += 1; brokeInThisHold = true
        // One odd frame can happen. Three without a good hold in between mean that this macOS speaks another language: stop for good.
        if brokenFrames >= 3 {
            session.closeReader(); ports.touches.stop()
            setReader(.unavailable("The trackpad sends data this version does not understand."))
        }
    }

    private func stopReader() {
        guard case .running = reader else { return }
        session.closeReader(); ports.touches.stop()
        setReader(.off)
    }

    private func setReader(_ state: TouchReaderState) {
        guard state != reader else { return }
        reader = state
        onReader(state)
    }

    // MARK: Events

    private func use(_ new: Pad) {
        var config = book.machineConfig(for: new)
        config.recording = recording; config.isSealed = isChecking
        let wasShown = scene.isShown, surface = scene.surface
        pad = new
        session.reconfigure(config)
        scene = PadScene(book: book, pad: new)
        scene.isShown = wasShown; scene.surface = surface
        show()
    }

    private var shown: PadScene?
    private func show() { if scene != shown { shown = scene; onScene(scene) } }

    /// What a finger asked for, and when, where and in which hold.
    private struct Order { var hold: Int, front: String?, time: Double }

    /// The one check for everything that changes something on this Mac.
    private func isStillWanted(_ order: Order, continuing: Bool = false) -> Bool {
        // The session has the last word, because a lock may come while macOS looks up the app.
        ports.frontApp.identity == order.front && session.allows(hold: order.hold, askedAt: order.time, continuing: continuing)
    }

    /// Changes something on the Mac, unless the order does not fit any more when its turn comes.
    private func carry(_ order: Order, continuing: Bool = false, _ work: @escaping @Sendable () -> Outcome?) {
        effects.async { [weak self] in
            guard let self, self.isStillWanted(order, continuing: continuing), let outcome = work(), outcome != .done else { return }
            self.queue.async {
                // What went wrong is not shown in the next hold.
                guard self.order.hold == order.hold else { return }
                self.report(outcome); self.show()
            }
        }
    }

    private func carryOut(_ events: [PadEvent], _ order: Order) {
        self.order = order
        let quiet = isChecking || recording
        for event in events {
            if event.isEffect, !isStillWanted(order) { continue }
            switch event {
            case .shown:
                scene = PadScene(book: book, pad: pad); scene.isShown = true
                switch reader {
                case .noTrackpad: scene.note = .init("No trackpad found", .trouble)
                case .unavailable(let why): scene.note = .init(why, .trouble)
                default: break
                }
            case .hidden:
                scene.isShown = false; scene.zone = nil; scene.trail = []; scene.question = nil
                sliding = nil; forgetLevels()
            case .zone(let zone):
                scene.zone = zone
                if zone != nil { scene.pressed = nil }
                // A slide whose finger rests is not over. What it moved so far still waits for the level.
                if let edge = sliding, zone == nil || zone == .edge(edge), case .asking = levels[scene.control(on: edge)] { continue }
                forgetLevels()
                if case .edge(let e) = zone { beginReading(e) }
            case .slideBegan(let edge):
                steps[edge] = 0; sliding = edge
                if levels[scene.control(on: edge)] == nil { beginReading(edge) }
            case .slide(let edge, let part): slide(edge, by: part, quiet: quiet)
            case .slideEnded: sliding = nil; forgetLevels()
            case .button(let i):
                scene.pressed = i
                if i < pad.buttons.count { run(pad.buttons[i].action, label: pad.buttons[i].label, quiet: quiet) }
            case .shape(let id):
                if let bound = pad.shapes.first(where: { $0.shape == id }) { run(bound.action, label: id, quiet: quiet) }
            case .shapeUnknown: scene.reading = nil; scene.note = .init("No shape on this pad looks like that")
            case .trail(let p):
                if scene.trail.isEmpty { scene.note = nil; scene.reading = nil }
                scene.trail.append(p)
            case .trailEnded: scene.trail = []
            case .ask(let ids): scene.question = ids; scene.note = nil; scene.reading = nil
            case .askEnded: scene.question = nil
            case .capture, .tap, .twoFingers, .clickMayFollow, .stroke: break
            }
        }
        newsAt = ports.clock()
        show()
        onEvents(events)
    }

    /// What was known is old now. A quick movement that still waits for its level is kept, and checked when its turn comes.
    private func forgetLevels() {
        levels = levels.filter { if case .asking(let part, _, _) = $0.value { part != 0 } else { false } }
    }

    private func beginReading(_ edge: PadMachine.Edge) {
        let control = scene.control(on: edge)
        scene.note = nil
        switch control {
        case .volume, .brightness:
            scene.reading = nil; newestQuestion = control
            // The answer that is on its way serves this finger too.
            if case .asking(_, let old, let turn) = levels[control], old.hold == order.hold {
                if !isStillWanted(old) { levels[control] = .asking(part: 0, order, turn: turn) }
                return
            }
            levelTurn += 1; levels[control] = .asking(part: 0, order, turn: levelTurn)
            let asked = levelTurn, mac = ports.mac
            effects.async { [weak self] in
                let now = mac.level(control == .volume ? .volume : .brightness)
                guard let self else { return }
                self.queue.async { self.learned(now, about: control, asked: asked) }
            }
        case .seek, .arrows: scene.reading = .steps(control, 0)
        case .off: scene.reading = nil
        }
    }

    private func learned(_ now: Double?, about control: EdgeControl, asked: Int) {
        guard case .asking(let waiting, let order, asked) = levels[control] else { return }
        // An answer that comes after the hold, or after another question, changes nothing on the pad any more.
        let before = scene, isNews = scene.isShown && order.hold == self.order.hold && control == newestQuestion
        // While the slide goes on its movement is not late, afterwards it is like any other order.
        let part = sliding.map(scene.control) == control || isStillWanted(order) ? waiting : 0
        if let now {
            levels[control] = .value(now); scene.reading = .level(control, now)
            if part != 0 { move(control, by: part, order, quiet: isChecking || recording) }
        } else {
            levels[control] = .missing
            scene.note = .init(control == .volume ? "This sound output has no volume control" : "This display has no brightness control", .trouble)
        }
        guard isNews else { scene = before; return }
        newsAt = ports.clock()
        show()
    }

    /// The order is the one of the movement, also when that had to wait until the level was known.
    private func move(_ control: EdgeControl, by part: Double, _ order: Order, quiet: Bool) {
        switch levels[control] {
        case .value(let old):
            let new = min(1, max(0, old + part))
            levels[control] = .value(new); scene.reading = .level(control, new)
            if quiet || new == old { return }
            let which: Level = control == .volume ? .volume : .brightness, mac = ports.mac, wanted = wanted
            wanted.change { $0[which] = new }
            // Always the newest value. When macOS is slow, the ones in between are left out, but never the last one
            // while the key is down: the display shows it as set.
            carry(order, continuing: true) { wanted.change { $0.removeValue(forKey: which) }.map { mac.setLevel(which, to: $0) } }
        case .asking(let before, _, let turn): levels[control] = .asking(part: before + part, order, turn: turn)
        case .missing, nil: break
        }
    }

    private func slide(_ edge: PadMachine.Edge, by part: Double, quiet: Bool) {
        let mac = ports.mac
        let control = scene.control(on: edge)
        switch control {
        case .off: break
        case .volume, .brightness: move(control, by: part, order, quiet: quiet)
        case .seek, .arrows:
            var rest = steps[edge, default: 0] + part
            var moved = 0
            while abs(rest) >= Self.stepSize {
                let forward = rest > 0
                rest -= forward ? Self.stepSize : -Self.stepSize
                moved += forward ? 1 : -1
                if quiet { continue }
                if control == .seek { carry(order) { mac.seek(forward: forward) } } else {
                    let way: ArrowKey = edge == .bottom ? (forward ? .right : .left) : (forward ? .up : .down)
                    carry(order) { mac.arrow(way) }
                }
            }
            steps[edge] = rest
            if case .steps(let c, let n) = scene.reading { scene.reading = .steps(c, n + moved) }
        }
    }

    private func run(_ action: PadAction, label: String, quiet: Bool) {
        scene.reading = nil
        scene.note = .init(action.title, .good)
        let mac = ports.mac
        if !quiet, action != .nothing { carry(order) { mac.perform(action) } }
    }

    private func report(_ outcome: Outcome) {
        switch outcome {
        case .done: break
        case .needsAccessibility: scene.note = .init("Needs Accessibility. See Settings", .trouble)
        case .notPossible(let why): scene.note = .init(why, .trouble)
        }
    }
}
