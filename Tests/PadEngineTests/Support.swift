import Foundation
@testable import PadEngine

let pad = SurfaceSize(width: 125, height: 77)

/// Drives a machine with made up touches. Positions are in millimetres from the bottom left corner.
struct Rig {
    var machine: PadMachine
    var now: Double = 100
    var events: [PadEvent] = []
    var device: UInt64 = 1
    var surface = pad

    init(_ config: PadMachine.Config = .init()) { machine = PadMachine(config: config) }

    mutating func send(_ input: PadInput) { events += machine.handle(input, at: now) }
    mutating func hold() { send(.key(down: true)) }
    mutating func letGo() { send(.key(down: false)) }
    mutating func wait(_ seconds: Double, keyDown: Bool = true, touches: [(Int, Double, Double)] = []) {
        let end = now + seconds
        while now < end - 1e-9 {
            now += 0.01
            if keyDown { send(.key(down: true)) }
            if !touches.isEmpty { frame(touches) }
            send(.tick)
        }
    }
    func touch(_ id: Int, _ x: Double, _ y: Double, _ phase: Touch.Phase = .touching, axis: Double = 9) -> Touch {
        Touch(id: id, phase: phase, position: Point(x / surface.width, y / surface.height), majorAxis: axis)
    }
    mutating func frame(_ touches: [(Int, Double, Double)], phase: Touch.Phase = .touching, axis: Double = 9) {
        send(.frame(TouchFrame(device: device, surface: surface, touches: touches.map { touch($0.0, $0.1, $0.2, phase, axis: axis) })))
    }
    mutating func raw(_ touches: [Touch]) { send(.frame(TouchFrame(device: device, surface: surface, touches: touches))) }
    mutating func down(_ x: Double, _ y: Double, axis: Double = 9) { down(1, x, y, axis: axis) }
    mutating func down(_ id: Int, _ x: Double, _ y: Double, axis: Double = 9) {
        now += 0.01; send(.key(down: true)); frame([(id, x, y)], phase: .began, axis: axis)
    }
    mutating func move(from a: (Double, Double), to b: (Double, Double)) { move(1, from: a, to: b) }
    mutating func move(_ id: Int, from a: (Double, Double), to b: (Double, Double), steps: Int = 20) {
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            now += 0.01; send(.key(down: true))
            frame([(id, a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)])
        }
    }
    mutating func up() { now += 0.01; send(.key(down: true)); frame([]) }
    mutating func draw(_ points: [Point], id: Int = 1) {
        for (i, p) in points.enumerated() {
            now += 0.01; send(.key(down: true))
            frame([(id, p.x, p.y)], phase: i == 0 ? .began : .touching)
        }
        up()
    }

    var slideTotal: Double { events.reduce(0) { if case .slide(_, let d) = $1 { $0 + d } else { $0 } } }
    var buttons: [Int] { events.compactMap { if case .button(let i) = $0 { i } else { nil } } }
    var effects: [PadEvent] { events.filter(\.isEffect) }
}

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
