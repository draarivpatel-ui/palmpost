import Foundation

/// Reads the touch records of the Mac's private trackpad framework.
///
/// Apple does not document them. The layout used here is the one that several public projects have described
/// since 2009: 96 bytes per touch. Anything that does not fit is refused, never guessed.
public enum RawTouchDecoder {
    public struct Problem: Error, Equatable { public let what: String }

    public static let recordSize = 96
    private enum Offset { static let id = 16, state = 20, x = 32, y = 36, majorAxis = 60 }

    public static func decode(_ bytes: UnsafeRawBufferPointer, count: Int) throws -> [Touch] {
        guard (0...TouchFrame.mostTouches).contains(count) else { throw Problem(what: "touch count \(count)") }
        guard bytes.count >= count * recordSize else { throw Problem(what: "short frame") }
        return try (0..<count).map { i in
            let base = i * recordSize
            func read<T>(_ offset: Int, _ type: T.Type) -> T { bytes.loadUnaligned(fromByteOffset: base + offset, as: type) }
            let phase: Touch.Phase = switch read(Offset.state, Int32.self) {
            case 0, 1, 2, 6: .hovering
            case 3: .began
            case 4: .touching
            case 5, 7: .ended
            case let other: throw Problem(what: "touch state \(other)")
            }
            let x = Double(read(Offset.x, Float.self)), y = Double(read(Offset.y, Float.self))
            let axis = Double(read(Offset.majorAxis, Float.self))
            guard x.isFinite, y.isFinite, (-0.1...1.1).contains(x), (-0.1...1.1).contains(y) else { throw Problem(what: "position") }
            guard axis.isFinite, (0...300).contains(axis) else { throw Problem(what: "contact size") }
            return Touch(id: Int(read(Offset.id, Int32.self)), phase: phase,
                         position: Point(min(1, max(0, x)), min(1, max(0, y))), majorAxis: axis)
        }
    }
}
