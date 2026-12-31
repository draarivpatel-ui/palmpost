import Foundation

/// A shape somebody taught, as the strokes that were drawn.
public struct ShapeTemplate: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var samples: [[Point]]
    public init(id: String, samples: [[Point]]) { self.id = id; self.samples = samples }
}

enum Stroke {
    static let count = 40

    static func length(_ p: [Point]) -> Double { zip(p, p.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }

    /// The same number of points at equal steps along the stroke, centred, with the longer side as 1.
    /// The proportions stay, so a flat line never becomes a tall one.
    static func normal(_ raw: [Point]) -> [Point]? {
        guard raw.count > 1, raw.allSatisfy(\.isFinite) else { return nil }
        let total = length(raw)
        guard total.isFinite, total > 0 else { return nil }
        let step = total / Double(count - 1)
        var out = [raw[0]], travelled = 0.0, previous = raw[0]
        for next in raw.dropFirst() {
            var gap = previous.distance(to: next)
            while travelled + gap >= step, out.count < count {
                let t = (step - travelled) / gap
                previous = Point(previous.x + (next.x - previous.x) * t, previous.y + (next.y - previous.y) * t)
                out.append(previous)
                gap = previous.distance(to: next); travelled = 0
                if gap == 0 { break }
            }
            travelled += gap; previous = next
        }
        while out.count < count { out.append(raw[raw.count - 1]) }
        let xs = out.map(\.x), ys = out.map(\.y)
        let size = max(xs.max()! - xs.min()!, ys.max()! - ys.min()!)
        guard size > 0 else { return nil }
        let cx = xs.reduce(0, +) / Double(count), cy = ys.reduce(0, +) / Double(count)
        return out.map { Point(($0.x - cx) / size, ($0.y - cy) / size) }
    }

    static func isClosed(_ p: [Point]) -> Bool { p[0].distance(to: p[p.count - 1]) < 0.25 && length(p) > 1.8 }

    /// The mean distance between two normal strokes. Small turns are forgiven, and a closed shape may start anywhere.
    static func distance(_ a: [Point], _ b: [Point]) -> Double {
        let shifts = isClosed(a) && isClosed(b) ? Array(stride(from: 0, to: count, by: 2)) : [0]
        var best = Double.infinity
        for degrees in stride(from: -12.0, through: 12, by: 6) {
            let s = sin(degrees * .pi / 180), c = cos(degrees * .pi / 180)
            let turned = a.map { Point($0.x * c - $0.y * s, $0.x * s + $0.y * c) }
            for shift in shifts {
                var sum = 0.0
                for i in 0..<count { sum += turned[(i + shift) % count].distance(to: b[i]) }
                best = min(best, sum / Double(count))
            }
        }
        return best
    }
}

public struct ShapeMatcher: Sendable {
    public enum Result: Equatable, Sendable { case none, match(String), unsure([String]) }

    static let sure = 0.12
    static let maybe = 0.17
    static let margin = 0.045

    private let known: [(id: String, samples: [[Point]])]

    public init(templates: [ShapeTemplate]) {
        known = templates.map { ($0.id, $0.samples.compactMap(Stroke.normal)) }.filter { !$0.1.isEmpty }
    }

    /// Two shapes that are both close are never decided by a hair: the person is asked.
    public func match(_ stroke: [Point]) -> Result {
        guard let drawn = Stroke.normal(stroke) else { return .none }
        let ranked = known.map { shape in (id: shape.id, distance: shape.samples.map { Stroke.distance(drawn, $0) }.min()!) }
            .sorted { $0.distance < $1.distance }
        guard let best = ranked.first, best.distance <= Self.maybe else { return .none }
        let rivals = ranked.dropFirst().filter { $0.distance - best.distance < Self.margin && $0.distance <= Self.maybe + Self.margin }
        if best.distance <= Self.sure, rivals.isEmpty { return .match(best.id) }
        return .unsure(([best] + rivals.prefix(1)).map(\.id))
    }
}

/// Teaches one shape by drawing it three times.
public struct ShapeTeacher: Sendable {
    public enum Answer: Equatable, Sendable {
        case more(Int)
        /// This drawing did not look like the ones before it. It was not kept.
        case different(Int)
        case tooClose(to: String)
        case unclear
        case done
    }
    public static let needed = 3
    static let alike = 0.14

    public private(set) var samples: [[Point]] = []
    private let others: [ShapeTemplate]
    public init(others: [ShapeTemplate]) { self.others = others }

    public mutating func add(_ stroke: [Point]) -> Answer {
        guard let drawn = Stroke.normal(stroke) else { return .unclear }
        for sample in samples.compactMap(Stroke.normal) where Stroke.distance(drawn, sample) > Self.alike {
            return .different(Self.needed - samples.count)
        }
        samples.append(stroke)
        if samples.count < Self.needed { return .more(Self.needed - samples.count) }
        let kept = samples.compactMap(Stroke.normal)
        for other in others {
            for known in other.samples.compactMap(Stroke.normal) where kept.contains(where: { Stroke.distance($0, known) < ShapeMatcher.sure }) {
                samples = []
                return .tooClose(to: other.id)
            }
        }
        return .done
    }
}
