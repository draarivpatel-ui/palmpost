import Testing
@testable import PadEngine

@Suite struct Review8CancelledClick {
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

    @Test func aTapThatCrossesIntoTheNextButtonStillOwesItsClick() {
        let c = Clock(), s = session(c), f = Filter(gate: s.gate)
        s.handle(.key(down: true))
        c.now += 0.01; frame(s, 24, 74, .began)
        // Two millimetres sideways cross a column of the top row. That cancels the button, but the finger is still a tap of ours.
        c.now += 0.02; frame(s, 26, 74, .touching)
        c.now += 0.01; s.handle(.interrupt(.otherKey))
        c.now += 0.01; frame(s, 0, 0, .ended)
        #expect(s.gate.awaitsClick(at: c.now))
        c.now += 0.04
        #expect(f.keeps(.down(.left), at: c.now))
        c.now += 0.01
        #expect(f.keeps(.up(.left), at: c.now))
    }

    @Test func aTapThatTurnsInwardFromAnEdgeStillOwesItsClick() {
        let c = Clock(), s = session(c), f = Filter(gate: s.gate)
        s.handle(.key(down: true))
        c.now += 0.01; frame(s, 121, 40, .began)
        // Two millimetres inward give the trackpad back as a pointer, but macOS can still make a click of so short a way.
        c.now += 0.02; frame(s, 119, 40, .touching)
        c.now += 0.01; s.handle(.key(down: false))
        c.now += 0.01; frame(s, 0, 0, .ended)
        #expect(s.gate.awaitsClick(at: c.now))
        c.now += 0.04
        #expect(f.keeps(.down(.left), at: c.now))
        c.now += 0.01
        #expect(f.keeps(.up(.left), at: c.now))
    }

    @Test func aTapWithTwoFingersOwesNothing() {
        let c = Clock(), s = session(c)
        s.handle(.key(down: true)); c.now += 0.01; frame(s, 24, 74, .began); c.now += 0.02; frame(s, 26, 74, .touching); c.now += 0.01
        s.handle(.frame(TouchFrame(device: 1, surface: pad, touches: [Touch(id: 1, phase: .touching, position: Point(26 / 125, 74 / 77), majorAxis: 9), Touch(id: 2, phase: .began, position: Point(60 / 125, 74 / 77), majorAxis: 9)])))
        c.now += 0.03; frame(s, 0, 0, .ended); #expect(!s.gate.awaitsClick(at: c.now))
    }
}
