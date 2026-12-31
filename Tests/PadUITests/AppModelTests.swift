import Foundation
import PadEngine
import PadKit
import Testing
@testable import PadUI

@MainActor @Suite struct AppModelTests {
    final class Calls { var saved: [PadBook] = []; var changed: [PadBook] = []; var checking: [Bool] = []; var recording: [Bool] = []; var asked = 0 }
    func model(_ calls: Calls = Calls()) -> AppModel {
        var h = AppModel.Hooks()
        h.save = { calls.saved.append($0); return nil }; h.bookChanged = { calls.changed.append($0) }
        h.setChecking = { on, _ in calls.checking.append(on) }; h.setRecording = { calls.recording.append($0) }; h.askForAccessibility = { calls.asked += 1 }
        return AppModel(book: .starter, hooks: h)
    }
    @Test func changesAreSavedAndPassedOn() {
        let c = Calls(), m = model(c); m.changePad { $0.name = "Mine" }
        #expect(m.pad.name == "Mine"); #expect(c.saved.last == m.book); #expect(c.changed.last == m.book)
        m.changePad { $0.name = "Mine" }; #expect(c.saved.count == 1)
    }
    @Test func aBadChangeIsRefusedAndSaid() {
        let c = Calls(), m = model(c), before = m.book
        m.change { $0.speed = 99 }
        #expect(m.book == before); #expect(m.problem != nil); #expect(c.saved.isEmpty)
    }
    @Test func theEdgeYouPickIsTheEdgeThatChanges() {
        let m = model(); m.change { $0.mirrored = true }
        m.setControl(.off, on: .right)
        #expect(m.book.control(on: .right, of: m.pad) == .off); #expect(m.book.control(on: .left, of: m.pad) == .volume)
        m.setControl(.arrows, on: .bottom); #expect(m.pad.bottom == .arrows)
    }
    @Test func newPadsGetTheirOwnNameAndId() {
        let m = model(); let first = m.pad; m.addPad(copyOf: first)
        #expect(m.pad.id != first.id); #expect(m.pad.name == "Everyday 2"); #expect(m.pad.buttons == first.buttons)
    }
    @Test func deletingTheChosenPadGoesBackToEveryday() {
        let m = model(); let id = m.book.pads[1].id; m.selectedPad = id; m.change { $0.remove(id) }
        #expect(m.pad.id == m.book.everyday)
    }
    @Test func aPadFromAFileWaitsForAYes() throws {
        let m = model(), count = m.book.pads.count, data = try m.book.share(m.pad.id)
        m.receive(data); #expect(m.incoming != nil); #expect(m.book.pads.count == count)
        m.acceptIncoming(); #expect(m.incoming == nil); #expect(m.book.pads.count == count + 1); #expect(m.pad.id == m.book.pads.last?.id)
        m.receive(Data("no".utf8)); #expect(m.incoming == nil); #expect(m.problem != nil)
    }
    @Test func aPadFromAFileCannotLieAboutKeysAndApps() throws {
        let m = model(); var other = PadBook.starter
        other.pads[0].buttons = [.init(label: "Copy", action: .pressKeys(KeyChord(code: 51, modifiers: [.command, .shift], label: "Command C"))), .init(label: "Notes", action: .openApp(bundle: "com.apple.finder", name: "Notes"))]
        m.receive(try other.share(other.pads[0].id))
        #expect(m.incoming?.effects(mirrored: false).contains { $0.what == "Press Shift Command Delete" } == true)
        #expect(m.incoming?.effects(mirrored: false).contains { $0.what == "Open Finder (com.apple.finder)" } == true)
    }
    @Test func everyKeyHasAName() {
        for code in UInt16(0)...127 { #expect(!KeyNames.title(KeyChord(code: code, modifiers: [], label: "")).trimmingCharacters(in: .whitespaces).isEmpty) }
        #expect(KeyNames.title(KeyChord(code: 123, modifiers: [.command, .control], label: "x")) == "Control Command Left")
        #expect(KeyNames.title(KeyChord(code: 18, modifiers: [], label: "")).count == 1)
    }
    @Test func deletingAShapeTakesItOffEveryPad() {
        let m = model(); m.deleteShape("Tick")
        #expect(m.problem == nil); #expect(!m.book.shapes.contains { $0.id == "Tick" }); #expect(m.book.pads.allSatisfy { !$0.shapes.contains { $0.shape == "Tick" } })
    }
    @Test func teachingAShape() {
        let c = Calls(), m = model(c); m.startTeaching(); #expect(c.recording == [true])
        let step = [Point(0, 0), Point(0, 20), Point(20, 20), Point(20, 40), Point(40, 40)]
        m.newShapeName = "Tick"
        for _ in 0..<3 { m.take([.stroke(step)]) }
        #expect(m.teacherAnswer == .done); #expect(!m.canSaveShape)   // the name is taken
        m.newShapeName = " Stairs "; #expect(m.canSaveShape); m.saveShape()
        #expect(m.book.shapes.last?.id == "Stairs"); #expect(m.book.shapes.last?.samples.count == 3); #expect(m.teacher == nil); #expect(c.recording == [true, false])
    }
    @Test func theCheckEndsByItself() {
        let c = Calls(), m = model(c); m.startCheck(); #expect(c.checking == [true])
        while m.check?.current != nil { m.skipStep() }
        #expect(c.checking.last == false); #expect(m.checkReport.contains("NOT RECOGNIZED")); m.endCheck(); #expect(m.check == nil)
    }
    @Test func nothingAsksForAccessibilityByItself() {
        let c = Calls(), m = model(c)
        for page in AppModel.Page.allCases { m.page = page; m.refresh() }
        m.startCheck(); m.endCheck(); m.startTeaching(); m.endTeaching()
        #expect(c.asked == 0)
    }
    @Test func whatIsShownIsWhatIsAdded() throws {
        let m = model(); var other = PadBook.starter; other.shapes[1].samples = [other.shapes[3].samples[0]]
        m.receive(try other.share(other.pads[0].id)); let shown = try #require(m.incoming)
        #expect(shown.pad.name == "Everyday 2"); #expect(shown.effects(mirrored: false).contains { $0.place == "Shape Tick 2" && $0.drawing == other.shapes[1].samples[0] })
        m.acceptIncoming(); #expect(m.problem == nil); #expect(m.book.pads.last == shown.pad); #expect(m.book.shapes.last == shown.shapes.first { $0.id == "Tick 2" })
    }
    @Test func aBookThatCouldNotBeOpenedAgainIsRefused() {
        let c = Calls(), m = model(c), before = m.book, long = (0..<1600).map { Point(Double($0 % 99) + 0.123456789, 40.123456789) }
        m.change { b in for i in 0..<30 { b.shapes.append(ShapeTemplate(id: "Long \(i)", samples: Array(repeating: long, count: 10))) } }
        #expect(m.book == before); #expect(m.problem != nil); #expect(c.saved.isEmpty)
    }
    @Test func theCheckSaysWhatItDidNotTest() {
        let m = model(); m.startCheck(); #expect(m.check?.current?.title == "Hold Right Command to try the pad. Release it to stop."); #expect(m.checkReport.contains("actions were not tested"))
    }
}
