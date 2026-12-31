import AppKit
import PadEngine
import PadKit

/// Seconds that never jump, whatever happens to the clock in the menu bar.
public func steadyNow() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

/// Runs work on the main thread, in order. Other than the main queue it also gets its turn while a panel or a menu
/// is open that was itself started from the main queue.
public func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
    let modes = [CFRunLoopMode.commonModes.rawValue, RunLoop.Mode.modalPanel.rawValue as CFString, RunLoop.Mode.eventTracking.rawValue as CFString] as CFArray
    CFRunLoopPerformBlock(CFRunLoopGetMain(), modes) { MainActor.assumeIsolated(work) }
    CFRunLoopWakeUp(CFRunLoopGetMain())
}

/// Asks the Mac whether one key is down. This needs no permission and never sees what is typed.
public final class MacKeys: KeyLooking {
    public init() {}
    private static let codes: [PadBook.HoldKey: CGKeyCode] = [
        .rightCommand: 54, .leftCommand: 55, .leftShift: 56, .leftOption: 58, .leftControl: 59,
        .rightShift: 60, .rightOption: 61, .rightControl: 62, .function: 63,
    ]
    public func isDown(_ key: PadBook.HoldKey) -> Bool { CGEventSource.keyState(.hidSystemState, key: Self.codes[key]!) }
    /// Whether the same key on the other side is down.
    static func twinIsDown(of key: PadBook.HoldKey) -> Bool {
        let twin: PadBook.HoldKey? = switch key {
        case .rightCommand: .leftCommand
        case .leftCommand: .rightCommand
        case .rightOption: .leftOption
        case .leftOption: .rightOption
        case .rightControl: .leftControl
        case .leftControl: .rightControl
        case .rightShift: .leftShift
        case .leftShift: .rightShift
        case .function: nil
        }
        return twin.map { CGEventSource.keyState(.hidSystemState, key: codes[$0]!) } ?? false
    }
    public func pressCount() -> UInt64 { UInt64(CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)) }
    public func isMouseButtonDown() -> Bool { CGEventSource.buttonState(.hidSystemState, button: .left) }
    public func otherModifierDown(besides key: PadBook.HoldKey) -> Bool {
        Self.codes.contains { $0.key != key && CGEventSource.keyState(.hidSystemState, key: $0.value) }
    }
}

public final class MacFrontApp: FrontAppLooking {
    public init() {}
    public var bundleIdentifier: String? { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    public var identity: String? { NSWorkspace.shared.frontmostApplication.map { "\($0.processIdentifier)" } }
}

public enum Permission {
    /// Looks without asking. macOS shows nothing.
    public static var hasAccessibility: Bool { AXIsProcessTrusted() }

    #if SHIPPING
    /// Shows the question of macOS. Only ever called from a click on the button that says so.
    @MainActor public static func askForAccessibility() {
        // The value of kAXTrustedCheckOptionPrompt.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
    #endif
}

/// Tells when the Mac goes to sleep, locks or changes the user, and when a lock or another user's turn is over.
@MainActor public final class MacWatch {
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    public init(left: @escaping @Sendable (ReleaseReason) -> Void, back: @escaping @Sendable (ReleaseReason) -> Void) {
        let space = NSWorkspace.shared.notificationCenter
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ reason: ReleaseReason, _ report: @escaping @Sendable (ReleaseReason) -> Void) {
            tokens.append((center, center.addObserver(forName: name, object: nil, queue: nil) { _ in report(reason) }))
        }
        on(space, NSWorkspace.willSleepNotification, .sleep, left)
        on(space, NSWorkspace.screensDidSleepNotification, .sleep, left)
        on(space, NSWorkspace.didWakeNotification, .sleep, left)
        on(space, NSWorkspace.sessionDidResignActiveNotification, .userSwitch, left)
        on(space, NSWorkspace.sessionDidBecomeActiveNotification, .userSwitch, back)
        on(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"), .lock, left)
        on(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked"), .lock, back)
    }
    public func stop() { for (c, t) in tokens { c.removeObserver(t) }; tokens = [] }
}
