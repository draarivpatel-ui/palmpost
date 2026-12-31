import AppKit
import PadEngine
import PadKit
import SwiftUI

/// Draws the real views into PNG files without opening a window.
@MainActor public enum Pictures {
    static func save(_ view: some View, _ size: NSSize, dark: Bool, to url: URL) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.colorScheme, dark ? .dark : .light))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        // The window is never shown. Controls only draw themselves completely inside one.
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false; window.appearance = host.appearance; window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }

    public static func all(into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let book = PadBook.starter
        func scene(_ edit: (inout PadScene) -> Void) -> PadScene { var s = PadScene(book: book, pad: book.pads[0]); s.isShown = true; edit(&s); return s }
        let ring = book.shapes[0].samples[0].prefix(330).map { Point($0.x * 1.3 + 46, $0.y * 1.3 + 16) }
        let scenes: [(String, PadScene)] = [
            ("rest", scene { _ in }),
            ("volume", scene { $0.zone = .edge(.right); $0.reading = .level(.volume, 0.62) }),
            ("brightness", scene { $0.zone = .edge(.left); $0.reading = .level(.brightness, 0.35) }),
            ("seek", scene { $0.zone = .edge(.bottom); $0.reading = .steps(.seek, 3) }),
            ("button", scene { $0.zone = .button(1); $0.pressed = 1 }),
            ("drawing", scene { $0.zone = .middle; $0.trail = Array(ring) }),
            ("question", scene { $0.question = ["Roof", "Tick"] }),
            ("done", scene { $0.note = .init("Open Reminders", .good) }),
            ("trouble", scene { $0.note = .init("This display has no brightness control", .trouble) }),
        ]
        for dark in [false, true] {
            let tone = dark ? "dark" : "light"
            for (name, s) in scenes {
                try save(PadView(scene: s, shapes: book.shapes), DisplayPanel.size, dark: dark, to: folder.appendingPathComponent("display-\(name)-\(tone).png"))
            }
            for page in AppModel.Page.allCases {
                let model = AppModel(book: book); model.page = page
                if page == .check {
                    model.startCheck(); model.take([.shown, .slideBegan(.right), .slide(.right, 0.3), .slideBegan(.left), .slide(.left, 0.3)])
                }
                try save(SettingsView(model: model), NSSize(width: 900, height: 680), dark: dark, to: folder.appendingPathComponent("settings-\(page.id.rawValue.lowercased().replacingOccurrences(of: " ", with: "-"))-\(tone).png"))
            }
            var hostile = book
            hostile.pads[0].name = "Quick edits"; hostile.pads[0].left = .arrows
            hostile.pads[0].buttons[0] = .init(label: "Copy", action: .pressKeys(KeyChord(code: 51, modifiers: [.command], label: "Command C")))
            let asking = AppModel(book: book); asking.receive(try hostile.share(hostile.pads[0].id))
            try save(IncomingPad(model: asking).background(Color(nsColor: .windowBackgroundColor)), NSSize(width: 480, height: 420), dark: dark, to: folder.appendingPathComponent("settings-import-\(tone).png"))
            let teaching = AppModel(book: book); teaching.page = .shapes; teaching.startTeaching()
            teaching.teach(book.shapes[2].samples[0].map { Point($0.x, $0.y * 0.4 + $0.x * 0.5) }); teaching.teach(book.shapes[2].samples[0].map { Point($0.x, $0.y * 0.42 + $0.x * 0.5) })
            try save(SettingsView(model: teaching), NSSize(width: 900, height: 680), dark: dark, to: folder.appendingPathComponent("settings-teach-\(tone).png"))
        }
    }

    /// Writes the pictures an app icon is made of.
    public static func icon(into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = points * scale
                guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                let c = NSGraphicsContext.current!.cgContext
                let grid: CGFloat = px <= 32 ? 16 : 1024
                c.translateBy(x: 0, y: CGFloat(px)); c.scaleBy(x: CGFloat(px) / grid, y: -CGFloat(px) / grid)
                if px <= 32 { drawSmallIcon(c) } else { drawIcon(c) }
                NSGraphicsContext.restoreGraphicsState()
                try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }

    /// The same sign for tiny sizes: no shadow, no rim, and every edge on a whole pixel. Drawn on a 16 grid.
    private static func drawSmallIcon(_ c: CGContext) {
        func fill(_ v: Color, _ p: [(CGFloat, CGFloat)]) {
            c.setFillColor(NSColor(v).usingColorSpace(.sRGB)!.cgColor)
            c.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) }); c.closePath(); c.fillPath()
        }
        c.addPath(CGPath(roundedRect: CGRect(x: 1, y: 1, width: 14, height: 14), cornerWidth: 3.4, cornerHeight: 3.4, transform: nil))
        c.setFillColor(NSColor(Look.green).usingColorSpace(.sRGB)!.cgColor); c.fillPath()
        fill(Look.cream, [(7, 3), (9, 3), (9, 13), (7, 13)])
        fill(Look.cream, [(6, 4), (11, 4), (12.5, 5.5), (11, 7), (6, 7)])
        fill(Look.green, [(6, 7), (10, 7), (10, 8), (6, 8)])
        fill(Look.signal, [(5, 8), (10, 8), (10, 11), (5, 11), (3.5, 9.5)])
    }

    /// A signpost with two arms on an enamel plate. Drawn on a 1024 grid, top left first.
    private static func drawIcon(_ c: CGContext) {
        func color(_ v: Color) -> CGColor { NSColor(v).usingColorSpace(.sRGB)!.cgColor }
        func shape(_ p: [(CGFloat, CGFloat)]) { c.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) }); c.closePath() }
        let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
        c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
        c.addPath(plate); c.setFillColor(color(Look.green)); c.fillPath()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.addPath(CGPath(roundedRect: CGRect(x: 130, y: 130, width: 764, height: 764), cornerWidth: 158, cornerHeight: 158, transform: nil))
        c.setStrokeColor(color(Look.greenLift)); c.setLineWidth(12); c.strokePath()
        c.setFillColor(color(Look.cream))
        shape([(464, 262), (512, 216), (560, 262), (560, 814), (464, 814)]); c.fillPath()
        shape([(388, 292), (706, 292), (802, 374), (706, 456), (388, 456)]); c.fillPath()
        c.setFillColor(color(Look.green)); c.fill(CGRect(x: 464, y: 456, width: 96, height: 34))
        c.setFillColor(color(Look.signal))
        shape([(318, 490), (636, 490), (636, 654), (318, 654), (222, 572)]); c.fillPath()
    }
}
