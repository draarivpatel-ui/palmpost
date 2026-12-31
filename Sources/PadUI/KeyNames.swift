import Carbon.HIToolbox
import PadEngine

/// What a key press is called on this Mac, with the keyboard that is in use.
@MainActor enum KeyNames {
    private static let fixed: [Int: String] = [
        kVK_Return: "Return", kVK_Tab: "Tab", kVK_Space: "Space", kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete", kVK_Escape: "Escape",
        kVK_LeftArrow: "Left", kVK_RightArrow: "Right", kVK_DownArrow: "Down", kVK_UpArrow: "Up", kVK_Home: "Home", kVK_End: "End",
        kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_Help: "Help", kVK_ANSI_KeypadEnter: "Keypad Enter", kVK_ANSI_KeypadClear: "Keypad Clear",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
        kVK_ANSI_Keypad0: "Keypad 0", kVK_ANSI_Keypad1: "Keypad 1", kVK_ANSI_Keypad2: "Keypad 2", kVK_ANSI_Keypad3: "Keypad 3", kVK_ANSI_Keypad4: "Keypad 4",
        kVK_ANSI_Keypad5: "Keypad 5", kVK_ANSI_Keypad6: "Keypad 6", kVK_ANSI_Keypad7: "Keypad 7", kVK_ANSI_Keypad8: "Keypad 8", kVK_ANSI_Keypad9: "Keypad 9",
        kVK_ANSI_KeypadDecimal: "Keypad Decimal", kVK_ANSI_KeypadPlus: "Keypad Plus", kVK_ANSI_KeypadMinus: "Keypad Minus", kVK_ANSI_KeypadMultiply: "Keypad Multiply",
        kVK_ANSI_KeypadDivide: "Keypad Divide", kVK_ANSI_KeypadEquals: "Keypad Equals", kVK_JIS_KeypadComma: "Keypad Comma", kVK_JIS_Eisu: "Eisu", kVK_JIS_Kana: "Kana",
        kVK_Command: "Left Command", kVK_RightCommand: "Right Command", kVK_Shift: "Left Shift", kVK_RightShift: "Right Shift", kVK_Option: "Left Option",
        kVK_RightOption: "Right Option", kVK_Control: "Left Control", kVK_RightControl: "Right Control", kVK_CapsLock: "Caps Lock", kVK_Function: "Fn (Globe)",
        kVK_VolumeUp: "Volume Up", kVK_VolumeDown: "Volume Down", kVK_Mute: "Mute",
    ]
    static func title(_ chord: KeyChord) -> String {
        let order: [(KeyChord.Modifier, String)] = [(.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Command")]
        return (order.filter { chord.modifiers.contains($0.0) }.map(\.1) + [fixed[Int(chord.code)] ?? letter(chord.code) ?? "Key \(chord.code)"]).joined(separator: " ")
    }
    /// What the key writes without any modifier.
    private static func letter(_ code: UInt16) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        var dead: UInt32 = 0, count = 0, out = [UniChar](repeating: 0, count: 4)
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) {
            UCKeyTranslate($0, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &count, &out)
        }
        guard status == noErr, count > 0 else { return nil }
        let text = String(utf16CodeUnits: out, count: count).uppercased()
        return text.unicodeScalars.allSatisfy { !$0.properties.isWhitespace && $0.properties.generalCategory != .control && $0.properties.generalCategory != .privateUse } ? text : nil
    }
}
