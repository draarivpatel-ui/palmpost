import Foundation
import Testing
@testable import PadEngine

@Suite struct DecoderTests {
    /// Builds the 96 byte records the way the public headers describe them.
    static func bytes(_ touches: [(id: Int32, state: Int32, x: Float, y: Float, axis: Float)]) -> [UInt8] {
        var out: [UInt8] = []
        for t in touches {
            var r = [UInt8](repeating: 0, count: 96)
            func put<T>(_ v: T, _ at: Int) { withUnsafeBytes(of: v) { for (i, b) in $0.enumerated() { r[at + i] = b } } }
            put(Int32(7), 0); put(Double(12.5), 8); put(t.id, 16); put(t.state, 20); put(t.x, 32); put(t.y, 36)
            put(Float(0.5), 48); put(Float(1.5), 56); put(t.axis, 60); put(Float(7), 64)
            out += r
        }
        return out
    }
    func decode(_ b: [UInt8], _ n: Int) throws -> [Touch] { try b.withUnsafeBytes { try RawTouchDecoder.decode($0, count: n) } }

    @Test func readsTouches() throws {
        let t = try decode(Self.bytes([(1, 3, 0.25, 0.5, 9), (2, 4, 0.75, 0.1, 30), (3, 5, 0.5, 0.5, 8), (4, 2, 0.5, 0.5, 8)]), 4)
        #expect(t.map(\.id) == [1, 2, 3, 4])
        #expect(t.map(\.phase) == [.began, .touching, .ended, .hovering])
        #expect(t[0].position == Point(0.25, 0.5)); #expect(t[1].majorAxis == 30)
    }
    @Test func emptyFramesAreFine() throws { #expect(try decode([], 0).isEmpty) }
    @Test func refusesWhatItDoesNotUnderstand() {
        let good = Self.bytes([(1, 4, 0.5, 0.5, 9)])
        #expect(throws: RawTouchDecoder.Problem.self) { try decode(good, -1) }
        #expect(throws: RawTouchDecoder.Problem.self) { try decode(good, 2) }
        #expect(throws: RawTouchDecoder.Problem.self) { try decode(good, 4000) }
        for t: (Int32, Int32, Float, Float, Float) in [(1, 9, 0.5, 0.5, 9), (1, -1, 0.5, 0.5, 9), (1, 4, .nan, 0.5, 9), (1, 4, 5, 0.5, 9), (1, 4, 0.5, -3, 9), (1, 4, 0.5, 0.5, .infinity), (1, 4, 0.5, 0.5, -4)] {
            #expect(throws: RawTouchDecoder.Problem.self) { try decode(Self.bytes([(t.0, t.1, t.2, t.3, t.4)]), 1) }
        }
    }
    @Test func smallOvershootIsClamped() throws { #expect(try decode(Self.bytes([(1, 4, 1.02, -0.01, 9)]), 1)[0].position == Point(1, 0)) }
    @Test func randomBytesNeverCrash() {
        var g = SeededRandom(state: 3)
        for _ in 0..<3000 { _ = try? decode((0..<192).map { _ in UInt8.random(in: 0...255, using: &g) }, 2) }
    }
}
