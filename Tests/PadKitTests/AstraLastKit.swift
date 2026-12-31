import Foundation
import Testing
@testable import PadEngine
@testable import PadKit

@Suite struct AstraLastKit {
    @Test func liftJustAfterKeyUp() {
        let d = Desk(); d.hold(); d.touch(10,74,.began)
        var filter = EventFilter(gate:d.pad.gate)
        d.keys.set(down:false); d.now.value += 0.06
        d.touches.send(.init(device:1,surface:.init(width:125,height:77),touches:[]))
        d.pad.settle()
        #expect(d.mac.log.isEmpty); #expect(!d.pad.isHeld)
        #expect(filter.keeps(.down(.left),at:d.now.value+0.04) == true)
    }
    @Test func echoAfterAppOpens() {
        var b = PadBook.starter
        b.pads[0].buttons[0].action = .openApp(bundle:"com.apple.finder",name:"Finder")
        let d = Desk(book:b); d.front.bundleIdentifier = "editor"; d.hold(); d.tap(10,74)
        var filter = EventFilter(gate:d.pad.gate)
        #expect(d.mac.log == ["Open Finder"]); #expect(d.pad.gate.awaitsClick(at:d.now.value))
        d.front.bundleIdentifier = "com.apple.finder"; d.step(0.02)
        #expect(!d.pad.isHeld); #expect(d.pointer.isActive)
        #expect(filter.keeps(.down(.left),at:d.now.value+0.04) == true)
    }
    /// Astra's test showed that clicks got through. Now they do not, so it asks for the opposite.
    @Test func checkingStillClicks() {
        let d = Desk(); d.pad.setChecking(true,pad:PadBook.starter.everyday); d.hold()
        d.tap(60,40); var filter = EventFilter(gate:d.pad.gate)
        #expect(d.mac.log.isEmpty)
        #expect(filter.keeps(.down(.left),at:d.now.value+0.02) == true)
        #expect(filter.keeps(.up(.left),at:d.now.value+0.03) == true)
    }
    @Test func twoFingersChangeVolume() {
        let d = Desk()
        func fingers(_ offset:Double,_ phase:Touch.Phase) {
            d.step()
            func t(_ i:Int, _ x:Double, _ y:Double,_ phase:Touch.Phase) -> Touch { Touch(id:i,phase:phase,position:Point(x/125,y/77),majorAxis:9) }
            d.touches.send(.init(device:1,surface:.init(width:125,height:77),touches:[t(1,100,40+offset,.touching),t(2,120,40+offset,phase)]))
            d.pad.settle()
        }
        d.hold()
        fingers(0,.began)
        for i in 1...7 {fingers(Double(i),.touching)}
        print("Actual volume actions", d.mac.log)
        #expect(d.mac.log.isEmpty)
    }
    @Test func scrollWithFingerAlreadyDown() {
        let d = Desk()
        d.hold(); d.letGo()
        func frame(_ y:Double, _ newY:Double?, _ phase:Touch.Phase = .touching) {
            d.step()
            var contacts = [Touch(id:1,phase:phase,position:Point(60/125,y/77),majorAxis:9)]
            if let newY {contacts += [Touch(id:2,phase:newY == 73 ? .began : .touching,position:Point(87/125,newY/77),majorAxis:9)]}
            d.touches.send(.init(device:1,surface:.init(width:125,height:77),touches:contacts))
            d.pad.settle()
        }
        frame(50,nil,.began); d.hold(); frame(50,73); frame(47,70); frame(44,nil)
        print("Actual scroll actions", d.mac.log)
        #expect(d.mac.log.isEmpty)
    }
    @Test func interruptInsideLastFrontCheck() throws {
        final class Front: FrontAppLooking, @unchecked Sendable {
            let entered = DispatchSemaphore(value:0), resume = DispatchSemaphore(value:0)
            let calls = Box(0)
            var bundleIdentifier: String? {"test"}
            var identity: String? {
                calls.value += 1
                if calls.value == 6 { entered.signal(); _ = resume.wait(timeout:.now()+2) }
                return "test"
            }
        }
        let keys = RehearsalKeys(), mac = RehearsalMac(), touches = RehearsalTouches(), front = Front(), now = Box(100.0)
        let p = PadController(book:.starter,ports:.init(keys:keys,touches:touches,pointer:RehearsalPointer(),mac:mac,frontApp:front,clock:{now.value}),onScene:{_ in})
        keys.set(down:true); p.look(); p.settle()
        let size = SurfaceSize(width:125,height:77)
        touches.send(.init(device:1,surface:size,touches:[Touch(id:1,phase:.began,position:Point(0.06,0.97),majorAxis:9)]))
        now.value += 0.05; touches.send(.init(device:1,surface:size,touches:[]))
        try #require(front.entered.wait(timeout:.now()+1) == .success)
        p.interrupt(.lock); now.value += 1
        front.resume.signal(); p.settle()
        print("After simulated lock", mac.log)
        #expect(mac.log.isEmpty); p.stop()
    }
}
