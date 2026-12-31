import Foundation
import PadEngine

/// Keeps the book in one readable file. Without a folder it keeps nothing.
public final class BookStore: Sendable {
    public static var home: URL { URL.applicationSupportDirectory.appendingPathComponent("Palmpost", isDirectory: true) }
    private let folder: URL?
    public let isFirstRun: Bool
    /// The unreadable file is still in its place, so nothing may be written over it.
    private let isBlocked = Kept(false)

    public init(folder: URL?) {
        self.folder = folder
        isFirstRun = folder.map { !FileManager.default.fileExists(atPath: $0.appendingPathComponent("pads.json").path) } ?? false
    }

    public func load() -> (book: PadBook, problem: String?) {
        guard let folder, !isFirstRun else { return (.starter, nil) }
        let file = folder.appendingPathComponent("pads.json")
        do { return (try PadBook.read(Data(contentsOf: file)), nil) } catch {
            // A file that cannot be read is put aside, never overwritten.
            let kept = folder.appendingPathComponent("pads that could not be read \(UUID().uuidString.prefix(8)).json")
            do { try FileManager.default.moveItem(at: file, to: kept) } catch {
                isBlocked.value = true
                return (.starter, "Your saved pads could not be read or put aside. They are still in \(file.path), and nothing you change now is saved.")
            }
            return (.starter, "Your saved pads could not be read. The file was kept as \(kept.lastPathComponent) and you start with the ready made pads.")
        }
    }

    /// Returns what went wrong, or nothing.
    public func save(_ book: PadBook) -> String? {
        guard let folder else { return nil }
        if isBlocked.value { return "Your change works now but is not saved, because the old file could not be read or put aside." }
        do {
            let data = try book.data()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent("pads.json"), options: .atomic)
            return nil
        } catch { return "Your change works now but could not be saved." }
    }
}
