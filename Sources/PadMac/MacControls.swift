import AppKit
import AudioToolbox
import CoreAudio
import PadEngine
import PadKit

/// The real volume, brightness, media commands, apps and shortcuts.
public final class MacControls: MacControlling, @unchecked Sendable {
    public init() {}

    public func level(_ which: Level) -> Double? { which == .volume ? Sound.volume() : Screen.brightness() }

    public func setLevel(_ which: Level, to value: Double) -> Outcome {
        guard value.isFinite else { return .notPossible("That is not a level") }
        let v = min(1, max(0, value))
        switch which {
        case .volume: return Sound.setVolume(v) ? .done : .notPossible("This sound output has no volume control")
        case .brightness: return Screen.setBrightness(v) ? .done : .notPossible("This display has no brightness control")
        }
    }

    public func seek(forward: Bool) -> Outcome { Media.send(forward ? .skipForward : .skipBack) }

    public func arrow(_ direction: ArrowKey) -> Outcome {
        let code: CGKeyCode = switch direction { case .left: 123; case .right: 124; case .down: 125; case .up: 126 }
        return Self.press(code, [])
    }

    public func perform(_ action: PadAction) -> Outcome {
        switch action {
        case .nothing: return .done
        case .playPause: return Permission.hasAccessibility ? Self.mediaKey(16) : Media.send(.playPause)
        case .nextTrack: return Permission.hasAccessibility ? Self.mediaKey(17) : Media.send(.next)
        case .previousTrack: return Permission.hasAccessibility ? Self.mediaKey(18) : Media.send(.previous)
        case .mute: return Sound.toggleMute() ? .done : .notPossible("This sound output cannot be muted")
        case .sleepDisplay: return Self.run("/usr/bin/pmset", ["displaysleepnow"])
        case .runShortcut(let name): return Self.run("/usr/bin/shortcuts", ["run", name])
        case .openApp(let bundle, let name):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return .notPossible("\(name) is not on this Mac") }
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
            return .done
        case .pressKeys(let keys):
            var flags: CGEventFlags = []
            for m in keys.modifiers {
                switch m {
                case .command: flags.insert(.maskCommand)
                case .option: flags.insert(.maskAlternate)
                case .control: flags.insert(.maskControl)
                case .shift: flags.insert(.maskShift)
                }
            }
            return Self.press(CGKeyCode(keys.code), flags)
        }
    }

    /// A key press with exactly these modifiers. The held key is not part of it.
    private static func press(_ code: CGKeyCode, _ flags: CGEventFlags) -> Outcome {
        guard Permission.hasAccessibility else { return .needsAccessibility }
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return .notPossible("macOS did not take the key press") }
            e.flags = flags
            e.post(tap: .cgSessionEventTap)
        }
        return .done
    }

    /// The same events the media keys of a keyboard send.
    private static func mediaKey(_ key: Int) -> Outcome {
        for down in [true, false] {
            let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: down ? 0xA00 : 0xB00), timestamp: 0,
                                       windowNumber: 0, context: nil, subtype: 8, data1: (key << 16) | ((down ? 0xA : 0xB) << 8), data2: -1)
            guard let event = e?.cgEvent else { return .notPossible("macOS did not take the media key") }
            event.post(tap: .cghidEventTap)
        }
        return .done
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Outcome {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
        do { try p.run(); return .done } catch { return .notPossible("macOS did not start it") }
    }
}

enum Sound {
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static var output: AudioDeviceID? {
        var id = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size), a = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr && id != 0 ? id : nil
    }
    private static func canSet(_ id: AudioDeviceID, _ a: inout AudioObjectPropertyAddress) -> Bool {
        var yes = DarwinBoolean(false)
        return AudioObjectHasProperty(id, &a) && AudioObjectIsPropertySettable(id, &a, &yes) == noErr && yes.boolValue
    }
    private static let master = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    static func volume() -> Double? {
        guard let id = output else { return nil }
        var v = Float32(0), size = UInt32(4), a = address(master)
        guard canSet(id, &a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr, v.isFinite else { return nil }
        return Double(v)
    }
    static func setVolume(_ value: Double) -> Bool {
        guard let id = output else { return false }
        var v = Float32(value), a = address(master)
        guard canSet(id, &a), AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v) == noErr else { return false }
        if value > 0, muted(id) == true { _ = setMuted(id, false) }
        return true
    }
    static func toggleMute() -> Bool {
        guard let id = output, let now = muted(id) else { return false }
        return setMuted(id, !now)
    }
    private static func muted(_ id: AudioDeviceID) -> Bool? {
        var m = UInt32(0), size = UInt32(4), a = address(kAudioDevicePropertyMute)
        guard AudioObjectHasProperty(id, &a), AudioObjectGetPropertyData(id, &a, 0, nil, &size, &m) == noErr else { return nil }
        return m != 0
    }
    private static func setMuted(_ id: AudioDeviceID, _ on: Bool) -> Bool {
        var m = UInt32(on ? 1 : 0), a = address(kAudioDevicePropertyMute)
        return canSet(id, &a) && AudioObjectSetPropertyData(id, &a, 0, nil, 4, &m) == noErr
    }
}

/// Brightness has no public call. This one is looked up while the app runs and may be missing.
enum Screen {
    private struct Calls: @unchecked Sendable {
        let get: @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
        let set: @convention(c) (UInt32, Float) -> Int32
    }
    private static let calls: Calls? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let g = dlsym(h, "DisplayServicesGetBrightness"), let s = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return Calls(get: unsafeBitCast(g, to: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self),
                     set: unsafeBitCast(s, to: (@convention(c) (UInt32, Float) -> Int32).self))
    }()
    /// The first display that answers, the main one first.
    private static func find() -> (id: UInt32, value: Double)? {
        guard let calls else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 8), n = UInt32(0)
        guard CGGetActiveDisplayList(8, &ids, &n) == .success else { return nil }
        for id in ids.prefix(Int(n)) {
            var v = Float(-1)
            if calls.get(id, &v) == 0, v.isFinite, (0...1).contains(v) { return (id, Double(v)) }
        }
        return nil
    }
    static func brightness() -> Double? { find()?.value }
    static func setBrightness(_ value: Double) -> Bool {
        guard let calls, let id = find()?.id else { return false }
        return calls.set(id, Float(value)) == 0
    }
}

/// Media commands without a permission. The framework is private too, and newer versions of macOS may ignore it.
enum Media {
    enum Command: UInt32 { case playPause = 2, next = 4, previous = 5, skipBack = 12, skipForward = 13 }
    private static let call: (@convention(c) (UInt32, CFDictionary?) -> Bool)? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY), let s = dlsym(h, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(s, to: (@convention(c) (UInt32, CFDictionary?) -> Bool).self)
    }()
    static func send(_ command: Command) -> Outcome {
        guard let call else { return .notPossible("This version of macOS has no media commands for apps") }
        // Yes says little: macOS 27.3 always says it, also when no player listened. No would be a real no.
        return call(command.rawValue, nil) ? .done : .notPossible("macOS did not take the media command")
    }
}
