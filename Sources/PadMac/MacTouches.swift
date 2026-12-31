import Foundation
import PadEngine
import PadKit

/// Reads the trackpad through the private MultitouchSupport framework of macOS.
///
/// The framework is looked up while the app runs. If Apple removes or changes it, the reader says that it is
/// unavailable and the rest of the app goes on.
public final class MacTouches: TouchReading, @unchecked Sendable {
    private typealias Device = UnsafeMutableRawPointer
    private typealias Callback = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Void
    private struct Framework: @unchecked Sendable {
        let list: @convention(c) () -> Unmanaged<CFArray>?
        let size: @convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32
        let id: @convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32
        let register: @convention(c) (Device, Callback) -> Void
        let unregister: @convention(c) (Device, Callback) -> Void
        let start: @convention(c) (Device, Int32) -> Int32
        let stop: @convention(c) (Device) -> Int32
        let running: @convention(c) (Device) -> Bool

        init?() {
            guard let h = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY) else { return nil }
            func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(h, name).map { unsafeBitCast($0, to: type) } }
            guard let list = find("MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self),
                  let size = find("MTDeviceGetSensorSurfaceDimensions", (@convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self),
                  let id = find("MTDeviceGetDeviceID", (@convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32).self),
                  let register = find("MTRegisterContactFrameCallback", (@convention(c) (Device, Callback) -> Void).self),
                  let unregister = find("MTUnregisterContactFrameCallback", (@convention(c) (Device, Callback) -> Void).self),
                  let start = find("MTDeviceStart", (@convention(c) (Device, Int32) -> Int32).self),
                  let stop = find("MTDeviceStop", (@convention(c) (Device) -> Int32).self),
                  let running = find("MTDeviceIsRunning", (@convention(c) (Device) -> Bool).self) else { return nil }
            self.list = list; self.size = size; self.id = id; self.register = register; self.unregister = unregister
            self.start = start; self.stop = stop; self.running = running
        }
    }
    private static let framework = Framework()

    /// The callback of the framework carries no owner, so the one active reader is kept here.
    private final class Desk: @unchecked Sendable {
        let lock = NSLock()
        var devices: [UnsafeMutableRawPointer: (id: UInt64, size: SurfaceSize)] = [:]
        var frames: (@Sendable (TouchFrame) -> Void)?
        var broken: (@Sendable () -> Void)?
        /// Device lists stay alive for a while, because a last frame may still be on its way when they stop.
        var lists: [CFArray] = []
        var number: UInt64 = 0
    }
    private static let desk = Desk()

    private static let callback: Callback = { device, touches, count, _, _ in
        guard let device else { return }
        let desk = MacTouches.desk
        desk.lock.lock()
        desk.number += 1
        let number = desk.number, info = desk.devices[device], frames = desk.frames, broken = desk.broken
        desk.lock.unlock()
        guard let info, let frames else { return }
        do {
            let n = Int(count)
            let bytes = UnsafeRawBufferPointer(start: touches, count: touches == nil ? 0 : max(0, min(n, TouchFrame.mostTouches)) * RawTouchDecoder.recordSize)
            frames(TouchFrame(device: info.id, surface: info.size, touches: try RawTouchDecoder.decode(bytes, count: n), number: number))
        } catch { broken?() }
    }

    public init() {}

    /// Every trackpad with its size in millimetres. Reading the list starts nothing.
    public static func trackpads() -> [SurfaceSize] { find().map(\.size) }

    private static func find() -> [(device: UnsafeMutableRawPointer, id: UInt64, size: SurfaceSize)] {
        guard let f = framework, let list = f.list()?.takeRetainedValue() else { return [] }
        desk.lock.withLock { desk.lists = desk.lists.suffix(3) + [list] }
        var seen: Set<UInt64> = [], pointers: Set<UnsafeMutableRawPointer> = []
        return (0..<CFArrayGetCount(list)).compactMap { i in
            guard let raw = CFArrayGetValueAtIndex(list, i) else { return nil }
            let device = UnsafeMutableRawPointer(mutating: raw)
            var w: Int32 = 0, h: Int32 = 0, id: UInt64 = 0
            guard f.size(device, &w, &h) == 0 else { return nil }
            let isNamed = f.id(device, &id) == 0 && id != 0
            // In hundredths of a millimetre. Trackpads are wider than tall. A Magic Mouse and a Touch Bar are not.
            let size = SurfaceSize(width: Double(w) / 100, height: Double(h) / 100)
            guard size.width > size.height, (60...300).contains(size.width), (40...200).contains(size.height) else { return nil }
            // The same trackpad may be in the list twice. One that has no name of its own still counts.
            guard pointers.insert(device).inserted, !isNamed || seen.insert(id).inserted else { return nil }
            // The number is ours, never zero and never shared, whatever macOS answered.
            return (device, UInt64(i + 1), size)
        }
    }

    public func start(frames: @escaping @Sendable (TouchFrame) -> Void, broken: @escaping @Sendable () -> Void) -> TouchReaderState {
        guard let f = Self.framework else { return .unavailable("This version of macOS has no trackpad reader this app knows.") }
        stop()
        let found = Self.find()
        guard !found.isEmpty else { return .noTrackpad }
        Self.desk.lock.withLock {
            Self.desk.devices = Dictionary(found.map { ($0.device, ($0.id, $0.size)) }, uniquingKeysWith: { a, _ in a })
            Self.desk.frames = frames; Self.desk.broken = broken
        }
        var running = 0
        for d in found {
            f.register(d.device, Self.callback)
            if f.start(d.device, 0) == 0 { running += 1 }
        }
        if running == 0 { stop(); return .unavailable("macOS did not let this app read the trackpad.") }
        return .running(trackpads: running)
    }

    public func stop() {
        guard let f = Self.framework else { return }
        let devices = Self.desk.lock.withLock {
            defer { Self.desk.devices = [:]; Self.desk.frames = nil; Self.desk.broken = nil }
            return Array(Self.desk.devices.keys)
        }
        for d in devices { f.unregister(d, Self.callback); _ = f.stop(d) }
    }

    public var isAlive: Bool {
        guard let f = Self.framework else { return false }
        let devices = Self.desk.lock.withLock { Array(Self.desk.devices.keys) }
        return devices.contains { f.running($0) }
    }
}
