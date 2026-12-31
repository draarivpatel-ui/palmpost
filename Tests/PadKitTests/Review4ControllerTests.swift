import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

private struct EffectCall: Equatable {
    var title: String
    var keyDown: Bool
}

/// The first action blocks the effect queue, as a slow answer from macOS does.
private final class BlockingPerformMac: MacControlling, @unchecked Sendable {
    let keys: RehearsalKeys
    let entered = DispatchSemaphore(value: 0)
    let releaseFirst = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var count = 0
    private var entries: [EffectCall] = []

    init(keys: RehearsalKeys) { self.keys = keys }
    var calls: [EffectCall] { lock.withLock { entries } }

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
            entered.signal()
            _ = releaseFirst.wait(timeout: .now() + 5)
        }
        let down = keys.isDown(.rightCommand)
        lock.withLock { entries.append(EffectCall(title: action.title, keyDown: down)) }
        return .done
    }
}

@Suite struct Review4ControllerTests {
    @Test func aQueuedActionDoesNotRunInTheNextHold() {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), pointer = RehearsalPointer(), now = Box(100.0)
        let mac = BlockingPerformMac(keys: keys)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: pointer, mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in })

        func look(_ dt: Double = 0.01) { now.value += dt; pad.look() }
        func send(_ x: Double, _ y: Double, _ phase: Touch.Phase) {
            look()
            touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, y / 77), majorAxis: 9)]))
            pad.look()
        }
        func tap(_ x: Double) { send(x, 74, .began); send(x, 74, .ended) }

        keys.set(down: true); look()
        tap(10)
        #expect(mac.entered.wait(timeout: .now() + 1) == .success)
        tap(120)
        keys.set(down: false); look(0.02)
        #expect(!pad.isHeld)
        keys.set(down: true); look(0.02)
        #expect(pad.isHeld)
        look()

        mac.releaseFirst.signal()
        pad.settle()
        // The first action was already being carried out. The second one was only waiting in line and belongs to the hold before.
        #expect(mac.calls.count == 1)
        pad.stop()
    }
    @Test func aNewDrawingDoesNotStartWhileTheClickIsStillDown() {
        let d = Desk()
        d.hold()
        d.touch(60, 40, .began)
        for i in 1...4 { d.touch(60 + Double(i) * 3, 40) }
        d.keys.setMouseButton(true)
        d.step()
        #expect(d.pad.gate.mode(at: d.now.value) == .none)
        d.touch(0, 0, .ended)

        // The button never came up. Moving the finger again is still a drag, not a shape.
        let points = PadBook.starter.shapes.first { $0.id == "Zigzag" }!.samples[0]
        for (i, p) in points.enumerated() { d.touch(p.x + 40, p.y + 20, i == 0 ? .began : .touching) }
        d.touch(0, 0, .ended)
        #expect(d.mac.log.isEmpty)
        #expect(d.scene.value?.trail.isEmpty != false)
        d.keys.setMouseButton(false)
        d.pad.stop()
    }

    @Test func aPauseInTheSameSlideDoesNotLoseWhatTheFingerAlreadyDid() {
        let d = SlowDesk(SlowMac(read: true))
        d.mac.reads.value = [0.1]
        d.key(true)
        d.touch(121, 10, .began)
        #expect(d.mac.entered.wait(timeout: .now() + 1) == .success)
        for i in 1...30 { d.touch(121, 10 + Double(i)) }

        // The finger rests, but it does not lift. The same slide can speak again.
        for _ in 0..<8 { d.step(0.05) }
        d.touch(121, 40)
        for i in 41...50 { d.touch(121, Double(i)) }
        for _ in 0..<50 { d.mac.go.signal() }
        d.pad.settle()
        #expect((d.mac.sets.value.last ?? 0) > 0.5)
        d.pad.stop()
    }

    @Test func aSlideThatEndedAfterARestIsNotCaughtUpWithLater() {
        let d = SlowDesk(SlowMac(read: true))
        d.mac.reads.value = [0.1]
        d.key(true)
        d.touch(121, 10, .began)
        #expect(d.mac.entered.wait(timeout: .now() + 1) == .success)
        for i in 1...30 { d.touch(121, 10 + Double(i)) }
        for _ in 0..<8 { d.step(0.05) }
        d.touch(0, 0, .ended)
        for _ in 0..<50 { d.mac.go.signal() }
        d.pad.settle()
        #expect(d.mac.sets.value.isEmpty)
        d.pad.stop()
    }

    @Test func aDragThatBeganBeforeTheKeyIsNotADrawing() {
        let d = Desk()
        d.keys.setMouseButton(true)
        d.hold()
        let points = PadBook.starter.shapes.first { $0.id == "Zigzag" }!.samples[0]
        for (i, p) in points.enumerated() { d.touch(p.x + 40, p.y + 20, i == 0 ? .began : .touching) }
        d.touch(0, 0, .ended)
        #expect(d.mac.log.isEmpty)
        // After the button came up the pad draws again.
        d.keys.setMouseButton(false); d.step()
        for (i, p) in points.enumerated() { d.touch(p.x + 40, p.y + 20, i == 0 ? .began : .touching) }
        d.touch(0, 0, .ended); d.pad.settle()
        #expect(d.mac.log.count == 1)
        d.pad.stop()
    }

    /// `nil` stands for a wait in the same hold that is longer than anybody would connect with the tap.
    @Test(arguments: [ReleaseReason.sleep, .lock, nil]) func whatStillWaitsIsDropped(_ reason: ReleaseReason?) {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), now = Box(100.0), mac = BlockingPerformMac(keys: keys)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in })
        keys.set(down: true); now.value += 0.01; pad.look()
        for x in [10.0, 120.0] {
            for phase in [Touch.Phase.began, .ended] {
                now.value += 0.01; pad.look()
                touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, 74.0 / 77), majorAxis: 9)]))
                pad.look()
            }
            if x == 10 { #expect(mac.entered.wait(timeout: .now() + 1) == .success) }
        }
        if let reason { pad.interrupt(reason); pad.look() } else {
            for _ in 0..<10 { now.value += 0.05; pad.look() }
            #expect(pad.isHeld)
        }
        mac.releaseFirst.signal(); pad.settle()
        #expect(mac.calls.count == 1)
        pad.stop()
    }
}
