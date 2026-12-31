import Foundation
import Testing
@testable import PadEngine

@Suite struct ReviewInputSafetyTests {
    @Test func aStationaryThumbBecomesRestingEvenWhenFramesGoQuiet() {
        var r = Rig(); r.hold()
        r.down(1, 60, 3)
        // A stationary finger can go quiet. It still has to become a resting thumb.
        r.wait(0.6)
        r.now += 0.01; r.send(.key(down: true)); r.raw([r.touch(1, 60, 3), r.touch(2, 121, 20, .began)])
        for i in 1...20 { r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 60, 3), (2, 121, 20 + Double(i))]) }
        #expect(r.events.contains(.slideBegan(.right)))
        #expect(!r.events.contains(.twoFingers))
    }

    @Test func aTouchingFrameFromBeforeALiftCannotReplayAButton() {
        var r = Rig(); r.hold()
        r.down(10, 74); r.up()
        #expect(r.buttons == [0])
        // A stale copy of the touch arrives after the lift, then a repeated empty frame.
        r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 10, 74)])
        r.now += 0.01; r.send(.key(down: true)); r.frame([])
        #expect(r.buttons == [0])
    }

    @Test func anOutOfOrderKeyDownSampleCannotReopenAfterKeyUp() {
        var machine = PadMachine()
        _ = machine.handle(.key(down: true), at: 100)
        _ = machine.handle(.key(down: false), at: 100.2)
        // This sample was taken before the key up, but reached the machine after it.
        let events = machine.handle(.key(down: true), at: 100.1)
        #expect(!machine.isHeld)
        #expect(!events.contains(.shown))
    }

    @Test func staleKeyEvidenceDoesNotRenewAHold() {
        var lease = HoldLease()
        _ = lease.key(down: true, at: 100)
        _ = lease.check(at: 100.4)
        // A look from before the 100.4 tick arrives late. It is not fresh evidence.
        _ = lease.key(down: true, at: 99.9)
        #expect(lease.check(at: 100.6) == .ended(.keySilent))
    }

    @Test func aBrokenClockCannotStartAHold() {
        for bad in [Double.nan, Double.infinity, -Double.infinity] {
            var lease = HoldLease()
            _ = lease.key(down: false, at: 100)
            #expect(lease.key(down: true, at: bad) == nil)
            #expect(!lease.isHeld)
        }
    }

    @Test func aClockStepBackwardsDoesNotKeepTheGateOpen() {
        let gate = CaptureGate()
        gate.set(.everything, until: 100)
        #expect(gate.mode(at: 99.9) == .everything)
        #expect(gate.mode(at: 40) == .none)
    }

    @Test func aResumedSlideDoesNotApplyMovementFromTheQuietGap() {
        var r = Rig(); r.hold()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 30))
        #expect(r.events.contains(.slideBegan(.right)))
        r.wait(0.5)
        r.events = []
        r.now += 0.01; r.send(.key(down: true)); r.frame([(1, 121, 34)])
        #expect(r.slideTotal == 0)
    }
}

@Suite struct ReviewTeachingTests {
    static func straightLine() -> [Point] { (0..<20).map { Point(Double($0) * 2, 0) } }
    static func curvedLine() -> [Point] {
        (0..<20).map { i in
            let t = Double(i) / 19
            return Point(Double(i) * 2, pow(t, 4) * 24)
        }
    }

    @Test func teachingChecksEveryKeptSampleAgainstKnownShapes() {
        let straight = Self.straightLine(), curved = Self.curvedLine()
        var teacher = ShapeTeacher(others: [ShapeTemplate(id: "line", samples: [straight])])
        #expect(teacher.add(straight) == .more(2))
        #expect(teacher.add(straight) == .more(1))
        // The first two kept samples are the existing shape. Rejecting only the third drawing misses that twin.
        #expect(teacher.add(curved) == .tooClose(to: "line"))
    }
}

private final class SessionBox: @unchecked Sendable { weak var session: PadSession? }

@Suite struct ReviewSessionTests {
    @Test func aReceiverMayAskTheSessionForState() {
        let box = SessionBox()
        let answered = DispatchSemaphore(value: 0)
        let clock = 100.0
        let session = PadSession(config: .init(), clock: { clock }) { _ in
            _ = box.session?.isHeld
            answered.signal()
        }
        box.session = session
        Thread.detachNewThread { session.handle(.key(down: true)) }
        #expect(answered.wait(timeout: .now() + 0.5) == .success)
    }
}

@Suite struct ManyThreadsTests {
    @Test func aLateLookOnlyCountsFromWhenItWasTaken() {
        var lease = HoldLease()
        _ = lease.key(down: true, at: 100)
        _ = lease.check(at: 100.4)
        _ = lease.key(down: true, at: 100.1)
        #expect(lease.check(at: 100.55) == nil)
        #expect(lease.check(at: 100.65) == .ended(.keySilent))
    }
    @Test func eventsAreNeverHandedOverInsideEachOther() {
        final class Box: @unchecked Sendable { var session: PadSession?; var depth = 0; var deepest = 0; var events: [PadEvent] = [] }
        let box = Box()
        box.session = PadSession(config: .init(), clock: { 100 }) { events in
            box.depth += 1; box.deepest = max(box.deepest, box.depth)
            if events.contains(.shown) { box.session?.handle(.interrupt(.paused)) }
            box.events += events
            box.depth -= 1
        }
        box.session!.handle(.key(down: true))
        #expect(box.deepest == 1)
        #expect(box.events == [.shown, .hidden(.paused)])
        box.session = nil
    }
    /// Keys, frames, timers and interruptions from many threads at once: nothing hangs, events stay whole and in order.
    @Test func theSessionSurvivesACrowd() {
        final class Log: @unchecked Sendable { let lock = NSLock(); var events: [PadEvent] = [] }
        let log = Log(), size = SurfaceSize(width: 125, height: 77)
        let session = PadSession(config: .init(), clock: { ProcessInfo.processInfo.systemUptime }) { e in log.lock.withLock { log.events += e } }
        DispatchQueue.concurrentPerform(iterations: 8) { worker in
            for i in 0..<2000 {
                switch worker {
                case 0, 1: session.handle(.key(down: i % 50 != 0))
                case 2: session.handle(.tick)
                case 3 where i % 97 == 0: session.handle(.interrupt(.lock))
                case 4: _ = session.isHeld; _ = session.gate.mode(at: ProcessInfo.processInfo.systemUptime)
                default: session.handle(.frame(TouchFrame(device: UInt64(worker), surface: size, touches: i % 9 == 0 ? [] : [Touch(id: 1, phase: i % 9 == 1 ? .began : .touching, position: Point(0.97, Double(i % 100) / 100), majorAxis: 9)])))
                }
            }
        }
        session.handle(.interrupt(.quit))
        #expect(!session.isHeld); #expect(session.gate.mode(at: ProcessInfo.processInfo.systemUptime) == .none)
        var shown = false
        for event in log.lock.withLock({ log.events }) {
            if event == .shown { #expect(!shown); shown = true }
            if case .hidden = event { #expect(shown); shown = false }
            if event.isEffect { #expect(shown) }
        }
        #expect(!shown)
    }
}
