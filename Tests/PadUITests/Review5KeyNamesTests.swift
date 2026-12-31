import Testing
@testable import PadUI
import PadEngine

@MainActor @Suite struct Review5KeyNamesTests {
    @Test func volumeKeysHaveTheirTrueNames() {
        #expect(KeyNames.title(KeyChord(code: 72, modifiers: [], label: "")) == "Volume Up")
        #expect(KeyNames.title(KeyChord(code: 73, modifiers: [], label: "")) == "Volume Down")
        #expect(KeyNames.title(KeyChord(code: 74, modifiers: [], label: "")) == "Mute")
    }

    @Test func theJISKeypadCommaIsNotConfusedWithTheTopRow() {
        #expect(KeyNames.title(KeyChord(code: 95, modifiers: [], label: "")) == "Keypad Comma")
    }
}
