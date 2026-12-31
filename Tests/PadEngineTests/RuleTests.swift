import Foundation
import Testing
@testable import PadEngine

/// The few rules that hold everything together.
@Suite struct RuleTests {
    final class Clock { var now = 50.0 }
    static let tick = ShapeTemplate(id: "Tick", samples: [Drawn.path(Drawn.shapes["check"]!)])
    static let left = ShapeTemplate(id: "Tick 2", samples: [Drawn.path(Drawn.shapes["left"]!)])
    func card(_ shapes: [ShapeTemplate], _ actions: [PadAction]) -> PadCard {
        PadCard(pad: Pad(name: "Everyday", left: .off, right: .off, bottom: .off, buttons: [], shapes: zip(shapes, actions).map { .init(shape: $0.id, action: $1) }), shapes: shapes)
    }

    // MARK: One permit

    @Test func anOrderNeedsItsOwnLiveHold() {
        let c = Clock(), s = PadSession(config: .init(), clock: { c.now }) { _ in }
        s.handle(.key(down: true)); let hold = s.hold
        #expect(s.allows(hold: hold, askedAt: c.now)); #expect(!s.allows(hold: hold - 1, askedAt: c.now))
        // Late, but the finger still holds the edge.
        for _ in 0..<5 { c.now += 0.1; s.handle(.key(down: true)) }
        #expect(!s.allows(hold: hold, askedAt: 50)); #expect(s.allows(hold: hold, askedAt: 50, continuing: true))
        // Nobody has looked at the key for too long: the hold is over, also when nobody has noticed yet.
        c.now += 0.6; #expect(s.isHeld); #expect(!s.allows(hold: hold, askedAt: c.now, continuing: true))
        c.now -= 0.5; s.handle(.key(down: false))
        #expect(s.allows(hold: hold, askedAt: c.now)); #expect(!s.allows(hold: hold, askedAt: c.now - 0.4, continuing: true))
        #expect(!s.allows(hold: hold, askedAt: .nan)); #expect(!s.allows(hold: hold, askedAt: c.now + 5))
    }
    @Test func anotherLayoutEndsWhatWasAskedFor() {
        let c = Clock(), s = PadSession(config: .init(), clock: { c.now }) { _ in }
        s.handle(.key(down: true)); let hold = s.hold; s.handle(.key(down: false))
        s.reconfigure(.init()); #expect(!s.allows(hold: hold, askedAt: c.now))
    }
    @Test func framesOfAnOlderReaderAreThrownAway() {
        let c = Clock(), s = PadSession(config: .init(), clock: { c.now }) { _ in }
        let old = s.openReader(); let tick = PadInput.tick
        #expect(s.handle(tick, from: old)); s.closeReader(); #expect(!s.handle(tick, from: old))
        let new = s.openReader(); #expect(!s.handle(tick, from: old)); #expect(s.handle(tick, from: new))
    }

    // MARK: Events stay as they are

    @Test func aClickMayOnlyBeChangedWhileTheHoldIsLive() {
        let c = Clock(), s = PadSession(config: .init(), clock: { c.now }) { _ in }, filter = EventFilter(gate: s.gate)
        #expect(!filter.mayUnmark(at: c.now))
        s.handle(.key(down: true)); #expect(filter.mayUnmark(at: c.now + 0.3))
        // The looks at the key stop. The permission runs out by itself.
        #expect(!filter.mayUnmark(at: c.now + 0.51))
        s.handle(.interrupt(.otherKey)); #expect(!filter.mayUnmark(at: c.now))
        s.handle(.key(down: false)); s.handle(.key(down: true)); #expect(filter.mayUnmark(at: c.now)); s.handle(.key(down: false)); #expect(!filter.mayUnmark(at: c.now))
    }
    @Test func manyTapsKeepOnlyAFewWaitingClicks() {
        let gate = CaptureGate(); var filter = EventFilter(gate: gate)
        for i in 0..<20 { gate.expectClick(from: 50 + Double(i) / 1000, landed: 49.9) }
        var kept = 0
        while kept < 50, filter.keeps(.down(.left), at: 50.1) { kept += 1; _ = filter.keeps(.up(.left), at: 50.1) }
        #expect(kept == CaptureGate.mostTaps)
    }

    // MARK: Fingers

    @Test func aFingerFromBeforeMayRestButNotMove() {
        for moves in [false, true] {
            var r = Rig(); r.frame([(1, 60, 40)], phase: .began); r.now += 0.02; r.hold()
            // It drifts a little before the second one lands. That does not count.
            r.now += 0.02; r.send(.key(down: true)); r.frame([(1, 64.5, 40)])
            r.now += 0.02; r.raw([r.touch(1, 64.5, 40), r.touch(2, 121, 20, .began)])
            for i in 1...20 { r.now += 0.01; r.send(.key(down: true)); r.frame([(1, moves ? 64.5 + Double(i) : 64.5, 40), (2, 121, 20 + Double(i))]) }
            #expect(r.events.contains(.twoFingers) == moves)
            #expect(moves ? r.slideTotal < 0.1 : r.slideTotal > 0.2)
        }
    }
    @Test func anAnswerEndsTogetherWithItsQuestion() {
        var c = PadMachine.Config(); let line = [Point(40, 40), Point(50, 40), Point(60, 40)]
        c.shapes = ["A", "B"].map { ShapeTemplate(id: $0, samples: [line]) }
        for late in [false, true] {
            var r = Rig(c); r.hold(); r.draw(line); r.wait(late ? 3.94 : 1); r.down(10, 74); r.wait(0.08); r.up()
            #expect(r.effects.isEmpty == late); #expect(r.machine.capture == .none)
        }
    }
    @Test func twoFingersAreToldOnceAndAlsoAfterAClick() {
        var r = Rig(); r.hold(); r.down(60, 40); r.send(.mouseButton(down: true)); #expect(!r.events.contains(.twoFingers))
        r.send(.mouseButton(down: false))
        for _ in 0..<3 { r.now += 0.01; r.raw([r.touch(1, 60, 40), r.touch(2, 80, 40, r.events.contains(.twoFingers) ? .touching : .began)]) }
        #expect(r.events.filter { $0 == .twoFingers }.count == 1)
    }

    /// One finger on the right edge with 125 looks a second, like a real trackpad. Seconds until the first step.
    static func firstStep(_ speed: Double) -> (time: Double, total: Double) {
        var r = Rig(), first: Double?, y = 8.0; r.hold(); let start = r.now
        r.frame([(1, 121, y)], phase: .began)
        while y < 60 { r.now += 0.008; y += speed * 0.008; r.send(.key(down: true)); r.frame([(1, 121, y)]); if first == nil, r.slideTotal != 0 { first = r.now - start } }
        r.now += 0.008; r.frame([]); return (first ?? .infinity, r.slideTotal)
    }
    @Test func oneFingerStillFeelsImmediate() {
        for speed in [15.0, 30, 60, 120, 250, 500] {
            let got = Self.firstStep(speed); print("one finger, \(Int(speed)) mm/s: first step after \(Int((got.time * 1000).rounded())) ms")
            // The wait is over when a slow finger has left the dead zone. Only a fast one notices it, and nothing of its way is lost.
            #expect(got.time <= max(0.06, 2 / speed + 0.017)); #expect(got.total > (52 - 2 - speed * 0.009) / (77 * 0.85))
        }
    }
    @Test func aFlickThatIsOverAtOnceStillCounts() {
        var r = Rig(); r.hold(); r.down(121, 20); for i in 1...3 { r.now += 0.008; r.frame([(1, 121, 20 + Double(i) * 4)]) }
        #expect(r.effects.isEmpty); r.now += 0.008; r.frame([]); #expect(r.slideTotal > 0.1); #expect(r.events.last(where: { if case .slideEnded = $0 { true } else { false } }) != nil)
    }
    @Test func aSecondFingerThatLandsALittleLaterIsInTime() {
        for speed in [30.0, 120, 250] { for late in [1, 2, 3, 5] {
            var r = Rig(), y = 20.0; r.hold(); r.frame([(1, 121, y)], phase: .began)
            for i in 1...20 {
                r.now += 0.008; y += speed * 0.008; r.send(.key(down: true))
                r.raw([r.touch(1, 121, min(y, 70))] + (i < late ? [] : [r.touch(2, 100, min(y, 70), i == late ? .began : .touching)]))
            }
            r.now += 0.008; r.frame([]); #expect(r.effects.isEmpty, "\(speed) mm/s, \(late) frames later")
        } }
    }
    @Test func aFingerThatFollowsLaterStillMakesTwo() {
        // The other one was down before, long ago, or was given up after a long press. It starts up to 3 mm behind.
        for kind in ["before", "pressed"] { for behind in [0.0, 1, 2, 2.9] {
            var r = Rig()
            if kind == "before" { r.frame([(1, 100, 73)], phase: .began); r.now += 0.02; r.hold() } else { r.hold(); r.down(100, 73); r.wait(1.2, touches: [(1, 100, 73)]) }
            r.now += 0.01; r.raw([r.touch(1, 100, 73), r.touch(2, 121, 50, .began)]); r.events = []
            for i in 1...20 { r.now += 0.01; r.send(.key(down: true)); r.raw([r.touch(1, 100, 73 - max(0, Double(i) - behind)), r.touch(2, 121, 50 - Double(i))]) }
            r.up(); #expect(r.effects.isEmpty, "\(kind), \(behind) mm behind")
        } }
    }
    @Test func aSlowPairIsNoticedBeforeTheSlideBegins() {
        // The other finger starts almost 3 mm behind, and both are so slow that the wait after the landing is long over.
        var r = Rig(); r.frame([(1, 100, 40)], phase: .began); r.now += 0.02; r.hold()
        r.now += 0.01; r.raw([r.touch(1, 100, 40), r.touch(2, 121, 20, .began)])
        for i in 1...40 { r.now += 0.01; r.send(.key(down: true)); let y = Double(i) / 4; r.raw([r.touch(1, 100, 40 + max(0, y - 2.7)), r.touch(2, 121, 20 + y)]) }
        #expect(r.effects.isEmpty); #expect(r.events.contains(.twoFingers))
    }
    @Test func theFrameWithTheSecondFingerHasTheFirstWord() {
        var r = Rig(); r.hold(); r.frame([(1, 121, 20)], phase: .began); r.now += 0.035; r.frame([(1, 121, 23)]); r.now += 0.01; r.frame([(1, 121, 26)])
        r.now += 0.01; r.raw([r.touch(1, 121, 27), r.touch(2, 100, 27, .began)]); #expect(r.effects.isEmpty)
        // Without a second one the wait ends by itself, also when the finger sends nothing new.
        var q = Rig(); q.hold(); q.frame([(1, 121, 20)], phase: .began); q.now += 0.045; q.frame([(1, 121, 23)]); q.now += 0.001; q.frame([(1, 121, 26)])
        #expect(q.effects.isEmpty); q.now += 0.01; q.send(.key(down: true)); #expect(q.slideTotal > 0.04)
    }
    @Test func aThumbThatRestsMayShakeALittle() {
        var r = Rig(); r.frame([(1, 60, 5)], phase: .began); r.now += 0.02; r.hold()
        r.now += 0.01; r.raw([r.touch(1, 60, 5), r.touch(2, 121, 10, .began)])
        for i in 1...50 { r.now += 0.01; r.send(.key(down: true)); r.raw([r.touch(1, 60 + 0.1 * Double(i), 5 + (i % 2 == 0 ? 0.3 : 0)), r.touch(2, 121, 10 + Double(i))]) }
        #expect(r.slideTotal > 0.6); #expect(!r.events.contains(.twoFingers))
    }

    // MARK: The click of a cancelled tap

    @Test(arguments: [ReleaseReason.keyUp, .otherKey, .otherApp, .settingsChanged, .lock, .userSwitch, .sleep]) func aCancelledTapNeverClicksBelow(_ reason: ReleaseReason) {
        let nobody = [.lock, .userSwitch, .sleep].contains(reason)
        // The lift comes before or after the end of the hold.
        for liftsFirst in [true, false] {
            let c = Clock(), h = FilterTests(), s = PadSession(config: .init(), clock: { c.now }) { _ in }, f = FilterTests.Filter(gate: s.gate)
            s.handle(.key(down: true)); h.frame(s, 10, 74, .began); c.now += 0.08
            if liftsFirst { h.frame(s, 10, 74, .ended); c.now += 0.02 }
            s.handle(.interrupt(reason)); #expect(s.gate.awaitsClick(at: c.now) != nobody)
            if !liftsFirst { c.now += 0.02; h.frame(s, 10, 74, .ended) }
            c.now += 0.1; s.handle(.key(down: false))
            #expect(f.keeps(.down(.left), at: c.now) != nobody); #expect(f.keeps(.up(.left), at: c.now) != nobody)
            // Only this one.
            #expect(!f.keeps(.down(.left), at: c.now)); _ = f.keeps(.up(.left), at: c.now)
        }
    }
    @Test func aRealPressAfterTheKeyIsUpCostsNoLaterClick() {
        let c = Clock(), h = FilterTests(), s = PadSession(config: .init(), clock: { c.now }) { _ in }, f = FilterTests.Filter(gate: s.gate)
        s.handle(.key(down: true)); h.frame(s, 10, 74, .began); c.now += 0.05; s.handle(.key(down: false))
        // The finger is still down and presses the trackpad. That click is the person's own, and so is the next one.
        c.now += 0.05; #expect(!f.keeps(.down(.left), at: c.now)); c.now += 0.05; #expect(!f.keeps(.up(.left), at: c.now)); h.frame(s, 0, 0, .ended)
        c.now += 0.1; #expect(!f.keeps(.down(.left), at: c.now)); #expect(!f.keeps(.up(.left), at: c.now))
    }
    @Test func whatIsNoTapOwesNoClick() {
        let c = Clock(), h = FilterTests(), s = PadSession(config: .init(), clock: { c.now }) { _ in }
        // In the middle, far away, or for a long time.
        for (from, to, time) in [((60.0, 40.0), (60.0, 40.0), 0.08), ((121, 20), (121, 40), 0.2), ((10, 74), (10, 74), 0.7)] {
            s.handle(.key(down: true)); h.frame(s, from.0, from.1, .began)
            for i in 1...10 { c.now += time / 10; s.handle(.key(down: true)); h.frame(s, from.0 + (to.0 - from.0) * Double(i) / 10, from.1 + (to.1 - from.1) * Double(i) / 10, .touching) }
            s.handle(.key(down: false)); h.frame(s, 0, 0, .ended); #expect(!s.gate.awaitsClick(at: c.now), "\(from)"); c.now += 1
        }
    }

    @Test func aTrackpadWithoutANameDoesNothing() {
        var r = Rig(); r.device = 0; r.hold(); r.down(10, 74); r.now += 0.03; r.frame([]); #expect(r.effects.isEmpty); #expect(r.machine.capture == .none)
    }

    // MARK: The guided check

    @Test func theCheckIsSealed() {
        for seals in [true, false] {
            var config = PadMachine.Config(); config.isSealed = seals
            let c = Clock(), h = FilterTests(), s = PadSession(config: config, clock: { c.now }) { _ in }, f = FilterTests.Filter(gate: s.gate)
            func kept() -> [Bool] { [EventFilter.Kind.move, .scroll, .down(.right), .up(.right)].map { f.keeps($0, at: c.now) } }
            let all = Array(repeating: true, count: 4), nothing = Array(repeating: false, count: 4)
            #expect(kept() == nothing); s.handle(.key(down: true)); #expect(kept() == (seals ? all : nothing))
            // On a button the pad always keeps clicks, but scrolling only in the check.
            h.frame(s, 10, 74, .began); #expect(f.keeps(.scroll, at: c.now) == seals); #expect(f.keeps(.move, at: c.now))
            // Two fingers go to the Mac, in the check they do not. That is also true for a tap with two that lifts after the key.
            s.handle(.frame(TouchFrame(device: 1, surface: pad, touches: [Touch(id: 1, phase: .touching, position: Point(10 / 125, 74 / 77), majorAxis: 9), Touch(id: 2, phase: .began, position: Point(40 / 125, 74 / 77), majorAxis: 9)])))
            #expect(kept() == (seals ? all : nothing)); #expect(s.gate.awaitsClick(at: c.now) == seals)
            s.handle(.key(down: false)); c.now += 0.1; s.handle(.key(down: false)); #expect(kept() == (seals ? all : nothing))
            h.frame(s, 0, 0, .ended); #expect(s.gate.awaitsClick(at: c.now) == seals)
            c.now += CaptureGate.clickEcho; s.handle(.key(down: false)); #expect(kept() == nothing); c.now += 0.1; #expect(!s.gate.awaitsClick(at: c.now))
            // A finger in the middle owes its click only in the check.
            s.handle(.key(down: true)); h.frame(s, 60, 40, .began); c.now += 0.05; h.frame(s, 60, 40, .ended); #expect(s.gate.awaitsClick(at: c.now) == seals)
            // Nobody is there any more: nothing is kept, not even for a moment.
            s.handle(.interrupt(.lock)); #expect(kept() == nothing); #expect(!s.gate.awaitsClick(at: c.now))
        }
    }

    // MARK: Files

    @Test func newNamesNeverMeetOldOnes() throws {
        // The file brings its own Tick and a Tick 2, and the book has a Tick already.
        let file = card([Self.tick, Self.left], [.sleepDisplay, .mute])
        var book = PadBook.starter
        let offer = book.fitted(try PadCard.read(JSONEncoder().encode(file)))
        #expect(offer.effects(mirrored: false).map(\.place) == ["Shape Tick 3", "Shape Tick 2"]); #expect(offer.pad.name == "Everyday 2")
        let before = book; book.install(offer)
        #expect(book.problems.isEmpty); #expect(book.pads.last == offer.pad); #expect(Array(book.shapes.prefix(before.shapes.count)) == before.shapes)
        for (shape, action) in [(Self.tick, PadAction.sleepDisplay), (Self.left, .mute)] {
            var r = Rig(book.machineConfig(for: offer.pad)); r.hold(); r.draw(shape.samples[0])
            guard case .shape(let id)? = r.effects.first else { Issue.record("\(shape.id) did nothing"); continue }
            #expect(offer.pad.shapes.first { $0.shape == id }?.action == action)
        }
    }
    @Test func theSameShapeIsNotAddedTwice() throws {
        var book = PadBook.starter; let count = book.shapes.count
        book.add(try PadCard.read(book.share(book.pads[0].id))); #expect(book.shapes.count == count); #expect(book.problems.isEmpty)
    }
    @Test(arguments: ["Neither", " neither", "NEITHER ", "Ｎeither"]) func theAnswerOfTheAppIsNoName(_ name: String) {
        #expect(throws: PadFileProblem.self) { try PadCard.read(JSONEncoder().encode(card([ShapeTemplate(id: name, samples: Self.tick.samples)], [.mute]))) }
        #expect(!ShapeTemplate.isFree(name, in: []))
        #expect(!ShapeTemplate.isFree("TICK", in: PadBook.starter.shapes)); #expect(ShapeTemplate.isFree("Stairs", in: PadBook.starter.shapes))
    }
    @Test func namesThatReadTheSameAreRefused() throws {
        var other = Self.left; other.id = "tick "
        #expect(throws: PadFileProblem.self) { try PadCard.read(JSONEncoder().encode(card([Self.tick, other], [.mute, .mute]))) }
    }
    @Test func theSameDrawingBackwardsIsStillOneShape() {
        #expect(PadBook.starter.shapes.allSatisfy { $0.looksLikeOneShape })
        #expect(!ShapeTemplate(id: "x", samples: [Self.tick.samples[0], Self.left.samples[0]]).looksLikeOneShape)
        #expect(ShapeTemplate(id: "x", samples: [Self.tick.samples[0], Self.tick.samples[0].reversed()]).looksLikeOneShape)
    }
    @Test func nothingIsWrittenThatCouldNotBeRead() throws {
        var book = PadBook.starter
        let long = (0..<1600).map { Point(Double($0 % 99) + 0.123456789, 40.123456789) }
        for i in 0..<30 { book.shapes.append(ShapeTemplate(id: "Long \(i)", samples: Array(repeating: long, count: 10))) }
        #expect(book.problems.isEmpty)
        #expect(throws: PadFileProblem.self) { try book.data() }
        book.pads[0].shapes = book.shapes.map { ShapeBinding(shape: $0.id, action: .mute) }.suffix(30)
        #expect(throws: PadFileProblem.self) { try book.share(book.pads[0].id) }
    }
}
