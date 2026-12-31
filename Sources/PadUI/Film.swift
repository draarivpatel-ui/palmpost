import AppKit
import PadEngine
import PadKit
import SwiftUI

/// Draws the short film frame by frame: a drawn trackpad with a made up finger, and the real display on top.
/// The finger goes through the real engine, so the film can only show what the engine does.
@MainActor public enum Film {
    static let size = NSSize(width: 1280, height: 720), rate = 30.0
    private final class Stage: @unchecked Sendable { let lock = NSLock(); var now = 100.0; var scene: PadScene?; }

    struct Moment { var words = ""; var keyDown = false; var finger: Point?; var pressed = false }

    public static func draw(into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stage = Stage(), keys = RehearsalKeys(), touches = RehearsalTouches(), mac = RehearsalMac(volume: 0.3, brightness: 0.8)
        let book = PadBook.starter
        let pad = PadController(book: book, ports: .init(keys: keys, touches: touches, pointer: RehearsalPointer(), mac: mac, frontApp: RehearsalFrontApp(), clock: { stage.lock.withLock { stage.now } }),
                                onScene: { s in stage.lock.withLock { stage.scene = s } })
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.frame = NSRect(origin: .zero, size: size); host.appearance = NSAppearance(named: .aqua)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false; window.contentView = host
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 3 / 2, pixelsHigh: Int(size.height) * 3 / 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size

        var frame = 0, wasDown = false
        func shoot(_ m: Moment) throws {
            stage.lock.withLock { stage.now += 1 / rate }
            keys.set(down: m.keyDown); pad.look()
            if m.pressed, let f = m.finger {
                touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: [Touch(id: 1, phase: wasDown ? .touching : .began, position: Point(f.x / 125, f.y / 77), majorAxis: 9)]))
            } else if wasDown { touches.send(TouchFrame(device: 1, surface: .init(width: 125, height: 77), touches: [])) }
            wasDown = m.pressed
            pad.settle()
            host.rootView = AnyView(FilmFrame(moment: m, scene: stage.lock.withLock { stage.scene }, shapes: book.shapes).frame(width: size.width, height: size.height).environment(\.colorScheme, .light))
            host.layoutSubtreeIfNeeded()
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [.compressionFactor: 0.1])?.write(to: folder.appendingPathComponent(String(format: "%04d.png", frame)))
            frame += 1
        }
        func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        var at = Point(62, 34)
        func hold(_ seconds: Double, _ words: String, key: Bool, pressed: Bool = false, show: Bool = true) throws {
            for i in 0..<Int(seconds * rate) {
                // A resting hand is never completely still.
                let sway = Double(i) / rate * 2
                try shoot(Moment(words: words, keyDown: key, finger: show ? Point(at.x + (pressed ? 0 : sin(sway) * 0.5), at.y + (pressed ? 0 : cos(sway) * 0.4)) : nil, pressed: pressed))
            }
        }
        func go(_ to: Point, _ seconds: Double, _ words: String, key: Bool = true, pressed: Bool = false) throws {
            let from = at, n = max(1, Int(seconds * rate))
            for i in 1...n {
                let t = ease(Double(i) / Double(n))
                at = Point(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t)
                try shoot(Moment(words: words, keyDown: key, finger: at, pressed: pressed))
            }
        }
        // Somebody who never heard of it has to get it in the first three seconds.
        let what = "Your Mac's trackpad, turned into a control pad"
        try hold(0.6, what, key: false)
        try hold(1.0, what, key: true)
        try go(Point(120, 18), 0.6, what)
        try go(Point(120, 52), 1.6, "Right edge, volume", pressed: true); try hold(0.5, "Right edge, volume", key: true)
        try go(Point(4, 54), 0.7, "Left edge, brightness")
        try go(Point(4, 26), 1.5, "Left edge, brightness", pressed: true); try hold(0.4, "Left edge, brightness", key: true)
        try go(Point(38, 4), 0.6, "Bottom edge, skip")
        try go(Point(88, 4), 1.5, "Bottom edge, skip", pressed: true); try hold(0.4, "Bottom edge, skip", key: true)
        try go(Point(37, 72), 0.7, "Top row, your buttons")
        try hold(0.15, "Top row, your buttons", key: true, pressed: true); try hold(1.0, "Top row, your buttons", key: true)
        let tick = book.shapes[1].samples[0].map { Point($0.x * 1.35 + 46, $0.y * 1.35 + 17) }
        try go(tick[0], 0.7, "Draw a shape you taught it")
        for p in tick { for _ in 0..<2 { at = p; try shoot(Moment(words: "Draw a shape you taught it", keyDown: true, finger: p, pressed: true)) } }
        try hold(1.3, "Draw a shape you taught it", key: true)
        try go(Point(62, 34), 0.8, "Let go, and it is a trackpad again", key: false)
        try hold(0.9, "Let go, and it is a trackpad again", key: false)
        try hold(1.8, "Free and open source, for macOS 14 or later", key: false)
        pad.stop()
        print("\(frame) frames", mac.log.suffix(3))
    }
}

private struct FilmFrame: View {
    var moment: Film.Moment
    var scene: PadScene?
    var shapes: [ShapeTemplate]

    var body: some View {
        ZStack {
            Color(red: 0.86, green: 0.835, blue: 0.765)
            HStack(alignment: .center, spacing: 64) {
                VStack(alignment: .leading, spacing: 44) {
                    HStack(spacing: 14) {
                        PostMark().fill(Look.green).frame(width: 44, height: 44)
                        Text("PALMPOST").font(Look.sign(34)).foregroundStyle(Look.green)
                    }
                    Text(moment.words).font(.system(size: 38, weight: .bold)).foregroundStyle(Look.ink).lineLimit(3).frame(width: 350, height: 150, alignment: .topLeading)
                    HStack(spacing: 20) {
                        key
                        Text(moment.keyDown ? "Hold right Command" : "Right Command").font(.system(size: 20, weight: .semibold)).foregroundStyle(Look.ink).frame(width: 190, alignment: .leading)
                    }
                    Text("A drawing. The finger is made up, the display is the app's own.").font(.system(size: 15, weight: .medium)).foregroundStyle(Look.ink.opacity(0.78)).frame(width: 330, alignment: .leading)
                }
                VStack(spacing: 12) {
                    ZStack {
                        if let scene, scene.isShown {
                            PadView(scene: scene, shapes: shapes).still().frame(width: 440, height: 271).environment(\.colorScheme, .dark).shadow(color: .black.opacity(0.3), radius: 16, y: 9)
                        } else {
                            RoundedRectangle(cornerRadius: 21).strokeBorder(Look.green.opacity(0.35), style: .init(lineWidth: 2, dash: [7, 7])).frame(width: 440, height: 271)
                        }
                    }
                    caption("On the screen").padding(.bottom, 8)
                    trackpad
                    caption("Your trackpad")
                }
            }
        }
    }
    private func caption(_ words: String) -> some View {
        Text(words).font(.system(size: 16, weight: .semibold)).foregroundStyle(Look.ink.opacity(0.8))
    }
    private var key: some View {
        HStack(spacing: 0) {
            VStack(alignment: .trailing, spacing: 14) {
                Image(systemName: "command").font(.system(size: 22, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
                Text("command").font(.system(size: 18, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(14)
        }
        .foregroundStyle(moment.keyDown ? Look.ink : Look.cream)
        .frame(width: 132, height: 92)
        .background(RoundedRectangle(cornerRadius: 13).fill(moment.keyDown ? Look.signal : Look.ink))
        .background(RoundedRectangle(cornerRadius: 13).fill(Look.ink.opacity(0.55)).offset(y: moment.keyDown ? 1 : 7))
        .offset(y: moment.keyDown ? 5 : 0)
    }
    private var trackpad: some View {
        let w = 440.0, h = 271.0
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 21).fill(LinearGradient(colors: [Color(white: 0.965), Color(white: 0.9)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 21).strokeBorder(Color(white: 0.62), lineWidth: 1.5)
            if let f = moment.finger {
                Circle().fill(moment.pressed ? Look.signal : Look.ink.opacity(0.28))
                    .overlay(Circle().strokeBorder(Look.ink.opacity(0.5), lineWidth: 1.5))
                    .frame(width: moment.pressed ? 34 : 42, height: moment.pressed ? 34 : 42)
                    .position(x: f.x / 125 * w, y: (1 - f.y / 77) * h)
            }
        }.frame(width: w, height: h)
    }
}
private extension PadView { func still() -> PadView { var v = self; v.moves = false; return v } }
