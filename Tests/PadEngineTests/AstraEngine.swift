import Foundation
import Testing
@testable import PadEngine

@Suite struct AstraEngine {
    @Test func neitherAtTimeout() throws {
        var c = PadMachine.Config()
        let line = [Point(40, 40), Point(50, 40), Point(60, 40)]
        c.shapes = ["A", "B"].map { ShapeTemplate(id: $0, samples: [line]) }
        var r = Rig(c)
        r.hold()
        r.draw(line)
        try #require(r.events.contains { if case .ask = $0 { true } else { false } })
        r.wait(3.94)
        r.down(120, 74)
        r.wait(0.08)
        r.up()
        #expect(r.effects.isEmpty)
    }

    @Test func twoLateClicks() {
        let c = FilterTests.Clock(), helper = FilterTests()
        let s = helper.session(c), f = FilterTests.Filter(gate: s.gate)
        s.handle(.key(down: true))
        for _ in 0..<2 {
            c.now += 0.04
            helper.frame(s, 10, 74, .began)
            c.now += 0.06
            helper.frame(s, 10, 74, .ended)
        }
        for _ in 0..<2 {
            c.now += 0.05
            #expect(f.keeps(.down(.left), at: c.now))
            _ = f.keeps(.up(.left), at: c.now)
        }
    }

    @Test func oldFingerPlusNewFinger() {
        var r = Rig()
        r.frame([(1, 60, 40)], phase: .began)
        r.now += 0.04
        r.hold()
        r.now += 0.02
        r.raw([r.touch(1, 61, 40), r.touch(2, 35, 74, .began)])
        r.now += 0.03
        r.raw([r.touch(1, 66, 41), r.touch(2, 40, 75)])
        r.up()
        #expect(r.effects.isEmpty)
    }

    @Test func differentSample() throws {
        let tick = PadBook.starter.shapes[1].samples[0]
        let line = [Point(40, 40), Point(50, 40), Point(60, 40)]
        let shape = ShapeTemplate(id: "Tick", samples: [tick, line])
        let p = Pad(name: "Demo", left: .off, right: .off, bottom: .off,
                    buttons: [], shapes: [.init(shape: "Tick", action: .sleepDisplay)])
        let data = try JSONEncoder().encode(PadCard(pad: p, shapes: [shape]))
        // Such a file is refused, so there is nothing left to draw.
        #expect(throws: PadFileProblem.self) { try PadCard.read(data) }
    }
}

extension AstraEngine {
    @Test func importCannotRetargetShape() throws {
        let shown = ShapeTemplate(id: "Tick", samples: [Drawn.path(Drawn.shapes["check"]!)])
        let unused = ShapeTemplate(id: "Tick 2", samples: [Drawn.path(Drawn.shapes["left"]!)])
        let p = Pad(name: "Demo", left: .off, right: .off, bottom: .off, buttons: [],
                    shapes: [.init(shape: "Tick", action: .sleepDisplay)])
        let data = try JSONEncoder().encode(PadCard(pad: p, shapes: [shown, unused]))
        // A shape that the pad does not use is refused. Names that collide are in RuleTests.
        #expect(throws: PadFileProblem.self) { try PadCard.read(data) }
    }

    @Test func oneIsNotTwo() {
        var b = PadBook.starter
        b.pads[0].buttons = []
        b.pads[0].shapes = []
        b.pads[0].left = .off
        b.pads[0].right = .off
        b.pads[0].bottom = .off
        var check = TrackpadCheck(book: b, pad: b.pads[0])
        var r = Rig(b.machineConfig(for: b.pads[0]))
        r.hold()
        r.down(55, 40)
        r.up()
        r.down(55, 40)
        r.send(.mouseButton(down: true))
        r.up()
        r.letGo()
        check.take(r.events)
        #expect(check.current?.kind == .twoFingers)
    }

    @Test func secondDeviceCannotLiftFirst() {
        var r = Rig()
        r.device = 0
        r.hold()
        r.down(10, 74)
        // Unrelated device also got ID 0. Its empty frame is not a lift on the first one.
        r.now += 0.04
        r.surface = SurfaceSize(width: 160, height: 115)
        r.frame([])
        #expect(r.effects.isEmpty)
    }
}

extension AstraEngine {
    @Test func neitherIsAlwaysSafe() throws {
        let line = [Point(40, 40), Point(50, 40), Point(60, 40)]
        let names = ["Neither", "One"]
        let templates = names.map { ShapeTemplate(id: $0, samples: [line]) }
        let p = Pad(name: "Demo", left: .off, right: .off, bottom: .off,
                    buttons: [], shapes: names.map { .init(shape: $0, action: .sleepDisplay) })
        // The name is taken by the answer of the app itself.
        let data = try JSONEncoder().encode(PadCard(pad: p, shapes: templates))
        #expect(throws: PadFileProblem.self) { try PadCard.read(data) }
    }
}
