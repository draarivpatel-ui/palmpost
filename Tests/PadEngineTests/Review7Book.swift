import Foundation
import Testing
@testable import PadEngine

@Suite struct Review7Book {
    @Test func aSavedBookWithAnOlderNeitherShapeStillOpens() throws {
        var book = PadBook.starter
        let sample = (0...12).map { Point(24 * Double($0) / 12, 0) }
        let shape = ShapeTemplate(id: "Neither", samples: [sample, sample, sample])
        book.shapes.append(shape)
        book.pads[0].shapes.append(ShapeBinding(shape: shape.id, action: .mute))

        // Version 9cb186d accepted and saved this book. Updating the app must not make its pads unreadable.
        let data = try JSONEncoder().encode(book)
        let loaded = try PadBook.read(data)
        #expect(loaded.pads.count == book.pads.count)
        #expect(loaded.shapes.contains(shape))
    }
}
