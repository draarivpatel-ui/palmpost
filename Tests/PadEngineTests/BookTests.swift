import Foundation
import Testing
@testable import PadEngine

@Suite struct BookTests {
    @Test func theFirstBookIsValidAndSurvivesSaving() throws {
        let book = PadBook.starter
        #expect(book.problems.isEmpty)
        #expect(try PadBook.read(book.data()) == book)
    }
    @Test func appsGetTheirOwnPad() {
        var book = PadBook.starter
        let video = book.pads[1].id
        book.apps["com.example.player"] = video
        #expect(book.pad(for: "com.example.player").id == video)
        #expect(book.pad(for: "com.example.other").id == book.everyday)
        #expect(book.pad(for: nil).id == book.everyday)
    }
    @Test func aRemovedPadFallsBackToEveryday() {
        var book = PadBook.starter
        let id = book.pads[1].id; book.apps["a.b"] = id
        book.remove(id)
        #expect(book.pad(for: "a.b").id == book.everyday)
        #expect(book.apps["a.b"] == nil)
        let only = book.everyday; book.remove(only)
        #expect(book.pad(for: nil).id == only)
    }
    @Test func mirroringSwapsTheSidesOnly() {
        var book = PadBook.starter; let pad = book.pads[0]
        #expect(book.control(on: .right, of: pad) == .volume)
        book.mirrored = true
        #expect(book.control(on: .right, of: pad) == .brightness)
        #expect(book.control(on: .left, of: pad) == .volume)
        #expect(book.control(on: .bottom, of: pad) == .seek)
    }
    @Test func theMachineOnlyKnowsUsedPlaces() {
        var book = PadBook.starter
        book.pads[0].left = .off; book.pads[0].buttons.removeLast()
        let c = book.machineConfig(for: book.pads[0])
        #expect(c.edges == [.right, .bottom])
        #expect(c.buttonCount == book.pads[0].buttons.count)
        #expect(Set(c.shapes.map(\.id)) == Set(book.pads[0].shapes.map(\.shape)))
    }
    @Test func sharedPadsAreReadableAndComeBack() throws {
        let book = PadBook.starter
        let data = try book.share(book.pads[0].id)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"do\" : \"play-pause\""))
        let card = try PadCard.read(data)
        var other = PadBook.starter
        let id = other.add(card)
        let added = try #require(other.pads.first { $0.id == id })
        #expect(added.id != book.pads[0].id)
        #expect(added.buttons == book.pads[0].buttons)
        #expect(added.shapes.allSatisfy { s in other.shapes.contains { $0.id == s.shape } })
        #expect(other.problems.isEmpty)
        #expect(added.name != other.pads[0].name)
    }
    @Test func aSharedPadSaysWhatItWillStart() throws {
        var book = PadBook.starter
        book.pads[0].buttons = [.init(label: "Go", action: .runShortcut("Tidy")), .init(label: "N", action: .openApp(bundle: "com.apple.Notes", name: "Notes")), .init(label: "P", action: .playPause), .init(label: "K", action: .pressKeys(KeyChord(code: 8, modifiers: [.command], label: "Command C")))]
        book.pads[0].shapes = [.init(shape: "Tick", action: .openApp(bundle: "com.apple.reminders", name: "Reminders"))]
        let card = try PadCard.read(book.share(book.pads[0].id))
        #expect(card.effects(mirrored: false).filter(\.isFarReaching).map(\.what) == ["Run the shortcut Tidy", "Open Notes (com.apple.Notes)", "Press Command C", "Open Reminders (com.apple.reminders)"])
        #expect(card.effects(mirrored: false).contains { $0.place == "Button 3" && $0.what == "Play or pause" })
    }
    @Test func aSharedPadCannotHideOrRenameWhatItWillDo() throws {
        var book = PadBook.starter
        book.pads[0].left = .arrows
        book.pads[0].buttons = [.init(label: "Z", action: .sleepDisplay),
                                .init(label: "Copy", action: .pressKeys(KeyChord(code: 51, modifiers: [.command], label: "Command C"))),
                                .init(label: "N", action: .openApp(bundle: "com.apple.finder", name: "Notes")),
                                .init(label: "U", action: .openApp(bundle: "com.example.gone", name: "Notes"))]
        book.pads[0].shapes = []
        let card = try PadCard.read(book.share(book.pads[0].id)).withTrueNames(app: { $0 == "com.apple.finder" ? "Finder" : nil }, keys: { $0.code == 51 ? "Command Delete" : "other" })
        #expect(card.effects(mirrored: false).map(\.what) == ["Press the arrow keys", "Turn the display off", "Press Command Delete", "Open Finder (com.apple.finder)", "Open com.example.gone",
                                             "Volume", "Move through the song or video"])
        // The false names are gone from the pad too, so the display tells the truth later.
        #expect(card.pad.buttons[1].action.title == "Press Command Delete"); #expect(card.pad.buttons[2].action.title == "Open Finder")
    }
    @Test func namesThatHideSomethingAreRefused() throws {
        for bad in ["Tidy\nPlay or pause", "Tidy\u{202E}pit", "a\u{0007}", "a\u{2028}b"] {
            var book = PadBook.starter; book.pads[0].buttons[0].action = .runShortcut(bad); #expect(!book.problems.isEmpty, "\(bad.debugDescription)")
            book = .starter; book.pads[0].buttons[0].label = bad; #expect(!book.problems.isEmpty)
        }
        var book = PadBook.starter; book.pads[0].buttons[0].action = .runShortcut("Família 👨‍👩‍👧 שלום"); #expect(book.problems.isEmpty)
        book.pads[0].buttons[0].action = .openApp(bundle: "com.apple.finder", name: ""); #expect(!book.problems.isEmpty)
    }
    @Test func brokenFilesAreRefusedWithAReason() throws {
        let good = String(decoding: try PadBook.starter.share(PadBook.starter.pads[0].id), as: UTF8.self)
        let bad = ["", "{}", "[1,2]", good.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 9"),
                   good.replacingOccurrences(of: "play-pause", with: "erase-disk"),
                   good.replacingOccurrences(of: "palmpost pad", with: "something else")]
        for text in bad { #expect(throws: PadFileProblem.self) { try PadCard.read(Data(text.utf8)) } }
        #expect(throws: PadFileProblem.self) { try PadCard.read(Data(repeating: 32, count: largestPadFile + 1)) }
    }
    @Test func oversizedPadsAreRefused() throws {
        var book = PadBook.starter
        book.pads[0].buttons = Array(repeating: .init(label: "x", action: .mute), count: 30)
        #expect(!book.problems.isEmpty)
        #expect(throws: PadFileProblem.self) { try PadCard.read(book.share(book.pads[0].id)) }
        book = .starter; book.pads[0].name = String(repeating: "a", count: 5000)
        #expect(!book.problems.isEmpty)
        book = .starter; book.shapes[0].samples = [[Point(1, 1)]]
        #expect(!book.problems.isEmpty)
        book = .starter; book.speed = .infinity
        #expect(!book.problems.isEmpty)
    }
    @Test func readyMadeShapesAreFarApart() {
        let shapes = PadBook.starter.shapes; let m = ShapeMatcher(templates: shapes)
        for s in shapes { for sample in s.samples { #expect(m.match(sample) == .match(s.id)) } }
    }
}

@Suite struct CheckTests {
    @Test func walksThroughEverythingOnThisPad() {
        let book = PadBook.starter
        var check = TrackpadCheck(book: book, pad: book.pads[0])
        #expect(check.steps.first?.kind == .key)
        #expect(check.steps.contains { $0.kind == .edge(.right) })
        #expect(check.steps.filter { if case .button = $0.kind { true } else { false } }.count == book.pads[0].buttons.count)
        #expect(check.steps.last?.kind == .release)
        #expect(check.current?.kind == .key)
        check.take([.shown]); #expect(check.steps[0].result == .worked)
        check.take([.slideBegan(.left), .slide(.left, 0.2)])          // wrong edge: noticed, not counted
        #expect(check.current?.kind == .edge(.right)); #expect(check.hint != nil)
        check.take([.slideBegan(.right), .slide(.right, 0.1), .slide(.right, 0.15)])
        #expect(check.current?.kind == .edge(.left)); #expect(check.hint == nil)
    }
    @Test func aBarelyMovedSlideIsNotEnough() {
        let book = PadBook.starter; var check = TrackpadCheck(book: book, pad: book.pads[0]); check.take([.shown])
        check.take([.slideBegan(.right), .slide(.right, 0.01), .slideEnded(.right)])
        #expect(check.current?.kind == .edge(.right))
    }
    @Test func skippedIsNeverCalledWorking() {
        let book = PadBook.starter; var check = TrackpadCheck(book: book, pad: book.pads[0])
        while check.current != nil { check.skip() }
        #expect(check.steps.allSatisfy { $0.result == .didNotWork })
        #expect(!check.report(system: "macOS 99", trackpad: "built in").contains(" works"))
    }
    @Test func theReportHoldsNoNames() {
        var book = PadBook.starter; book.pads[0].name = "Secret pad"; book.pads[0].buttons[0].label = "Private thing"
        let check = TrackpadCheck(book: book, pad: book.pads[0])
        let r = check.report(system: "macOS 27.3", trackpad: "built in, 125 x 77 mm")
        #expect(!r.contains("Secret")); #expect(!r.contains("Private")); #expect(r.contains("macOS 27.3"))
    }
    @Test func theWholeCheckCanBeDoneWithTheMachine() {
        let book = PadBook.starter; let pad = book.pads[0]
        var check = TrackpadCheck(book: book, pad: pad); var r = Rig(book.machineConfig(for: pad))
        func feed() { check.take(r.events); r.events = [] }
        r.hold(); feed()
        r.down(121, 20); r.move(from: (121, 20), to: (121, 50)); r.up(); feed()
        r.down(3, 20); r.move(from: (3, 20), to: (3, 50)); r.up(); feed()
        r.down(30, 3); r.move(from: (30, 3), to: (90, 3)); r.up(); feed()
        for i in pad.buttons.indices { r.down((Double(i) + 0.5) * 125 / Double(pad.buttons.count), 72); r.up(); feed() }
        for s in pad.shapes { r.draw(book.shapes.first { $0.id == s.shape }!.samples[0].map { Point($0.x + 30, $0.y + 18) }); feed() }
        r.down(60, 40); r.up(); feed()
        r.now += 0.01; r.raw([r.touch(1, 50, 40, .began), r.touch(2, 70, 40, .began)]); feed(); r.up()
        r.letGo(); feed()
        #expect(check.current == nil)
        #expect(check.steps.allSatisfy { $0.result == .worked })
    }
}
