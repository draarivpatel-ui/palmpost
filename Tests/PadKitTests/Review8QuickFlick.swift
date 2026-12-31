import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

@Suite struct Review8QuickFlick {
    @Test func aFlickBeforeTheLandingWaitStillCountsWhenTheLevelIsSlow() throws {
        let d = SlowDesk(SlowMac(read: true))
        d.key(true)
        d.touch(121, 20, .began)
        try #require(d.mac.entered.wait(timeout: .now() + 1) == .success)
        // The lift comes before the 50 ms landing wait is over. The movement after the dead zone is made up for at the lift.
        d.touch(121, 21.5)
        d.touch(121, 23)
        d.touch(121, 25)
        d.touch(0, 0, .ended)
        d.mac.go.signal()
        d.pad.settle()
        #expect(!d.mac.sets.value.isEmpty)
        d.pad.stop()
    }

    /// A flick up by 4 mm that waits for the level.
    private func flick() throws -> SlowDesk {
        let d = SlowDesk(SlowMac(read: true)); d.mac.reads.value = [0.1, 0.1, 0.1]
        d.key(true); d.touch(121, 20, .began)
        try #require(d.mac.entered.wait(timeout: .now() + 1) == .success)
        d.touch(121, 23); d.touch(121, 27); d.touch(0, 0, .ended)
        return d
    }
    private func answer(_ d: SlowDesk) { for _ in 0..<50 { d.mac.go.signal() }; d.pad.settle(); d.pad.stop() }

    @Test func twoFlicksBothCount() throws {
        let one = try flick(); answer(one)
        let d = try flick(); d.touch(121, 20, .began); d.touch(121, 23); d.touch(121, 27); d.touch(0, 0, .ended); answer(d)
        let first = try #require(one.mac.sets.value.last), both = try #require(d.mac.sets.value.last)
        #expect(first > 0.12); #expect(abs((both - 0.1) - 2 * (first - 0.1)) < 1e-9)
    }
    @Test func anOldFlickIsNotAddedToANewOne() throws {
        let one = try flick(); answer(one)
        let d = try flick(); for _ in 0..<10 { d.step(0.05) }
        d.touch(121, 20, .began); d.touch(121, 23); d.touch(121, 27); d.touch(0, 0, .ended); answer(d)
        #expect(d.mac.sets.value.last == one.mac.sets.value.last)
    }
    @Test func aFlickCountsWhenTheKeyComesUpRightAfterIt() throws {
        let d = try flick(); d.key(false); answer(d)
        #expect(d.mac.sets.value.count == 1); #expect(d.scene.value?.isShown == false); #expect(d.scene.value?.reading == nil)
    }
    @Test func aFlickFromAnEarlierHoldDoesNot() throws {
        let d = try flick(); d.key(false); d.step(0.05); d.key(true); d.touch(121, 20, .began); answer(d)
        #expect(d.mac.sets.value.isEmpty)
    }
    @Test func theAnswerForAFlickDoesNotCoverWhatCameAfterIt() throws {
        // Volume on the right, brightness on the left: the finger is there already when the volume answers.
        let d = try flick(); d.touch(4, 20, .began); answer(d)
        #expect(d.mac.sets.value.count == 1)
        guard case .level(.brightness, _) = d.scene.value?.reading else { Issue.record("\(String(describing: d.scene.value?.reading))"); return }
    }

    @Test func aFingerThatComesBackSeesItsLevel() throws {
        let d = try flick(); d.touch(4, 20, .began); d.touch(0, 0, .ended); d.touch(121, 20, .began); answer(d)
        #expect(d.mac.sets.value.count == 1)
        guard case .level(.volume, _) = d.scene.value?.reading else { Issue.record("\(String(describing: d.scene.value?.reading))"); return }
    }

    @Test func anAnswerForAnotherEdgeIsNotShownWhileThisOneIsAskedFor() throws {
        let d = try flick(); d.touch(4, 20, .began); d.mac.go.signal()
        // The Mac looks up the brightness next, so the volume is answered by now.
        try #require(d.mac.entered.wait(timeout: .now() + 1) == .success)
        d.step(); #expect(d.scene.value?.zone == .edge(.left)); #expect(d.scene.value?.reading == nil); answer(d)
    }
    @Test func aFingerThatRestsStillGetsWhatItMoved() throws {
        let d = SlowDesk(SlowMac(read: true)); d.mac.reads.value = [0.1]
        d.key(true); d.touch(121, 20, .began)
        try #require(d.mac.entered.wait(timeout: .now() + 1) == .success)
        for i in 1...20 { d.touch(121, 20 + Double(i)) }
        for _ in 0..<40 { d.touch(121, 40) }
        answer(d); #expect((d.mac.sets.value.last ?? 0) > 0.3)
    }

    @Test func theNextHoldDoesNotShowTheLevelOfTheLastOne() throws {
        let d = try flick(); d.key(false); d.step(0.05); d.key(true); d.mac.go.signal(); d.pad.settle()
        #expect(d.scene.value?.isShown == true); #expect(d.scene.value?.reading == nil); #expect(d.mac.sets.value.isEmpty); d.pad.stop()
    }
}
