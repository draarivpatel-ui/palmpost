import PadEngine
import PadKit
import SwiftUI

public struct SettingsView: View {
    @Bindable var model: AppModel
    public init(model: AppModel) { self.model = model }

    public var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 208)
            Divider()
            ScrollView {
                Group {
                    switch model.page {
                    case .pads: PadsPage(model: model)
                    case .shapes: ShapesPage(model: model)
                    case .check: CheckPage(model: model)
                    case .general: GeneralPage(model: model)
                    case .about: AboutPage(model: model)
                    }
                }
                .padding(28).frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 860, minHeight: 620)
        .tint(Look.accent)
        .alert("That did not work", isPresented: .init(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") {}
        } message: { Text(model.problem ?? "") }
        .sheet(isPresented: .init(get: { model.incoming != nil }, set: { if !$0 { model.incoming = nil } })) { IncomingPad(model: model) }
        .onChange(of: model.page) { old, new in
            if old == .check { model.endCheck() }
            if old == .shapes { model.endTeaching() }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 9) {
                PostMark().fill(Look.accent).frame(width: 24, height: 24)
                Text("PALMPOST").font(Look.sign(19)).foregroundStyle(Look.accent)
            }
            .padding(.leading, 10).padding(.top, 22).padding(.bottom, 20)
            .accessibilityElement(children: .ignore).accessibilityLabel("Palmpost")
            ForEach(AppModel.Page.allCases) { page in
                let on = model.page == page
                Button { model.page = page } label: {
                    HStack(spacing: 9) {
                        Image(systemName: page.symbol).frame(width: 20)
                        Text(page.rawValue)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 13, weight: on ? .semibold : .regular))
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(on ? Look.accent.opacity(0.18) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer()
            readerLine.padding(10)
        }
        .padding(.horizontal, 10).background(Look.accent.opacity(0.07)).background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private var readerLine: some View {
        switch model.reader {
        case .unavailable(let why): Label(why, systemImage: "exclamationmark.triangle.fill").font(.callout)
        case .noTrackpad: Label("No trackpad found", systemImage: "exclamationmark.triangle.fill").font(.callout)
        default: if !model.isOn { Label("Paused", systemImage: "pause.fill").font(.callout) }
        }
    }
}

struct PageTitle: View {
    var text: String
    var body: some View { Text(text).font(.system(size: 24, weight: .bold)).accessibilityAddTraits(.isHeader).padding(.bottom, 18) }
}
struct Row<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(title).frame(width: 130, alignment: .leading)
            content
            Spacer(minLength: 0)
        }
    }
}

// MARK: Pads

struct PadsPage: View {
    @Bindable var model: AppModel
    private var scene: PadScene { PadScene(book: model.book, pad: model.pad) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(text: "Pads").padding(.bottom, -8)
            HStack(spacing: 10) {
                Picker("Pad", selection: $model.selectedPad) { ForEach(model.book.pads) { Text($0.name).tag($0.id) } }
                    .labelsHidden().frame(width: 200).accessibilityLabel("Pad")
                Button("New", systemImage: "plus") { model.addPad() }
                Menu("More") {
                    Button("Duplicate") { model.addPad(copyOf: model.pad) }
                    Button("Export…") { Files.export(model) }
                    Button("Import…") { Files.importPad(model) }
                    Divider()
                    Button("Use for all other apps") { model.change { $0.everyday = model.pad.id } }.disabled(model.pad.id == model.book.everyday)
                    Button("Delete", role: .destructive) { let id = model.pad.id; model.change { $0.remove(id) } }.disabled(model.pad.id == model.book.everyday)
                }.fixedSize()
                Spacer()
            }
            PadView(scene: scene, shapes: model.book.shapes, marked: model.selectedZone) { model.selectedZone = $0 }
                .frame(maxWidth: 520)
            editor
            // Without a top row there is nothing to pick up there.
            if model.pad.buttons.isEmpty { Row(title: "Top row") { addButton } }
            Divider()
            Row(title: "Name") {
                TextField("Name", text: .init(get: { model.pad.name }, set: { new in if !new.isEmpty { model.changePad { $0.name = String(new.prefix(60)) } } })).labelsHidden().frame(width: 220)
            }
            Row(title: "Used in") { apps }
        }
    }

    @ViewBuilder private var editor: some View {
        switch model.selectedZone {
        case .edge(let e):
            Row(title: "\(e.rawValue.capitalized) edge") {
                Picker("Control", selection: .init(get: { scene.control(on: e) }, set: { model.setControl($0, on: e) })) {
                    ForEach(EdgeControl.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden().frame(width: 270)
                if scene.control(on: e) == .arrows, !model.hasAccessibility { NeedsAccess() }
            }
        case .button(let i) where i < model.pad.buttons.count:
            VStack(alignment: .leading, spacing: 10) {
                Row(title: "Button \(i + 1)") {
                    TextField("Label", text: .init(get: { i < model.pad.buttons.count ? model.pad.buttons[i].label : "" }, set: { new in model.changePad { if i < $0.buttons.count { $0.buttons[i].label = String(new.prefix(30)) } } })).labelsHidden().frame(width: 110)
                    ActionPicker(model: model, action: model.pad.buttons[i].action) { a in model.changePad { if i < $0.buttons.count { $0.buttons[i].action = a } } }
                }
                Row(title: "") {
                    Button("Move left") { model.changePad { $0.buttons.swapAt(i, i - 1) }; model.selectedZone = .button(i - 1) }.disabled(i == 0)
                    Button("Move right") { model.changePad { $0.buttons.swapAt(i, i + 1) }; model.selectedZone = .button(i + 1) }.disabled(i >= model.pad.buttons.count - 1)
                    Button("Remove") { model.selectedZone = nil; model.changePad { $0.buttons.remove(at: i) } }
                    addButton
                }
            }
        case .middle: shapeRows
        default:
            HStack(spacing: 12) { Text("Pick a place on the pad to change it.").foregroundStyle(Look.quiet); if !model.pad.buttons.isEmpty { addButton } }
        }
    }

    @ViewBuilder private var addButton: some View {
        if model.pad.buttons.count < Pad.mostButtons {
            Button("Add a button") {
                model.changePad { $0.buttons.append(PadButton(label: "New", action: .nothing)) }
                model.selectedZone = .button(model.pad.buttons.count - 1)
            }
        }
    }

    private var shapeRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.book.shapes) { shape in
                let bound = model.pad.shapes.first { $0.shape == shape.id }
                HStack(spacing: 14) {
                    ShapeSketch(points: shape.samples.first ?? []).stroke(.primary, style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round)).frame(width: 22, height: 22).accessibilityHidden(true)
                    Text(shape.id).frame(width: 94, alignment: .leading)
                    ActionPicker(model: model, action: bound?.action ?? .nothing) { a in
                        model.changePad { p in
                            p.shapes.removeAll { $0.shape == shape.id }
                            if a != .nothing { p.shapes.append(ShapeBinding(shape: shape.id, action: a)) }
                        }
                    }
                }
            }
            Button("Teach a new shape") { model.page = .shapes; model.startTeaching() }
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.pad.id == model.book.everyday { Text("Every app without a pad of its own") }
            ForEach(model.book.apps.filter { $0.value == model.pad.id }.keys.sorted(), id: \.self) { app in
                HStack {
                    Text(Files.appName(app))
                    Button("Remove", systemImage: "xmark.circle.fill") { model.change { $0.apps[app] = nil } }.labelStyle(.iconOnly).buttonStyle(.borderless).accessibilityLabel("Remove \(Files.appName(app))")
                }
            }
            Button("Add an app…") { if let app = Files.chooseApp() { let id = model.pad.id; model.change { $0.apps[app.bundle] = id } } }
        }
    }
}

struct NeedsAccess: View {
    var body: some View { Label("Needs Accessibility, see General", systemImage: "hand.raised.fill").font(.callout).foregroundStyle(Look.quiet) }
}

struct ActionPicker: View {
    var model: AppModel
    var action: PadAction
    var set: (PadAction) -> Void
    @State private var naming = false
    @State private var shortcut = ""
    @State private var recordingKeys = false

    var body: some View {
        HStack(spacing: 10) {
            Menu(action.title) {
                ForEach([PadAction.nothing, .playPause, .nextTrack, .previousTrack, .mute, .sleepDisplay], id: \.self) { a in Button(a.title) { set(a) } }
                Divider()
                Button("Open an app…") { if let app = Files.chooseApp() { set(.openApp(bundle: app.bundle, name: app.name)) } }
                Button("Run a shortcut…") { shortcut = ""; naming = true }
                Button("Press keys…") { recordingKeys = true }
            }
            .frame(maxWidth: 250)
            .popover(isPresented: $naming) {
                HStack {
                    TextField("Name in the Shortcuts app", text: $shortcut).frame(width: 210).onSubmit(useShortcut)
                    Button("Use", action: useShortcut).disabled(shortcut.trimmingCharacters(in: .whitespaces).isEmpty)
                }.padding()
            }
            .popover(isPresented: $recordingKeys) { KeyRecorder { keys in set(.pressKeys(keys)); recordingKeys = false }.padding() }
            if case .pressKeys = action, !model.hasAccessibility { NeedsAccess() }
        }
    }
    private func useShortcut() {
        let name = shortcut.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { set(.runShortcut(name)); naming = false }
    }
}

struct KeyRecorder: View {
    var done: (KeyChord) -> Void
    @State private var monitor: Any?
    var body: some View {
        Text("Press the keys now").font(.headline).padding(6)
            .onAppear {
                // Only hears keys while this window is in front.
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                    let pairs: [(NSEvent.ModifierFlags, KeyChord.Modifier)] = [(.control, .control), (.option, .option), (.shift, .shift), (.command, .command)]
                    var chord = KeyChord(code: e.keyCode, modifiers: pairs.filter { e.modifierFlags.contains($0.0) }.map(\.1), label: "")
                    chord.label = KeyNames.title(chord)
                    done(chord)
                    return nil
                }
            }
            .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}

struct IncomingPad: View {
    var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add the pad \(model.incoming?.pad.name ?? "")?").font(.title2.bold())
            let effects = model.incoming?.effects(mirrored: model.book.mirrored) ?? []
            if effects.isEmpty { Text("It does nothing yet.") } else {
                Text(effects.contains(where: \.isFarReaching) ? "This is everything it does. Add it only if you trust the lines with the orange sign." : "This is everything it does.")
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 7) {
                        ForEach(Array(effects.enumerated()), id: \.offset) { _, e in
                            GridRow {
                                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Look.signal).opacity(e.isFarReaching ? 1 : 0)
                                    .accessibilityLabel(e.isFarReaching ? "Look at this one" : "")
                                HStack(spacing: 7) {
                                    if let drawing = e.drawing { ShapeSketch(points: drawing).stroke(.primary, style: .init(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).frame(width: 15, height: 15).accessibilityHidden(true) }
                                    Text(e.place).foregroundStyle(Look.quiet).lineLimit(1)
                                }.frame(maxWidth: 140, alignment: .leading)
                                Text(e.what).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }.frame(maxHeight: 280).fixedSize(horizontal: false, vertical: true)
            }
            HStack { Spacer(); Button("Cancel", role: .cancel) { model.incoming = nil }; Button("Add") { model.acceptIncoming() }.keyboardShortcut(effects.contains(where: \.isFarReaching) ? nil : .defaultAction) }
        }.padding(24).frame(width: 480)
    }
}

// MARK: Shapes

struct ShapesPage: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle(text: "Shapes")
            if model.teacher != nil { TeachView(model: model) } else {
                VStack(spacing: 0) {
                    ForEach(model.book.shapes) { shape in
                        HStack(spacing: 18) {
                            ShapeSketch(points: shape.samples.first ?? []).stroke(Look.accent, style: .init(lineWidth: 3, lineCap: .round, lineJoin: .round)).frame(width: 34, height: 34).accessibilityHidden(true)
                            Text(shape.id).font(.system(size: 14, weight: .semibold)).frame(width: 130, alignment: .leading)
                            Text(use(shape.id)).foregroundStyle(Look.quiet)
                            Spacer()
                            Button("Delete") { model.deleteShape(shape.id) }
                        }.padding(.vertical, 12)
                        Divider()
                    }
                }
                if model.book.shapes.isEmpty { Text("No shapes yet. Teach one and give it something to do on a pad.").foregroundStyle(Look.quiet).padding(.bottom, 8) }
                Button("Teach a new shape") { model.startTeaching() }.buttonStyle(.borderedProminent).padding(.top, 20)
            }
        }
    }
    private func use(_ id: String) -> String {
        let pads = model.book.pads.filter { $0.shapes.contains { $0.shape == id } }.map(\.name)
        return pads.isEmpty ? "Not on a pad yet" : "On " + pads.formatted(.list(type: .and))
    }
}

struct TeachView: View {
    @Bindable var model: AppModel
    @State private var stroke: [Point] = []
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let samples = model.teacher?.samples ?? []
        VStack(alignment: .leading, spacing: 18) {
            Text(message).font(.system(size: 15, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 20) {
                canvas
                VStack(spacing: 12) {
                    ForEach(0..<ShapeTeacher.needed, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(i < samples.count ? 0.3 : 0.45), style: .init(lineWidth: 1.5, dash: i < samples.count ? [] : [5, 4]))
                            .overlay { if i < samples.count { ShapeSketch(points: samples[i]).stroke(Look.accent, style: .init(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).padding(14) } }
                            .frame(width: 74, height: 74)
                    }
                }.accessibilityElement(children: .ignore).accessibilityLabel("\(samples.count) of \(ShapeTeacher.needed) drawings kept")
            }
            HStack {
                TextField("Name of the shape", text: $model.newShapeName).frame(width: 220).onSubmit { model.saveShape() }
                Button("Save") { model.saveShape() }.buttonStyle(.borderedProminent).disabled(!model.canSaveShape)
                Button("Cancel") { model.endTeaching() }
            }
        }
    }
    private var message: String {
        switch model.teacherAnswer {
        case nil: "Hold \(model.book.holdKey.title) and draw the shape on the trackpad, or draw it here with the pointer."
        case .more(let n): "Good. Draw it again, \(n) more \(n == 1 ? "time" : "times")."
        case .different(let n): "That one looked different, so it was not kept. \(n) more \(n == 1 ? "time" : "times")."
        case .tooClose(let other): "This is too close to \(other). Try a shape that looks different."
        case .unclear: "That was too short to read. Draw it a little larger."
        case .done: "Learned. Give it a name."
        }
    }
    private var canvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Look.Paint.of(scheme).ground)
            RoundedRectangle(cornerRadius: 12).strokeBorder(Look.Paint.of(scheme).rim, lineWidth: 1.5)
            Path { p in if stroke.count > 1 { p.addLines(stroke.map { CGPoint(x: $0.x, y: 246 - $0.y) }) } }.stroke(Look.signal, style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 400, height: 246)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { stroke.append(Point($0.location.x, 246 - $0.location.y)) }
            .onEnded { _ in model.teach(stroke); stroke = [] })
        .accessibilityLabel("Drawing area")
    }
}

// MARK: Check

struct CheckPage: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PageTitle(text: "Check my trackpad")
            if let check = model.check { running(check) } else {
                Text("This walks through every edge, button and shape of the pad \(model.pad.name) and tells you which ones your trackpad recognizes. While you use the pad for the check, nothing on this Mac changes: the volume stays where it is, no app opens, and clicks and scrolling are kept away too. So it does not test what the actions do. After the last step the pad works for real again.")
                    .frame(maxWidth: 520, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                Button("Start") { model.startCheck() }.buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 18)
            }
        }
    }
    @ViewBuilder private func running(_ check: TrackpadCheck) -> some View {
        let current = check.current
        HStack(alignment: .top, spacing: 26) {
            VStack(alignment: .leading, spacing: 14) {
                if let current {
                    Text(current.title).font(.system(size: 17, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                } else {
                    let bad = check.steps.filter { $0.result == .didNotWork }.count
                    Text(bad == 0 ? "All gestures were recognized. Actions were not tested." : "\(bad) of \(check.steps.count) gestures were not recognized. Actions were not tested.").font(.system(size: 17, weight: .semibold))
                }
                PadView(scene: model.liveScene?.isShown == true ? model.liveScene! : PadScene(book: model.book, pad: model.pad), shapes: model.book.shapes, marked: zone(current?.kind))
                Label(current == nil ? "The check is over. The pad works for real again." : check.hint ?? "While you use the pad here, nothing on this Mac changes, not even by a click.", systemImage: "info.circle.fill").font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if current != nil { Button("It was not noticed") { model.skipStep() } } else {
                        Button("Copy the result") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(model.checkReport, forType: .string) }.buttonStyle(.borderedProminent)
                    }
                    Button(current == nil ? "Close" : "Stop") { model.endCheck() }
                }
            }.frame(maxWidth: 400)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(check.steps) { step in
                    HStack(spacing: 8) {
                        Image(systemName: step.result == .worked ? "checkmark.circle.fill" : step.result == .didNotWork ? "xmark.octagon.fill" : "circle")
                            .foregroundStyle(step.result == .worked ? Look.accent : step.result == .didNotWork ? Look.signal : Color.secondary)
                        Text(step.plainTitle).fontWeight(step.id == current?.id ? .semibold : .regular)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(step.plainTitle), \(step.result == .worked ? "recognized" : step.result == .didNotWork ? "not recognized" : "not checked yet")")
                }
            }.font(.system(size: 13))
        }
    }
    private func zone(_ kind: TrackpadCheck.Kind?) -> PadMachine.Zone? {
        switch kind { case .edge(let e): .edge(e); case .button(let i): .button(i); case .shape, .tap, .twoFingers: .middle; default: nil }
    }
}

// MARK: General and About

struct GeneralPage: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(text: "General").padding(.bottom, -14)
            Row(title: "Use the pad") { Toggle("Use the pad", isOn: $model.isOn).toggleStyle(.switch).labelsHidden() }
            Row(title: "Hold key") {
                Picker("Hold key", selection: .init(get: { model.book.holdKey }, set: { k in model.change { $0.holdKey = k } })) { ForEach(PadBook.HoldKey.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 200)
            }
            Row(title: "Slide speed") {
                Slider(value: .init(get: { model.book.speed }, set: { v in model.change { $0.speed = v } }), in: 0.5...2, step: 0.25) { Text("Slide speed") } minimumValueLabel: { Text("Slow") } maximumValueLabel: { Text("Fast") }.labelsHidden().frame(width: 260)
            }
            Row(title: "") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle("Swap the left and right edge", isOn: .init(get: { model.book.mirrored }, set: { v in model.change { $0.mirrored = v } }))
                    Toggle("Open at login", isOn: .init(get: { model.opensAtLogin }, set: { v in model.problem = model.hooks.setOpensAtLogin(v); model.refresh() }))
                }
            }
            Divider()
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: model.hasAccessibility ? "checkmark.shield.fill" : "hand.raised.fill").font(.system(size: 22)).foregroundStyle(Look.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 8) {
                    Text(model.hasAccessibility ? "Accessibility is on" : "Accessibility is off").font(.system(size: 14, weight: .semibold))
                    Text(model.hasAccessibility
                         ? "The pointer stands still while you use the pad, and a tap in the middle is a plain click."
                         : "Volume, brightness, apps and shortcuts work without it. With it, the pointer stands still while you use the pad, a tap in the middle is a plain click instead of a Command click, and buttons can press keys.")
                        .foregroundStyle(Look.quiet).frame(maxWidth: 480, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    if !model.hasAccessibility { Button("Ask macOS for Accessibility") { model.hooks.askForAccessibility() } }
                }
            }
        }
    }
}

struct AboutPage: View {
    var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 18) {
                PostMark().fill(Look.accent).frame(width: 68, height: 68)
                Text("PALMPOST").font(Look.sign(46)).foregroundStyle(Look.accent)
            }.accessibilityElement(children: .ignore).accessibilityLabel("Palmpost").accessibilityAddTraits(.isHeader)
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "in development"), beta. Free and open source under the MIT License.")
            Text("It never connects to the internet. It reads the trackpad while the hold key is down and usually for 15 seconds after. It learns that keys were pressed, not which ones. Only when you choose Press keys does it read the next keys you press in its window, and it saves them.")
            Text("The trackpad and the brightness are read through parts of macOS that Apple does not document. After a macOS update they may stop working, or the app may crash until there is a new version.")
            if model.isRehearsal { Label("Rehearsal: nothing on this Mac is changed", systemImage: "theatermasks.fill") }
        }.frame(maxWidth: 540, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }
}
