import Foundation
import Testing
@testable import PadEngine

enum Drawn {
    static func path(_ corners: [(Double, Double)], size: Double = 30, at c: (Double, Double) = (45, 25), wobble: Double = 0, seed: UInt64 = 1) -> [Point] {
        var g = SeededRandom(state: seed); var out: [Point] = []
        for i in 1..<corners.count {
            for s in 0..<12 {
                let t = Double(s) / 12, a = corners[i - 1], b = corners[i]
                out.append(Point(c.0 + size * (a.0 + (b.0 - a.0) * t) + Double.random(in: -1...1, using: &g) * wobble,
                                 c.1 + size * (a.1 + (b.1 - a.1) * t) + Double.random(in: -1...1, using: &g) * wobble))
            }
        }
        out.append(Point(c.0 + size * corners.last!.0, c.1 + size * corners.last!.1))
        return out
    }
    static func circle(start: Double = 90, clockwise: Bool = true, size: Double = 26, squash: Double = 1, wobble: Double = 0, seed: UInt64 = 1) -> [Point] {
        path((0...36).map { i in
            let a = (start + (clockwise ? -10.0 : 10.0) * Double(i)) * .pi / 180
            return (0.5 + 0.5 * cos(a), 0.5 + 0.5 * sin(a) * squash)
        }, size: size, wobble: wobble, seed: seed)
    }
    static let shapes: [String: [(Double, Double)]] = [
        "check": [(0, 0.5), (0.35, 0), (1, 1)], "z": [(0, 1), (1, 1), (0, 0), (1, 0)],
        "caret": [(0, 0), (0.5, 1), (1, 0)], "vee": [(0, 1), (0.5, 0), (1, 1)],
        "right": [(0, 0.5), (1, 0.5)], "left": [(1, 0.5), (0, 0.5)], "up": [(0.5, 0), (0.5, 1)],
        "ell": [(0, 1), (0, 0), (0.7, 0)],
    ]
    static func book() -> [ShapeTemplate] {
        shapes.sorted { $0.key < $1.key }.map { name, c in
            ShapeTemplate(id: name, samples: (1...3).map { path(c, size: 26 + Double($0) * 2, wobble: 0.4, seed: UInt64($0)) })
        } + [ShapeTemplate(id: "circle", samples: (1...3).map { circle(start: 80 + Double($0) * 5, wobble: 0.4, seed: UInt64($0)) })]
    }
}

@Suite struct ShapeTests {
    @Test func knowsItsOwnShapesDrawnAgain() {
        let m = ShapeMatcher(templates: Drawn.book()); var wrong = 0, unsure = 0, total = 0
        for (name, c) in Drawn.shapes {
            for seed in 10..<40 {
                total += 1
                switch m.match(Drawn.path(c, size: 18 + Double(seed), wobble: 1.0, seed: UInt64(seed))) {
                case .match(let id): if id != name { wrong += 1 }
                default: unsure += 1
                }
            }
        }
        #expect(wrong == 0)
        #expect(Double(unsure) / Double(total) < 0.05)
    }
    @Test func aCircleMayStartAnywhere() {
        let m = ShapeMatcher(templates: Drawn.book())
        for start in stride(from: 0.0, to: 360, by: 45) { #expect(m.match(Drawn.circle(start: start, wobble: 0.5, seed: 9)) == .match("circle")) }
    }
    @Test func directionsAreDifferentShapes() {
        let m = ShapeMatcher(templates: Drawn.book())
        #expect(m.match(Drawn.path(Drawn.shapes["left"]!, seed: 5)) == .match("left"))
        #expect(m.match(Drawn.path(Drawn.shapes["right"]!, seed: 5)) == .match("right"))
    }
    @Test func scribblesAreNotShapes() {
        let m = ShapeMatcher(templates: Drawn.book()); var fired = 0
        for seed in 0..<200 {
            var g = SeededRandom(state: UInt64(seed) + 500)
            let c = (0..<7).map { _ in (Double.random(in: 0...1, using: &g), Double.random(in: 0...1, using: &g)) }
            if case .match = m.match(Drawn.path(c)) { fired += 1 }
        }
        #expect(fired <= 2)
    }
    @Test func inBetweenShapesAreAsked() {
        // Halfway between a caret and a line going up and to the right.
        let two = [ShapeTemplate(id: "a", samples: [Drawn.path([(0, 0), (0.5, 1), (1, 0)])]),
                   ShapeTemplate(id: "b", samples: [Drawn.path([(0, 0), (0.5, 1), (1, 0.7)])])]
        guard case .unsure(let ids) = ShapeMatcher(templates: two).match(Drawn.path([(0, 0), (0.5, 1), (1, 0.35)])) else { Issue.record("did not ask"); return }
        #expect(Set(ids) == ["a", "b"])
    }
    @Test func badStrokesAreNothing() {
        let m = ShapeMatcher(templates: Drawn.book())
        #expect(m.match([]) == .none)
        #expect(m.match([Point(1, 1)]) == .none)
        #expect(m.match(Array(repeating: Point(1, 1), count: 50)) == .none)
        #expect(m.match([Point(0, 0), Point(.nan, 1), Point(2, 2)]) == .none)
        #expect(ShapeMatcher(templates: []).match(Drawn.circle()) == .none)
    }
    @Test func teachingNeedsThreeAlike() {
        var t = ShapeTeacher(others: [])
        #expect(t.add(Drawn.path(Drawn.shapes["z"]!, seed: 1)) == .more(2))
        #expect(t.add(Drawn.path(Drawn.shapes["z"]!, wobble: 0.8, seed: 2)) == .more(1))
        #expect(t.add(Drawn.circle()) == .different(1))
        #expect(t.add(Drawn.path(Drawn.shapes["z"]!, wobble: 0.8, seed: 3)) == .done)
        #expect(t.samples.count == 3)
    }
    @Test func teachingWarnsAboutATwin() {
        var t = ShapeTeacher(others: Drawn.book())
        _ = t.add(Drawn.path(Drawn.shapes["z"]!, seed: 1)); _ = t.add(Drawn.path(Drawn.shapes["z"]!, seed: 2))
        #expect(t.add(Drawn.path(Drawn.shapes["z"]!, seed: 3)) == .tooClose(to: "z"))
    }
    @Test func theMachineMatchesAndAsks() {
        var c = PadMachine.Config(); c.shapes = Drawn.book()
        var r = Rig(c); r.hold(); r.draw(Drawn.path(Drawn.shapes["z"]!, wobble: 0.5, seed: 7))
        #expect(r.effects == [.shape("z")])
        c.shapes = [ShapeTemplate(id: "a", samples: [Drawn.path([(0, 0), (0.5, 1), (1, 0)])]),
                    ShapeTemplate(id: "b", samples: [Drawn.path([(0, 0), (0.5, 1), (1, 0.7)])])]
        let between = Drawn.path([(0, 0), (0.5, 1), (1, 0.35)])
        var q = Rig(c); q.hold(); q.draw(between)
        #expect(q.effects.isEmpty)
        guard case .ask(let ids)? = q.events.last(where: { if case .ask = $0 { true } else { false } }) else { Issue.record("no question"); return }
        q.down(60, 74); q.up()   // middle of three answers
        #expect(q.effects == [.shape(ids[1])])
        // "Neither", a timeout and letting go all do nothing.
        var n = Rig(c); n.hold(); n.draw(between); n.down(120, 74); n.up(); #expect(n.effects.isEmpty); #expect(n.events.contains(.askEnded))
        var o = Rig(c); o.hold(); o.draw(between); o.wait(5); #expect(o.effects.isEmpty); #expect(o.events.contains(.askEnded))
        var l = Rig(c); l.hold(); l.draw(between); l.letGo(); l.now += 0.1; l.hold(); l.down(10, 74); l.up(); #expect(l.effects == [.button(0)])
    }
    @Test func recordingOnlyHandsOverTheStroke() {
        var c = PadMachine.Config(); c.shapes = Drawn.book(); c.recording = true
        var r = Rig(c); r.hold(); r.draw(Drawn.path(Drawn.shapes["z"]!))
        #expect(r.effects.isEmpty)
        #expect(r.events.contains { if case .stroke(let p) = $0 { p.count > 20 } else { false } })
    }
}
