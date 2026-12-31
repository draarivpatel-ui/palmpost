import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

final class Box<T>: @unchecked Sendable {
    private let lock = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
}

/// The whole pad with stand-ins for the Mac. The timer is off: the test looks at the key itself.
final class Desk {
    let keys = RehearsalKeys(), touches = RehearsalTouches(), pointer = RehearsalPointer(), mac: RehearsalMac, front = RehearsalFrontApp()
    let now = Box(100.0), scene = Box<PadScene?>(nil), reader = Box(TouchReaderState.off)
    var pad: PadController!
    init(book: PadBook = .starter, mac: RehearsalMac = RehearsalMac()) {
        self.mac = mac
        let now = now, scene = scene, reader = reader
        pad = PadController(book: book, ports: .init(keys: keys, touches: touches, pointer: pointer, mac: mac, frontApp: front, clock: { now.value }),
                            onScene: { scene.value = $0 }, onReader: { reader.value = $0 })
    }
    func step(_ dt: Double = 0.01) { now.value += dt; pad.look(); pad.settle() }
    func hold() { keys.set(down: true); step() }
    func letGo() { keys.set(down: false); step() }
    func touch(_ x: Double, _ y: Double, _ phase: Touch.Phase = .touching) {
        step()
        touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, y / 77), majorAxis: 9)]))
        pad.settle()
    }
    func slide(_ a: (Double, Double), _ b: (Double, Double), lift: Bool = true) {
        touch(a.0, a.1, .began)
        for i in 1...20 { let t = Double(i) / 20; touch(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t) }
        if lift { touch(0, 0, .ended) }
    }
    func tap(_ x: Double, _ y: Double) { touch(x, y, .began); touch(0, 0, .ended) }
}

@Suite struct ControllerTests {
    @Test func theRightEdgeChangesTheVolumeFromWhereItIs() {
        let d = Desk(); d.hold(); d.slide((121, 20), (121, 50))
        let v = d.mac.level(.volume)!
        #expect(v > 0.75 && v < 0.95)
        // This finger runs with 150 mm in a second. The first step holds what it did during the short wait after the landing.
        #expect(d.mac.log.first == "volume 44" || d.mac.log.first == "volume 45" || d.mac.log.first == "volume 46" || d.mac.log.first == "volume 47")
        #expect(d.scene.value?.reading == .level(.volume, v))
        #expect(d.mac.level(.brightness) == 0.7)
    }
    @Test func theLeftEdgeChangesTheBrightness() {
        let d = Desk(); d.hold(); d.slide((3, 50), (3, 20))
        #expect(d.mac.level(.brightness)! < 0.35); #expect(d.mac.level(.volume) == 0.4)
    }
    @Test func levelsStopAtTheEnds() {
        let d = Desk(); d.hold(); d.slide((121, 5), (121, 62)); d.slide((121, 5), (121, 62))
        #expect(d.mac.level(.volume) == 1)
        d.slide((121, 62), (121, 55)); #expect(d.mac.level(.volume)! < 1)
    }
    @Test func theBottomEdgeSteps() {
        let d = Desk(); d.hold(); d.slide((30, 3), (70, 3))
        #expect(d.mac.log.count >= 5 && d.mac.log.allSatisfy { $0 == "seek forward" })
        #expect(d.scene.value?.reading == .steps(.seek, d.mac.log.count))
    }
    @Test func buttonsAndShapesDoWhatWasChosen() {
        let d = Desk(); d.hold(); d.tap(10, 74); d.tap(120, 74)
        #expect(d.mac.log == ["Previous track", "Open Mission Control"])
        let points = PadBook.starter.shapes.first { $0.id == "Zigzag" }!.samples[0]
        for (i, p) in points.enumerated() { d.touch(p.x + 40, p.y + 20, i == 0 ? .began : .touching) }
        #expect(d.scene.value?.trail.isEmpty == false)
        d.touch(0, 0, .ended)
        #expect(d.mac.log.last == "Turn the display off"); #expect(d.scene.value?.trail == [])
    }
    @Test func anAppGetsItsOwnPad() {
        var book = PadBook.starter; book.apps["com.example.film"] = book.pads[1].id
        let d = Desk(book: book); d.front.bundleIdentifier = "com.example.film"; d.hold()
        #expect(d.scene.value?.pad.name == "Film night")
        d.tap(10, 74); #expect(d.mac.log == ["Play or pause"])
        d.letGo(); d.front.bundleIdentifier = "other"; d.hold(); #expect(d.scene.value?.pad.name == "Everyday")
    }
    @Test func theReaderRunsOnlyAroundTheKey() {
        let d = Desk(); d.step(); #expect(!d.touches.isRunning)
        d.hold(); #expect(d.touches.isRunning); d.letGo(); #expect(d.touches.isRunning)
        d.step(PadController.readerLinger + 1); #expect(!d.touches.isRunning)
        #expect(!d.pointer.isActive)
        d.hold(); #expect(d.touches.isRunning)
    }
    @Test func aShortcutWithTheHeldKeyEndsThePad() {
        let d = Desk(); d.hold(); #expect(d.pad.isHeld)
        d.keys.typeSomething(); d.step(); #expect(!d.pad.isHeld)
        d.slide((121, 20), (121, 50)); #expect(d.mac.log.isEmpty)
        d.letGo(); d.hold(); #expect(d.pad.isHeld)
    }
    @Test func anotherModifierEndsItToo() {
        let d = Desk(); d.hold(); d.keys.setOtherModifier(true); d.step(); #expect(!d.pad.isHeld)
        let e = Desk(); e.keys.setOtherModifier(true); e.hold(); #expect(!e.pad.isHeld)
    }
    @Test(arguments: [ReleaseReason.sleep, .lock, .userSwitch]) func theMacGoingAwayGivesEverythingBack(_ reason: ReleaseReason) {
        let d = Desk(); d.hold(); d.slide((121, 20), (121, 40), lift: false)
        #expect(d.pad.gate.mode(at: d.now.value) == .everything)
        d.pad.interrupt(reason)
        #expect(d.pad.gate.mode(at: d.now.value) == .none)
        d.pad.settle(); #expect(!d.pointer.isActive); #expect(!d.touches.isRunning)
        // The key still looks pressed when the Mac comes back. Nothing starts until it was up once.
        let before = d.mac.log.count
        d.slide((121, 20), (121, 50)); #expect(d.mac.log.count == before); #expect(!d.pad.isHeld)
        d.pad.comeBack(from: reason); d.step(); #expect(!d.pad.isHeld)
        d.letGo(); d.hold(); d.slide((121, 20), (121, 30)); #expect(d.mac.log.count > before)
    }
    @Test func aLostTrackpadGivesEverythingBack() {
        let d = Desk(); d.hold(); d.slide((121, 20), (121, 40), lift: false); d.touches.isAlive = false; d.step()
        #expect(!d.pad.isHeld); #expect(d.pad.gate.mode(at: d.now.value) == .none)
    }
    @Test func aTurnedOffTapGivesEverythingBack() {
        let d = Desk(); d.hold(); d.slide((121, 20), (121, 40), lift: false); d.pointer.breakDown()
        #expect(d.pad.gate.mode(at: d.now.value) == .none); #expect(!d.pad.isHeld)
    }
    @Test func strangeDataSwitchesTheReaderOff() {
        let d = Desk()
        for _ in 0..<3 { d.hold(); d.touches.sendBroken(); d.pad.settle(); #expect(!d.pad.isHeld); d.letGo() }
        guard case .unavailable = d.reader.value else { Issue.record("still reading"); return }
        let starts = d.touches.starts; d.hold(); #expect(d.touches.starts == starts); #expect(d.scene.value?.note?.tone == .trouble)
    }
    @Test func withoutATrackpadItSaysSo() {
        let d = Desk(); d.touches.state = .noTrackpad; d.hold(); #expect(d.scene.value?.note?.text == "No trackpad found")
    }
    @Test func checkingAndTeachingChangeNothing() {
        let d = Desk(); d.pad.setChecking(true, pad: PadBook.starter.pads[0].id); d.pad.settle(); d.hold()
        d.slide((121, 20), (121, 50)); d.tap(10, 74); #expect(d.mac.log.isEmpty); #expect(d.scene.value?.note != nil)
        let e = Desk(); e.pad.setRecording(true); e.pad.settle(); e.hold(); e.slide((121, 20), (121, 50)); e.tap(10, 74); #expect(e.mac.log.isEmpty)
    }
    @Test func pausedMeansNothingRuns() {
        let d = Desk(); d.hold(); d.pad.setOn(false); d.pad.settle(); #expect(!d.pad.isHeld); #expect(!d.touches.isRunning)
        d.step(); d.slide((121, 20), (121, 50)); #expect(d.mac.log.isEmpty)
    }
    @Test func stoppingReturnsWithThePadGivenBack() {
        let d = Desk(); d.hold(); d.slide((121, 20), (121, 40), lift: false); d.pad.stop()
        #expect(d.pad.gate.mode(at: d.now.value) == .none); #expect(!d.pointer.isActive); #expect(!d.touches.isRunning)
    }
    @Test func missingRightsAreSaidPlainly() {
        let mac = RehearsalMac(); mac.answer = .needsAccessibility
        let d = Desk(mac: mac); d.hold(); d.tap(10, 74); #expect(d.scene.value?.note?.tone == .trouble)
        let none = Desk(mac: RehearsalMac(volume: nil)); none.hold(); none.slide((121, 20), (121, 50))
        #expect(none.mac.log.isEmpty); #expect(none.scene.value?.note?.text == "This sound output has no volume control")
    }
    @Test func rareBrokenFramesDoNotAddUpOverDays() {
        let d = Desk()
        for _ in 0..<5 { d.hold(); d.touches.sendBroken(); d.pad.settle(); d.letGo(); d.step(1); d.hold(); d.letGo(); d.step(1) }
        d.hold(); #expect(d.reader.value != .off)
        if case .unavailable = d.reader.value { Issue.record("one odd frame a day switched the trackpad off for good") }
        for _ in 0..<3 { d.touches.sendBroken() }; d.pad.settle()
        guard case .unavailable = d.reader.value else { Issue.record("three in one go have to switch it off"); return }
    }
    @Test func oddFramesBetweenGoodHoldsDoNotAddUp() {
        let d = Desk()
        for _ in 0..<4 { d.hold(); d.step(0.2); d.letGo(); d.touches.sendBroken(); d.pad.settle(); d.step(1) }
        if case .unavailable = d.reader.value { Issue.record("odd frames between good holds added up") }
        for _ in 0..<3 { d.touches.sendBroken() }; d.pad.settle()
        guard case .unavailable = d.reader.value else { Issue.record("three in a row have to switch it off"); return }
    }
    @Test func pressingTheTrackpadInTheMiddleIsAClickNotADrawing() {
        let d = Desk(); d.hold(); d.touch(60, 40, .began); for i in 1...5 { d.touch(60 + Double(i) * 3, 40) }
        #expect(d.pad.gate.mode(at: d.now.value) == .movement)
        d.keys.setMouseButton(true); d.step()
        #expect(d.pad.gate.mode(at: d.now.value) == .none); #expect(d.scene.value?.trail.isEmpty == true)
        for i in 1...5 { d.touch(80, 40 + Double(i) * 3) }; #expect(d.pad.gate.mode(at: d.now.value) == .none)
        d.touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: [])); d.pad.settle(); #expect(d.mac.log.isEmpty)
    }
    @Test func oldNewsLeaveTheDisplay() {
        let d = Desk(); d.hold(); d.slide((121, 20), (121, 50)); #expect(d.scene.value?.reading != nil)
        for _ in 0..<10 { d.step(0.1) }; #expect(d.scene.value?.reading != nil)
        for _ in 0..<6 { d.step(0.1) }; #expect(d.scene.value?.reading == nil); #expect(d.scene.value?.isShown == true)
        d.tap(10, 74); #expect(d.scene.value?.pressed == 0)
        for _ in 0..<16 { d.step(0.1) }; #expect(d.scene.value?.pressed == nil); #expect(d.scene.value?.note == nil)
    }
    @Test func theTimerLooksByItself() async throws {
        let d = Desk(); let start = ProcessInfo.processInfo.systemUptime, now = d.now
        _ = start; d.pad.start(); d.keys.set(down: true); now.value += 0.1
        for _ in 0..<100 where !d.pad.isHeld { try await Task.sleep(for: .milliseconds(10)) }
        #expect(d.pad.isHeld)
        d.keys.set(down: false)
        for _ in 0..<100 where d.pad.isHeld { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!d.pad.isHeld); d.pad.stop()
    }
}

/// A Mac that does not answer.
final class StuckMac: MacControlling, @unchecked Sendable {
    let entered = DispatchSemaphore(value: 0), answer = DispatchSemaphore(value: 0), log = Box<[String]>([])
    let level: Bool
    init(stuckOnLevel: Bool) { level = stuckOnLevel }
    private func hang(_ s: String) { log.value += [s]; entered.signal(); _ = answer.wait(timeout: .now() + 5) }
    func level(_ which: Level) -> Double? { if level { hang("level") }; return 0.5 }
    func setLevel(_ which: Level, to value: Double) -> Outcome { log.value += ["set"]; return .done }
    func seek(forward: Bool) -> Outcome { .done }
    func arrow(_ direction: ArrowKey) -> Outcome { .done }
    func perform(_ action: PadAction) -> Outcome { hang("action"); return .notPossible("late") }
}
@Suite struct StuckMacTests {
    @Test(arguments: [false, true]) func theTrackpadComesBackWhenMacOSDoesNotAnswer(onLevel: Bool) throws {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), pointer = RehearsalPointer(), mac = StuckMac(stuckOnLevel: onLevel), now = Box(100.0), scene = Box<PadScene?>(nil)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: pointer, mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { scene.value = $0 })
        func step(_ dt: Double = 0.01) { now.value += dt; pad.look() }
        func send(_ x: Double, _ y: Double, _ phase: Touch.Phase?) { step(); touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase.map { [Touch(id: 1, phase: $0, position: Point(x / 125, y / 77), majorAxis: 9)] } ?? [])) }
        keys.set(down: true); step(); #expect(pointer.isActive)
        if onLevel { send(121, 20, .began); for i in 1...10 { send(121, 20 + Double(i), .touching) } } else { send(10, 74, .began); send(0, 0, nil) }
        #expect(mac.entered.wait(timeout: .now() + 2) == .success)
        let start = ContinuousClock.now
        keys.set(down: false); step(); #expect(!pad.isHeld); step(0.5); #expect(!pointer.isActive)
        #expect(ContinuousClock.now - start < .seconds(2), "the pad waited for macOS")
        // The next hold works, and what was asked for before does not happen late.
        keys.set(down: true); step(); #expect(pad.isHeld); step(); #expect(scene.value?.isShown == true)
        send(10, 74, .began); send(0, 0, nil); pad.look(); step(1); pad.stop()
        let before = mac.log.value; for _ in 0..<4 { mac.answer.signal() }; pad.settle()
        #expect(mac.log.value == before); #expect(scene.value?.note?.text != "late")
    }
    @Test func aSlideBeforeTheVolumeIsKnownStillCounts() {
        let d = Desk(); d.hold(); d.slide((121, 20), (121, 50)); #expect(d.mac.log.last?.hasPrefix("volume ") == true)
    }
}

/// Answers when it is told to.
final class SlowMac: MacControlling, @unchecked Sendable {
    let entered = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0), sets = Box<[Double]>([]), reads = Box<[Double]>([0.5])
    let waitsOnRead: Bool, waitsOnSet: Bool
    init(read: Bool = false, set: Bool = false) { waitsOnRead = read; waitsOnSet = set }
    private func pause() { entered.signal(); _ = go.wait(timeout: .now() + 5) }
    func level(_ which: Level) -> Double? { if waitsOnRead { pause() }; let r = reads.value; if r.count > 1 { reads.value.removeFirst() }; return r[0] }
    func setLevel(_ which: Level, to value: Double) -> Outcome { if waitsOnSet { pause() }; sets.value += [value]; return .done }
    func seek(forward: Bool) -> Outcome { .done }
    func arrow(_ direction: ArrowKey) -> Outcome { .done }
    func perform(_ action: PadAction) -> Outcome { pause(); return .notPossible("late") }
}
/// The pad with a clock of its own and no waiting for effects.
final class SlowDesk {
    let keys = RehearsalKeys(), touches = RehearsalTouches(), mac: SlowMac, now = Box(100.0), scene = Box<PadScene?>(nil)
    let pad: PadController
    init(_ mac: SlowMac) {
        self.mac = mac; let now = now, scene = scene
        pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { scene.value = $0 })
    }
    func step(_ dt: Double = 0.01) { now.value += dt; pad.look() }
    func key(_ down: Bool) { keys.set(down: down); step() }
    func touch(_ x: Double, _ y: Double, _ phase: Touch.Phase = .touching) {
        step()
        touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, y / 77), majorAxis: 9)]))
        pad.look()
    }
}
@Suite struct SlowMacTests {
    @Test func aSlowOutputStillEndsWhereTheDisplaySays() {
        let d = SlowDesk(SlowMac(set: true)); d.key(true); d.touch(121, 20, .began); d.pad.settle()
        for i in 1...10 { d.touch(121, 20 + Double(i)) }
        #expect(d.mac.entered.wait(timeout: .now() + 2) == .success)
        // The first change is still on its way while the finger goes on and rests.
        for i in 11...30 { d.touch(121, 20 + Double(i)) }
        for _ in 0..<40 { d.touch(121, 50) }
        for _ in 0..<50 { d.mac.go.signal() }; d.pad.settle()
        guard case .level(_, let shown) = d.scene.value?.reading else { Issue.record("no reading"); return }
        #expect(d.mac.sets.value.last == shown); #expect(d.mac.sets.value.count < 10)
    }
    @Test func aLevelFromAnEarlierHoldIsNotSetLate() {
        let d = SlowDesk(SlowMac(set: true)); d.key(true); d.touch(121, 20, .began); d.pad.settle()
        for i in 1...20 { d.touch(121, 20 + Double(i)) }
        #expect(d.mac.entered.wait(timeout: .now() + 2) == .success)
        d.key(false); d.step(1); d.key(true); d.step()
        for _ in 0..<50 { d.mac.go.signal() }; d.pad.settle()
        #expect(d.mac.sets.value.count == 1)
    }
    @Test func whatTheOwnQueueCouldNotDoInTimeIsLeftOut() {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), mac = RehearsalMac(), now = Box(100.0), busy = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in },
                                onEvents: { if $0.contains(.shown) { busy.signal(); _ = go.wait(timeout: .now() + 5) } })
        keys.set(down: true); pad.look(); #expect(busy.wait(timeout: .now() + 2) == .success)
        for phase in [Touch.Phase.began, .ended] {
            now.value += 0.02
            touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(10 / 125, 74 / 77), majorAxis: 9)]))
        }
        now.value += 1; go.signal(); pad.settle()
        #expect(mac.log.isEmpty)
    }
    @Test func aLevelIsNotSetLongAfterTheKeyIsUp() {
        let d = SlowDesk(SlowMac(set: true)); d.key(true); d.touch(121, 20, .began); d.pad.settle()
        for i in 1...20 { d.touch(121, 20 + Double(i)) }
        #expect(d.mac.entered.wait(timeout: .now() + 2) == .success)
        d.key(false); d.step(1)
        for _ in 0..<50 { d.mac.go.signal() }; d.pad.settle()
        #expect(d.mac.sets.value.count == 1)
    }
    @Test func whatTheFingerDidBeforeTheVolumeWasKnownCounts() {
        let d = SlowDesk(SlowMac(read: true)); d.key(true); d.touch(121, 20, .began)
        #expect(d.mac.entered.wait(timeout: .now() + 2) == .success)
        for i in 1...20 { d.touch(121, 20 + Double(i)) }; #expect(d.mac.sets.value.isEmpty)
        d.mac.go.signal(); d.pad.settle()
        #expect((d.mac.sets.value.last ?? 0) > 0.55)
    }
    @Test func aLateAnswerIsNotShownInTheNextHold() {
        let d = SlowDesk(SlowMac()); d.key(true); d.touch(10, 74, .began); d.touch(0, 0, .ended)
        #expect(d.mac.entered.wait(timeout: .now() + 2) == .success)
        d.key(false); d.step(0.05); d.key(true); d.step()
        d.mac.go.signal(); d.pad.settle(); #expect(d.scene.value?.isShown == true); #expect(d.scene.value?.note == nil)
        d.touch(10, 74, .began); d.touch(0, 0, .ended); d.mac.go.signal(); d.pad.settle(); #expect(d.scene.value?.note?.text == "late")
    }
    @Test func anOldLookAtTheVolumeIsNotUsed() {
        let d = SlowDesk(SlowMac(read: true)); d.mac.reads.value = [0.1, 0.8]
        d.key(true); d.touch(121, 20, .began)
        #expect(d.mac.entered.wait(timeout: .now() + 2) == .success)
        d.touch(0, 0, .ended); d.key(false); d.step(0.5); d.key(true); d.touch(121, 20, .began); d.step()
        for _ in 0..<50 { d.mac.go.signal() }; d.pad.settle()
        #expect(d.scene.value?.reading == .level(.volume, 0.8))
    }
}
