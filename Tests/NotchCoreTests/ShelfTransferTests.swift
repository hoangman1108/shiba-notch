import Foundation
import Testing

@testable import NotchCore

struct ShelfFileNameTests {
    @Test(arguments: [
        ("a.png", "a 2.png"),
        ("a 2.png", "a 3.png"),
        ("a 9.png", "a 10.png"),
        ("a 1.png", "a 1 2.png"),
        ("Photo 2024.png", "Photo 2024 2.png"),
        ("Archive (3 files).zip", "Archive (3 files) 2.zip"),
        ("README", "README 2"),
        (".zshrc", ".zshrc 2"),
        ("folder 2", "folder 3"),
        ("v1.2", "v1.2 2"),
        ("a.tar.gz", "a 2.tar.gz"),
        ("a 2.tar.gz", "a 3.tar.gz"),
        (".tar.gz", ".tar 2.gz"),
        ("Dr. Who", "Dr. Who 2"),
        ("ảnh.PNG", "ảnh 2.PNG"),
        ("Copied text.txt", "Copied text 2.txt"),
    ])
    func raisesTheNumberBeforeTheExtension(name: String, next: String) {
        #expect(ShelfFileName.next(after: name) == next)
    }

    @Test(arguments: ["a.png", "a.tar.gz", ".zshrc", "README", "v1.2", "a.", "..a", "Dr. Who", ""])
    func splittingLosesNothing(name: String) {
        let parts = ShelfFileName.split(name)
        #expect(parts.stem + parts.suffix == name)
    }

    @Test func takesTheFirstFreeName() {
        let taken: Set = ["a.png", "a 2.png"]
        #expect(ShelfFileName.free("a.png", isTaken: taken.contains) == "a 3.png")
        #expect(ShelfFileName.free("b.png", isTaken: taken.contains) == "b.png")
    }
}

struct ShelfTransferPlanTests {
    private let folder = URL(fileURLWithPath: "/Users/me/Out")
    private let one = URL(fileURLWithPath: "/Users/me/Desktop/a.png")
    private let two = URL(fileURLWithPath: "/Users/me/Downloads/A.png")
    private let three = URL(fileURLWithPath: "/Users/me/Downloads/b.txt")

    private func plan(
        _ files: [URL], _ taken: ShelfTransfer.Taken, kind: ShelfTransfer.Kind = .move,
        names: Set<String> = []
    ) -> ShelfTransfer.Plan {
        ShelfTransfer(kind: kind, files: files, folder: folder)
            .plan(taken) { names.contains($0.lastPathComponent) }
    }

    @Test func freeNamesAreKept() {
        for taken in [ShelfTransfer.Taken.keepBoth, .skip] {
            let plan = plan([one, three], taken)
            #expect(plan.moves.map(\.from) == [one, three])
            #expect(plan.moves.map(\.to.path) == ["/Users/me/Out/a.png", "/Users/me/Out/b.txt"])
            #expect(plan.skipped.isEmpty)
        }
    }

    @Test func aTakenNameIsSkippedOrNumbered() {
        let skip = plan([one, three], .skip, names: ["a.png"])
        #expect(skip.moves.map(\.from) == [three])
        #expect(skip.skipped == [one])

        let both = plan([one, three], .keepBoth, names: ["a.png", "a 2.png"])
        #expect(both.moves.map(\.to.lastPathComponent) == ["a 3.png", "b.txt"])
        #expect(both.skipped.isEmpty)
    }

    @Test func twoFilesOfOneNameNeverShareATarget() {
        #expect(plan([one, two], .skip).skipped == [two])
        #expect(plan([one, two], .keepBoth).moves.map(\.to.lastPathComponent)
            == ["a.png", "A 2.png"])
    }

    @Test func aFileAlreadyInTheFolderIsCopiedButNotMoved() {
        let inside = folder.appendingPathComponent("a.png")
        let move = plan([inside], .keepBoth, names: ["a.png"])
        #expect(move.moves.isEmpty)
        #expect(move.alreadyThere == [inside])
        let copy = plan([inside], .keepBoth, kind: .copy, names: ["a.png"])
        #expect(copy.moves.map(\.to.lastPathComponent) == ["a 2.png"])
    }

    @Test func aFolderNeverGoesInsideItself() {
        let parent = URL(fileURLWithPath: "/Users/me")
        let sibling = URL(fileURLWithPath: "/Users/me/Ou")
        let plan = plan([folder, parent, sibling], .keepBoth, kind: .copy)
        #expect(plan.insideItself == [folder, parent])
        #expect(plan.moves.map(\.from) == [sibling])
    }
}

struct ShelfTransferDiskTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("shelf-transfer-\(UUID().uuidString.prefix(8))")

    private func file(_ path: String, _ text: String = "x") throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    @Test func undoingAMoveRestoresTheFilesAndEveryShelf() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let files = [try file("one/a.txt", "1"), try file("two/b.txt", "2")]
        let out = root.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var board = ShelfBoard()
        board.add(files)
        board.add([files[0]], to: board.addShelf())
        let before = board

        let plan = ShelfTransfer(kind: .move, files: files, folder: out)
            .plan(.skip) { _ in false }
        let moved = await ShelfTransfer.perform(plan.moves, kind: .move)
        #expect(moved.done == plan.moves && moved.failures.isEmpty)
        board.relocate(moved.done)
        #expect(board.items.map(\.name) == ["a.txt", "b.txt", "a.txt"])
        #expect(board.items.allSatisfy { $0.url.deletingLastPathComponent().path == out.path })
        #expect(board.items.map(\.id) == before.items.map(\.id))

        let back = await ShelfTransfer.perform(moved.done.undone, kind: .move)
        board.relocate(back.done)
        #expect(board == before)
        #expect(files.map(text) == ["1", "2"])
    }

    @Test(arguments: [ShelfTransfer.Kind.move, .copy])
    func neverOverwrites(kind: ShelfTransfer.Kind) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try file("in/a.txt", "new")
        let target = try file("out/a.txt", "old")
        let outcome = await ShelfTransfer.perform([ShelfMove(from: source, to: target)], kind: kind)
        #expect(outcome.done.isEmpty)
        #expect(outcome.failures.map(\.name) == ["a.txt"])
        #expect(text(target) == "old")
        #expect(text(source) == "new")
        let left = try FileManager.default.contentsOfDirectory(
            atPath: target.deletingLastPathComponent().path)
        #expect(left == ["a.txt"])
    }

    @Test func oneFailureDoesNotStopTheRest() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let gone = root.appendingPathComponent("gone.txt")
        let there = try file("there.txt")
        let outcome = await ShelfTransfer.perform(
            [gone, there].map { ShelfMove(from: $0, to: $0.appendingPathExtension("copy")) },
            kind: .copy)
        #expect(outcome.failures.map(\.name) == ["gone.txt"])
        #expect(outcome.done.map(\.from) == [there])
        #expect(text(there) == "x")
    }

    @Test func cancellingStopsBeforeTheNextFile() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try file("a.txt")
        let move = ShelfMove(from: source, to: root.appendingPathComponent("b.txt"))
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            return await ShelfTransfer.perform([move], kind: .move)
        }
        task.cancel()
        let outcome = await task.value
        #expect(outcome.wasCancelled && outcome.done.isEmpty)
        #expect(text(source) == "x")
    }

    @Test func aLockedFileIsCopiedAndLeavesNothingBehind() async throws {
        let source = try file("in/a.txt")
        let folder = source.deletingLastPathComponent()
        let copy = folder.appendingPathComponent("b.txt")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: source.path)
        defer {
            for url in [source, copy] {
                try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: url.path)
            }
            try? FileManager.default.removeItem(at: root)
        }
        let first = await ShelfTransfer.perform([ShelfMove(from: source, to: copy)], kind: .copy)
        #expect(first.failures.isEmpty)
        let again = await ShelfTransfer.perform([ShelfMove(from: source, to: copy)], kind: .copy)
        #expect(again.failures.count == 1)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.sorted() == ["a.txt", "b.txt"])
        let attributes = try FileManager.default.attributesOfItem(atPath: copy.path)
        #expect(attributes[.immutable] as? Bool == true)
    }

    @Test func foldersAndLinksAreCopiedWhole() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let inner = try file("in/deep/a.txt", "1")
        let source = root.appendingPathComponent("in")
        let link = source.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "deep")
        let copy = root.appendingPathComponent("copy")
        let outcome = await ShelfTransfer.perform([ShelfMove(from: source, to: copy)], kind: .copy)
        #expect(outcome.failures.isEmpty)
        #expect(text(copy.appendingPathComponent("deep/a.txt")) == "1")
        #expect(text(inner) == "1")
        #expect(try FileManager.default.destinationOfSymbolicLink(
            atPath: copy.appendingPathComponent("link").path) == "deep")
    }

    @Test func aLinkMayGoIntoTheFolderItPointsTo() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try file("out/a.txt").deletingLastPathComponent()
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        let plan = ShelfTransfer(kind: .move, files: [link], folder: folder)
            .plan(.skip) { _ in false }
        #expect(plan.insideItself.isEmpty)
        #expect(plan.moves.map(\.from) == [link])
    }
}
