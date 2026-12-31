import Testing
@testable import PadEngine

@Suite struct Review8Seal {
    final class Clock { var now = 50.0 }

    @Test func theSealLasts35HundredthsAfterTheHoldItselfEnds() {
        var config = PadMachine.Config(); config.isSealed = true
        let c = Clock(), s = PadSession(config: config, clock: { c.now }) { _ in }
        s.handle(.key(down: true))
        // No touch arrives. The next look at the key is the one that sees it up, as can happen between two polls.
        c.now += 0.02; s.handle(.key(down: false))
        #expect(s.gate.mode(at: c.now + 0.34) == .sealed)
        #expect(s.gate.mode(at: c.now + 0.36) == .none)
    }

    @Test func leavingTheCheckKeepsItsSealAndEnteringMakesNone() {
        for sealed in [true, false] {
            var old = PadMachine.Config(), new = old; old.isSealed = sealed; new.isSealed = !sealed
            let c = Clock(), s = PadSession(config: old, clock: { c.now }) { _ in }
            s.handle(.key(down: true)); c.now += 0.1; s.reconfigure(new)
            #expect((s.gate.mode(at: c.now + 0.34) == .sealed) == sealed); #expect(s.gate.mode(at: c.now + 0.36) == .none)
        }
    }

    @Test func everyButtonOfAMouseIsKeptInTheCheckAndFollowedOnItsOwn() {
        var config = PadMachine.Config(); config.isSealed = true
        let c = Clock(), s = PadSession(config: config, clock: { c.now }) { _ in }, f = FilterTests.Filter(gate: s.gate)
        #expect(!f.keeps(.down(.other(2)), at: c.now)); s.handle(.key(down: true))
        #expect(f.keeps(.down(.other(3)), at: c.now)); #expect(!f.keeps(.drag(.other(2)), at: c.now)); #expect(!f.keeps(.up(.other(2)), at: c.now))
        s.handle(.interrupt(.lock)); #expect(f.keeps(.up(.other(3)), at: c.now)); #expect(!f.keeps(.down(.other(3)), at: c.now))
    }
}
