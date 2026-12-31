import AppKit
import PadEngine
import PadKit
import SwiftUI

/// The on screen display: a panel that never takes the focus and lets every click through.
@MainActor public final class DisplayPanel {
    private var panel: NSPanel?
    private var pending: DispatchWorkItem?
    private var spoken: String?
    private let model: DisplayModel
    /// A short press of the key, as in a shortcut, shows nothing.
    static let patience = 0.14
    public static let size = NSSize(width: 460, height: 460 * 77 / 125)

    public init() { model = DisplayModel() }

    public func show(_ scene: PadScene, shapes: [ShapeTemplate]) {
        model.scene = scene; model.shapes = shapes
        if scene.isShown {
            if panel?.isVisible == true { announce(scene); return }
            if scene.zone != nil { appear(); return }
            guard pending == nil else { return }
            let work = DispatchWorkItem { [weak self] in self?.pending = nil; if self?.model.scene?.isShown == true { self?.appear() } }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience, execute: work)
        } else {
            pending?.cancel(); pending = nil; spoken = nil
            panel?.orderOut(nil)
        }
    }

    private func appear() {
        pending?.cancel(); pending = nil
        let p = panel ?? make()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let area = screen?.visibleFrame else { return }
        p.setFrameOrigin(NSPoint(x: area.midX - p.frame.width / 2, y: area.minY + 28))
        p.orderFrontRegardless()
        if let scene = model.scene { announce(scene) }
    }

    private func make() -> NSPanel {
        let margin: CGFloat = 24
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.size.width + margin * 2, height: Self.size.height + margin * 2), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .statusBar; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.ignoresMouseEvents = true; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = NSHostingView(rootView: DisplayRoot(model: model).padding(margin))
        panel = p
        return p
    }

    private func announce(_ scene: PadScene) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let text = scene.spoken, text != spoken else { return }
        spoken = text
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}

@MainActor @Observable final class DisplayModel { var scene: PadScene?; var shapes: [ShapeTemplate] = [] }

private struct DisplayRoot: View {
    var model: DisplayModel
    var body: some View {
        if let scene = model.scene {
            PadView(scene: scene, shapes: model.shapes).frame(width: DisplayPanel.size.width, height: DisplayPanel.size.height)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
        }
    }
}
