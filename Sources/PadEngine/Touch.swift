import Foundation

public struct Point: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }

    public var isFinite: Bool { x.isFinite && y.isFinite }
    public func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }

    // Written as [x, y] so that exported shapes stay readable.
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        x = try c.decode(Double.self); y = try c.decode(Double.self)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(x); try c.encode(y)
    }
}

/// The size of a trackpad in millimetres.
public struct SurfaceSize: Hashable, Sendable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
    var isUsable: Bool { width.isFinite && height.isFinite && (40...400).contains(width) && (30...400).contains(height) }
}

/// One finger in one frame. The position goes from 0 to 1, starting at the bottom left corner.
public struct Touch: Hashable, Sendable {
    public enum Phase: Hashable, Sendable, CaseIterable {
        case hovering, began, touching, ended
        var isContact: Bool { self == .began || self == .touching }
    }
    public var id: Int
    public var phase: Phase
    public var position: Point
    /// The longer side of the contact patch. A palm is much longer than a fingertip.
    public var majorAxis: Double
    public init(id: Int, phase: Phase, position: Point, majorAxis: Double) {
        self.id = id; self.phase = phase; self.position = position; self.majorAxis = majorAxis
    }
}

public struct TouchFrame: Hashable, Sendable {
    public var device: UInt64
    public var surface: SurfaceSize
    public var touches: [Touch]
    /// Counts up for every frame the reader received. Frames that overtook each other are dropped.
    public var number: UInt64?
    public init(device: UInt64, surface: SurfaceSize, touches: [Touch], number: UInt64? = nil) {
        self.device = device; self.surface = surface; self.touches = touches; self.number = number
    }
    public static let mostTouches = 20

    /// A frame that makes no sense is never guessed at. It gives the trackpad back instead.
    var isSane: Bool {
        guard surface.isUsable, touches.count <= Self.mostTouches else { return false }
        guard Set(touches.map(\.id)).count == touches.count else { return false }
        return touches.allSatisfy {
            $0.position.isFinite && (0...1).contains($0.position.x) && (0...1).contains($0.position.y)
                && $0.majorAxis.isFinite && $0.majorAxis >= 0
        }
    }
}
