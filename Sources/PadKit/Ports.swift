import Foundation
import PadEngine

/// Looks at the keyboard. Only looks: it never sees which letters are typed.
public protocol KeyLooking: AnyObject, Sendable {
    func isDown(_ key: PadBook.HoldKey) -> Bool
    /// Goes up with every key press on the Mac. Tells that a shortcut was typed, not which one.
    func pressCount() -> UInt64
    /// Another modifier key is down together with the held key.
    func otherModifierDown(besides key: PadBook.HoldKey) -> Bool
    /// The left mouse button, or the trackpad pressed until it clicks.
    func isMouseButtonDown() -> Bool
}

public enum TouchReaderState: Equatable, Sendable {
    case off, running(trackpads: Int), noTrackpad
    /// The private framework is missing or answered in a way this version does not understand.
    case unavailable(String)
}

public protocol TouchReading: AnyObject, Sendable {
    /// Called on any thread.
    func start(frames: @escaping @Sendable (TouchFrame) -> Void, broken: @escaping @Sendable () -> Void) -> TouchReaderState
    func stop()
    var isAlive: Bool { get }
}

/// Keeps pointer movement and clicks away from other apps while the gate says so.
public protocol PointerGuarding: AnyObject, Sendable {
    func begin(gate: CaptureGate, holdKey: PadBook.HoldKey, lost: @escaping @Sendable () -> Void)
    /// Called at every look at the key and every event, for guards that have to act by themselves.
    func refresh()
    func end()
}

public enum Outcome: Equatable, Sendable {
    case done
    case needsAccessibility
    case notPossible(String)
}

public enum Level: String, Sendable { case volume, brightness }

/// Everything that changes something on the Mac.
public protocol MacControlling: AnyObject, Sendable {
    func level(_ which: Level) -> Double?
    func setLevel(_ which: Level, to value: Double) -> Outcome
    /// One step through the song or video, forwards or backwards.
    func seek(forward: Bool) -> Outcome
    func arrow(_ direction: ArrowKey) -> Outcome
    func perform(_ action: PadAction) -> Outcome
}
public enum ArrowKey: Sendable { case left, right, up, down }

public protocol FrontAppLooking: AnyObject, Sendable {
    var bundleIdentifier: String? { get }
    /// Tells one running app from every other, also from a second copy of itself.
    var identity: String? { get }
}
extension FrontAppLooking { public var identity: String? { bundleIdentifier } }
