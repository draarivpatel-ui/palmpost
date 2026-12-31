import AppKit
import Foundation
import PadEngine
import PadKit
import PadMac

/// Checks that can run on any Mac without changing it.
enum SelfTest {
    /// The whole chain with its real timers, made up touches and stand-ins for everything that acts.
    static func run() -> Int32 {
        let keys = RehearsalKeys(), touches = RehearsalTouches(), mac = RehearsalMac()
        let pad = PadController(book: .starter, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: steadyNow), onScene: { _ in })
        pad.start()
        func send(_ x: Double, _ y: Double, _ phase: Touch.Phase) {
            let all = phase == .ended ? [] : [Touch(id: 1, phase: phase, position: Point(x / 125, y / 77), majorAxis: 9)]
            touches.send(TouchFrame(device: 1, surface: SurfaceSize(width: 125, height: 77), touches: all))
            usleep(8000)
        }
        func slide(_ a: (Double, Double), _ b: (Double, Double)) {
            send(a.0, a.1, .began)
            for i in 1...25 { let t = Double(i) / 25; send(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, .touching) }
            send(0, 0, .ended)
        }
        keys.set(down: true); usleep(200_000)
        slide((121, 20), (121, 45)); slide((3, 50), (3, 30)); slide((30, 3), (60, 3))
        send(37, 74, .began); send(0, 0, .ended)
        for (i, p) in PadBook.starter.shapes[1].samples[0].enumerated() { send(p.x + 45, p.y + 22, i == 0 ? .began : .touching) }
        send(0, 0, .ended); usleep(100_000)
        keys.set(down: false); usleep(200_000)
        let before = mac.log.count
        slide((121, 20), (121, 45)); usleep(50_000)
        pad.stop()
        let log = mac.log
        let checks: [(String, Bool)] = [
            ("right edge changes the volume", mac.level(.volume)! > 0.6), ("left edge changes the brightness", mac.level(.brightness)! < 0.5),
            ("bottom edge skips forward", log.contains("seek forward")), ("a button works", log.contains("Play or pause")),
            ("a shape works", log.contains("Open Reminders")), ("nothing happens without the key", log.count == before),
        ]
        for (name, good) in checks { print(good ? "ok     " : "FAILED ", name) }
        return checks.allSatisfy(\.1) ? 0 : 1
    }

    /// Runs the real look at the key for a while and prints what it costs. Everything that acts is a stand-in.
    static func idleCost() -> Int32 {
        let pad = PadController(book: .starter, ports: .init(keys: MacKeys(), touches: RehearsalTouches(), pointer: RehearsalPointer(), mac: RehearsalMac(), frontApp: MacFrontApp(), clock: steadyNow), onScene: { _ in })
        func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
        pad.start(); sleep(1)
        let c = cpu(), t = steadyNow()
        sleep(30)
        let used = cpu() - c, time = steadyNow() - t
        pad.stop()
        print(String(format: "%.4f s of processor time in %.1f s, %.3f %% of one core", used, time, used / time * 100))
        return 0
    }

    /// Puts up the invisible shield as if a finger were on an edge, then hangs the app on purpose.
    /// The app has to end itself with code 70, which takes the shield away.
    @MainActor static func freeze(hang: Bool) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let pointer = MacPointer(mayTap: false), gate = CaptureGate()
        gate.set(.everything, until: steadyNow() + 0.9)
        pointer.begin(gate: gate, holdKey: .rightCommand) {}
        pointer.refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            print("shield is up:", app.windows.contains { $0.isVisible }); fflush(stdout)
            if hang { sleep(20); print("FAILED still here"); exit(1) }
        }
        app.run()
        exit(0)
    }

    /// The main thread sits in the loop of an open panel or a menu, started from the main queue. It is busy, not hung:
    /// the shield has to appear and go away again, and the app has to stay.
    @MainActor static func panelOpen() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let pointer = MacPointer(mayTap: false), gate = CaptureGate()
        DispatchQueue.main.async {
            func wait(_ mode: RunLoop.Mode, _ seconds: Double) {
                let end = steadyNow() + seconds
                while steadyNow() < end { CFRunLoopRunInMode(CFRunLoopMode(mode.rawValue as CFString), 0.05, false) }
            }
            @MainActor func shieldIsUp() -> Bool { app.windows.contains { $0.isVisible } }
            var good = true
            for (name, mode) in [("panel", RunLoop.Mode.modalPanel), ("menu", .eventTracking)] {
                gate.set(.everything, until: steadyNow() + 0.9)
                pointer.begin(gate: gate, holdKey: .rightCommand) {}
                pointer.refresh()
                wait(mode, 0.3); let up = shieldIsUp()
                wait(mode, 3); pointer.end()
                wait(mode, 0.3); let gone = !shieldIsUp()
                print(up && gone ? "ok     " : "FAILED ", "\(name) open: shield came \(up), shield went \(gone), app still here"); fflush(stdout)
                good = good && up && gone
            }
            exit(good ? 0 : 1)
        }
        app.run()
        exit(1)
    }

    /// Only reads. Nothing is asked for and nothing is changed.
    static func facts() -> Int32 {
        let mac = MacControls()
        print("Trackpads:", MacTouches.trackpads().map { "\($0.width) x \($0.height) mm" })
        print("Accessibility:", Permission.hasAccessibility)
        print("Volume can be read:", mac.level(.volume) != nil, " Brightness can be read:", mac.level(.brightness) != nil)
        print("Hold key is down:", MacKeys().isDown(.rightCommand))
        if CommandLine.arguments.contains("--open-trackpad") {
            let counter = Counter(), reader = MacTouches()
            print("Reader:", reader.start(frames: { _ in counter.add(frame: true) }, broken: { counter.add(frame: false) }))
            sleep(2)
            print("Alive:", reader.isAlive, " Frames:", counter.frames, " Not understood:", counter.broken)
            reader.stop()
            print("Alive after stopping:", reader.isAlive)
        }
        return 0
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var frames = 0, broken = 0
    func add(frame: Bool) { lock.withLock { if frame { frames += 1 } else { broken += 1 } } }
}
