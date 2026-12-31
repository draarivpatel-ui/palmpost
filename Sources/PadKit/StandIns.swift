import Foundation
import PadEngine

// Stand-ins for the Mac. Tests, previews and the rehearsal mode use them, so nothing real ever changes.

public final class RehearsalMac: MacControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var levels: [Level: Double]
    private var entries: [String] = []
    public var answer: Outcome = .done
    public init(volume: Double? = 0.4, brightness: Double? = 0.7) {
        levels = [:]; levels[.volume] = volume; levels[.brightness] = brightness
    }
    public var log: [String] { lock.withLock { entries } }
    public func level(_ which: Level) -> Double? { lock.withLock { levels[which] } }
    public func setLevel(_ which: Level, to value: Double) -> Outcome {
        lock.withLock { levels[which] = value; entries.append("\(which.rawValue) \(Int((value * 100).rounded()))") }; return answer
    }
    public func seek(forward: Bool) -> Outcome { note(forward ? "seek forward" : "seek back") }
    public func arrow(_ direction: ArrowKey) -> Outcome { note("arrow \(direction)") }
    public func perform(_ action: PadAction) -> Outcome { note(action.title) }
    private func note(_ s: String) -> Outcome { lock.withLock { entries.append(s) }; return answer }
}

public final class RehearsalKeys: KeyLooking, @unchecked Sendable {
    private let lock = NSLock()
    private var down = false, count: UInt64 = 0, other = false, button = false
    public init() {}
    public func set(down: Bool) { lock.withLock { self.down = down } }
    public func typeSomething() { lock.withLock { count += 1 } }
    public func setOtherModifier(_ on: Bool) { lock.withLock { other = on } }
    public func setMouseButton(_ on: Bool) { lock.withLock { button = on } }
    public func isMouseButtonDown() -> Bool { lock.withLock { button } }
    public func isDown(_ key: PadBook.HoldKey) -> Bool { lock.withLock { down } }
    public func pressCount() -> UInt64 { lock.withLock { count } }
    public func otherModifierDown(besides key: PadBook.HoldKey) -> Bool { lock.withLock { other } }
}

public final class RehearsalTouches: TouchReading, @unchecked Sendable {
    private let lock = NSLock()
    private var frames: (@Sendable (TouchFrame) -> Void)?
    private var broken: (@Sendable () -> Void)?
    public var state = TouchReaderState.running(trackpads: 1)
    public var isAlive = true
    public private(set) var starts = 0
    public init() {}
    public var isRunning: Bool { lock.withLock { frames != nil } }
    public func start(frames: @escaping @Sendable (TouchFrame) -> Void, broken: @escaping @Sendable () -> Void) -> TouchReaderState {
        lock.withLock { starts += 1; if case .running = state { self.frames = frames; self.broken = broken } }; return state
    }
    public func stop() { lock.withLock { frames = nil; broken = nil } }
    public func send(_ frame: TouchFrame) { lock.withLock { frames }?(frame) }
    public func sendBroken() { lock.withLock { broken }?() }
}

public final class RehearsalPointer: PointerGuarding, @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    private var lost: (@Sendable () -> Void)?
    public init() {}
    public var isActive: Bool { lock.withLock { active } }
    public func begin(gate: CaptureGate, holdKey: PadBook.HoldKey, lost: @escaping @Sendable () -> Void) { lock.withLock { active = true; self.lost = lost } }
    public func refresh() {}
    public func end() { lock.withLock { active = false; lost = nil } }
    public func breakDown() { lock.withLock { lost }?() }
}

public final class RehearsalFrontApp: FrontAppLooking, @unchecked Sendable {
    private let lock = NSLock()
    private var id: String?
    public init(_ id: String? = nil) { self.id = id }
    public var bundleIdentifier: String? { get { lock.withLock { id } } set { lock.withLock { id = newValue } } }
}
