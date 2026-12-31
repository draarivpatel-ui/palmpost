import Foundation
import PadEngine

/// What the on screen display shows. A plain value, so it can be drawn without a trackpad.
public struct PadScene: Equatable, Sendable {
    public enum Reading: Equatable, Sendable { case level(EdgeControl, Double), steps(EdgeControl, Int) }
    public struct Note: Equatable, Sendable {
        public enum Tone: Sendable { case plain, good, trouble }
        public var text: String
        public var tone: Tone
        public init(_ text: String, _ tone: Tone = .plain) { self.text = text; self.tone = tone }
    }
    public var isShown = false
    public var pad: Pad
    public var left: EdgeControl
    public var right: EdgeControl
    public var bottom: EdgeControl
    public var zone: PadMachine.Zone?
    public var reading: Reading?
    public var note: Note?
    /// The drawing in millimetres.
    public var trail: [Point] = []
    /// Names of the shapes in question. The top row shows them and "Neither".
    public var question: [String]?
    public var pressed: Int?
    public var surface = SurfaceSize(width: 125, height: 77)

    public init(book: PadBook, pad: Pad) {
        self.pad = pad
        left = book.control(on: .left, of: pad); right = book.control(on: .right, of: pad); bottom = book.control(on: .bottom, of: pad)
    }
    public func control(on edge: PadMachine.Edge) -> EdgeControl {
        switch edge { case .left: left; case .right: right; case .bottom: bottom }
    }
    /// The same news for VoiceOver.
    public var spoken: String? {
        if let question { return "Did you mean " + question.joined(separator: " or ") + "? Tap the top row to answer." }
        if let note { return note.text }
        switch reading {
        case .level(let c, let v): return "\(c.title) \(Int((v * 100).rounded())) percent"
        case .steps(_, let n): return n == 0 ? nil : "\(abs(n)) \(abs(n) == 1 ? "step" : "steps") \(n > 0 ? "forward" : "back")"
        case nil: return nil
        }
    }
}
