import Testing
@testable import PadEngine

@Suite struct Review6SessionTests {
    @Test func batchesCarryTheHoldTheyWereMadeIn() {
        var now = 100.0
        var seen: [(events: [PadEvent], hold: Int)] = []
        let session = PadSession(config: .init(), clock: { now }, receiveWithHold: { events, hold in
            seen.append((events, hold))
        })

        session.handle(.key(down: true))
        let first = session.hold
        now += 0.02; session.handle(.key(down: false))
        #expect(seen.map { $0.hold } == [first, first])
        #expect(seen.last?.events == [.hidden(.keyUp)])

        // An interrupt while nothing is held still makes everything older worthless, without making an empty batch.
        now += 0.02; session.handle(.interrupt(.sleep))
        #expect(session.hold == first + 1)
        #expect(seen.count == 2)

        // The forced release still needs one key up. The next shown batch carries the number of the new hold.
        now += 0.02; session.handle(.key(down: false))
        #expect(seen.count == 2)
        now += 0.02; session.handle(.key(down: true))
        #expect(session.hold == first + 2)
        #expect(seen.map { $0.hold } == [first, first, first + 2])
        #expect(seen.last?.events == [.shown])
    }

    @Test func theCleanupOfAnEndingHoldCannotPassForAnOldAction() {
        var now = 100.0
        var seen: [(events: [PadEvent], hold: Int)] = []
        let session = PadSession(config: .init(), clock: { now }, receiveWithHold: { events, hold in
            seen.append((events, hold))
        })

        session.handle(.key(down: true))
        let first = session.hold
        now += 0.02; session.handle(.interrupt(.sleep))
        #expect(session.hold == first + 1)
        #expect(seen.last?.hold == first + 1)
        #expect(seen.last?.events.allSatisfy { !$0.isEffect } == true)
    }

    @Test func waitingBatchesKeepTheirOwnNumbersWhenTheReceiverFeedsTheSession() {
        final class Box {
            weak var session: PadSession?
            var now = 100.0
            var fed = false
            var seen: [(events: [PadEvent], hold: Int)] = []
        }
        let box = Box()
        let session = PadSession(config: .init(), clock: { box.now }, receiveWithHold: { events, hold in
            box.seen.append((events, hold))
            if events == [.shown], !box.fed {
                box.fed = true
                box.now += 0.02; box.session?.handle(.key(down: false))
                box.now += 0.02; box.session?.handle(.interrupt(.sleep))
            }
        })
        box.session = session

        session.handle(.key(down: true))
        let first = box.seen.first?.hold ?? -1
        #expect(box.seen.map { $0.events } == [[.shown], [.hidden(.keyUp)]])
        #expect(box.seen.map { $0.hold } == [first, first])

        box.now += 0.02; session.handle(.key(down: false))
        box.now += 0.02; session.handle(.key(down: true))
        #expect(box.seen.map { $0.events } == [[.shown], [.hidden(.keyUp)], [.shown]])
        #expect(box.seen.map { $0.hold } == [first, first, first + 2])
    }
}
