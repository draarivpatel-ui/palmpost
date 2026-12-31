import AppKit
import Observation
import PadEngine
import PadKit

/// What the windows show and change. The parts that touch the Mac come in as closures.
@MainActor @Observable public final class AppModel {
    public struct Hooks {
        public var save: (PadBook) -> String? = { _ in nil }
        public var bookChanged: (PadBook) -> Void = { _ in }
        public var setOn: (Bool) -> Void = { _ in }
        public var setChecking: (Bool, UUID?) -> Void = { _, _ in }
        public var setRecording: (Bool) -> Void = { _ in }
        public var hasAccessibility: () -> Bool = { false }
        public var askForAccessibility: () -> Void = {}
        public var opensAtLogin: () -> Bool = { false }
        public var setOpensAtLogin: (Bool) -> String? = { _ in nil }
        public var trackpads: () -> [SurfaceSize] = { [] }
        public init() {}
    }
    public enum Page: String, CaseIterable, Identifiable {
        case pads = "Pads", shapes = "Shapes", check = "Check my trackpad", general = "General", about = "About"
        public var id: Self { self }
        var symbol: String {
            switch self { case .pads: "rectangle.and.hand.point.up.left"; case .shapes: "scribble.variable"; case .check: "checklist"; case .general: "gearshape"; case .about: "signpost.right" }
        }
    }

    public var hooks: Hooks
    public private(set) var book: PadBook
    public var page = Page.pads
    public var selectedPad: UUID
    public var selectedZone: PadMachine.Zone? = .edge(.right)
    public var reader = TouchReaderState.off
    public var isOn = true { didSet { if isOn != oldValue { hooks.setOn(isOn) } } }
    public var hasAccessibility = false
    public var opensAtLogin = false
    public var problem: String?
    public var liveScene: PadScene?
    public private(set) var check: TrackpadCheck?
    public private(set) var teacher: ShapeTeacher?
    public private(set) var teacherAnswer: ShapeTeacher.Answer?
    public var newShapeName = ""
    /// A pad from a file that waits for a yes, exactly as it would be added.
    public var incoming: PadCard?
    public let isRehearsal: Bool

    public init(book: PadBook, hooks: Hooks = .init(), isRehearsal: Bool = true) {
        self.book = book; self.hooks = hooks; self.isRehearsal = isRehearsal
        selectedPad = book.everyday
        refresh()
    }

    public func refresh() { hasAccessibility = hooks.hasAccessibility(); opensAtLogin = hooks.opensAtLogin() }

    public var pad: Pad { book.pads.first { $0.id == selectedPad } ?? book.pad(for: nil) }

    public func change(_ edit: (inout PadBook) -> Void) {
        var new = book
        edit(&new)
        guard new != book else { return }
        if let first = new.problems.first { problem = first; return }
        // Too large to be saved is too large to be used. Otherwise it would be gone after the next start.
        do { _ = try new.data() } catch { problem = (error as? PadFileProblem)?.description ?? "This cannot be saved."; return }
        book = new
        if !new.pads.contains(where: { $0.id == selectedPad }) { selectedPad = new.everyday }
        problem = hooks.save(new)
        hooks.bookChanged(new)
    }
    public func changePad(_ edit: (inout Pad) -> Void) {
        let id = pad.id
        change { b in if let i = b.pads.firstIndex(where: { $0.id == id }) { edit(&b.pads[i]) } }
    }
    public func setControl(_ control: EdgeControl, on edge: PadMachine.Edge) {
        let swapped = book.mirrored
        changePad { p in
            switch (edge, swapped) {
            case (.bottom, _): p.bottom = control
            case (.left, false), (.right, true): p.left = control
            case (.right, false), (.left, true): p.right = control
            }
        }
    }
    public func addPad(copyOf old: Pad? = nil) {
        var new = old ?? Pad(name: "New pad", left: .brightness, right: .volume, bottom: .off, buttons: [], shapes: [])
        new.id = UUID()
        let base = new.name
        var n = 2
        while book.pads.contains(where: { $0.name == new.name }) { new.name = "\(base) \(n)"; n += 1 }
        change { $0.pads.append(new) }
        if book.pads.contains(where: { $0.id == new.id }) { selectedPad = new.id }
    }

    // MARK: Files

    public func receive(_ data: Data) {
        do { incoming = book.fitted(try PadCard.read(data).withTrueNames(app: Files.installedName, keys: KeyNames.title)) } catch let p as PadFileProblem { problem = p.description } catch { problem = "The file cannot be read." }
    }
    public func acceptIncoming() {
        guard let card = incoming else { return }
        incoming = nil
        change { $0.install(card) }
        if book.pads.contains(card.pad) { selectedPad = card.pad.id }
    }

    // MARK: Check

    public func startCheck() { check = TrackpadCheck(book: book, pad: pad); hooks.setChecking(true, pad.id) }
    public func endCheck() { check = nil; hooks.setChecking(false, nil) }
    public func skipStep() { check?.skip(); if check?.current == nil { hooks.setChecking(false, nil) } }
    public var checkReport: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let pads = hooks.trackpads().map { "\(Int($0.width.rounded())) x \(Int($0.height.rounded())) mm" }.joined(separator: ", ")
        return (check ?? TrackpadCheck(book: book, pad: pad)).report(system: "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)", trackpad: pads.isEmpty ? "none found" : pads)
    }

    // MARK: Teaching

    public func startTeaching() { teacher = ShapeTeacher(others: book.shapes); teacherAnswer = nil; newShapeName = ""; hooks.setRecording(true) }
    public func endTeaching() { teacher = nil; teacherAnswer = nil; hooks.setRecording(false) }
    public func teach(_ stroke: [Point]) {
        guard teacher != nil, teacherAnswer != .done else { return }
        teacherAnswer = teacher!.add(stroke)
        if case .tooClose = teacherAnswer { teacher = ShapeTeacher(others: book.shapes) }
    }
    public var canSaveShape: Bool {
        let name = newShapeName.trimmingCharacters(in: .whitespaces)
        return teacherAnswer == .done && !name.isEmpty && name.count <= 60 && ShapeTemplate.isFree(name, in: book.shapes)
    }
    public func saveShape() {
        guard canSaveShape, let samples = teacher?.samples else { return }
        let shape = ShapeTemplate(id: newShapeName.trimmingCharacters(in: .whitespaces), samples: samples)
        change { $0.shapes.append(shape) }
        endTeaching()
    }
    public func deleteShape(_ id: String) {
        change { b in
            b.shapes.removeAll { $0.id == id }
            for i in b.pads.indices { b.pads[i].shapes.removeAll { $0.shape == id } }
        }
    }

    // MARK: From the pad

    public func take(_ events: [PadEvent]) {
        if check != nil { check!.take(events); if check!.current == nil { hooks.setChecking(false, nil) } }
        if teacher != nil { for case .stroke(let points) in events { teach(points) } }
    }
}
