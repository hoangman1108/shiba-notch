import Foundation
import Testing

@testable import NotchCore

struct ShelfClipboardContentTests {
    private let file = URL(fileURLWithPath: "/Users/me/a.png")
    private let picture = Data([1])

    private func content(
        types: Set<String> = [], files: [URL] = [], text: String? = nil, image: Data? = nil
    ) -> ShelfClipboard.Content {
        ShelfClipboard.content(types: types, files: files, text: text) { image }
    }

    @Test func filesWinThenTextThenImage() {
        #expect(content(files: [file], text: "a.png", image: picture) == .files([file]))
        #expect(content(text: "cells", image: picture) == .text("cells"))
        #expect(content(image: picture) == .image(picture))
        #expect(content(text: "", image: picture) == .image(picture))
        #expect(content() == .nothing)
    }

    @Test func aPasswordIsNeverRead() {
        #expect(content(types: ["org.nspasteboard.ConcealedType"], text: "hunter2") == .concealed)
    }
}
