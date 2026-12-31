import Testing
@testable import PadEngine

@Suite struct ZoneTests {
    let c = PadMachine.Config()
    @Test func everyPlaceHasOneZone() {
        #expect(c.zone(at: 120, 40, on: pad) == .edge(.right))
        #expect(c.zone(at: 3, 40, on: pad) == .edge(.left))
        #expect(c.zone(at: 60, 3, on: pad) == .edge(.bottom))
        #expect(c.zone(at: 60, 40, on: pad) == .middle)
        #expect(c.zone(at: 5, 75, on: pad) == .button(0))
        #expect(c.zone(at: 124, 75, on: pad) == .button(c.buttonCount - 1))
    }
    @Test func cornersFollowAFixedOrder() {
        #expect(c.zone(at: 124, 76, on: pad) == .button(c.buttonCount - 1))
        #expect(c.zone(at: 124, 1, on: pad) == .edge(.right))
        #expect(c.zone(at: 1, 1, on: pad) == .edge(.left))
    }
    @Test func unusedEdgesBelongToTheMiddle() {
        var c = PadMachine.Config(); c.edges = [.right]; c.buttonCount = 0
        #expect(c.zone(at: 3, 40, on: pad) == .middle)
        #expect(c.zone(at: 60, 75, on: pad) == .middle)
    }
    @Test func edgesStayAFingerWideOnABigTrackpad() {
        let big = SurfaceSize(width: 160, height: 115)
        #expect(c.zone(at: 160 - c.sideWidth + 1, 50, on: big) == .edge(.right))
        #expect(c.zone(at: 160 - c.sideWidth - 1, 50, on: big) == .middle)
    }
}

@Suite struct SlideTests {
    @Test func slidingUpTheRightEdge() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 50)); r.up()
        #expect(r.events.contains(.slideBegan(.right)))
        #expect(r.events.contains(.slideEnded(.right)))
        #expect(r.slideTotal > 0.3 && r.slideTotal < 0.5)
    }
    @Test func downIsNegativeAndBottomGoesSideways() {
        var r = Rig(); r.hold()
        r.down(3, 60); r.move(from: (3, 60), to: (3, 30)); r.up()
        #expect(r.slideTotal < -0.3)
        r.events = []
        r.down(40, 3); r.move(from: (40, 3), to: (90, 3)); r.up()
        #expect(r.events.contains(.slideBegan(.bottom)))
        #expect(r.slideTotal > 0.3)
    }
    @Test func touchingAnEdgeNeverJumps() {
        var r = Rig(); r.hold()
        r.down(121, 70 - 10); r.wait(0.2, touches: [(1, 121, 60)]); r.up()
        #expect(r.slideTotal == 0)
        #expect(!r.events.contains(.slideBegan(.right)))
    }
    @Test func theSlideKeepsItsEdgeWhenTheFingerDrifts() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 40)); r.move(from: (121, 40), to: (90, 60)); r.up()
        #expect(r.events.filter { $0 == .slideBegan(.right) }.count == 1)
        #expect(r.slideTotal > 0.4)
    }
    @Test func movingInwardsFromTheEdgeIsPointing() {
        var r = Rig(); r.hold()
        r.down(121, 40); r.move(from: (121, 40), to: (70, 42)); 
        #expect(r.slideTotal == 0)
        #expect(r.machine.capture == .none)
    }
    @Test func keyUpInTheMiddleOfASlideStopsIt() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 40))
        r.letGo(); r.events = []
        r.now += 0.01; r.frame([(1, 121, 60)]); r.now += 0.01; r.frame([(1, 121, 70)])
        #expect(r.effects.isEmpty)
        #expect(r.machine.capture == .none)
    }
}

@Suite struct ButtonTests {
    @Test func firesOnLiftInTheSameButton() {
        var r = Rig(); r.hold()
        r.down(10, 74); #expect(r.buttons.isEmpty); r.up()
        #expect(r.buttons == [0])
    }
    @Test func slidingOffCancels() {
        var r = Rig(); r.hold()
        r.down(10, 74); r.move(from: (10, 74), to: (60, 74)); r.up()
        #expect(r.buttons.isEmpty)
    }
    @Test func aRestingFingerDoesNotFire() {
        var r = Rig(); r.hold()
        r.down(10, 74); r.wait(1.5, touches: [(1, 10, 74)]); r.up()
        #expect(r.buttons.isEmpty)
    }
    @Test func keyUpBeforeLiftFiresNothing() {
        var r = Rig(); r.hold()
        r.down(10, 74); r.letGo(); r.now += 0.01; r.frame([])
        #expect(r.buttons.isEmpty)
    }
    @Test func lostFramesFireNothing() {
        var r = Rig(); r.hold()
        r.down(10, 74); r.wait(1.0); r.up()
        #expect(r.buttons.isEmpty)
    }
    @Test func aLateLiftAfterAGapFiresNothing() {
        // No timer ran in between, the first thing to arrive is the lift.
        var r = Rig(); r.hold()
        r.down(10, 74); r.now += 0.4; r.frame([])
        #expect(r.machine.isHeld)
        #expect(r.buttons.isEmpty)
    }
}

@Suite struct OtherFingersTests {
    @Test func aTapInTheMiddleIsLeftAlone() {
        var r = Rig(); r.hold()
        r.down(60, 40); r.up()
        #expect(r.effects.isEmpty)
        #expect(r.events.contains(.tap))
        #expect(!r.events.contains(.capture(.everything)))
    }
    @Test func twoFingersBelongToTheMac() {
        var r = Rig(); r.hold()
        r.down(121, 30)
        r.now += 0.01; r.raw([r.touch(1, 121, 30), r.touch(2, 80, 30, .began)])
        #expect(r.machine.capture == .none)
        r.events = []
        for i in 1...20 { r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 121, 30 + Double(i)), (2, 80, 30 + Double(i))]) }
        #expect(r.effects.isEmpty)
        // One of the two lifts: the other still does nothing until it lifts as well.
        for i in 1...20 { r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 121, 50 + Double(i))]) }
        #expect(r.effects.isEmpty)
        r.up()
        r.down(3, 121, 20); r.move(3, from: (121, 20), to: (121, 40)); r.up()
        #expect(r.slideTotal > 0.2)
    }
    @Test func aThumbRestingOnTheBottomEdgeDoesNotCount() {
        var r = Rig(); r.hold()
        r.down(1, 60, 3); r.wait(0.6, touches: [(1, 60, 3)])
        r.now += 0.01; r.send(.key(down: true)); r.raw([r.touch(1, 60, 3), r.touch(2, 121, 20, .began)])
        for i in 1...20 { r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 60, 3), (2, 121, 20 + Double(i))]) }
        #expect(r.events.contains(.slideBegan(.right)))
        #expect(!r.events.contains(.slideBegan(.bottom)))
    }
    @Test func aRestingThumbThatStartsToMoveMakesItTwoFingers() {
        var r = Rig(); r.hold()
        r.down(1, 60, 3); r.wait(0.6, touches: [(1, 60, 3)])
        r.now += 0.01; r.send(.key(down: true)); r.raw([r.touch(1, 60, 3), r.touch(2, 121, 20, .began)])
        for i in 1...20 { r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 60, 3 + Double(i)), (2, 121, 20 + Double(i))]) }
        #expect(r.machine.capture == .none)
        #expect(r.events.contains(.twoFingers))
    }
    @Test func aRestingFingerMayStillSlideAlone() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.wait(0.8, touches: [(1, 121, 20)])
        #expect(r.machine.capture == .none)
        r.move(from: (121, 20), to: (121, 45)); r.up()
        #expect(r.slideTotal > 0.2)
    }
    @Test func aPalmIsIgnored() {
        var r = Rig(); r.hold()
        r.down(121, 20, axis: 40)
        for i in 1...20 { r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 121, 20 + Double(i))], axis: 40) }
        #expect(r.effects.isEmpty)
        #expect(r.machine.capture == .none)
    }
    @Test func aFingerThatBecomesAPalmStops() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 30)); r.events = []
        for i in 1...10 { r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 121, 30 + Double(i))], axis: 40) }
        #expect(r.slideTotal == 0)
        #expect(r.machine.capture == .none)
    }
    @Test func touchesFromBeforeTheKeyAreIgnored() {
        var r = Rig()
        r.frame([(1, 121, 20)], phase: .began)
        r.now += 0.01; r.hold(); r.move(from: (121, 20), to: (121, 50)); r.up()
        #expect(r.effects.isEmpty)
        // The reader starts with the key: a touch first seen as already touching is old too.
        var q = Rig(); q.hold(); q.move(from: (121, 20), to: (121, 50)); q.up()
        #expect(q.effects.isEmpty)
    }
    @Test func aReusedNumberIsANewFinger() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 30))
        // The lift was lost. The same number begins again somewhere else.
        r.events = []; r.down(10, 74); 
        #expect(r.slideTotal == 0)
        r.up(); #expect(r.buttons == [0])
    }
    @Test func aJumpIsNotASlide() {
        var r = Rig(); r.hold()
        r.down(121, 10); r.move(from: (121, 10), to: (121, 16)); r.events = []
        r.now += 0.01; r.frame([(1, 121, 70)])
        #expect(r.slideTotal == 0)
        #expect(r.machine.capture == .none)
    }
    @Test func framesThatOvertookEachOtherAreDropped() {
        var r = Rig(); r.hold(); var n: UInt64 = 10
        func f(_ t: [Touch], _ number: UInt64) -> PadInput { .frame(TouchFrame(device: 1, surface: pad, touches: t, number: number)) }
        let began = r.touch(1, 10, 74, .began)
        r.send(f([began], n)); n += 1; r.now += 0.02; r.send(f([], n))
        #expect(r.buttons == [0])
        r.now += 0.01; r.send(f([began], n - 1)); r.now += 0.01; r.send(f([], n))
        #expect(r.buttons == [0])
        n += 1; r.now += 0.01; r.send(f([began], n)); n += 1; r.now += 0.01; r.send(f([], n))
        #expect(r.buttons == [0, 0])
    }
    @Test func aSecondTrackpadDoesNotInterfere() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.device = 2; r.now += 0.01; r.frame([(1, 60, 40)], phase: .began); r.device = 1
        r.move(from: (121, 20), to: (121, 40))
        #expect(r.slideTotal > 0.2)
        r.up(); r.device = 2; r.up(); r.events = []
        r.surface = SurfaceSize(width: 160, height: 115)
        r.down(156, 30); r.move(from: (156, 30), to: (156, 60)); r.up()
        #expect(r.slideTotal > 0.2)
    }
    @Test func pressingTheTrackpadInTheMiddleIsADrag() {
        var r = Rig(); r.hold()
        r.down(60, 40); r.send(.mouseButton(down: true))
        #expect(r.machine.capture == .none)
        r.move(from: (60, 40), to: (90, 60)); r.up()
        #expect(r.effects.isEmpty)
    }
}

@Suite struct ReleaseTests {
    static let interruptions: [ReleaseReason] = [.otherKey, .sleep, .lock, .userSwitch, .deviceLost, .tapDisabled, .paused, .quit]
    @Test(arguments: interruptions) func everythingStopsAtOnce(_ reason: ReleaseReason) {
        var r = Rig(); r.hold()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 30))
        #expect(r.machine.capture == .everything)
        r.events = []; r.send(.interrupt(reason))
        #expect(r.machine.capture == .none)
        #expect(r.events.contains(.hidden(reason)))
        r.events = []
        r.move(from: (121, 30), to: (121, 60)); r.up()
        #expect(r.events.isEmpty)
    }
    @Test func newSettingsEndAHoldButDoNotBlockTheNextOne() {
        var m = PadMachine(); _ = m.reconfigure(.init(), at: 1)
        #expect(m.handle(.key(down: true), at: 1.1).contains(.shown))
        #expect(m.reconfigure(.init(), at: 1.2).contains(.hidden(.settingsChanged)))
        #expect(m.handle(.key(down: true), at: 1.3).isEmpty)
    }
    @Test func framesThatStopGiveThePadBack() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 30))
        r.wait(0.6)
        #expect(r.machine.capture == .none)
        #expect(r.machine.isHeld)
    }
    @Test func brokenFramesGiveThePadBack() {
        let bad: [[Touch]] = [
            [Touch(id: 1, phase: .touching, position: Point(.nan, 0.5), majorAxis: 9)],
            [Touch(id: 1, phase: .touching, position: Point(3, 0.5), majorAxis: 9)],
            [Touch(id: 1, phase: .touching, position: Point(0.5, 0.5), majorAxis: .infinity)],
            [Touch(id: 1, phase: .touching, position: Point(0.5, 0.5), majorAxis: 9), Touch(id: 1, phase: .touching, position: Point(0.6, 0.5), majorAxis: 9)],
            (0..<40).map { Touch(id: $0, phase: .touching, position: Point(0.5, 0.5), majorAxis: 9) },
        ]
        for touches in bad {
            var r = Rig(); r.hold(); r.down(121, 20); r.move(from: (121, 20), to: (121, 30))
            r.raw(touches)
            #expect(r.machine.capture == .none)
            #expect(!r.machine.isHeld)
        }
    }
    /// Whatever is lost, repeated or shuffled, the pad comes back and nothing happens without the key.
    @Test(arguments: 0..<8) func randomTroubleNeverKeepsThePad(_ block: UInt64) {
        for seed in 0..<250 {
            var g = SeededRandom(state: block &* 7919 &+ UInt64(seed))
            var r = Rig(); var keyReally = false; var lastDownSample = -1.0
            for _ in 0..<400 {
                r.now += [0, 0.002, 0.008, 0.016, 0.1, 0.7].randomElement(using: &g)!
                if Int.random(in: 0..<200, using: &g) == 0 { r.now += Double.random(in: 1...90, using: &g) }
                let before = r.events.count
                switch Int.random(in: 0..<20, using: &g) {
                case 0: keyReally.toggle()
                case 1: r.send(.interrupt(Self.interruptions.randomElement(using: &g)!))
                case 2: r.send(.tick)
                case 3: r.send(.mouseButton(down: Bool.random(using: &g)))
                case 4..<10:
                    if keyReally { lastDownSample = r.now }
                    r.send(.key(down: keyReally))
                    if Int.random(in: 0..<6, using: &g) == 0 {
                        // An older look says "down" and arrives late. It must not count.
                        let held = r.machine.isHeld
                        r.events += r.machine.handle(.key(down: true), at: r.now - Double.random(in: 0.001...0.9, using: &g))
                        #expect(r.machine.isHeld == held)
                    }
                    if !keyReally { #expect(!r.machine.isHeld); #expect(r.machine.capture == .none) }
                default:
                    r.device = UInt64.random(in: 1...2, using: &g)
                    let n = Int.random(in: 0...3, using: &g)
                    r.raw((0..<n).map { i in
                        Touch(id: i + Int.random(in: 0...1, using: &g) * 3, phase: Touch.Phase.allCases.randomElement(using: &g)!,
                              position: Point(Double.random(in: 0...1, using: &g), Double.random(in: 0...1, using: &g)),
                              majorAxis: Double.random(in: 4...30, using: &g))
                    })
                }
                let fresh = r.events[before...]
                if r.machine.capture != .none { #expect(r.machine.isHeld) }
                if fresh.contains(where: \.isEffect) {
                    #expect(lastDownSample >= 0 && r.now - lastDownSample <= 0.5 + 1e-9)
                }
            }
            // Now the world goes silent, except for the timer.
            r.now += 0.51; r.send(.tick)
            #expect(!r.machine.isHeld); #expect(r.machine.capture == .none)
        }
    }
}
