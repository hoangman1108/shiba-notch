import Foundation
import Testing

@testable import NotchCore

struct ShelfOwnFilesTests {
    private let root = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("shelf-clip-\(UUID().uuidString.prefix(8))")
    private var store: ShelfStore { ShelfStore(folder: root) }
    private var clipboard: ShelfOwnFiles { store.clipboard }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    @Test func savesUnderANameNotTaken() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let names = try (0..<3).map { _ in
            try clipboard.save(Data("x".utf8), name: "Copied text.txt")
        }.map(\.lastPathComponent)
        #expect(names == ["Copied text.txt", "Copied text 2.txt", "Copied text 3.txt"])
    }

    @Test func ownsOnlyTheFilesItSaved() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = try clipboard.save(Data("x".utf8), name: "Copied text.txt")
        let folder = clipboard.folder
        #expect(clipboard.owns(saved))

        let mine = folder.appendingPathComponent("mine.txt")
        try Data("mine".utf8).write(to: mine)
        let copy = folder.appendingPathComponent("copy.txt")
        try FileManager.default.copyItem(at: saved, to: copy)
        #expect(!clipboard.owns(mine))
        #expect(!clipboard.owns(copy))
        #expect(!clipboard.owns(folder))
        #expect(!clipboard.owns(folder.appendingPathComponent("missing.txt")))

        let renamed = folder.appendingPathComponent("Note.txt")
        try FileManager.default.moveItem(at: saved, to: renamed)
        #expect(clipboard.owns(renamed))
        let outside = root.appendingPathComponent("Note.txt")
        try FileManager.default.moveItem(at: renamed, to: outside)
        #expect(!clipboard.owns(outside))
    }

    @Test func deletesSavedFilesAndNothingElse() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = try clipboard.save(Data("x".utf8), name: "Copied text.txt")
        let outside = root.appendingPathComponent("mine.txt")
        try Data("mine".utf8).write(to: outside)
        let beside = clipboard.folder.appendingPathComponent("report.pdf")
        try Data("mine".utf8).write(to: beside)
        let inner = clipboard.folder.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)

        for url in [saved, outside, beside, inner] { try clipboard.delete(url) }
        try clipboard.delete(saved)
        #expect(!exists(saved))
        #expect(exists(outside))
        #expect(exists(beside))
        #expect(exists(inner))
    }

    @Test func dropsAFileOnlyOnceNoShelfListsIt() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let saved = try clipboard.save(Data("x".utf8), name: "Copied text.txt")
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

    /// A finished file outside the app's folders, as a zip is before it is adopted.
    private func finished(_ name: String) throws -> URL {
        let folder = root.appendingPathComponent("scratch")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data("zip".utf8).write(to: url)
        return url
    }

    @Test func adoptsAFinishedFileUnderAFreeName() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try store.made.adopt(finished("a.zip"))
        let source = try finished("a.zip")
        let second = try store.made.adopt(source)
        #expect([first, second].map(\.lastPathComponent) == ["a.zip", "a 2.zip"])
        #expect(store.made.owns(first) && store.made.owns(second))
        #expect(!exists(source))
    }

    @Test func aMadeFileGoesOnceNoShelfListsItAndAnUnmarkedOneStays() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let listed = try store.made.adopt(finished("listed.zip"))
        let unlisted = try store.made.adopt(finished("unlisted.zip"))
        let copied = try clipboard.save(Data("x".utf8), name: "Copied text.txt")
        let mine = store.made.folder.appendingPathComponent("mine.zip")
        try Data("mine".utf8).write(to: mine)
        var board = ShelfBoard()
        let items = board.add([listed, unlisted, copied, mine])
        var left = board
        left.remove(Set(items.dropFirst().map(\.id)))

        let dropped = store.dropped(from: board, to: left)
        #expect(Set(dropped) == [unlisted, copied])
        for url in dropped + [mine] { try store.delete(url) }
        #expect(exists(listed))
        #expect(exists(mine))
        #expect(!exists(unlisted))
        #expect(!exists(copied))
    }

    @Test func leftoversGoOnlyWhenOldUnlistedAndTheApps() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let listed = try store.made.adopt(finished("listed.zip"))
        let leftover = try store.made.adopt(finished("leftover.zip"))
        let copied = try clipboard.save(Data("x".utf8), name: "Copied text.txt")
        let mine = store.made.folder.appendingPathComponent("mine.zip")
        try Data("mine".utf8).write(to: mine)
        var board = ShelfBoard()
        let items = board.add([listed])

        try store.removeLeftovers(listed: items, olderThan: Date().addingTimeInterval(-60))
        #expect([listed, leftover, copied, mine].allSatisfy(exists))

        try store.removeLeftovers(listed: items, olderThan: Date().addingTimeInterval(60))
        #expect(exists(listed) && exists(mine))
        #expect(!exists(leftover) && !exists(copied))
    }

    @Test func leftoversStayWhileAnUnreadableListIsSetAside() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let zip = try store.made.adopt(finished("a.zip"))
        try Data("broken".utf8).write(to: store.fileURL)
        var store = store
        try store.setAsideUnreadable()

        try store.removeLeftovers(listed: [], olderThan: Date().addingTimeInterval(60))
        #expect(exists(zip))
    }

    @Test func aFirstLaunchHasNoLeftovers() throws {
        try store.removeLeftovers(listed: [], olderThan: Date())
    }

    @Test func aKeptFileStartsItsClockAgain() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let zip = try store.made.adopt(finished("a.zip"))
        Thread.sleep(forTimeInterval: 0.05)
        let left = Date()
        try store.noteKept(zip)

        try store.removeLeftovers(listed: [], olderThan: left)
        #expect(exists(zip))
        #expect(store.made.owns(zip))
    }

    @Test func aMadeFileMovedOutIsTheUsers() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let zip = try store.made.adopt(finished("a.zip"))
        let moved = root.appendingPathComponent("a.zip")
        try FileManager.default.moveItem(at: zip, to: moved)
        try store.delete(moved)
        #expect(exists(moved))
        try FileManager.default.moveItem(at: moved, to: zip)
        #expect(store.made.owns(zip))
    }
}
