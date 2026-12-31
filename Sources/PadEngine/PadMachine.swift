import Foundation

public enum PadInput: Sendable {
    /// The held key was looked at. Sent many times a second while it is down.
    case key(down: Bool)
    case frame(TouchFrame)
    case tick
    /// The state of the mouse button. Sent with every look at the key, not only when it changes.
    case mouseButton(down: Bool)
    case interrupt(ReleaseReason)
}

public enum PadEvent: Equatable, Sendable {
    case shown
    case hidden(ReleaseReason)
    case capture(CaptureMode)
    case zone(PadMachine.Zone?)
    case slideBegan(PadMachine.Edge)
    /// A part of the full range, from the last event on. Never an absolute value, so nothing can jump.
    case slide(PadMachine.Edge, Double)
    case slideEnded(PadMachine.Edge)
    case button(Int)
    case tap
    case twoFingers
    /// A finger that landed on an edge or a button lifted soon, in time or after its hold. macOS may still turn that into a click.
    /// The value is the time at which its finger landed.
    case clickMayFollow(landed: Double)
    case trail(Point)
    case trailEnded
    case stroke([Point])
    case shape(String)
    case shapeUnknown
    /// Not sure which shape was meant. The top row becomes the answers, followed by "neither".
    case ask([String])
    case askEnded

    /// Events that change something on the Mac.
    public var isEffect: Bool {
        switch self {
        case .slide, .button, .shape: true
        default: false
        }
    }
}

/// Turns looks at the key and touch frames into events. It has no timers, no threads and no idea of the system.
public struct PadMachine: Sendable {
    public enum Edge: String, CaseIterable, Codable, Sendable { case left, right, bottom }
    public enum Zone: Hashable, Sendable { case edge(Edge), button(Int), middle }

    public struct Config: Sendable {
        public var edges: Set<Edge> = [.left, .right, .bottom]
        public var buttonCount = 5
        public var shapes: [ShapeTemplate] = []
        /// Hand strokes over without matching them, to teach a new shape.
        public var recording = false
        /// For the guided check: during a hold no click and no scrolling reaches the Mac.
        public var isSealed = false
        /// 1 means that nearly the whole edge is the whole range.
        public var slideSpeed = 1.0
        public var limits = HoldLease.Limits()

        // Millimetres, so a finger has the same room on every trackpad.
        public var sideWidth = 12.0
        public var bottomHeight = 10.0
        public var topHeight = 13.0
        var deadZone = 2.0
        var tapSlop = 3.0
        var buttonSlop = 8.0
        /// A finger beside the acting one is only allowed to rest. This far is still resting.
        var stillness = 1.0
        /// After this way of the acting finger, the small moves of a resting one are forgotten.
        var stretch = 6.0
        var jump = 25.0
        var palmAxis = 24.0
        var shortestStroke = 15.0
        var mostPoints = 1500

        // Seconds.
        /// So long a slide waits after the landing, because the second of two fingers lands a little later.
        var landing = 0.05
        var restAfter = 0.4
        var longestPress = 1.0
        var longestTap = 0.3
        var longestTapClick = 0.5
        var silence = 0.3
        var questionTime = 4.0
        public init() {}

        /// The top row wins over the sides, the sides win over the bottom.
        public func zone(at x: Double, _ y: Double, on size: SurfaceSize, answers: Int? = nil) -> Zone {
            let columns = answers ?? buttonCount
            if columns > 0, y >= size.height - topHeight {
                return .button(min(columns - 1, max(0, Int(x / size.width * Double(columns)))))
            }
            if edges.contains(.left), x <= sideWidth { return .edge(.left) }
            if edges.contains(.right), x >= size.width - sideWidth { return .edge(.right) }
            if edges.contains(.bottom), y <= bottomHeight { return .edge(.bottom) }
            return .middle
        }
    }

    private struct Key: Hashable { var device: UInt64; var id: Int }
    private struct Track {
        /// `ignored` fingers do nothing until they lift. `resting` ones may still wake up.
        enum Role { case live, resting, ignored }
        var role: Role
        var start: Point
        var last: Point
        /// Where it was when somebody last made sure that it rests.
        var anchor: Point
        var since: Double
        var isPalm = false
        /// It landed on an edge, a button or an answer. Whatever happens to the hold, the click of its tap is not for the app below.
        var isOurs = false
    }
    /// An answer keeps the shape it stood for when the finger landed. `nil` is "neither".
    private enum Kind { case edge(Edge, engaged: Bool), button(Int), answer(Int, String?), middle }
    private struct Gesture { var key: Key; var kind: Kind; var points: [Point] = []; var suspended = false
        /// The place where a slide will begin, and the length of its edge. The movement since then is not lost.
        var ready: (from: Point, length: Double)?
    }
    private struct Question { var ids: [String]; var until: Double }

    public private(set) var config: Config
    private var lease: HoldLease
    private var tracks: [Key: Track] = [:]
    private var lastFrame: [UInt64: Double] = [:]
    private var lastNumber: [UInt64: UInt64] = [:]
    private var gesture: Gesture?
    private var yielded = false
    private var toldTwoFingers = false
    private var buttonIsDown = false
    private var question: Question?
    private var shownZone: Zone?
    private var matcher: ShapeMatcher
    public private(set) var capture = CaptureMode.none
    private var out: [PadEvent] = []

    public init(config: Config = .init()) {
        self.config = config
        lease = HoldLease(limits: config.limits)
        matcher = ShapeMatcher(templates: config.shapes)
    }

    public var isHeld: Bool { lease.isHeld }
    /// The pad may not be kept past this moment without new input.
    public var deadline: Double? { lease.deadline }
    public var now: Double { lease.now }

    /// A new reader has never seen a finger. What an older one saw is not mixed with it.
    mutating func forgetFingers() {
        tracks = [:]; lastFrame = [:]; lastNumber = [:]; gesture = nil
    }

    /// Changes the layout. A pad in use is given back first.
    public mutating func reconfigure(_ new: Config, at time: Double) -> [PadEvent] {
        let events = isHeld ? handle(.interrupt(.settingsChanged), at: time) : []
        config = new
        lease.limits = new.limits
        matcher = ShapeMatcher(templates: new.shapes)
        return events
    }

    public mutating func handle(_ input: PadInput, at time: Double) -> [PadEvent] {
        out = []
        switch input {
        case .key(let down):
            apply(lease.key(down: down, at: time))
        case .interrupt(let reason):
            apply(lease.force(reason, at: time))
        case .tick, .mouseButton, .frame:
            apply(lease.check(at: time))
        }
        switch input {
        case .frame(let frame):
            // First settle what the time since the last frame means, then look at the new one.
            if isHeld { passTime(isBeforeFrame: true) }
            if frame.isSane { take(frame) } else { apply(lease.force(.badFrame, at: time)); tracks = [:] }
        case .mouseButton(let down): buttonIsDown = down
        default: break
        }
        // With the button down, a finger in the middle clicks or drags. It does not draw.
        if buttonIsDown, let g = gesture, case .middle = g.kind { yield() }
        if isHeld { passTime() }
        publish()
        return out
    }

    // MARK: Hold

    private mutating func apply(_ change: HoldLease.Change?) {
        switch change {
        case .began:
            gesture = nil; yielded = false; toldTwoFingers = false; question = nil; buttonIsDown = false
            for k in tracks.keys { tracks[k]!.role = .ignored }
            out.append(.shown)
        case .ended(let reason):
            cancelGesture()
            endQuestion()
            for k in tracks.keys { tracks[k]!.role = .ignored }
            yielded = false
            publish()
            out.append(.hidden(reason))
        case nil: break
        }
    }

    private mutating func passTime(isBeforeFrame: Bool = false) {
        if let q = question, now >= q.until { endQuestion() }
        // The frame that waits may show a second finger, so it has the first word.
        if !isBeforeFrame { beginSlide() }
        guard let g = gesture, let t = tracks[g.key] else { return }
        // A finger that does not move may send nothing at all, so resting is decided before silence.
        if case .edge(_, engaged: false) = g.kind, g.ready == nil, now - t.since > config.restAfter {
            tracks[g.key]!.role = .resting; gesture = nil
            return
        }
        if now - (lastFrame[g.key.device] ?? now) > config.silence {
            // The trackpad went quiet. A slide may go on when it speaks again, nothing else may.
            if case .edge = g.kind { gesture!.suspended = true } else { cancelGesture(); tracks[g.key]?.role = .ignored }
            return
        }
        switch g.kind {
        case .button, .answer: if now - t.since > config.longestPress { tracks[g.key]!.role = .ignored; gesture = nil }
        case .edge, .middle: break
        }
    }

    // MARK: Fingers

    private mutating func take(_ frame: TouchFrame) {
        let size = frame.surface
        // Zero stands for a trackpad nobody could name. Two of those would look like one.
        guard frame.device != 0 else { return }
        if let number = frame.number {
            guard number > lastNumber[frame.device] ?? 0 else { return }
            lastNumber[frame.device] = number
        }
        lastFrame[frame.device] = now
        let resumed = gesture?.key.device == frame.device && gesture!.suspended
        if resumed { gesture!.suspended = false }

        // Once a finger landed it counts whether another one moves together with it, from this very frame on.
        if isHeld, frame.touches.contains(where: { $0.phase == .began }) { dropAnchors() }
        var contacts: Set<Key> = []
        for touch in frame.touches where touch.phase.isContact {
            let key = Key(device: frame.device, id: touch.id)
            let place = Point(touch.position.x * size.width, touch.position.y * size.height)
            contacts.insert(key)
            let old = tracks[key]
            if old == nil || touch.phase == .began {
                if old != nil, gesture?.key == key { cancelGesture() }
                // Only a finger whose landing was seen counts. Any other was there before, or is an echo.
                let isOld = !isHeld || touch.phase != .began
                let elsewhere = gesture.map { $0.key.device != frame.device } ?? false
                let isLive = !isOld && !elsewhere
                tracks[key] = Track(role: isLive ? .live : .ignored, start: place, last: place, anchor: place, since: now, isOurs: isLive && config.isSealed)
                if isHeld, !isOld { lease.activity(at: now) }
            } else if old!.last.distance(to: place) > config.jump {
                // No finger moves that far between two frames: the lift was lost, or the data is wrong.
                if gesture?.key == key { cancelGesture() }
                tracks[key]!.role = .ignored; tracks[key]!.isOurs = false
                tracks[key]!.last = place
            } else {
                if old!.last.distance(to: place) > 0.2, old!.role == .live || old!.role == .resting { lease.activity(at: now) }
                tracks[key]!.last = place
            }
            if touch.majorAxis > config.palmAxis {
                if gesture?.key == key { cancelGesture() }
                tracks[key]!.role = .ignored; tracks[key]!.isPalm = true; tracks[key]!.isOurs = false
            }
        }
        // A lift may bring the last bit of the way. A place far away is no place: the finger left where it was seen last.
        for touch in frame.touches where touch.phase == .ended {
            let key = Key(device: frame.device, id: touch.id), place = Point(touch.position.x * size.width, touch.position.y * size.height)
            if let old = tracks[key], old.last.distance(to: place) <= config.jump { tracks[key]!.last = place }
        }
        // Two fingers belong to the Mac. That is decided before a lift can count as a tap.
        let company = tracks.filter { $0.value.role != .live && !$0.value.isPalm && $0.key.device == frame.device }
        let acts = tracks.contains { $0.value.role == .live && $0.key.device == frame.device }
        let movesTogether = isHeld && acts && company.contains { $0.value.anchor.distance(to: $0.value.last) >= config.stillness }
        if movesTogether { giveToTwoFingers() }

        let lifted = tracks.keys.filter { $0.device == frame.device && !contacts.contains($0) }
        for key in lifted { if let t = tracks[key], mayBeTap(t), now - t.since <= config.longestTapClick { out.append(.clickMayFollow(landed: t.since)) } }
        if !resumed, let g = gesture, lifted.contains(g.key) { progress(g, on: size, isAlone: company.isEmpty) }
        if let g = gesture, lifted.contains(g.key) { finish(g, on: size) }
        for key in lifted { tracks[key] = nil }

        guard isHeld else { return }
        let live = tracks.filter { $0.value.role == .live }
        if live.isEmpty { yielded = false; toldTwoFingers = false }
        if live.count > 1 { giveToTwoFingers() }
        if yielded { return }
        if let only = live.first?.value, only.anchor.distance(to: only.last) >= config.stretch { dropAnchors() }

        if gesture == nil, let (key, track) = live.first {
            begin(key, track, on: size)
        } else if gesture == nil, let (key, track) = tracks.first(where: {
            $0.value.role == .resting && $0.value.start.distance(to: $0.value.last) >= config.deadZone
        }) {
            tracks[key]!.role = .live
            begin(key, track, on: size)
        }
        // What moved while the trackpad was given back is not made up for.
        if resumed, let g = gesture, let place = tracks[g.key]?.last { gesture!.points = [place] }
        if let g = gesture, g.key.device == frame.device { progress(g, on: size, isAlone: company.isEmpty) }
    }
    private mutating func dropAnchors() { for k in tracks.keys { tracks[k]!.anchor = tracks[k]!.last } }

    private mutating func begin(_ key: Key, _ track: Track, on size: SurfaceSize) {
        let kind: Kind = switch config.zone(at: track.start.x, track.start.y, on: size, answers: question.map { $0.ids.count + 1 }) {
        case .edge(let e): .edge(e, engaged: false)
        case .button(let i): if let q = question { .answer(i, i < q.ids.count ? q.ids[i] : nil) } else { .button(i) }
        case .middle: .middle
        }
        gesture = Gesture(key: key, kind: kind, points: [track.start])
        if case .middle = kind {} else { tracks[key]!.isOurs = true }
    }

    private mutating func progress(_ g: Gesture, on size: SurfaceSize, isAlone: Bool) {
        guard let track = tracks[g.key], let from = g.points.last else { return }
        let place = track.last
        switch g.kind {
        case .edge(let edge, let engaged):
            func along(_ p: Point) -> Double { edge == .bottom ? p.x : p.y }
            func across(_ p: Point) -> Double { edge == .bottom ? p.y : p.x }
            let length = (edge == .bottom ? size.width : size.height) * 0.85
            if engaged {
                slide(edge, from: from, to: place, length: length)
            } else if g.ready != nil {
                beginSlide()
            } else if track.start.distance(to: place) >= config.deadZone * (isAlone ? 1 : 2) {
                if abs(along(place) - along(track.start)) >= abs(across(place) - across(track.start)) {
                    // The way to here is not counted, so the value starts exactly where it was.
                    gesture!.ready = (place, length)
                    beginSlide()
                } else {
                    yield()
                }
            }
        case .button(let i), .answer(let i, _):
            let now = config.zone(at: place.x, place.y, on: size, answers: question.map { $0.ids.count + 1 })
            if now != .button(i) || track.start.distance(to: place) > config.buttonSlop { yield() }
        case .middle:
            guard from != place else { return }
            if g.points.count >= config.mostPoints { yield(); return }
            gesture!.points.append(place)
            if track.start.distance(to: place) > config.tapSlop || !isStillTap(g) { out.append(.trail(place)) }
        }
    }

    /// Begins the slide that is ready, as soon as nobody can expect a second finger any more, at the latest with the lift.
    private mutating func beginSlide(atLift: Bool = false) {
        guard let g = gesture, case .edge(let edge, engaged: false) = g.kind, let ready = g.ready, let track = tracks[g.key],
              atLift || now - track.since >= config.landing else { return }
        gesture!.kind = .edge(edge, engaged: true)
        out.append(.slideBegan(edge))
        slide(edge, from: ready.from, to: track.last, length: ready.length)
    }
    private mutating func slide(_ edge: Edge, from: Point, to place: Point, length: Double) {
        gesture!.points = [place]
        let part = (edge == .bottom ? place.x - from.x : place.y - from.y) / length * config.slideSpeed
        if part != 0 { out.append(.slide(edge, part)) }
    }

    private func isStillTap(_ g: Gesture) -> Bool {
        guard let first = g.points.first else { return true }
        return g.points.allSatisfy { $0.distance(to: first) <= config.tapSlop }
    }

    private mutating func finish(_ g: Gesture, on size: SurfaceSize) {
        guard isHeld, let track = tracks[g.key] else { gesture = nil; return }
        beginSlide(atLift: true)
        let hasSlid = if case .edge(_, engaged: true)? = gesture?.kind { true } else { false }
        gesture = nil
        switch g.kind {
        case .edge(let edge, _):
            if hasSlid { out.append(.slideEnded(edge)) }
        case .button(let i): out.append(.button(i))
        case .answer(_, let id):
            endQuestion()
            if let id { out.append(.shape(id)) }
        case .middle:
            if isStillTap(g) {
                if now - track.since <= config.longestTap { out.append(.tap) }
                return
            }
            out.append(.trailEnded)
            guard Stroke.length(g.points) >= config.shortestStroke else { return }
            if config.recording { out.append(.stroke(g.points)); return }
            guard !config.shapes.isEmpty else { return }
            endQuestion()
            switch matcher.match(g.points) {
            case .match(let id): out.append(.shape(id))
            case .none: out.append(.shapeUnknown)
            case .unsure(let ids):
                question = Question(ids: ids, until: now + config.questionTime)
                out.append(.ask(ids))
            }
        }
    }

    // MARK: Giving back

    private mutating func yield() {
        cancelGesture()
        yielded = true
    }
    private mutating func giveToTwoFingers() {
        // What macOS makes of two fingers is for the Mac, except in the guided check.
        if !config.isSealed { for (k, t) in tracks where t.role == .live { tracks[k]!.isOurs = false } }
        yield()
        if !toldTwoFingers { toldTwoFingers = true; out.append(.twoFingers) }
    }

    /// macOS makes no click of a finger that went far.
    private func mayBeTap(_ track: Track) -> Bool { track.isOurs && track.start.distance(to: track.last) <= config.buttonSlop }
    /// Until then a finger that is still down may turn out to be a tap of ours, also after the hold.
    var mayTapUntil: Double? { tracks.values.filter(mayBeTap).map { $0.since + config.longestTapClick }.max() }

    private mutating func cancelGesture() {
        guard let g = gesture else { return }
        gesture = nil
        if case .edge(let edge, engaged: true) = g.kind { out.append(.slideEnded(edge)) }
        if case .middle = g.kind, !isStillTap(g) { out.append(.trailEnded) }
    }

    private mutating func endQuestion() {
        guard question != nil else { return }
        question = nil
        // A finger that is still on an answer answers nothing any more.
        if let g = gesture, case .answer = g.kind { tracks[g.key]?.role = .ignored; gesture = nil }
        out.append(.askEnded)
    }

    private mutating func publish() {
        var mode = CaptureMode.none, zone: Zone?
        if isHeld, let g = gesture, !g.suspended {
            switch g.kind {
            case .edge(let e, _): mode = .everything; zone = .edge(e)
            case .button(let i), .answer(let i, _): mode = .everything; zone = .button(i)
            case .middle: mode = .movement; zone = .middle
            }
        }
        if mode != capture { capture = mode; out.append(.capture(mode)) }
        if zone != shownZone { shownZone = zone; out.append(.zone(zone)) }
    }
}
