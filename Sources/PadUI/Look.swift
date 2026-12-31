import AppKit
import CoreText
import SwiftUI

/// Enamel on a signpost: bottle green, cream, and one signal orange for whatever is active.
public enum Look {
    static let green = Color(red: 0.059, green: 0.239, blue: 0.200)
    static let greenLift = Color(red: 0.094, green: 0.310, blue: 0.263)
    static let cream = Color(red: 0.957, green: 0.937, blue: 0.882)
    static let creamShade = Color(red: 0.894, green: 0.867, blue: 0.788)
    static let ink = Color(red: 0.071, green: 0.133, blue: 0.114)
    static let signal = Color(red: 0.961, green: 0.451, blue: 0.227)

    static let quiet = Color.primary.opacity(0.72)

    struct Paint {
        var ground, channel, line, rim, text, soft: Color
        static func of(_ scheme: ColorScheme) -> Paint {
            scheme == .dark
                ? Paint(ground: green, channel: greenLift, line: cream.opacity(0.22), rim: cream.opacity(0.36), text: cream, soft: cream.opacity(0.78))
                : Paint(ground: cream, channel: creamShade, line: green.opacity(0.25), rim: green.opacity(0.36), text: green, soft: ink.opacity(0.78))
        }
    }
    static let accent = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(red: 0.46, green: 0.78, blue: 0.67, alpha: 1) : NSColor(red: 0.059, green: 0.330, blue: 0.270, alpha: 1)
    })

    private static let register: Bool = {
        // In the app the resources sit in the app's own folder, during development next to the built files.
        let name = "PalmpostSign.ttf"
        let places = [Bundle.main.resourceURL?.appendingPathComponent(name),
                      Bundle.main.bundleURL.appendingPathComponent("Palmpost_PadUI.bundle/\(name)"),
                      Bundle.main.bundleURL.appendingPathComponent("Palmpost_PadUI.bundle/Contents/Resources/\(name)")]
        for case let url? in places where FileManager.default.fileExists(atPath: url.path) {
            return CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return false
    }()
    /// The app's own lettering. Used for the name and for big numbers only.
    static func sign(_ size: CGFloat) -> Font { _ = register; return .custom("PalmpostSign", fixedSize: size) }
}

/// One arm of a signpost, pointing left, right, up or down.
struct Arm: Shape {
    enum Way { case left, right, up, down }
    var way: Way
    var tip: CGFloat = 12
    func path(in r: CGRect) -> Path {
        let c: CGFloat = 4
        var p = Path()
        switch way {
        case .right, .left:
            p.move(to: CGPoint(x: r.minX + c, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - tip, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX - tip, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY)); p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - c), control: CGPoint(x: r.minX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + c)); p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            p.closeSubpath()
            return way == .right ? p : p.applying(CGAffineTransform(translationX: r.minX + r.maxX, y: 0).scaledBy(x: -1, y: 1))
        case .down, .up:
            p.move(to: CGPoint(x: r.minX + c, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - tip)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - tip))
            p.addLine(to: CGPoint(x: r.minX, y: r.minY + c)); p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            p.closeSubpath()
            return way == .down ? p : p.applying(CGAffineTransform(translationX: 0, y: r.minY + r.maxY).scaledBy(x: 1, y: -1))
        }
    }
}

/// The sign of the app: a post with one arm to each side, like the two edges of the pad.
public struct PostMark: Shape {
    public init() {}
    public func path(in r: CGRect) -> Path {
        let u = min(r.width, r.height) / 100
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.midX + (x - 50) * u, y: r.midY + (y - 50) * u) }
        func shape(_ c: [(CGFloat, CGFloat)]) -> Path { var p = Path(); p.addLines(c.map { pt($0.0, $0.1) }); p.closeSubpath(); return p }
        var p = shape([(42, 9), (50, 2), (58, 9), (58, 14), (82, 14), (97, 27), (82, 40), (30, 40), (30, 14), (42, 14)])
        p.addPath(shape([(18, 47), (70, 47), (70, 73), (58, 73), (58, 98), (42, 98), (42, 73), (18, 73), (3, 60)]))
        return p
    }
}
