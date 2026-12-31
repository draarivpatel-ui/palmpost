import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

private final class Review7ReadMac: MacControlling, @unchecked Sendable {
    let readEntered = DispatchSemaphore(value: 0)
    let releaseRead = DispatchSemaphore(value: 0)
    let readReturned = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var reads = 0
    private var setValues: [Double] = []
    var sets: [Double] { lock.withLock { setValues } }

    func level(_ which: Level) -> Double? {
        let first = lock.withLock { () -> Bool in
            reads += 1
            return reads == 1
        }
        if first {
            readEntered.signal()
            _ = releaseRead.wait(timeout: .now() + 1)
            readReturned.signal()
        }
        return 0.5
    }
    func setLevel(_ which: Level, to value: Double) -> Outcome {
        lock.withLock { setValues.append(value) }
        return .done
    }
    func seek(forward: Bool) -> Outcome { .done }
    func arrow(_ direction: ArrowKey) -> Outcome { .done }
    func perform(_ action: PadAction) -> Outcome { .done }
}

@Suite struct Review7Controller {
    @Test func aSlideOlderThanThePermitIsNotSetAfterTheKeyIsUp() throws {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), mac = Review7ReadMac(), now = Box(100.0)
        let slideReached = DispatchSemaphore(value: 0), padQueueMayGoOn = DispatchSemaphore(value: 0)
        let blocked = Box(false)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in }, onEvents: { events in
            let isSlide = events.contains { event in
                if case .slide(.right, _) = event { true } else { false }
            }
            guard isSlide, !blocked.value else { return }
            blocked.value = true
            slideReached.signal()
            _ = padQueueMayGoOn.wait(timeout: .now() + 2)
        })
        func frame(_ x: Double, _ y: Double, _ phase: Touch.Phase) {
            touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, y / 77), majorAxis: 9)]))
        }

        keys.set(down: true)
        now.value += 0.01
        pad.look()
        frame(121, 20, .began)
        try #require(mac.readEntered.wait(timeout: .now() + 1) == .success)
        now.value += 0.05 // A slide waits this long after the landing, for a second finger.
        for i in 1...6 {
            now.value += 0.005
            frame(121, 20 + Double(i), .touching)
        }
        try #require(slideReached.wait(timeout: .now() + 1) == .success)

        // The pad queue is still busy with the slide batch. Let the slow read answer, then let the frame thread
        // see that the key is up. The answer about the volume is already waiting in front of the cleanup batch.
        now.value += 0.34
        mac.releaseRead.signal()
        try #require(mac.readReturned.wait(timeout: .now() + 1) == .success)
        Thread.sleep(forTimeInterval: 0.02)
        keys.set(down: false)
        frame(0, 0, .ended)

        padQueueMayGoOn.signal()
        pad.settle()
        #expect(mac.sets.isEmpty)
        pad.stop()
    }
}
