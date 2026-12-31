import Testing
@testable import PadEngine

@Suite struct Review5FilterTests {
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

    @Test func aClickAndDragAfterAPressedTapBelongToThePerson() {
        let c = Clock(), s = session(c)
        let filter = Filter(gate: s.gate)
        s.handle(.key(down: true))
        c.now += 0.01; frame(s, 10, 74, .began)
        // A real press while this same finger is down is swallowed with the pad. macOS makes no later echo for it.
        c.now += 0.05; #expect(filter.keeps(.down(.left), at: c.now))
        c.now += 0.04; #expect(filter.keeps(.up(.left), at: c.now))
        c.now += 0.03; frame(s, 10, 74, .ended)
        c.now += 0.02; s.handle(.key(down: false))

        // The next click is the person's own, and a drag that grows out of it stays with it.
        c.now += 0.12; #expect(!filter.keeps(.down(.left), at: c.now))
        c.now += 0.02; #expect(!filter.keeps(.drag(.left), at: c.now))
        c.now += 0.08; #expect(!filter.keeps(.up(.left), at: c.now))
    }

    @Test func aClickFromBeforeTheFingerDoesNotCountAsItsPress() {
        let c = Clock(), s = session(c)
        let filter = Filter(gate: s.gate)
        // Open the gate directly, as another part of the pad can do, and swallow a click before this tap's finger lands.
        s.gate.set(.everything, until: c.now + 0.2)
        #expect(filter.keeps(.down(.left), at: c.now)); c.now += 0.01; #expect(filter.keeps(.up(.left), at: c.now))
        s.gate.close()
        s.handle(.key(down: true))
        c.now += 0.05; frame(s, 10, 74, .began)
        c.now += 0.08; frame(s, 10, 74, .ended)
        c.now += 0.02; s.handle(.key(down: false))

        // That older click was not a press of this tap, so the first click after the tap is still treated as its echo.
        c.now += 0.1; #expect(filter.keeps(.down(.left), at: c.now))
        c.now += 0.01; #expect(filter.keeps(.up(.left), at: c.now))
    }
}
