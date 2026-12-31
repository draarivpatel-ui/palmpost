import Foundation

/// The page "Check my trackpad": one thing after the other, on the person's own Mac.
public struct TrackpadCheck: Sendable {
    public enum Kind: Hashable, Sendable { case key, edge(PadMachine.Edge), button(Int), shape(String), tap, twoFingers, release }
    /// `worked` means that the gesture was recognized. What it would have done is not part of the check.
    public enum Result: Sendable { case waiting, worked, didNotWork }
    public struct Step: Sendable, Identifiable {
        public var kind: Kind
        public var title: String
        /// The same step without anything the person typed, for the report.
        public var plainTitle: String
        public var result = Result.waiting
        public var id: Kind { kind }
    }

    public private(set) var steps: [Step]
    /// What was noticed instead of the thing that was asked for.
    public private(set) var hint: String?
    private var slid: [PadMachine.Edge: Double] = [:]

    public init(book: PadBook, pad: Pad) {
        func edge(_ e: PadMachine.Edge) -> Step? {
            let control = book.control(on: e, of: pad)
            guard control != .off else { return nil }
            let text = e == .bottom ? "Slide along the bottom edge" : "Slide up or down along the \(e.rawValue) edge"
            return Step(kind: .edge(e), title: text, plainTitle: "\(e.rawValue) edge (\(control.rawValue))")
        }
        steps = [Step(kind: .key, title: "Hold \(book.holdKey.title) to try the pad. Release it to stop.", plainTitle: "hold key (\(book.holdKey.title))")]
            + [edge(.right), edge(.left), edge(.bottom)].compactMap { $0 }
            + pad.buttons.enumerated().map { i, b in
                Step(kind: .button(i), title: "Tap button \(i + 1) in the top row, \(b.label)", plainTitle: "button \(i + 1) of \(pad.buttons.count)") }
            + pad.shapes.enumerated().map { i, s in
                Step(kind: .shape(s.shape), title: "Draw this shape in the middle: \(s.shape)", plainTitle: "shape \(i + 1) of \(pad.shapes.count)") }
            + [Step(kind: .tap, title: "Tap once in the middle", plainTitle: "tap in the middle"),
               Step(kind: .twoFingers, title: "Put two fingers down in the middle", plainTitle: "two fingers"),
               Step(kind: .release, title: "Let go of the key", plainTitle: "letting go")]
    }

    public var current: Step? { steps.first { $0.result == .waiting } }

    public mutating func take(_ events: [PadEvent]) { for e in events { take(e) } }

    private mutating func take(_ event: PadEvent) {
        guard let i = steps.firstIndex(where: { $0.result == .waiting }) else { return }
        var saw: Kind?
        switch event {
        case .shown: saw = .key
        case .hidden(.keyUp): saw = .release
        case .slideBegan(let e): slid[e] = 0
        case .slide(let e, let part):
            slid[e, default: 0] += abs(part)
            if slid[e]! >= 0.08 { saw = .edge(e) }
        case .button(let n): saw = .button(n)
        case .shape(let s): saw = .shape(s)
        case .shapeUnknown: hint = "A drawing arrived, but it did not look like a shape on this pad."
        case .tap: saw = .tap
        case .twoFingers: saw = .twoFingers
        default: break
        }
        guard let saw else { return }
        if saw == steps[i].kind {
            steps[i].result = .worked; hint = nil
        } else if steps[i].kind == .release, saw == .key {
            // Pressing the key again before the last step is fine.
        } else if let other = steps.first(where: { $0.kind == saw }), other.result != .worked, saw != .key, saw != .release {
            hint = "Noticed something else: \(other.plainTitle)."
        }
    }

    /// The person says that it did not work.
    public mutating func skip() {
        guard let i = steps.firstIndex(where: { $0.result == .waiting }) else { return }
        steps[i].result = .didNotWork; hint = nil
    }

    /// Plain text to copy into a report. It holds nothing the person typed.
    public func report(system: String, trackpad: String) -> String {
        let lines = steps.map { s in
            let word = switch s.result { case .worked: "recognized"; case .didNotWork: "NOT RECOGNIZED"; case .waiting: "not checked" }
            return "- \(s.plainTitle): \(word)"
        }
        return (["Trackpad check. Gestures only, actions were not tested", "System: \(system)", "Trackpad: \(trackpad)"] + lines).joined(separator: "\n")
    }
}
