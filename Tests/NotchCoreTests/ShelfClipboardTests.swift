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

struct ShelfClipboardFileTests {
    private let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("shelf-clip-\(UUID().uuidString.prefix(8))")
    private var clipboard: ShelfClipboard {
        ShelfClipboard(folder: root.appendingPathComponent("Clipboard"))
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    @Test func savesUnderANameNotTaken() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let names = try (0..<3).map { _ in
            try clipboard.save(Data("x".utf8), name: "Copied text", fileExtension: "txt")
        }.map(\.lastPathComponent)
        #expect(names == ["Copied text.txt", "Copied text 2.txt", "Copied text 3.txt"])
    }

    @Test func ownsOnlyWhatIsDirectlyInItsFolder() {
        let folder = clipboard.folder
        #expect(clipboard.owns(folder.appendingPathComponent("a.txt")))
        #expect(!clipboard.owns(folder))
        #expect(!clipboard.owns(folder.appendingPathComponent("sub/a.txt")))
        #expect(!clipboard.owns(root.appendingPathComponent("Clipboard 2/a.txt")))
        #expect(!clipboard.owns(URL(fileURLWithPath: folder.path + "/../a.txt")))
    }

    @Test func deletesSavedFilesAndNothingElse() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = try clipboard.save(Data("x".utf8), name: "Copied text", fileExtension: "txt")
        let outside = root.appendingPathComponent("mine.txt")
        try Data("mine".utf8).write(to: outside)
        let inner = clipboard.folder.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)

        for url in [saved, outside, inner] { try clipboard.delete(url) }
        try clipboard.delete(saved)
        #expect(!exists(saved))
        #expect(exists(outside))
        #expect(exists(inner))
    }

    @Test func dropsAFileOnlyOnceNoShelfListsIt() {
        let saved = clipboard.folder.appendingPathComponent("Copied text.txt")
        let other = URL(fileURLWithPath: "/Users/me/a.png")
        var board = ShelfBoard()
        let first = board.activeID
        let added = board.add([saved, other])
        let second = board.addShelf()

        var moved = board
        moved.move([added[0].id], to: second)
        #expect(clipboard.dropped(from: board, to: moved).isEmpty)

        var renamed = board
        renamed.relocate(from: saved, to: clipboard.folder.appendingPathComponent("Note.txt"))
        #expect(clipboard.dropped(from: board, to: renamed).isEmpty)

        var cleared = board
        cleared.clear(first)
        #expect(clipboard.dropped(from: board, to: cleared) == [saved])

        var deleted = board
        deleted.delete(first)
        #expect(clipboard.dropped(from: board, to: deleted) == [saved])

        var listedTwice = board
        listedTwice.add([saved], to: second)
        var removed = listedTwice
        removed.remove([added[0].id])
        #expect(clipboard.dropped(from: listedTwice, to: removed).isEmpty)
    }
}
