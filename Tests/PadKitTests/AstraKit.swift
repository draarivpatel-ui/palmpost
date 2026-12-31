import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

@Suite struct AstraKit {
    @Test func upBeforeLift() {
        let d = Desk()
        d.hold()
        d.touch(10, 74, .began)
        for _ in 0..<6 { d.step() }
        d.keys.set(down: false)
        d.now.value += 0.008
        d.touches.send(.init(device: 1, surface: .init(width: 125, height: 77), touches: []))
        d.pad.settle()
        d.step()
        #expect(d.mac.log.isEmpty)
    }

    @Test func focusMoved() {
        var b = PadBook.starter
        b.apps["player"] = b.pads[1].id
        b.pads[1].buttons[0].action = .pressKeys(.init(code: 36, modifiers: [], label: "Return"))
        let d = Desk(book: b)
        d.front.bundleIdentifier = "player"
        d.hold()
        d.touch(10, 74, .began)
        d.front.bundleIdentifier = "editor"
        d.touch(0, 0, .ended)
        #expect(d.mac.log.isEmpty)
    }

    @Test func stopCheckDuringTap() {
        let d = Desk()
        d.pad.setChecking(true, pad: PadBook.starter.pads[1].id)
        d.hold()
        d.touch(10, 74, .began)
        d.pad.setChecking(false)
        d.touch(0, 0, .ended)
        #expect(d.mac.log.isEmpty)
    }

    @Test func lockUntilUnlock() {
        let d = Desk()
        d.hold()
        d.pad.interrupt(.lock)
        d.letGo()
        d.hold()
        d.tap(10, 74)
        #expect(d.mac.log.isEmpty)
    }

    @Test func noGuardNoReader() {
        let d = Desk()
        d.touches.state = .unavailable("No reader")
        d.hold()
        #expect(!d.pointer.isActive)
    }

    @Test func savedPadsStillLoad() throws {
        var b = PadBook.starter
        let sample = (0..<1600).map { Point(Double($0 % 99), 40) }
        let shapes = (1...6).map {
            ShapeTemplate(id: "Test \($0)", samples: Array(repeating: sample, count: 10))
        }
        let p = Pad(name: "Test", left: .off, right: .off, bottom: .off,
                    buttons: [], shapes: shapes.map { .init(shape: $0.id, action: .mute) })
        let bytes = try JSONEncoder().encode(PadCard(pad: p, shapes: shapes))
        print("Input bytes", bytes.count)
        b.add(try PadCard.read(bytes))
        try #require(b.problems.isEmpty)
        let encoded = try b.data()
        print("Saved bytes", encoded.count)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try #require(BookStore(folder: folder).save(b) == nil)
        let loaded = BookStore(folder: folder).load()
        #expect(loaded.book.pads.count == b.pads.count)
    }
}

private final class LostTap: PointerGuarding, @unchecked Sendable {
    var lost: (@Sendable () -> Void)?
    var starts = 0
    func begin(gate: CaptureGate, holdKey: PadBook.HoldKey, lost: @escaping @Sendable () -> Void) {
        starts += 1
        self.lost = lost
    }
    func refresh() {}
    func end() { lost = nil }
}

extension AstraKit {
    @Test func lostTapIsReinstalled() {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), pointer = LostTap()
        let mac = RehearsalMac(), clock = Box(100.0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: pointer, mac: mac, frontApp: RehearsalFrontApp(), clock: { clock.value }), onScene: { _ in })
        func look(_ down: Bool) { keys.set(down: down); clock.value += 0.05; pad.look(); pad.settle() }
        look(true)
        pointer.lost?()
        look(false)
        look(true)
        for ts in [[Touch(id: 1, phase: .began, position: Point(0.05, 0.95), majorAxis: 9)], []] {
            clock.value += 0.05
            touches.send(.init(device: 1, surface: .init(width: 125, height: 77), touches: ts))
        }
        pad.settle()
        print("Guard starts", pointer.starts, "actions", mac.log)
        #expect(pointer.starts == 2 || mac.log.isEmpty)
        pad.stop()
    }

    @Test func shortcutBeforeFirstPoll() {
        let d = Desk()
        d.step()
        d.keys.set(down: true)
        d.keys.typeSomething()
        d.step(0.08)
        d.tap(10, 74)
        #expect(d.mac.log.isEmpty)
    }

    @Test func slowReadWhileStoppingCheck() throws {
        let d = SlowDesk(SlowMac(read: true))
        d.pad.setChecking(true, pad: PadBook.starter.everyday)
        d.key(true)
        d.touch(121, 20, .began)
        try #require(d.mac.entered.wait(timeout: .now() + 1) == .success)
        d.touch(121, 24)
        d.touch(121, 31)
        d.pad.setChecking(false)
        d.pad.look()
        d.mac.go.signal()
        d.pad.settle()
        #expect(d.mac.sets.value.isEmpty)
    }
}

extension AstraKit {
    @Test func expiredWhilePollingStalled() throws {
        let d = SlowDesk(SlowMac(set: true))
        d.key(true)
        d.touch(121, 20, .began)
        d.pad.settle()
        d.now.value += 0.05 // A slide waits this long after the landing, for a second finger.
        d.touch(121, 24)
        d.touch(121, 27)
        try #require(d.mac.entered.wait(timeout: .now() + 1) == .success)
        d.touch(121, 30)
        d.keys.set(down: false)
        d.now.value += 10
        #expect(d.pad.gate.mode(at: d.now.value) == .none)
        d.mac.go.signal()
        d.mac.go.signal()
        d.pad.settle()
        #expect(d.mac.sets.value.count == 1)
        d.pad.stop()
    }

    @Test func remapWhileQueued() throws {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), mac = RehearsalMac()
        let clock = Box(100.0), entered = DispatchSemaphore(value: 0), resume = DispatchSemaphore(value: 0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { clock.value }), onScene: { _ in }, onEvents: {
            if $0.contains(.zone(.button(0))) {
                entered.signal()
                _ = resume.wait(timeout: .now() + 2)
            }
        })
        keys.set(down: true)
        pad.look()
        let size = SurfaceSize(width: 125, height: 77)
        touches.send(.init(device: 1, surface: size, touches: [.init(id: 1, phase: .began, position: Point(0.05, 0.95), majorAxis: 9)]))
        try #require(entered.wait(timeout: .now() + 1) == .success)
        var b = PadBook.starter
        b.pads[0].buttons[0].action = .sleepDisplay
        pad.update(b)
        clock.value += 0.05
        touches.send(.init(device: 1, surface: size, touches: []))
        resume.signal()
        pad.settle()
        #expect(!mac.log.contains("Turn the display off"))
        pad.stop()
    }
}

private final class DelayedReader: TouchReading, @unchecked Sendable {
    var old: (@Sendable (TouchFrame) -> Void)?
    var current: (@Sendable (TouchFrame) -> Void)?
    var isAlive: Bool { current != nil }
    func start(frames: @escaping @Sendable (TouchFrame) -> Void, broken: @escaping @Sendable () -> Void) -> TouchReaderState {
        current = frames
        return .running(trackpads: 1)
    }
    func stop() { old = current; current = nil }
}

extension AstraKit {
    @Test func oldReaderCannotStartGesture() {
        let keys = RehearsalKeys(), touches = DelayedReader(), mac = RehearsalMac(), clock = Box(100.0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { clock.value }), onScene: { _ in })
        func look(_ down: Bool) { keys.set(down: down); clock.value += 0.05; pad.look(); pad.settle() }
        look(true)
        pad.interrupt(.sleep)
        look(false)
        look(true)
        let size = SurfaceSize(width: 125, height: 77)
        touches.old?(.init(device: 1, surface: size, touches: [.init(id: 1, phase: .began, position: Point(0.05, 0.95), majorAxis: 9)], number: 1))
        clock.value += 0.05
        touches.current?(.init(device: 1, surface: size, touches: [], number: 2))
        pad.settle()
        #expect(mac.log.isEmpty)
        pad.stop()
    }
}
