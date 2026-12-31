@preconcurrency import AppKit
import PadEngine
import PadKit

/// Picks the best guard that is allowed: an event tap with Accessibility, a small shield without.
public final class MacPointer: PointerGuarding, @unchecked Sendable {
    private let tap = TapGuard(), shield = ShieldGuard()
    private let lock = NSLock()
    private var active: (any PointerGuarding)?
    private let mayTap: Bool
    /// `mayTap: false` leaves the event tap out, for checks.
    public init(mayTap: Bool = true) { self.mayTap = mayTap }
    public func begin(gate: CaptureGate, holdKey: PadBook.HoldKey, lost: @escaping @Sendable () -> Void) {
        let usesTap = mayTap && tap.start(gate: gate, holdKey: holdKey, lost: lost)
        if !usesTap { shield.begin(gate: gate, holdKey: holdKey, lost: lost) }
        lock.withLock { active = usesTap ? tap : shield }
    }
    public func refresh() { lock.withLock { active }?.refresh() }
    public func end() {
        let old = lock.withLock { defer { active = nil }; return active }
        old?.end()
    }
}

/// Filters mouse events while the key is held. The tap belongs to this process: when the process ends, macOS
/// removes it, and when it is slow, macOS switches it off. A tap that was switched off once is never used again.
final class TapGuard: PointerGuarding, @unchecked Sendable {
    private let lock = NSLock()
    private var port: CFMachPort?
    private var filter: EventFilter?
    private var lost: (@Sendable () -> Void)?
    private var holdKey = PadBook.HoldKey.rightCommand

    func begin(gate: CaptureGate, holdKey: PadBook.HoldKey, lost: @escaping @Sendable () -> Void) { _ = start(gate: gate, holdKey: holdKey, lost: lost) }

    /// Answers no when macOS does not allow the tap or does not really switch it on. Then nothing is filtered.
    func start(gate: CaptureGate, holdKey: PadBook.HoldKey, lost: @escaping @Sendable () -> Void) -> Bool {
        guard Permission.hasAccessibility, let port = lock.withLock({ port }) ?? create() else { retire(); return false }
        lock.withLock { filter = EventFilter(gate: gate); self.lost = lost; self.holdKey = holdKey }
        CGEvent.tapEnable(tap: port, enable: true)
        if CFMachPortIsValid(port), CGEvent.tapIsEnabled(tap: port) { return true }
        retire()
        return false
    }

    /// A new tap, switched off, with a thread that ends together with it. Only called when Accessibility was already given.
    private func create() -> CFMachPort? {
        let kinds: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
                                    .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel]
        let mask = kinds.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let new = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, me in
            guard let me else { return Unmanaged.passUnretained(event) }
            return Unmanaged<TapGuard>.fromOpaque(me).takeUnretainedValue().judge(type, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        CGEvent.tapEnable(tap: new, enable: false)
        lock.withLock { port = new }
        let handed = Handed(new)
        let thread = Thread {
            let new = handed.value
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, new, 0), .commonModes)
            // A retired tap is not valid any more. Then this thread ends within a minute.
            while CFMachPortIsValid(new) { CFRunLoopRunInMode(.defaultMode, 60, false) }
        }
        thread.name = "pad events"; thread.qualityOfService = .userInteractive
        thread.start()
        return new
    }
    private func retire() {
        let old = lock.withLock { () -> CFMachPort? in defer { port = nil; filter = nil; lost = nil }; return port }
        guard let old else { return }
        CGEvent.tapEnable(tap: old, enable: false)
        CFMachPortInvalidate(old)
    }

    func refresh() {}
    func end() {
        // First nobody is told any more: macOS also reports it when the app itself switches the tap off.
        let port = lock.withLock { () -> CFMachPort? in filter = nil; lost = nil; return self.port }
        if let port { CGEvent.tapEnable(tap: port, enable: false) }
    }

    private func judge(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        let kind: EventFilter.Kind, other = EventFilter.Button.other(Int(event.getIntegerValueField(.mouseEventButtonNumber)))
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tell = lock.withLock({ lost }) { retire(); tell() }
            return pass
        case .mouseMoved: kind = .move
        case .leftMouseDown: kind = .down(.left)
        case .rightMouseDown: kind = .down(.right)
        case .leftMouseUp: kind = .up(.left)
        case .rightMouseUp: kind = .up(.right)
        case .leftMouseDragged: kind = .drag(.left)
        case .rightMouseDragged: kind = .drag(.right)
        case .otherMouseDown: kind = .down(other)
        case .otherMouseUp: kind = .up(other)
        case .otherMouseDragged: kind = .drag(other)
        case .scrollWheel: kind = .scroll
        default: return pass
        }
        let now = steadyNow()
        let (keep, unmark, key) = lock.withLock { (filter?.keeps(kind, at: now) ?? false, filter?.mayUnmark(at: now) ?? false, holdKey) }
        if keep { return nil }
        // The held key is ours, so a click stays a plain click and does not become a Command click. That is only true
        // while the hold is live. The same key on the other side of the keyboard always counts.
        if unmark, event.flags.contains(key.flag), !MacKeys.twinIsDown(of: key) { event.flags.remove(key.flag) }
        return pass
    }
}
/// Takes something to another thread that uses it alone from then on.
private struct Handed<T>: @unchecked Sendable { let value: T; init(_ value: T) { self.value = value } }

extension PadBook.HoldKey {
    var flag: CGEventFlags {
        switch self {
        case .leftCommand, .rightCommand: .maskCommand
        case .leftOption, .rightOption: .maskAlternate
        case .leftControl, .rightControl: .maskControl
        case .leftShift, .rightShift: .maskShift
        case .function: .maskSecondaryFn
        }
    }
}

/// Works without any permission: puts the pointer back where it was, and holds a small invisible panel under
/// it that takes the click of a tap. Nothing of it outlives the process.
final class ShieldGuard: PointerGuarding, @unchecked Sendable {
    private let lock = NSLock()
    private var gate: CaptureGate?
    private var pinned: CGPoint?
    private var wantsPanel = false
    private var askedMainAt: Double?
    private var watchdog: DispatchSourceTimer?
    @MainActor private static var panel: NSPanel?

    func begin(gate: CaptureGate, holdKey: PadBook.HoldKey, lost: @escaping @Sendable () -> Void) { lock.withLock { self.gate = gate } }

    func refresh() {
        guard let gate = lock.withLock({ gate }) else { return }
        let now = steadyNow(), mode = gate.mode(at: now)
        if mode == .none {
            lock.withLock { pinned = nil }
        } else if let here = CGEvent(source: nil)?.location {
            let target = lock.withLock { () -> CGPoint? in
                if pinned == nil { pinned = here }
                return pinned
            }
            if let target, abs(target.x - here.x) + abs(target.y - here.y) > 0.5 {
                CGWarpMouseCursorPosition(target)
                // Ends the short pause macOS makes after a warp. This can only connect the pointer, never cut it off.
                CGAssociateMouseAndMouseCursorPosition(1)
            }
        }
        let awaitsClick = gate.awaitsClick(at: now)
        showPanel(mode >= .everything || awaitsClick)
        // The pointer is free again while the click of a tap may still come, so the shield goes with it.
        if mode == .none, awaitsClick { onMain { [self] in if lock.withLock({ wantsPanel }) { Self.place() } } }
    }

    func end() {
        lock.withLock { gate = nil; pinned = nil }
        showPanel(false)
    }

    private func showPanel(_ on: Bool) {
        let changed = lock.withLock { () -> Bool in
            guard wantsPanel != on else { return false }
            wantsPanel = on
            return true
        }
        guard changed else { return }
        onMain { [self] in
            // The wish may have changed while this waited.
            if lock.withLock({ wantsPanel }) { Self.place(); startWatchdog() } else { Self.panel?.orderOut(nil); stopWatchdog() }
        }
    }

    @MainActor private static func place() {
        let p = panel ?? {
            let new = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 44, height: 44), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            new.level = .screenSaver; new.isOpaque = false; new.hasShadow = false; new.isReleasedWhenClosed = false
            // macOS sends clicks through fully clear pixels, so it is almost clear.
            new.backgroundColor = NSColor(white: 0.5, alpha: 0.01)
            new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            new.setAccessibilityElement(false)
            panel = new
            return new
        }()
        let at = NSEvent.mouseLocation
        p.setFrameOrigin(NSPoint(x: at.x - 22, y: at.y - 22))
        p.orderFrontRegardless()
    }

    /// A panel only goes away when the main thread works. If that thread hangs, the app ends itself, and
    /// macOS takes the panel down with it.
    private func startWatchdog() {
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
        t.schedule(deadline: .now() + 0.5, repeating: 0.5)
        t.setEventHandler { [self] in
            // Also when nobody calls refresh any more: no permission of the gate, no shield.
            let now = steadyNow()
            let gate: CaptureGate? = lock.withLock { self.gate }
            let isWanted = gate.map { $0.mode(at: now) >= .everything || $0.awaitsClick(at: now) } ?? false
            if !isWanted { showPanel(false) }
            let asked = lock.withLock { askedMainAt }
            if let asked {
                if steadyNow() - asked > 1.5 { _exit(70) }
            } else {
                lock.withLock { askedMainAt = steadyNow() }
                onMain { self.lock.withLock { self.askedMainAt = nil } }
            }
        }
        lock.withLock { watchdog?.cancel(); watchdog = t; askedMainAt = nil }
        t.activate()
    }
    private func stopWatchdog() { lock.withLock { watchdog?.cancel(); watchdog = nil; askedMainAt = nil } }
}
