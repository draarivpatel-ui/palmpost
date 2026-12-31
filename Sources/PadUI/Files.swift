import AppKit
import PadEngine
import UniformTypeIdentifiers

/// The open and save panels.
@MainActor enum Files {
    static func chooseApp() -> (bundle: String, name: String)? {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]; p.directoryURL = URL(fileURLWithPath: "/Applications"); p.prompt = "Choose"
        guard p.runModal() == .OK, let url = p.url, let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        return (id, url.deletingPathExtension().lastPathComponent)
    }
    static func appName(_ bundle: String) -> String { installedName(bundle) ?? bundle }
    static func installedName(_ bundle: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)?.deletingPathExtension().lastPathComponent
    }
    static func export(_ model: AppModel) {
        do {
            let data = try model.book.share(model.pad.id)
            let p = NSSavePanel()
            p.allowedContentTypes = [.json]
            p.nameFieldStringValue = model.pad.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".json"
            guard p.runModal() == .OK, let url = p.url else { return }
            try data.write(to: url, options: .atomic)
        } catch { model.problem = (error as? PadFileProblem)?.description ?? "The pad could not be saved there." }
    }
    static func importPad(_ model: AppModel) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.json]
        guard p.runModal() == .OK, let url = p.url else { return }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= largestPadFile, let data = try? Data(contentsOf: url) else { model.problem = "The file cannot be read or is too large."; return }
        model.receive(data)
    }
}
