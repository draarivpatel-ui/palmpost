import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

/// The first action blocks the pad effects queue. The second one has to wait behind it.
private final class Review5BlockingMac: MacControlling, @unchecked Sendable {
    let firstEntered = DispatchSemaphore(value: 0)
    let releaseFirst = DispatchSemaphore(value: 0)
    let secondEntered = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var count = 0
    private var entries: [String] = []

    var calls: [String] { lock.withLock { entries } }

    func level(_ which: Level) -> Double? { 0.5 }
    func setLevel(_ which: Level, to value: Double) -> Outcome { .done }
    func seek(forward: Bool) -> Outcome { .done }
    func arrow(_ direction: ArrowKey) -> Outcome { .done }
    func perform(_ action: PadAction) -> Outcome {
        let number = lock.withLock { () -> Int in
            count += 1
            return count
        }
        if number == 1 {
            firstEntered.signal()
            _ = releaseFirst.wait(timeout: .now() + 5)
        }
        if number == 2 { secondEntered.signal() }
        lock.withLock { entries.append(action.title) }
        return .done
    }
}

/// Keys that can let the first effect finish at one exact moment inside a look at the hold key.
private final class Review5Keys: KeyLooking, @unchecked Sendable {
    private let base = RehearsalKeys()
    private let lock = NSLock()
    private var mouseLook: (() -> Void)?

    func set(down: Bool) { base.set(down: down) }
    func onMouseLook(_ work: (() -> Void)?) { lock.withLock { mouseLook = work } }
    func isDown(_ key: PadBook.HoldKey) -> Bool { base.isDown(key) }
    func pressCount() -> UInt64 { base.pressCount() }
    func otherModifierDown(besides key: PadBook.HoldKey) -> Bool { base.otherModifierDown(besides: key) }
    func isMouseButtonDown() -> Bool {
        lock.withLock { mouseLook }?()
        return base.isMouseButtonDown()
    }
}

@Suite struct Review5ControllerTests {
    @Test func aTapRightBeforeTheKeyComesUpStillRuns() {
        let d = Desk()
        d.hold()
        d.tap(10, 74)
        d.letGo()
        d.pad.settle()
        #expect(d.mac.log == ["Previous track"])
        d.pad.stop()
    }

    @Test func sleepCleansWaitingEffectsBeforeTheyCanStart() {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), now = Box(100.0), mac = Review5BlockingMac()
        let padQueueMayGoOn = DispatchSemaphore(value: 0)
        let secondActionIsQueued = DispatchSemaphore(value: 0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in }, onEvents: { events in
            // Stand in for a pad queue that is still busy with work from before the sleep notification.
            if events.contains(.button(4)) {
                secondActionIsQueued.signal()
                _ = padQueueMayGoOn.wait(timeout: .now() + 2)
            }
        })
        func frame(_ x: Double, _ phase: Touch.Phase) {
            touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, 74.0 / 77), majorAxis: 9)]))
        }
        func tap(_ x: Double) {
            now.value += 0.01; frame(x, .began)
            now.value += 0.01; frame(x, .ended)
        }

        keys.set(down: true)
        now.value += 0.01; pad.look()
        tap(10)
        #expect(mac.firstEntered.wait(timeout: .now() + 1) == .success)
        tap(120)
        #expect(secondActionIsQueued.wait(timeout: .now() + 1) == .success)

        // The pad queue has not reached the cleanup yet when the first effect lets the second one start.
        pad.interrupt(.sleep)
        keys.set(down: false)
        mac.releaseFirst.signal()
        let secondRan = mac.secondEntered.wait(timeout: .now() + 1) == .success
        padQueueMayGoOn.signal()
        pad.settle()
        #expect(!secondRan)
        #expect(mac.calls == ["Previous track"])
        pad.stop()
    }
    @Test func aQueuedActionCannotStartInsideTheNextHold() {
        let keys = Review5Keys(), touches = RehearsalTouches(), now = Box(100.0), mac = Review5BlockingMac()
        let secondActionIsQueued = DispatchSemaphore(value: 0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in }, onEvents: { events in
            if events.contains(.button(4)) { secondActionIsQueued.signal() }
        })
        func frame(_ x: Double, _ phase: Touch.Phase) {
            touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, 74.0 / 77), majorAxis: 9)]))
        }
        func tap(_ x: Double) {
            now.value += 0.01; frame(x, .began)
            now.value += 0.01; frame(x, .ended)
        }
        func look(_ dt: Double = 0.01) { now.value += dt; pad.look() }

        keys.set(down: true); look()
        tap(10)
        #expect(mac.firstEntered.wait(timeout: .now() + 1) == .success)
        tap(120)
        #expect(secondActionIsQueued.wait(timeout: .now() + 1) == .success)
        keys.set(down: false); look()

        // The new hold has already begun when the mouse state is read. Let the waiting effects go exactly there:
        // no part of the event batch that would invalidate them has run on the pad queue yet.
        keys.onMouseLook {
            mac.releaseFirst.signal()
            _ = mac.secondEntered.wait(timeout: .now() + 0.3)
        }
        keys.set(down: true); look()
        keys.onMouseLook(nil)
        pad.settle()
        #expect(mac.calls == ["Previous track"])
        pad.stop()
    }

}
