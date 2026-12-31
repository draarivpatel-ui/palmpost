import AppKit
import PadEngine
import PadKit
import PadMac
import PadUI
import ServiceManagement
import SwiftUI

/// The menu bar app: puts the pad, the display and the settings together.
@MainActor final class AppMain: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    /// Only a packaged app may change the Mac. A plain `swift run` always works with stand-ins.
    #if SHIPPING
    static let mustRehearse = false
    #else
    static let mustRehearse = true
    #endif

    private let rehearsal: Bool
    private let store: BookStore
    private let model: AppModel
    private let display = DisplayPanel()
    private var controller: PadController!
    private var watch: MacWatch?
    private var item: NSStatusItem?
    private var window: NSWindow?

    init(rehearsal: Bool) {
        self.rehearsal = rehearsal
        store = BookStore(folder: rehearsal ? nil : BookStore.home)
        let loaded = store.load()
        model = AppModel(book: loaded.book, isRehearsal: rehearsal)
        super.init()
        model.problem = loaded.problem
        let model = model, display = display
        let mac: any MacControlling = rehearsal ? RehearsalMac() : MacControls()
        let pointer: any PointerGuarding = rehearsal ? RehearsalPointer() : MacPointer()
        controller = PadController(
            book: loaded.book,
            ports: .init(keys: MacKeys(), touches: MacTouches(), pointer: pointer, mac: mac, frontApp: MacFrontApp(), clock: steadyNow),
            onScene: { scene in onMain { display.show(scene, shapes: model.book.shapes); model.liveScene = scene } },
            onEvents: { events in onMain { model.take(events) } },
            onReader: { state in onMain { model.reader = state } })
        connect()
    }

    private func connect() {
        let controller = controller!, store = store
        model.hooks.save = { store.save($0) }
        model.hooks.bookChanged = { controller.update($0) }
        model.hooks.setOn = { controller.setOn($0) }
        model.hooks.setChecking = { controller.setChecking($0, pad: $1) }
        model.hooks.setRecording = { controller.setRecording($0) }
        model.hooks.trackpads = { MacTouches.trackpads() }
        #if SHIPPING
        guard !rehearsal else { return }
        model.hooks.hasAccessibility = { Permission.hasAccessibility }
        model.hooks.askForAccessibility = { Permission.askForAccessibility() }
        model.hooks.opensAtLogin = { SMAppService.mainApp.status == .enabled }
        model.hooks.setOpensAtLogin = { on in
            do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; return nil }
            catch { return "macOS did not change this. Look in System Settings, General, Login Items." }
        }
        #endif
        model.refresh()
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let controller = controller!
        watch = MacWatch(left: { controller.interrupt($0) }, back: { controller.comeBack(from: $0) })
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuImage
        item.button?.setAccessibilityLabel("Palmpost")
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        self.item = item
        controller.start()
        if store.isFirstRun, !rehearsal {
            // The file is written now, so this happens once.
            model.problem = store.save(model.book)
            openCheck(); model.startCheck()
        }
    }
    func applicationWillTerminate(_ note: Notification) { watch?.stop(); controller.stop() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { openSettings(); return false }

    static let menuImage: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            NSGraphicsContext.current?.cgContext.addPath(PostMark().path(in: rect.insetBy(dx: 1.5, dy: 1.5)).cgPath)
            NSColor.black.setFill(); NSGraphicsContext.current?.cgContext.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }()

    // MARK: Menu

    /// Somebody who clicks here is at the Mac, also when macOS did not tell that it was unlocked.
    func menuWillOpen(_ menu: NSMenu) { controller.comeBack() }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if rehearsal { menu.addItem(withTitle: "Rehearsal, nothing is changed", action: nil, keyEquivalent: ""); menu.addItem(.separator()) }
        menu.addItem(withTitle: model.isOn ? "Pause" : "Use the pad again", action: #selector(togglePause), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Check my trackpad…", action: #selector(openCheck), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Palmpost", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    @objc private func togglePause() { model.isOn.toggle() }
    @objc private func openCheck() { model.page = .check; openSettings() }
    @objc private func openSettings() {
        model.refresh()
        let w = window ?? {
            let new = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
            new.title = "Palmpost"; new.isReleasedWhenClosed = false; new.delegate = self
            new.contentView = NSHostingView(rootView: SettingsView(model: model))
            new.center(); new.setFrameAutosaveName("Settings")
            window = new
            return new
        }()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ note: Notification) { model.endCheck(); model.endTeaching() }
    func windowDidBecomeKey(_ note: Notification) { model.refresh() }
}
