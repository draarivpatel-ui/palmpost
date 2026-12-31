import Testing
@testable import PadEngine

@Suite struct Review8LiftFrame {
    @Test func theLastPositionInTheLiftFrameCounts() {
        func flick(endedCarriesLastPosition: Bool) -> Rig {
            var r = Rig(); r.hold(); r.down(121, 20)
            r.now += 0.008; r.frame([(1, 121, 24)])
            r.now += 0.008; r.frame([(1, 121, 26)])
            r.now += 0.008
            if endedCarriesLastPosition { r.raw([r.touch(1, 121, 30, .ended)]) } else { r.frame([(1, 121, 30)]); r.now += 0.008; r.frame([]) }
            return r
        }
        let separate = flick(endedCarriesLastPosition: false), inLift = flick(endedCarriesLastPosition: true)
        #expect(separate.slideTotal > 0.08)
        #expect(inLift.slideTotal == separate.slideTotal)
    }

    @Test func aLiftIsOneLastMovement() {
        // The dead zone is only left with the lift.
        var r = Rig(); r.hold(); r.down(121, 20); r.now += 0.01; r.raw([r.touch(1, 121, 24, .ended)]); #expect(r.effects.isEmpty)
        #expect(r.events.contains(.slideBegan(.right)))
        // A slide that is on its way gets its last step, but not when the trackpad was quiet in between.
        for quiet in [0.0, 0.4] {
            var q = Rig(); q.hold(); q.down(121, 20); q.move(from: (121, 20), to: (121, 40)); let before = q.slideTotal
            q.wait(quiet); q.now += 0.01; q.send(.key(down: true)); q.raw([q.touch(1, 121, 45, .ended)])
            #expect((q.slideTotal > before) == (quiet == 0))
        }
        // A place far away is a mistake. The button still counts.
        var b = Rig(); b.hold(); b.down(10, 74); b.now += 0.03; b.raw([b.touch(1, 0, 0, .ended)]); #expect(b.buttons == [0])
        // A finger that slipped off the button does not press it.
        var c = Rig(); c.hold(); c.down(10, 74); c.now += 0.03; c.raw([c.touch(1, 10, 60, .ended)]); #expect(c.effects.isEmpty)
    }
    @Test func aSecondFingerThatOnlyMovesWithItsLiftIsNoticed() {
        for turned in [false, true] {
            var r = Rig(); r.frame([(1, 100, 40)], phase: .began); r.now += 0.02; r.hold(); r.now += 0.01; r.raw([r.touch(1, 100, 40), r.touch(2, 10, 74, .began)])
            r.now += 0.03; let both = [r.touch(1, 100, 45, .ended), r.touch(2, 10, 74, .ended)]
            r.raw(turned ? both.reversed() : both); #expect(r.effects.isEmpty)
        }
    }
    @Test func theOrderOfTheFingersInAFrameDoesNotMatter() {
        for turned in [false, true] {
            var r = Rig(); r.frame([(1, 100, 40)], phase: .began); r.now += 0.02; r.hold(); r.now += 0.01; r.raw([r.touch(1, 100, 40), r.touch(2, 10, 74, .began)])
            r.now += 0.03; let three = [r.touch(1, 100, 45), r.touch(3, 60, 74, .began)]
            r.raw(turned ? three.reversed() : three); #expect(r.effects.isEmpty)
        }
    }
}
