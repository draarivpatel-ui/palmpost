import Testing
@testable import PadEngine

@Suite struct LeaseTests {
    @Test func beginsAndEndsWithTheKey() {
        var l = HoldLease()
        #expect(l.key(down: true, at: 1) == .began)
        #expect(l.key(down: true, at: 1.1) == nil)
        #expect(l.isHeld)
        #expect(l.key(down: false, at: 1.2) == .ended(.keyUp))
        #expect(!l.isHeld)
    }
    @Test func lostKeyUpEndsByItself() {
        var l = HoldLease()
        _ = l.key(down: true, at: 1)
        #expect(l.check(at: 1.4) == nil)
        #expect(l.check(at: 1.6) == .ended(.keySilent))
    }
    @Test func lateEvidenceCannotReviveAnExpiredHold() {
        var l = HoldLease()
        _ = l.key(down: true, at: 1)
        #expect(l.key(down: true, at: 3) == .ended(.keySilent))
        #expect(l.key(down: true, at: 3.1) == nil)
        #expect(!l.isHeld)
        _ = l.key(down: false, at: 3.2)
        #expect(l.key(down: true, at: 3.3) == .began)
    }
    @Test func stuckKeyWithoutTouchesEnds() {
        var l = HoldLease(); var t = 1.0; var end: HoldLease.Change?
        _ = l.key(down: true, at: t)
        while end == nil, t < 100 { t += 0.05; end = l.key(down: true, at: t) }
        #expect(end == .ended(.inactive))
        #expect(t < 1 + l.limits.inactivity + 0.2)
    }
    @Test func stuckKeyWithARestlessPalmEndsToo() {
        var l = HoldLease(); var t = 1.0; var end: HoldLease.Change?
        _ = l.key(down: true, at: t)
        while end == nil, t < 1000 { t += 0.05; l.activity(at: t); end = l.key(down: true, at: t) }
        #expect(end == .ended(.tooLong))
        #expect(t < 1 + l.limits.longest + 0.2)
    }
    @Test(arguments: ReleaseReason.allCases.filter { $0 != .keyUp })
    func forcedReleaseNeedsTheKeyToComeUp(_ reason: ReleaseReason) {
        var l = HoldLease()
        _ = l.key(down: true, at: 1)
        #expect(l.force(reason, at: 1.1) == .ended(reason))
        #expect(l.key(down: true, at: 1.2) == nil)
        #expect(!l.isHeld)
        #expect(l.key(down: false, at: 1.3) == nil)
        #expect(l.key(down: true, at: 1.4) == .began)
    }
    @Test func sleepWhileIdleStillAsksForAKeyUpFirst() {
        var l = HoldLease()
        #expect(l.force(.sleep, at: 1) == nil)
        #expect(l.key(down: true, at: 2) == nil)
        #expect(!l.isHeld)
    }
    @Test func aClockThatRunsBackwardsEndsTheHold() {
        var l = HoldLease()
        _ = l.key(down: true, at: 100)
        #expect(l.key(down: true, at: 99.9) == nil)
        #expect(l.key(down: true, at: 40) == .ended(.clockFault))
    }
    @Test func notANumberEndsTheHold() {
        var l = HoldLease()
        _ = l.key(down: true, at: 100)
        #expect(l.check(at: .nan) == .ended(.clockFault))
    }
}

@Suite struct GateTests {
    @Test func opensOnlyUntilItsDeadline() {
        let g = CaptureGate()
        #expect(g.mode(at: 1) == .none)
        g.set(.everything, until: 2)
        #expect(g.mode(at: 1.9) == .everything)
        #expect(g.mode(at: 2) == .none)
        #expect(g.mode(at: 50) == .none)
    }
    @Test func brokenDeadlinesNeverOpenIt() {
        let g = CaptureGate()
        g.set(.everything, until: .infinity); #expect(g.mode(at: 1) == .none)
        g.set(.everything, until: .nan); #expect(g.mode(at: 1) == .none)
    }
    @Test func aFrozenSessionLosesThePadByItself() {
        // The session is fed until a touch owns the pad, then nothing calls it any more.
        var clock = 10.0
        let s = PadSession(config: .init(), clock: { clock }) { _ in }
        s.handle(.key(down: true))
        clock += 0.01
        s.handle(.frame(TouchFrame(device: 1, surface: pad, touches: [Touch(id: 1, phase: .began, position: Point(0.98, 0.5), majorAxis: 9)])))
        #expect(s.gate.mode(at: clock) == .everything)
        #expect(s.gate.mode(at: clock + PadSession.captureSlice + 0.001) == .none)
    }
}
