import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

/// A sound output whose first change is stuck, so the next change has to wait in the effects queue.
private final class Review6VolumeMac: MacControlling, @unchecked Sendable {
    let firstEntered = DispatchSemaphore(value: 0)
    let releaseFirst = DispatchSemaphore(value: 0)
    let secondEntered = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var count = 0
    private var values: [Double] = []

    var sets: [Double] { lock.withLock { values } }

    func level(_ which: Level) -> Double? { 0.5 }
    func setLevel(_ which: Level, to value: Double) -> Outcome {
        let number = lock.withLock { () -> Int in
            count += 1
            return count
        }
        if number == 1 {
            firstEntered.signal()
            _ = releaseFirst.wait(timeout: .now() + 5)
        }
        if number == 2 { secondEntered.signal() }
        lock.withLock { values.append(value) }
        return .done
    }
    func seek(forward: Bool) -> Outcome { .done }
    func arrow(_ direction: ArrowKey) -> Outcome { .done }
    func perform(_ action: PadAction) -> Outcome { .done }
}

/// Keys that can let the first effect finish at one exact moment inside a look at the hold key.
private final class Review6Keys: KeyLooking, @unchecked Sendable {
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

private func review6Frame(_ x: Double, _ y: Double, _ phase: Touch.Phase) -> TouchFrame {
    TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, y / 77), majorAxis: 9)])
}

@Suite struct Review6ControllerTests {
    @Test func sleepDropsAQueuedVolumeChangeBeforeThePadQueueCleansUp() {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), now = Box(100.0), mac = Review6VolumeMac()
        let padQueueMayGoOn = DispatchSemaphore(value: 0)
        let slideEndIsOnPadQueue = DispatchSemaphore(value: 0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in }, onEvents: { events in
            if events.contains(.slideEnded(.right)) {
                slideEndIsOnPadQueue.signal()
                _ = padQueueMayGoOn.wait(timeout: .now() + 2)
            }
        })
        func look(_ dt: Double = 0.01) { now.value += dt; pad.look() }
        func send(_ x: Double, _ y: Double, _ phase: Touch.Phase) {
            look()
            touches.send(review6Frame(x, y, phase))
        }

        keys.set(down: true); look()
        send(121, 20, .began); pad.settle()
        for i in 1...20 { send(121, 20 + Double(i), .touching) }
        #expect(mac.firstEntered.wait(timeout: .now() + 1) == .success)
        for i in 21...34 { send(121, 20 + Double(i), .touching) }
        send(0, 0, .ended)
        #expect(slideEndIsOnPadQueue.wait(timeout: .now() + 1) == .success)

        // The pad queue is still busy when the sleep notice lands and the first change lets the waiting one start.
        pad.interrupt(.sleep)
        keys.set(down: false)
        mac.releaseFirst.signal()
        let secondRan = mac.secondEntered.wait(timeout: .now() + 0.35) == .success
        padQueueMayGoOn.signal()
        pad.settle()
        #expect(!secondRan)
        #expect(mac.sets.count == 1)
        pad.stop()
    }

    @Test func aQueuedVolumeChangeCannotStartInsideTheNextHold() {
        let keys = Review6Keys(), touches = RehearsalTouches(), now = Box(100.0), mac = Review6VolumeMac()
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in })
        func look(_ dt: Double = 0.01) { now.value += dt; pad.look() }
        func send(_ x: Double, _ y: Double, _ phase: Touch.Phase) {
            look()
            touches.send(review6Frame(x, y, phase))
            pad.look()
        }

        keys.set(down: true); look()
        send(121, 20, .began); pad.settle()
        for i in 1...20 { send(121, 20 + Double(i), .touching) }
        #expect(mac.firstEntered.wait(timeout: .now() + 1) == .success)
        for i in 21...34 { send(121, 20 + Double(i), .touching) }
        send(0, 0, .ended)
        keys.set(down: false); look(0.02)

        // The hold count has already changed at this point in the look, but no part of the new batch has run yet.
        keys.onMouseLook {
            mac.releaseFirst.signal()
            _ = mac.secondEntered.wait(timeout: .now() + 0.3)
        }
        keys.set(down: true); look(0.02)
        keys.onMouseLook(nil)
        pad.settle()
        #expect(mac.sets.count == 1)
        pad.stop()
    }
}
