import Foundation
import Testing
import PadEngine
@testable import PadKit

@Suite struct BookStoreTests {
    func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("palmpost-test-\(UUID().uuidString)") }
    @Test func savesAndLoads() {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        #expect(BookStore(folder: f).isFirstRun)
        var book = PadBook.starter; book.mirrored = true
        #expect(BookStore(folder: f).save(book) == nil)
        let again = BookStore(folder: f); #expect(!again.isFirstRun); #expect(again.load().book == book); #expect(again.load().problem == nil)
    }
    @Test func aBrokenFileIsKeptAndSaid() throws {
        let f = folder(); defer { try? FileManager.default.removeItem(at: f) }
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        try Data("{ broken".utf8).write(to: f.appendingPathComponent("pads.json"))
        let r = BookStore(folder: f).load()
        #expect(r.book == .starter); #expect(r.problem != nil)
        let kept = try FileManager.default.contentsOfDirectory(at: f, includingPropertiesForKeys: nil)
        #expect(kept.count == 1); #expect(try String(contentsOf: kept[0], encoding: .utf8) == "{ broken")
    }
    @Test func withoutAFolderNothingIsWritten() { let s = BookStore(folder: nil); #expect(s.save(.starter) == nil); #expect(!s.isFirstRun); #expect(s.load().book == .starter) }
}
