import Testing
@testable import PadUI
import PadEngine

@MainActor @Suite struct Review4KeyNamesTests {
    @Test func modifierKeysHaveTheirTrueNames() {
        let expected: [UInt16: String] = [
            54: "Right Command", 55: "Left Command", 56: "Left Shift", 58: "Left Option", 59: "Left Control",
            60: "Right Shift", 61: "Right Option", 62: "Right Control", 63: "Fn (Globe)",
        ]
        for (code, name) in expected {
            #expect(KeyNames.title(KeyChord(code: code, modifiers: [], label: "")) == name)
        }
    }

    @Test func keypadKeysAreNotConfusedWithTheTopRow() {
        #expect(KeyNames.title(KeyChord(code: 83, modifiers: [], label: "")) == "Keypad 1")
        #expect(KeyNames.title(KeyChord(code: 92, modifiers: [], label: "")) == "Keypad 9")
    }
}
