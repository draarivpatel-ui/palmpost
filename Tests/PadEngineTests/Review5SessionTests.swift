import Testing
@testable import PadEngine

@Suite struct Review5SessionTests {
    /// The number of a hold changes at once with the hold, not when somebody has read its events.
    @Test func theHoldNumberChangesWithTheHoldItself() {
        final class Box { var now = 10.0; var numbers: [Int] = [] }
        let b = Box(), s = PadSession(config: .init(), clock: { b.now }, receiveWithHold: { events, hold in if events.contains(.shown) { b.numbers.append(hold) } })
        s.handle(.key(down: true)); let first = s.hold
        b.now += 0.05; s.handle(.key(down: false))
        #expect(s.hold == first, "an action asked for right before the key came up still counts")
        b.now += 0.05; s.handle(.key(down: true))
        #expect(s.hold == first + 1)
        #expect(b.numbers == [first, first + 1])
    }

    /// Also when the key is up already.
    @Test(arguments: ReleaseReason.allCases) func leavingTheMacMakesOlderActionsWorthless(_ reason: ReleaseReason) {
        var now = 10.0
        let s = PadSession(config: .init(), clock: { now }) { _ in }
        s.handle(.key(down: true)); now += 0.05; s.handle(.key(down: false))
        let before = s.hold
        s.handle(.interrupt(reason))
        #expect((s.hold != before) == (reason != .keyUp))
    }
}
