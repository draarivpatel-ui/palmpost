import Foundation

/// What an edge changes.
public enum EdgeControl: String, Codable, CaseIterable, Sendable { 
    case off, volume, brightness, seek
    /// Sends the left and right (or up and down) arrow keys, for apps that jump with them. Needs Accessibility.
    case arrows

    public var title: String {
        switch self {
        case .off: "Nothing"
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .seek: "Move through the song or video"
        case .arrows: "Arrow keys"
        }
    }
}

public struct KeyChord: Hashable, Sendable, Codable {
    public enum Modifier: String, Codable, CaseIterable, Sendable { case control, option, shift, command }
    /// The Mac's own number of the key.
    public var code: UInt16
    public var modifiers: [Modifier]
    public var label: String
    public init(code: UInt16, modifiers: [Modifier], label: String) { self.code = code; self.modifiers = modifiers; self.label = label }
}

/// What a button or a shape does.
public enum PadAction: Hashable, Sendable {
    case nothing, playPause, nextTrack, previousTrack, mute, sleepDisplay
    case openApp(bundle: String, name: String)
    case runShortcut(String)
    case pressKeys(KeyChord)

    /// Reaches further than sound, light and media. Shown first before a pad from somebody else is added.
    public var isFarReaching: Bool {
        switch self {
        case .openApp, .runShortcut, .pressKeys, .sleepDisplay: true
        default: false
        }
    }
    public var title: String {
        switch self {
        case .nothing: "Nothing"
        case .playPause: "Play or pause"
        case .nextTrack: "Next track"
        case .previousTrack: "Previous track"
        case .mute: "Mute"
        case .sleepDisplay: "Turn the display off"
        case .openApp(_, let name): "Open \(name)"
        case .runShortcut(let name): "Run the shortcut \(name)"
        case .pressKeys(let keys): "Press \(keys.label)"
        }
    }
}

extension PadAction: Codable {
    private enum CodingKeys: String, CodingKey { case verb = "do", app, name, keys }
    private static let plain: [(String, PadAction)] = [
        ("nothing", .nothing), ("play-pause", .playPause), ("next-track", .nextTrack),
        ("previous-track", .previousTrack), ("mute", .mute), ("sleep-display", .sleepDisplay),
    ]
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let verb = try c.decode(String.self, forKey: .verb)
        if let known = Self.plain.first(where: { $0.0 == verb }) { self = known.1; return }
        switch verb {
        case "open-app": self = .openApp(bundle: try c.decode(String.self, forKey: .app), name: try c.decode(String.self, forKey: .name))
        case "run-shortcut": self = .runShortcut(try c.decode(String.self, forKey: .name))
        case "press-keys": self = .pressKeys(try c.decode(KeyChord.self, forKey: .keys))
        default: throw PadFileProblem("This file asks for something this version cannot do: \(verb.prefix(40)).")
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .openApp(let bundle, let name):
            try c.encode("open-app", forKey: .verb); try c.encode(bundle, forKey: .app); try c.encode(name, forKey: .name)
        case .runShortcut(let name): try c.encode("run-shortcut", forKey: .verb); try c.encode(name, forKey: .name)
        case .pressKeys(let keys): try c.encode("press-keys", forKey: .verb); try c.encode(keys, forKey: .keys)
        default: try c.encode(Self.plain.first { $0.1 == self }!.0, forKey: .verb)
        }
    }
}

public struct PadButton: Hashable, Codable, Sendable {
    public var label: String
    public var action: PadAction
    public init(label: String, action: PadAction) { self.label = label; self.action = action }
}

public struct ShapeBinding: Hashable, Codable, Sendable {
    /// The id of a shape in the book.
    public var shape: String
    public var action: PadAction
    public init(shape: String, action: PadAction) { self.shape = shape; self.action = action }
}

public struct Pad: Hashable, Codable, Sendable, Identifiable {
    public static let mostButtons = 6
    public var id: UUID
    public var name: String
    public var left: EdgeControl
    public var right: EdgeControl
    public var bottom: EdgeControl
    public var buttons: [PadButton]
    public var shapes: [ShapeBinding]
    public init(id: UUID = UUID(), name: String, left: EdgeControl, right: EdgeControl, bottom: EdgeControl, buttons: [PadButton], shapes: [ShapeBinding]) {
        self.id = id; self.name = name; self.left = left; self.right = right; self.bottom = bottom; self.buttons = buttons; self.shapes = shapes
    }
}

public struct PadFileProblem: Error, Equatable, CustomStringConvertible {
    public let description: String
    public init(_ text: String) { description = text }
}

/// No file is larger than this, neither one that is read nor one that is written. So whatever was saved can be opened.
public let largestPadFile = 10_000_000

extension String {
    /// Two names are the same when a person would read them as the same.
    var asRead: String { split(whereSeparator: \.isWhitespace).joined(separator: " ").folding(options: [.caseInsensitive, .widthInsensitive], locale: nil) }
}

/// Everything a person set up. Saved as one readable JSON file.
public struct PadBook: Hashable, Codable, Sendable {
    public enum HoldKey: String, Codable, CaseIterable, Sendable {
        case rightCommand, leftCommand, rightOption, leftOption, rightControl, leftControl, rightShift, leftShift, function
        public var title: String {
            switch self {
            case .rightCommand: "Right Command"
            case .leftCommand: "Left Command"
            case .rightOption: "Right Option"
            case .leftOption: "Left Option"
            case .rightControl: "Right Control"
            case .leftControl: "Left Control"
            case .rightShift: "Right Shift"
            case .leftShift: "Left Shift"
            case .function: "Fn (Globe)"
            }
        }
    }
    public static let currentVersion = 1

    public var version = PadBook.currentVersion
    public var holdKey = HoldKey.rightCommand
    /// Swaps the left and the right edge.
    public var mirrored = false
    public var speed = 1.0
    public var pads: [Pad]
    public var everyday: UUID
    /// Bundle identifier of an app to the pad it uses.
    public var apps: [String: UUID] = [:]
    public var shapes: [ShapeTemplate]

    public init(pads: [Pad], everyday: UUID, shapes: [ShapeTemplate]) { self.pads = pads; self.everyday = everyday; self.shapes = shapes }

    public func pad(for app: String?) -> Pad {
        let wanted = app.flatMap { apps[$0] }
        return pads.first { $0.id == wanted } ?? pads.first { $0.id == everyday } ?? pads[0]
    }

    public func control(on edge: PadMachine.Edge, of pad: Pad) -> EdgeControl {
        switch edge {
        case .bottom: pad.bottom
        case .left: mirrored ? pad.right : pad.left
        case .right: mirrored ? pad.left : pad.right
        }
    }

    public func machineConfig(for pad: Pad) -> PadMachine.Config {
        var c = PadMachine.Config()
        c.edges = Set(PadMachine.Edge.allCases.filter { control(on: $0, of: pad) != .off })
        c.buttonCount = pad.buttons.count
        c.slideSpeed = speed
        c.shapes = shapes.filter { s in pad.shapes.contains { $0.shape == s.id } }
        return c
    }

    public mutating func remove(_ id: UUID) {
        guard pads.count > 1, id != everyday else { return }
        pads.removeAll { $0.id == id }
        apps = apps.filter { $0.value != id }
    }

    // MARK: Files

    /// Everything wrong with this book, in words for people. Empty when it can be used.
    public var problems: [String] {
        var out: [String] = []
        if version != Self.currentVersion { out.append("It was made by another version.") }
        if pads.isEmpty || pads.count > 50 { out.append("It needs between 1 and 50 pads.") }
        if Set(pads.map(\.id)).count != pads.count || !pads.contains(where: { $0.id == everyday }) { out.append("Its list of pads does not add up.") }
        if !(speed.isFinite && (0.25...4).contains(speed)) { out.append("Its slide speed is out of range.") }
        if apps.count > 500 { out.append("It has too many apps.") }
        if Set(shapes.map(\.id)).count != shapes.count || shapes.count > 60 { out.append("Its list of shapes does not add up.") }
        for pad in pads { out += pad.problems }
        for shape in shapes { out += shape.problems }
        for pad in pads where !pad.shapes.allSatisfy({ b in shapes.contains { $0.id == b.shape } }) { out.append("A pad uses a shape that is missing.") }
        return out
    }

    public static func read(_ data: Data) throws -> PadBook {
        let book: PadBook = try decodeOrExplain(data)
        if let first = book.problems.first { throw PadFileProblem(first) }
        return book
    }
    public func data() throws -> Data { try encodeReadable(self) }

    /// One pad with its shapes, to give to somebody else.
    public func share(_ id: UUID) throws -> Data {
        guard let pad = pads.first(where: { $0.id == id }) else { throw PadFileProblem("That pad is gone.") }
        return try encodeReadable(PadCard(pad: pad, shapes: shapes.filter { s in pad.shapes.contains { $0.shape == s.id } }))
    }

    /// The pad from a file exactly as it would be in this book: with names that are still free, and with nothing it does
    /// not use. This is what a person has to see before they say yes.
    public func fitted(_ card: PadCard) -> PadCard {
        var pad = card.pad
        pad.id = UUID()
        // A shape that does nothing would come along without a line in the list.
        pad.shapes.removeAll { $0.action == .nothing }
        if pads.contains(where: { $0.name == pad.name }) {
            pad.name = (2...).lazy.map { "\(card.pad.name.prefix(56)) \($0)" }.first { n in !pads.contains { $0.name == n } }!
        }
        // First every new name, then one change of each binding. A new name never meets one of the file or the book.
        var names: [String: String] = [:], fitting: [ShapeTemplate] = []
        var taken = Set((shapes + card.shapes).map(\.id.asRead))
        for shape in card.shapes where pad.shapes.contains(where: { $0.shape == shape.id }) {
            var new = shape
            if let same = shapes.first(where: { $0.id.asRead == shape.id.asRead }), same != shape {
                new.id = (2...).lazy.map { "\(shape.id.prefix(56)) \($0)" }.first { !taken.contains($0.asRead) }!
                taken.insert(new.id.asRead)
            }
            names[shape.id] = new.id; fitting.append(new)
        }
        for i in pad.shapes.indices { pad.shapes[i].shape = names[pad.shapes[i].shape] ?? pad.shapes[i].shape }
        return PadCard(pad: pad, shapes: fitting)
    }
    /// Puts exactly this pad into the book. It has to come from `fitted`.
    public mutating func install(_ card: PadCard) {
        pads.append(card.pad)
        shapes += card.shapes.filter { !shapes.contains($0) }
    }
    /// Adds a pad from a file under new ids, so it can never replace something.
    @discardableResult public mutating func add(_ card: PadCard) -> UUID {
        let new = fitted(card)
        install(new)
        return new.pad.id
    }
}

/// The file somebody shares: one pad and the shapes it needs.
public struct PadCard: Hashable, Codable, Sendable {
    public static let kind = "palmpost pad"
    public var file = PadCard.kind
    public var version = 1
    public var pad: Pad
    public var shapes: [ShapeTemplate]
    public init(pad: Pad, shapes: [ShapeTemplate]) { self.pad = pad; self.shapes = shapes }

    public static func read(_ data: Data) throws -> PadCard {
        let card: PadCard = try decodeOrExplain(data)
        guard card.file == kind else { throw PadFileProblem("This is not a pad file.") }
        guard card.version == 1 else { throw PadFileProblem("This pad was made by a newer version.") }
        if let first = (card.pad.problems + card.shapes.flatMap(\.problems)).first { throw PadFileProblem(first) }
        guard Set(card.shapes.map(\.id.asRead)).count == card.shapes.count else { throw PadFileProblem("Two shapes in the file have the same name.") }
        guard card.pad.shapes.allSatisfy({ b in card.shapes.contains { $0.id == b.shape } }) else { throw PadFileProblem("A shape is missing in the file.") }
        guard card.shapes.allSatisfy({ s in card.pad.shapes.contains { $0.shape == s.id } }) else { throw PadFileProblem("The file holds a shape that its pad does not use.") }
        guard card.shapes.allSatisfy({ ShapeTemplate.isFree($0.id, in: []) }) else { throw PadFileProblem("A shape in the file is called \(ShapeTemplate.neither). That is the answer of the app when none of the shapes was meant.") }
        // A person sees one drawing for each shape, so there must not be another one behind it.
        if let odd = card.shapes.first(where: { !$0.looksLikeOneShape }) { throw PadFileProblem("The drawings of the shape \(odd.id.prefix(30)) do not look alike.") }
        return card
    }

    /// The same pad with names that are true on this Mac. A file can call an app or a key whatever it likes.
    public func withTrueNames(app: (String) -> String?, keys: (KeyChord) -> String) -> PadCard {
        func honest(_ action: PadAction) -> PadAction {
            switch action {
            case .openApp(let bundle, _): return .openApp(bundle: bundle, name: app(bundle) ?? bundle)
            case .pressKeys(var chord): chord.label = keys(chord); return .pressKeys(chord)
            default: return action
            }
        }
        var new = self
        for i in new.pad.buttons.indices { new.pad.buttons[i].action = honest(new.pad.buttons[i].action) }
        for i in new.pad.shapes.indices { new.pad.shapes[i].action = honest(new.pad.shapes[i].action) }
        return new
    }

    public struct Effect: Hashable, Sendable {
        public var place: String
        public var what: String
        public var isFarReaching: Bool
        /// What has to be drawn, when it is a shape.
        public var drawing: [Point]?
    }
    /// Everything this pad does, whatever it is. What reaches furthest comes first.
    /// `mirrored` is the setting of the Mac it is for: there the left and right edge change places.
    public func effects(mirrored: Bool) -> [Effect] {
        var all: [Effect] = []
        for (place, control) in [("Right edge", mirrored ? pad.left : pad.right), ("Left edge", mirrored ? pad.right : pad.left), ("Bottom edge", pad.bottom)] where control != .off {
            all.append(Effect(place: place, what: control == .arrows ? "Press the arrow keys" : control.title, isFarReaching: control == .arrows))
        }
        func add(_ place: String, _ action: PadAction, _ drawing: [Point]? = nil) {
            if case .nothing = action { return }
            var what = action.title
            if case .openApp(let bundle, let name) = action, name != bundle { what += " (\(bundle))" }
            all.append(Effect(place: place, what: what, isFarReaching: action.isFarReaching, drawing: drawing))
        }
        for (i, button) in pad.buttons.enumerated() { add("Button \(i + 1)", button.action) }
        for shape in pad.shapes { add("Shape \(shape.shape)", shape.action, shapes.first { $0.id == shape.shape }?.samples.first) }
        return all.filter(\.isFarReaching) + all.filter { !$0.isFarReaching }
    }
}

extension Pad {
    var problems: [String] {
        var out: [String] = []
        var words: [String] = [name]
        for b in buttons { words += [b.label, b.action.title] }
        for s in shapes { words += [s.shape, s.action.title] }
        if words.contains(where: \.hidesSomething) { out.append("A name in the pad holds characters that cannot be seen.") }
        if name.isEmpty || name.count > 60 { out.append("A pad needs a name of at most 60 letters.") }
        if buttons.count > Self.mostButtons { out.append("A pad can have at most \(Self.mostButtons) buttons.") }
        if shapes.count > 30 || Set(shapes.map(\.shape)).count != shapes.count { out.append("A pad uses a shape twice or has too many.") }
        if buttons.contains(where: { $0.label.count > 30 }) { out.append("A button label is too long.") }
        for action in buttons.map(\.action) + shapes.map(\.action) {
            switch action {
            case .openApp(let bundle, let name):
                let fine = bundle.count <= 155 && !bundle.isEmpty && bundle.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") }
                if !fine || name.isEmpty || name.count > 100 { out.append("A pad names an app in a way that makes no sense.") }
            case .runShortcut(let name): if name.isEmpty || name.count > 200 { out.append("A shortcut name is empty or too long.") }
            case .pressKeys(let k): if k.code > 127 || k.label.isEmpty || k.label.count > 60 || k.modifiers.count > 4 { out.append("A key press makes no sense.") }
            default: break
            }
        }
        return out
    }
}

private extension String {
    /// Line breaks, control characters and everything else that takes no room on the screen could hide what a pad does.
    /// The joiners inside emoji and some scripts are fine, and so are the marks that pick the plain or coloured form of an emoji.
    var hidesSomething: Bool {
        let all = Array(unicodeScalars)
        func writes(_ i: Int) -> Bool { all.indices.contains(i) && !all[i].isASCII && !all[i].isUnseen }
        func isForm(_ i: Int) -> Bool { all.indices.contains(i) && all[i].value == 0xFE0F }
        return all.indices.contains { i in
            switch all[i].value {
            case 0x200C, 0x200D: !(writes(i - 1) || isForm(i - 1) && writes(i - 2)) || !writes(i + 1)
            case 0xFE0E, 0xFE0F: i == 0 || !all[i - 1].properties.isEmoji || all[i - 1].isASCII && !(i + 1 < all.count && all[i + 1].value == 0x20E3)
            default: all[i].isUnseen
            }
        }
    }
}

private extension Unicode.Scalar {
    var isUnseen: Bool {
        [.control, .format, .lineSeparator, .paragraphSeparator].contains(properties.generalCategory) || properties.isDefaultIgnorableCodePoint || value == 0x2800
    }
}

extension ShapeTemplate {
    /// The top row offers this answer itself, so no new shape may have its name.
    public static let neither = "Neither"
    public static func isFree(_ name: String, in shapes: [ShapeTemplate]) -> Bool {
        name.asRead != neither.asRead && !shapes.contains { $0.id.asRead == name.asRead }
    }
    /// The same drawing, also when it was drawn the other way round.
    var looksLikeOneShape: Bool {
        let drawn = samples.compactMap(Stroke.normal), back = samples.compactMap { Stroke.normal($0.reversed()) }
        guard drawn.count == samples.count, back.count == samples.count else { return false }
        return drawn.indices.allSatisfy { i in
            drawn.indices.dropFirst(i + 1).allSatisfy { k in
                min(Stroke.distance(drawn[k], drawn[i]), Stroke.distance(drawn[i], drawn[k]), Stroke.distance(back[k], drawn[i]), Stroke.distance(drawn[i], back[k])) <= ShapeTeacher.alike
            }
        }
    }
    var problems: [String] {
        let fine = !id.isEmpty && id.count <= 60 && (1...10).contains(samples.count)
            && samples.allSatisfy { $0.count <= 1600 && $0.allSatisfy { p in p.isFinite && abs(p.x) < 10_000 && abs(p.y) < 10_000 } && Stroke.normal($0) != nil }
        return fine ? [] : ["The shape \(id.prefix(30)) cannot be read."]
    }
}

private func encodeReadable<T: Encodable>(_ value: T) throws -> Data {
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try e.encode(value)
    guard data.count <= largestPadFile else { throw PadFileProblem("That is more than fits into one file.") }
    return data
}
private func decodeOrExplain<T: Decodable>(_ data: Data) throws -> T {
    guard data.count <= largestPadFile else { throw PadFileProblem("The file is too large.") }
    do { return try JSONDecoder().decode(T.self, from: data) }
    catch let p as PadFileProblem { throw p }
    catch { throw PadFileProblem("The file cannot be read.") }
}
