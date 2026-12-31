import Testing
@testable import PadEngine

@Suite struct Review4FilterTests {
    final class Clock { var now = 50.0 }

    func session(_ clock: Clock) -> PadSession { PadSession(config: .init(), clock: { clock.now }) { _ in } }
    func frame(_ s: PadSession, _ x: Double, _ y: Double, _ phase: Touch.Phase) {
        s.handle(.frame(TouchFrame(device: 1, surface: pad, touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, y / 77), majorAxis: 9)])))
    }

    @Test func aPressOutsideATapDoesNotPassTheEchoOfTheNextTap() {
        let c = Clock(), s = session(c)
        var filter = EventFilter(gate: s.gate)
        s.handle(.key(down: true))
        c.now += 0.01; frame(s, 10, 74, .began)
        // Keep the finger on the button for longer than a tap. The press in the middle is not the click of a tap.
        for _ in 0..<11 { c.now += 0.05; s.handle(.key(down: true)); frame(s, 10, 74, .touching) }
        let keptDown = filter.keeps(.down(.left), at: c.now)
        #expect(keptDown)
        c.now += 0.01; let keptUp = filter.keeps(.up(.left), at: c.now)
        #expect(keptUp)
        c.now += 0.01; frame(s, 10, 74, .ended)
        #expect(!s.gate.awaitsClick(at: c.now))

        // A light tap straight after it does make a click of its own. That click still belongs to the pad.
        c.now += 0.05; frame(s, 10, 74, .began)
        c.now += 0.08; frame(s, 10, 74, .ended)
        #expect(s.gate.awaitsClick(at: c.now))
        c.now += 0.04
        let keptEchoDown = filter.keeps(.down(.left), at: c.now)
        #expect(keptEchoDown)
        c.now += 0.01
        let keptEchoUp = filter.keeps(.up(.left), at: c.now)
        #expect(keptEchoUp)
    }
}
