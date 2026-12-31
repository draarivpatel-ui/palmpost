import Testing
@testable import PadEngine

@Suite struct Review5ImportTests {
    private func problemFree(_ name: String) -> Bool {
        var book = PadBook.starter
        book.pads[0].buttons[0].action = .runShortcut(name)
        return book.problems.isEmpty
    }

    @Test func joinersCannotStandAloneOrSitNextToPlainAscii() {
        for bad in ["\u{200D}", "a\u{200D}", "\u{200D}a", "a\u{200D}क", "क\u{200D}a", "\u{200C}", "a\u{200C}ب"] {
            #expect(!problemFree(bad))
        }
    }

    @Test func fillerAndInherentCharactersAreRefused() {
        for hidden in ["\u{115F}", "\u{1160}", "\u{FFA0}", "\u{17B4}", "\u{17B5}", "\u{180E}"] {
            #expect(!problemFree("Tidy\(hidden)"), "U+\(String(hidden.unicodeScalars.first!.value, radix: 16)) must not pass")
        }
    }

    @Test func largerEmojiFamiliesAndFlagsStayAllowed() {
        for fine in ["🏳️\u{200D}🌈", "👨\u{200D}👩\u{200D}👧\u{200D}👦", "🇮🇳", "*️⃣", "#️⃣"] {
            #expect(problemFree(fine))
        }
    }
}
