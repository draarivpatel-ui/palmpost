import Testing
@testable import PadEngine

@Suite struct Review4ImportTests {
    @Test func invisibleFormatCharactersAreRefused() {
        for hidden in ["\u{200B}", "\u{2060}", "\u{FEFF}", "\u{E0001}", "\u{200D}", "\u{200C}", "\u{FE0F}", "\u{00AD}", "\u{034F}", "\u{3164}", "\u{2800}", "\u{FE00}", "\u{FFF9}", "1\u{FE0F}"] {
            var book = PadBook.starter
            book.pads[0].buttons[0].action = .runShortcut("Tidy\(hidden)")
            #expect(!book.problems.isEmpty, "U+\(String(hidden.unicodeScalars.first!.value, radix: 16)) must not pass")
        }
    }

    @Test func edgeEffectsUseThePhysicalEdgesOnThisMac() throws {
        var book = PadBook.starter
        book.mirrored = true
        let card = try PadCard.read(book.share(book.pads[0].id))
        let right = card.effects(mirrored: book.mirrored).first { $0.place == "Right edge" }?.what
        let left = card.effects(mirrored: book.mirrored).first { $0.place == "Left edge" }?.what
        #expect(right == book.control(on: .right, of: card.pad).title)
        #expect(left == book.control(on: .left, of: card.pad).title)
    }

    @Test func namesInAnyScriptAndEmojiStay() {
        for fine in ["\u{915}\u{94D}\u{200D}\u{937}", "\u{645}\u{6CC}\u{200C}\u{62E}\u{648}\u{627}\u{647}\u{645}", "❤️", "❤️\u{200D}🔥", "👩🏽\u{200D}🚀", "1️⃣", "☎\u{FE0E}", "Größe"] {
            var book = PadBook.starter
            book.pads[0].buttons[0].action = .runShortcut(fine)
            #expect(book.problems.isEmpty, "\(fine)")
        }
    }
}
