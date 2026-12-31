import Testing
@testable import PadEngine

@Suite struct FilterTests {
    final class Clock { var now = 50.0 }
    final class Filter {
        var filter: EventFilter
        init(gate: CaptureGate) { filter = EventFilter(gate: gate) }
        func keeps(_ kind: EventFilter.Kind, at time: Double) -> Bool { filter.keeps(kind, at: time) }
    }
    func session(_ clock: Clock) -> PadSession { PadSession(config: .init(), clock: { clock.now }) { _ in } }
    func frame(_ s: PadSession, _ x: Double, _ y: Double, _ phase: Touch.Phase) {
        s.handle(.frame(TouchFrame(device: 1, surface: pad, touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, y / 77), majorAxis: 9)])))
    }

    @Test func aTapOnAButtonDoesNotAlsoClick() {
        // macOS sends the click of a tap after the finger lifted, often after the key is up too.
        for letGo in [false, true] {
            let c = Clock(), s = session(c); let f = Filter(gate: s.gate)
            s.handle(.key(down: true)); c.now += 0.01; frame(s, 10, 74, .began); c.now += 0.08; frame(s, 10, 74, .ended)
            if letGo { c.now += 0.02; s.handle(.key(down: false)) }
            c.now += 0.1
            #expect(f.keeps(.down(.left), at: c.now)); c.now += 0.01
            #expect(!f.keeps(.move, at: c.now))
            #expect(f.keeps(.up(.left), at: c.now))
            // Only that one click. The next one is the person's own.
            #expect(!f.keeps(.down(.left), at: c.now)); #expect(!f.keeps(.up(.left), at: c.now))
        }
    }
    @Test func theWaitForThatClickIsShort() {
        let c = Clock(), s = session(c); let f = Filter(gate: s.gate)
        s.handle(.key(down: true)); c.now += 0.01; frame(s, 10, 74, .began); c.now += 0.08; frame(s, 10, 74, .ended); s.handle(.key(down: false))
        c.now += CaptureGate.clickEcho + 0.01
        #expect(!f.keeps(.down(.left), at: c.now))
    }
    @Test func aTapInTheMiddleClicks() {
        let c = Clock(), s = session(c); let f = Filter(gate: s.gate)
        s.handle(.key(down: true)); c.now += 0.01; frame(s, 60, 40, .began)
        #expect(f.keeps(.move, at: c.now)); #expect(!f.keeps(.down(.left), at: c.now)); #expect(!f.keeps(.up(.left), at: c.now))
        c.now += 0.08; frame(s, 60, 40, .ended); c.now += 0.05
        #expect(!f.keeps(.down(.left), at: c.now))
    }
    @Test func aLongSlideLeavesNoClickBehind() {
        let c = Clock(), s = session(c); let f = Filter(gate: s.gate)
        s.handle(.key(down: true)); c.now += 0.01; frame(s, 121, 20, .began)
        for i in 1...30 { c.now += 0.02; s.handle(.key(down: true)); frame(s, 121, 20 + Double(i), .touching) }
        c.now += 0.01; frame(s, 0, 0, .ended); c.now += 0.02
        #expect(!f.keeps(.down(.left), at: c.now))
    }
    @Test func aButtonThatWentDownForTheMacAlwaysComesUp() {
        // The worst thing a filter can do is to swallow the "up" of a "down" that an app has seen.
        let g = CaptureGate(); let f = Filter(gate: g)
        #expect(!f.keeps(.down(.left), at: 1))
        g.set(.everything, until: 3.5)
        #expect(!f.keeps(.drag(.left), at: 2.8)); #expect(!f.keeps(.up(.left), at: 2.9))
        #expect(f.keeps(.down(.left), at: 3)); g.close(); #expect(f.keeps(.up(.left), at: 3.1))
    }
    /// Found by the second review: with one count for both buttons, the "up" of the wrong one was swallowed.
    @Test func eachButtonIsFollowedOnItsOwn() {
        for (kept, passed) in [(EventFilter.Button.left, EventFilter.Button.right), (.right, .left)] {
            let g = CaptureGate(); let f = Filter(gate: g)
            g.set(.everything, until: 1.25)
            #expect(f.keeps(.down(kept), at: 1)); g.close()
            #expect(!f.keeps(.down(passed), at: 3.5))
            #expect(f.keeps(.up(kept), at: 3.6))
            #expect(!f.keeps(.up(passed), at: 3.7))
        }
    }
    @Test func aDragSharesTheFateOfItsClick() {
        let g = CaptureGate(); let f = Filter(gate: g)
        g.set(.everything, until: 2.5)
        #expect(f.keeps(.down(.left), at: 2)); #expect(f.keeps(.drag(.left), at: 2.2)); g.close()
        #expect(f.keeps(.drag(.left), at: 2.4)); #expect(f.keeps(.up(.left), at: 2.5)); #expect(!f.keeps(.drag(.left), at: 2.6))
    }
    @Test func aPressedButtonDoesNotCostTheNextClick() {
        // Somebody presses the trackpad until it clicks instead of tapping. macOS then sends no click after the lift.
        let c = Clock(), s = session(c); let f = Filter(gate: s.gate)
        s.handle(.key(down: true)); c.now += 0.01; frame(s, 10, 74, .began); c.now += 0.05
        #expect(f.keeps(.down(.left), at: c.now)); c.now += 0.05; #expect(f.keeps(.up(.left), at: c.now))
        frame(s, 10, 74, .ended); s.handle(.key(down: false)); c.now += 0.2
        #expect(!f.keeps(.down(.left), at: c.now)); #expect(!f.keeps(.up(.left), at: c.now))
    }
    @Test func twoQuickTapsLeaveNoClick() {
        // The click of the first tap arrives while the finger is down for the second one.
        let c = Clock(), s = session(c); let f = Filter(gate: s.gate)
        s.handle(.key(down: true)); c.now += 0.01; frame(s, 10, 74, .began); c.now += 0.06; frame(s, 10, 74, .ended)
        c.now += 0.08; frame(s, 10, 74, .began); c.now += 0.02
        #expect(f.keeps(.down(.left), at: c.now)); #expect(f.keeps(.up(.left), at: c.now)); c.now += 0.04
        frame(s, 10, 74, .ended); c.now += 0.1
        #expect(f.keeps(.down(.left), at: c.now)); #expect(f.keeps(.up(.left), at: c.now))
        c.now += 0.05; #expect(!f.keeps(.down(.left), at: c.now))
    }
    @Test func aLostUpDoesNotSwallowTheNextClick() {
        // The Mac still thinks the button is down. It has to see whatever comes next.
        let g = CaptureGate(); let f = Filter(gate: g)
        #expect(!f.keeps(.down(.left), at: 1))
        g.set(.everything, until: 2.5)
        #expect(!f.keeps(.down(.left), at: 2)); #expect(!f.keeps(.up(.left), at: 2.1))
    }
    @Test func theClickOfATapIsNeverARightClick() {
        let c = Clock(), s = session(c); let f = Filter(gate: s.gate)
        s.handle(.key(down: true)); c.now += 0.01; frame(s, 10, 74, .began); c.now += 0.08; frame(s, 10, 74, .ended); c.now += 0.05
        #expect(!f.keeps(.down(.right), at: c.now)); #expect(f.keeps(.down(.left), at: c.now))
    }
    @Test func whateverHappensUpsFollowTheirDowns() {
        var r = SeededRandom(state: 7)
        for _ in 0..<300 {
            let g = CaptureGate(); let f = Filter(gate: g); var now = 10.0, seen: [EventFilter.Button: Bool] = [:]
            for _ in 0..<60 {
                now += Double.random(in: 0.01...0.4, using: &r)
                switch Int.random(in: 0..<6, using: &r) {
                case 0: g.set(([.none, .movement, .everything] as [CaptureMode]).randomElement(using: &r)!, until: now + 0.25)
                case 1: g.close()
                case 2: g.expectClick(from: now, landed: now - 0.1)
                default:
                    let b: EventFilter.Button = Bool.random(using: &r) ? .left : .right
                    if let passed = seen.removeValue(forKey: b) { #expect(f.keeps(.up(b), at: now) == !passed) }
                    else { seen[b] = !f.keeps(.down(b), at: now) }
                }
            }
        }
    }
    @Test func scrollingIsNeverKept() {
        let g = CaptureGate(); let f = Filter(gate: g); g.set(.everything, until: 1.5)
        #expect(!f.keeps(.scroll, at: 1))
    }
    @Test func interruptionsForgetTheClick() {
        let c = Clock(), s = session(c); let f = Filter(gate: s.gate)
        s.handle(.key(down: true)); c.now += 0.01; frame(s, 10, 74, .began); c.now += 0.08; frame(s, 10, 74, .ended); s.handle(.interrupt(.lock))
        #expect(!f.keeps(.down(.left), at: c.now))
    }
}
