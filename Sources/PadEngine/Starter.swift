import Foundation

extension PadBook {
    /// The pads and shapes a new person starts with.
    public static var starter: PadBook {
        func line(_ corners: [(Double, Double)]) -> [Point] {
            var out: [Point] = []
            for (a, b) in zip(corners, corners.dropFirst()) {
                for step in 0..<12 {
                    let t = Double(step) / 12
                    out.append(Point(24 * (a.0 + (b.0 - a.0) * t), 24 * (a.1 + (b.1 - a.1) * t)))
                }
            }
            if let last = corners.last { out.append(Point(24 * last.0, 24 * last.1)) }
            return out
        }
        func onRing(_ step: Int) -> (Double, Double) {
            let angle = Double(90 - step * 10) * Double.pi / 180
            return (0.5 + 0.5 * cos(angle), 0.5 + 0.5 * sin(angle))
        }
        let ring = line((0...36).map(onRing))
        let shapes = [
            ShapeTemplate(id: "Circle", samples: [ring, ring.reversed()]),
            ShapeTemplate(id: "Tick", samples: [line([(0, 0.45), (0.35, 0), (1, 1)])]),
            ShapeTemplate(id: "Zigzag", samples: [line([(0, 1), (1, 1), (0, 0), (1, 0)])]),
            ShapeTemplate(id: "Roof", samples: [line([(0, 0), (0.5, 1), (1, 0)])]),
        ]
        func app(_ bundle: String, _ name: String) -> PadAction { .openApp(bundle: bundle, name: name) }
        let transport = [PadButton(label: "Back", action: .previousTrack), PadButton(label: "Play", action: .playPause), PadButton(label: "Next", action: .nextTrack)]
        // Fixed ids, so that the ready made pads are the same everywhere.
        func id(_ n: Int) -> UUID { UUID(uuidString: "F1A6E4B0-0000-4000-8000-00000000000\(n)")! }
        let pads = [
            Pad(id: id(1), name: "Everyday", left: .brightness, right: .volume, bottom: .seek,
                buttons: transport + [PadButton(label: "Mute", action: .mute), PadButton(label: "Windows", action: app("com.apple.exposelauncher", "Mission Control"))],
                shapes: [ShapeBinding(shape: "Circle", action: .playPause), ShapeBinding(shape: "Tick", action: app("com.apple.reminders", "Reminders")),
                         ShapeBinding(shape: "Zigzag", action: .sleepDisplay), ShapeBinding(shape: "Roof", action: app("com.apple.finder", "Finder"))]),
            Pad(id: id(2), name: "Film night", left: .brightness, right: .volume, bottom: .seek,
                buttons: [PadButton(label: "Play", action: .playPause), PadButton(label: "Mute", action: .mute)],
                shapes: [ShapeBinding(shape: "Zigzag", action: .sleepDisplay)]),
            Pad(id: id(3), name: "Writing desk", left: .brightness, right: .volume, bottom: .off,
                buttons: [PadButton(label: "Notes", action: app("com.apple.Notes", "Notes")), PadButton(label: "Words", action: app("com.apple.Dictionary", "Dictionary")),
                          PadButton(label: "Sums", action: app("com.apple.calculator", "Calculator")), PadButton(label: "Play", action: .playPause)],
                shapes: [ShapeBinding(shape: "Tick", action: app("com.apple.reminders", "Reminders"))]),
        ]
        return PadBook(pads: pads, everyday: pads[0].id, shapes: shapes)
    }
}
