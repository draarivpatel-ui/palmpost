import Foundation
import Testing
@testable import PadEngine

@Suite struct AstraLast {
    let line = [Point(40,40), Point(50,40), Point(60,40)]
    @Test func timedOutAnswerEcho() {
        var config = PadMachine.Config()
        config.shapes = ["A","B"].map { ShapeTemplate(id:$0, samples:[line]) }
        let c = FilterTests.Clock(), h = FilterTests()
        var events:[PadEvent] = []
        let s = PadSession(config: config, clock:{c.now}) { events += $0 }
        let f = FilterTests.Filter(gate:s.gate)
        s.handle(.key(down:true))
        h.frame(s,40,40,.began); c.now += 0.01; h.frame(s,50,40,.touching); c.now += 0.01; h.frame(s,60,40,.touching); c.now += 0.01; h.frame(s,0,0,.ended)
        #expect(events.contains { if case .ask = $0 {true} else {false} })
        for _ in 0..<39 { c.now += 0.1; s.handle(.key(down:true)) }
        c.now += 0.04; h.frame(s,120,74,.began); c.now += 0.08; h.frame(s,0,0,.ended)
        #expect(events.filter { $0.isEffect }.isEmpty)
        #expect(events.contains(.askEnded))
        #expect(f.keeps(.down(.left), at:c.now+0.04))
    }
    @Test func earlierMovesAtLift() {
        var r = Rig()
        r.frame([(1,60,50)], phase:.began); r.now += 0.04; r.hold()
        r.now += 0.02; r.raw([r.touch(1,60,50),r.touch(2,87,73,.began)])
        r.now += 0.02; r.raw([r.touch(1,60,47),r.touch(2,87,70)])
        r.now += 0.02; r.raw([r.touch(1,60,44)])
        print("Actual events", r.effects); #expect(r.effects.isEmpty)
    }
    @Test func earlierMovesTogetherOnEdge() {
        var r = Rig()
        r.frame([(1,100,40)], phase:.began); r.now += 0.04; r.hold()
        for i in 0...7 {
            r.now += 0.01
            r.raw([r.touch(1,100,40+Double(i)),r.touch(2,120,40+Double(i),i == 0 ? .began : .touching)])
        }
        #expect(r.events.contains(.twoFingers))
        print("Actual events", r.effects); #expect(r.effects.isEmpty)
    }
    @Test func invisibleUnusedShape() throws {
        var b = PadBook.starter
        let shape = ShapeTemplate(id:"Extra",samples:[line])
        let card = RuleTests().card([shape],[.nothing])
        let fitted = b.fitted(try PadCard.read(JSONEncoder().encode(card)))
        let shown = fitted.effects(mirrored:false)
        b.install(fitted)
        #expect(!b.shapes.contains(shape) || shown.contains { $0.drawing == line })
    }
}
