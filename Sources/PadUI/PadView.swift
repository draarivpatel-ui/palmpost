import PadEngine
import PadKit
import SwiftUI

extension EdgeControl {
    var symbol: String {
        switch self {
        case .off: "minus"
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .seek: "forward.fill"
        case .arrows: "arrow.left.arrow.right"
        }
    }
    var shortTitle: String {
        switch self {
        case .off: "Off"
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .seek: "Skip"
        case .arrows: "Arrow keys"
        }
    }
}

/// The trackpad as a drawing, with what is on it. The display and the settings use the same one.
public struct PadView: View {
    var scene: PadScene
    /// A place to point at, for the settings and the check.
    var marked: PadMachine.Zone?
    var shapes: [ShapeTemplate]
    var onPick: ((PadMachine.Zone) -> Void)?
    /// Off for the film, which draws every single frame itself.
    var moves = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still

    public init(scene: PadScene, shapes: [ShapeTemplate] = [], marked: PadMachine.Zone? = nil, onPick: ((PadMachine.Zone) -> Void)? = nil) {
        self.scene = scene; self.shapes = shapes; self.marked = marked; self.onPick = onPick
    }

    private var paint: Look.Paint { .of(scheme) }
    private var active: PadMachine.Zone? { scene.zone ?? marked }
    private var cells: [String] { scene.question.map { $0 + [ShapeTemplate.neither] } ?? scene.pad.buttons.map(\.label) }

    public var body: some View {
        GeometryReader { box in
            let w = box.size.width, h = box.size.height
            let row = h * 0.175, side = w * 0.105, foot = h * 0.145
            let hasRow = !cells.isEmpty, top = hasRow ? row : 0
            ZStack(alignment: .topLeading) {
                paint.ground
                if hasRow { buttons.frame(width: w, height: row) }
                edge(.left).frame(width: side, height: h - top).offset(y: top)
                edge(.right).frame(width: side, height: h - top).offset(x: w - side, y: top)
                edge(.bottom).frame(width: w - side * 2, height: foot).offset(x: side, y: h - foot)
                middle
                    .frame(width: w - side * 2 - 20, height: h - top - foot - 12)
                    .offset(x: side + 10, y: top + 6)
                trail(w, h)
            }
            .clipShape(RoundedRectangle(cornerRadius: h * 0.075, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: h * 0.075, style: .continuous).strokeBorder(paint.rim, lineWidth: 1.5))
        }
        .aspectRatio(scene.surface.width / scene.surface.height, contentMode: .fit)
        .animation(still || !moves ? nil : .easeOut(duration: 0.16), value: scene.zone)
        .animation(still || !moves ? nil : .easeOut(duration: 0.16), value: marked)
    }

    // MARK: Parts

    private func fill(_ on: Bool) -> Color { on ? Look.signal : .clear }
    private func text(_ on: Bool) -> Color { on ? Look.ink : paint.text }

    @ViewBuilder private func pickable(_ zone: PadMachine.Zone, _ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        if let onPick {
            Button { onPick(zone) } label: { content().contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(marked == zone ? .isSelected : [])
        } else { content().accessibilityElement(children: .ignore).accessibilityLabel(name) }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, label in
                let on = active == .button(i) || (scene.pressed == i && scene.question == nil)
                pickable(.button(i), "Button \(i + 1), \(label)") {
                    HStack(spacing: 5) {
                        // The way out never looks like one of the shapes.
                        if scene.question != nil, i == cells.count - 1 { Image(systemName: "xmark") }
                        Text(label.isEmpty ? " " : label)
                    }
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .foregroundStyle(text(on)).background(fill(on))
                }
                .overlay(alignment: .trailing) { if i < cells.count - 1 { paint.line.frame(width: 1) } }
            }
        }
        .overlay(alignment: .bottom) { paint.line.frame(height: 1) }
    }

    @ViewBuilder private func edge(_ e: PadMachine.Edge) -> some View {
        let control = scene.control(on: e), on = active == .edge(e)
        let level: Double? = if on, case .level(let c, let v) = scene.reading, c == control { v } else { nil }
        pickable(.edge(e), "\(e.rawValue.capitalized) edge, \(control.title)") {
            ZStack(alignment: e == .bottom ? .center : .bottom) {
                if control != .off || on { (on ? (level == nil ? Look.signal : paint.channel) : paint.channel.opacity(0.75)) }
                if let level { GeometryReader { g in Look.signal.frame(height: g.size.height * level).frame(maxHeight: .infinity, alignment: .bottom) } }
                if e == .bottom, control != .off {
                    HStack(spacing: 14) { Image(systemName: "chevron.left"); Text(control.shortTitle); Image(systemName: "chevron.right") }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(text(on))
                } else if control != .off {
                    Image(systemName: control.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(text(on && (level ?? 1) > 0.12)).padding(.bottom, 12)
                } else if onPick != nil {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(paint.soft).padding(e == .bottom ? 0 : 12)
                }
            }
        }
    }

    @ViewBuilder private var middle: some View {
        if !scene.trail.isEmpty { Color.clear }
        else if scene.question != nil {
            Text("Which one did you draw?").font(.system(size: 17, weight: .semibold)).foregroundStyle(paint.text).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let note = scene.note {
            HStack(spacing: 8) {
                if note.tone == .trouble { Image(systemName: "exclamationmark.triangle.fill") }
                Text(note.text).multilineTextAlignment(.center)
            }
            .font(.system(size: 16, weight: .semibold)).foregroundStyle(paint.text).minimumScaleFactor(0.7).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let reading = scene.reading { arm(reading) }
        else { legend }
    }

    /// The arm of the signpost: it points at the edge the finger is on.
    @ViewBuilder private func arm(_ reading: PadScene.Reading) -> some View {
        let edge: PadMachine.Edge = if case .edge(let e) = scene.zone { e } else { lastEdge(reading) }
        let (number, word): (String, String) = switch reading {
        case .level(let c, let v): ("\(Int((v * 100).rounded()))", c.shortTitle)
        case .steps(_, let n): ("\(abs(n))", n < 0 ? "Back" : "Forward")
        }
        let forward: Bool = if case .steps(_, let n) = reading { n >= 0 } else { true }
        let way: Arm.Way = switch edge { case .left: .left; case .right: .right; case .bottom: forward ? .right : .left }
        HStack(spacing: 12) {
            Text(number).font(Look.sign(46)).monospacedDigit()
            Text(word).font(.system(size: 17, weight: .semibold))
        }
        .foregroundStyle(scheme == .dark ? Look.green : Look.cream)
        .padding(.leading, way == .left ? 40 : 20).padding(.trailing, way == .left ? 20 : 40).padding(.vertical, 12)
        .background(Arm(way: way, tip: 24).fill(paint.text))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge == .left ? .leading : edge == .right ? .trailing : .center)
    }
    private func lastEdge(_ r: PadScene.Reading) -> PadMachine.Edge {
        let c: EdgeControl = switch r { case .level(let c, _), .steps(let c, _): c }
        return PadMachine.Edge.allCases.first { scene.control(on: $0) == c } ?? .right
    }

    private var legend: some View {
        let bound = scene.pad.shapes.compactMap { b in shapes.first { $0.id == b.shape }.map { (b, $0) } }.prefix(4)
        return pickable(.middle, "Middle, \(scene.pad.shapes.count) shapes") {
            VStack(spacing: 14) {
                Text(scene.pad.name).font(.system(size: 20, weight: .bold)).foregroundStyle(marked == .middle ? Look.ink : paint.text).lineLimit(1)
                if !bound.isEmpty {
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(Array(bound), id: \.1.id) { b, shape in
                            VStack(spacing: 7) {
                                ShapeSketch(points: shape.samples.first ?? []).stroke(marked == .middle ? Look.ink : paint.text, style: .init(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).frame(width: 26, height: 26)
                                Text(b.action.shortTitle).font(.system(size: 12)).foregroundStyle(marked == .middle ? Look.ink : paint.soft).lineLimit(2).multilineTextAlignment(.center)
                            }.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(marked == .middle ? Look.signal : .clear))
        }
    }

    private func trail(_ w: CGFloat, _ h: CGFloat) -> some View {
        Path { p in
            let at = scene.trail.map { CGPoint(x: $0.x / scene.surface.width * w, y: (1 - $0.y / scene.surface.height) * h) }
            if at.count > 1 { p.addLines(at) }
        }
        .stroke(Look.signal, style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round)).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A taught shape, fitted into its frame.
struct ShapeSketch: Shape {
    var points: [Point]
    func path(in r: CGRect) -> Path {
        guard points.count > 1 else { return Path() }
        let xs = points.map(\.x), ys = points.map(\.y)
        let w = xs.max()! - xs.min()!, h = ys.max()! - ys.min()!, k = min(r.width, r.height) / max(w, h, .leastNormalMagnitude)
        var p = Path()
        p.addLines(points.map { CGPoint(x: r.midX + ($0.x - xs.min()! - w / 2) * k, y: r.midY - ($0.y - ys.min()! - h / 2) * k) })
        return p
    }
}

extension PadAction {
    var shortTitle: String {
        switch self {
        case .openApp(_, let name): name
        case .runShortcut(let name): name
        case .pressKeys(let k): k.label
        case .playPause: "Play, pause"
        case .sleepDisplay: "Display off"
        default: title
        }
    }
}
