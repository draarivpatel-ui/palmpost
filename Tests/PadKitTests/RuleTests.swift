import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

@Suite struct ControllerRuleTests {
    @Test func everyReasonNeedsItsOwnWayBack() {
        let d = Desk(); d.pad.interrupt(.lock); d.pad.interrupt(.userSwitch); d.pad.settle()
        func triesToHold() -> Bool { d.letGo(); d.hold(); return d.pad.isHeld }
        #expect(!triesToHold()); d.pad.comeBack(from: .userSwitch); #expect(!triesToHold())
        #expect(!d.touches.isRunning)
        d.pad.comeBack(from: .lock); d.step()
        // The key was pressed before the unlock. It has to come up first.
        #expect(!d.pad.isHeld); #expect(triesToHold())
        // Whoever clicks in the menu is there.
        d.pad.interrupt(.lock); #expect(!triesToHold()); d.pad.comeBack(); #expect(triesToHold())
    }
    @Test func whatWasTypedOnTheLockScreenIsNotAShortcut() {
        let d = Desk(); d.step(); d.pad.interrupt(.lock); d.pad.settle(); for _ in 0..<5 { d.keys.typeSomething(); d.step() }
        d.pad.comeBack(from: .lock); d.step(); d.hold(); #expect(d.pad.isHeld)
    }
    @Test func anotherAppInFrontEndsTheHold() {
        let d = Desk(); d.front.bundleIdentifier = "a"; d.hold(); #expect(d.pad.isHeld)
        d.front.bundleIdentifier = "b"; d.step(); #expect(!d.pad.isHeld)
        d.step(); #expect(!d.pad.isHeld); d.letGo(); d.hold(); d.tap(10, 74); #expect(d.mac.log == ["Previous track"])
    }
    @Test func anActionThatWaitedWhileTheAppChangedIsDropped() {
        // No look at the key in between: only the check in the moment of doing it can notice.
        let keys = RehearsalKeys(), touches = RehearsalTouches(), front = RehearsalFrontApp("a"), mac = SlowMac(), now = Box(100.0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: front, clock: { now.value }), onScene: { _ in })
        keys.set(down: true); now.value += 0.01; pad.look()
        for x in [10.0, 40.0] { for phase in [Touch.Phase.began, .ended] {
            now.value += 0.01
            touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, 74 / 77), majorAxis: 9)]))
        }; if x == 10 { #expect(mac.entered.wait(timeout: .now() + 2) == .success) } }
        pad.look(); front.bundleIdentifier = "b"; mac.go.signal(); mac.go.signal(); pad.settle()
        #expect(mac.entered.wait(timeout: .now()) == .timedOut, "the second action was carried out")
        pad.stop()
    }
    @Test func afterAPauseTheKeyHasToComeUpFirst() {
        let d = Desk(); d.hold(); d.pad.setOn(false); d.step(); d.pad.setOn(true); d.step(); #expect(!d.pad.isHeld)
        d.letGo(); d.hold(); #expect(d.pad.isHeld)
    }
    @Test func theDisplayDoesNotClaimWhatWasDropped() {
        let front = RehearsalFrontApp("a"), keys = RehearsalKeys(), touches = RehearsalTouches(), mac = RehearsalMac(), now = Box(100.0), scene = Box<PadScene?>(nil), busy = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: front, clock: { now.value }), onScene: { scene.value = $0 },
                                onEvents: { if $0.contains(.shown) { busy.signal(); _ = go.wait(timeout: .now() + 5) } })
        keys.set(down: true); pad.look(); #expect(busy.wait(timeout: .now() + 2) == .success)
        for phase in [Touch.Phase.began, .ended] {
            now.value += 0.02
            touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(10 / 125, 74 / 77), majorAxis: 9)]))
        }
        front.bundleIdentifier = "b"; go.signal(); pad.settle()
        #expect(mac.log.isEmpty); #expect(scene.value?.note == nil); #expect(scene.value?.pressed == nil); pad.stop()
    }
    @Test func anOldAnswerAboutTheVolumeIsNotUsedForTheNextSlide() {
        let d = SlowDesk(SlowMac(read: true)); d.mac.reads.value = [0.1, 0.8]; d.key(true)
        d.touch(121, 20, .began); #expect(d.mac.entered.wait(timeout: .now() + 2) == .success); d.touch(0, 0, .ended)
        d.touch(121, 20, .began); d.mac.go.signal(); #expect(d.mac.entered.wait(timeout: .now() + 2) == .success); d.pad.look()
        #expect(d.scene.value?.reading == nil); d.mac.go.signal(); d.pad.settle(); #expect(d.scene.value?.reading == .level(.volume, 0.8)); d.pad.stop()
    }
    @Test func aSlideIsAsOldAsItsFingerNotAsTheQueue() {
        // The pad queue is late by 0.2 s, and the answer about the volume by another 0.15 s. Together that is too late.
        let keys = RehearsalKeys(), touches = RehearsalTouches(), mac = SlowMac(read: true), now = Box(100.0), stops = Box(0), at = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { now.value }), onScene: { _ in }, onEvents: { events in
            let isSlide = events.contains { if case .slide = $0 { true } else { false } }
            guard stops.value == 0 && events.contains(.zone(.edge(.right))) || stops.value == 1 && isSlide else { return }
            stops.value += 1; at.signal(); _ = go.wait(timeout: .now() + 5)
        })
        func finger(_ y: Double?, _ phase: Touch.Phase = .touching) {
            touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: y.map { [Touch(id: 1, phase: phase, position: Point(121 / 125, $0 / 77), majorAxis: 9)] } ?? []))
        }
        keys.set(down: true); pad.look(); finger(20, .began)
        #expect(at.wait(timeout: .now() + 2) == .success); #expect(mac.entered.wait(timeout: .now() + 2) == .success)
        now.value += 0.06
        for i in 1...6 { finger(20 + Double(i)) }
        now.value += 0.2; go.signal(); #expect(at.wait(timeout: .now() + 2) == .success)
        now.value += 0.15; mac.go.signal(); Thread.sleep(forTimeInterval: 0.05)
        keys.set(down: false); finger(nil); go.signal(); pad.settle()
        #expect(mac.sets.value.isEmpty); pad.stop()
    }
    @Test func theGuardWaitsForTheLiftOfACancelledTapAndThenLeaves() {
        let d = Desk(); d.hold(); d.touch(10, 74, .began); d.keys.set(down: false); d.step(0.02); #expect(!d.pad.isHeld)
        for _ in 0..<8 { d.step(0.05) }
        d.touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: [])); d.step(0.3)
        var filter = EventFilter(gate: d.pad.gate)
        #expect(d.pointer.isActive); #expect(filter.keeps(.down(.left), at: d.now.value) == true); #expect(filter.keeps(.up(.left), at: d.now.value) == true); #expect(d.mac.log.isEmpty)
        d.step(0.2); #expect(!d.pointer.isActive)
        // A finger that stays down is no tap. Nobody waits for it.
        d.hold(); d.touch(10, 74, .began); d.letGo(); for _ in 0..<12 { d.step(0.05) }; #expect(!d.pointer.isActive)
    }
    @Test func onlyTheCheckKeepsScrollingAndClicksInTheMiddleAway() {
        for checks in [true, false] {
            let d = Desk(); if checks { d.pad.setChecking(true, pad: PadBook.starter.everyday); d.pad.settle() }
            d.hold(); d.tap(60, 40); var filter = EventFilter(gate: d.pad.gate)
            func keptAll() -> [Bool] { [EventFilter.Kind.move, .scroll, .down(.left), .up(.left), .down(.right), .up(.right)].map { filter.keeps($0, at: d.now.value) } }
            #expect(keptAll() == Array(repeating: checks, count: 6))
            // The check ends with the release. What the fingers did a moment before still does not reach the Mac.
            d.letGo(); d.pad.setChecking(false); d.step(0.1); #expect(keptAll() == Array(repeating: checks, count: 6)); #expect(d.pointer.isActive == true)
            d.step(0.3); #expect(keptAll() == Array(repeating: false, count: 6))
        }
    }
    @Test func theCheckGivesEverythingBackWhenNobodyLooksAtTheKey() {
        let d = Desk(); d.pad.setChecking(true, pad: PadBook.starter.everyday); d.pad.settle(); d.hold()
        #expect(d.pad.gate.mode(at: d.now.value) == .sealed); #expect(d.pad.gate.mode(at: d.now.value + PadSession.captureSlice + 0.01) == .none)
        d.pad.interrupt(.lock); #expect(d.pad.gate.mode(at: d.now.value) == .none)
    }
    @Test func aFinishedCheckDoesNotEndEveryNewHold() {
        let d = Desk(); d.pad.setChecking(true, pad: PadBook.starter.everyday); d.pad.settle(); d.pad.setChecking(false); d.pad.settle(); d.hold(); #expect(d.pad.isHeld)
        // The open window says it again with every event.
        for _ in 0..<3 { d.pad.setChecking(false); d.pad.setRecording(false); d.step() }
        #expect(d.pad.isHeld); d.tap(10, 74); #expect(d.mac.log == ["Previous track"])
    }
    @Test func aCheckThatBeginsWhileTheKeyIsDownNeedsAFreshPress() {
        let d = Desk(); d.hold(); d.pad.setChecking(true, pad: PadBook.starter.everyday); d.step(); #expect(!d.pad.isHeld)
        d.letGo(); d.hold(); #expect(d.pad.isHeld)
    }
    @Test func aLookWithAFrameNeverProlongsAHold() {
        let d = Desk(); d.hold()
        for i in 0..<60 { d.now.value += 0.01; d.touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: [Touch(id: 1, phase: i == 0 ? .began : .touching, position: Point(0.97, 0.3 + Double(i) / 200), majorAxis: 9)])) }
        #expect(!d.pad.isHeld); #expect(d.pad.gate.mode(at: d.now.value) == .none)
    }
}

@Suite struct StoreRuleTests {
    @Test func aFileThatIsTooLargeNeverReplacesAGoodOne() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("palmpost-test-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: f) }
        let store = BookStore(folder: f); #expect(store.save(.starter) == nil)
        var book = PadBook.starter; let long = (0..<1600).map { Point(Double($0 % 99) + 0.123456789, 40.123456789) }
        for i in 0..<30 { book.shapes.append(ShapeTemplate(id: "Long \(i)", samples: Array(repeating: long, count: 10))) }
        #expect(store.save(book) != nil); #expect(BookStore(folder: f).load().book == .starter)
    }
    @Test func anUnreadableFileThatCannotBeMovedIsNotOverwritten() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("palmpost-test-\(UUID().uuidString)"), files = FileManager.default
        defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path); try? files.removeItem(at: f) }
        try files.createDirectory(at: f, withIntermediateDirectories: true); let file = f.appendingPathComponent("pads.json")
        try Data("{ broken".utf8).write(to: file); try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: f.path)
        let store = BookStore(folder: f), loaded = store.load(); #expect(loaded.problem?.contains("still in") == true)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
        #expect(store.save(.starter) != nil); #expect(try String(contentsOf: file, encoding: .utf8) == "{ broken")
    }
}
