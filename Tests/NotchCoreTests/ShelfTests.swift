import Foundation
import Testing

@testable import NotchCore

struct ShelfTests {
    private let home = "/Users/me"

    private func url(_ path: String) -> URL { URL(fileURLWithPath: path) }

    @Test func addsFilesOnceInTheOrderGiven() {
        var shelf = Shelf()
        let added = shelf.add([url("/Users/me/a.png"), url("/Users/me/b.pdf"), url("/Users/me/a.png")])
        #expect(added.map(\.name) == ["a.png", "b.pdf"])
        #expect(shelf.add([url("/Users/me/./b.pdf")]).isEmpty)
        #expect(shelf.items.map(\.name) == ["a.png", "b.pdf"])
    }

    @Test func skipsURLsThatAreNotFiles() {
        var shelf = Shelf()
        shelf.add([URL(string: "https://example.com/a.png")!])
        #expect(shelf.isEmpty)
    }

    @Test func removeTakesOnlyTheGivenItems() {
        var shelf = Shelf()
        let added = shelf.add([url("/a"), url("/b"), url("/c")])
        shelf.remove([added[0].id, added[2].id])
        #expect(shelf.items.map(\.name) == ["b"])
        shelf.removeAll()
        #expect(shelf.isEmpty)
    }

    @Test func restorePutsRemovedItemsBackInPlaceAndKeepsNewerOnes() {
        var shelf = Shelf()
        let before = shelf.add([url("/a"), url("/b"), url("/c")])
        shelf.remove([before[1].id])
        shelf.add([url("/d"), url("/b")])
        shelf.restore(before)
        #expect(shelf.items.map(\.name) == ["a", "b", "c", "d"])
        #expect(shelf.items.map(\.id).prefix(3) == before.map(\.id)[...])
    }

    @Test func relocateKeepsTheItemAndItsPlace() {
        var shelf = Shelf()
        let added = shelf.add([url("/x/old.txt"), url("/x/other.txt")])
        shelf.relocate(from: url("/x/old.txt"), to: url("/x/new.txt"))
        #expect(shelf.items.map(\.name) == ["new.txt", "other.txt"])
        #expect(shelf.items[0].id == added[0].id)
    }

    @Test func folderShortensTheHomeFolder() {
        #expect(ShelfItem(url: url("/Users/me/Desktop/a.png")).folder(home: home) == "~/Desktop")
        #expect(ShelfItem(url: url("/Users/me/a.png")).folder(home: home) == "~")
        #expect(ShelfItem(url: url("/Users/meg/a.png")).folder(home: home) == "/Users/meg")
        #expect(ShelfItem(url: url("/tmp/a.png")).folder(home: home) == "/tmp")
    }

    private func sortedNames(_ sort: ShelfSort, _ facts: [String: ShelfFileFacts]) -> [String] {
        var shelf = Shelf(sort: sort)
        shelf.add(["b 10.txt", "a.png", "b 9.txt", "gone.mov"].map { url("/f/\($0)") })
        return shelf.sorted { facts[$0.name] ?? .missing }.map(\.name)
    }

    private let facts: [String: ShelfFileFacts] = [
        "b 10.txt": ShelfFileFacts(exists: true, kind: "Plain Text", size: 10),
        "a.png": ShelfFileFacts(exists: true, kind: "PNG image", size: 500),
        "b 9.txt": ShelfFileFacts(exists: true, kind: "Plain Text", size: 10),
    ]

    @Test func dateAddedKeepsArrivalOrder() {
        #expect(sortedNames(.added, facts) == ["b 10.txt", "a.png", "b 9.txt", "gone.mov"])
    }

    @Test func nameSortsNumbersLikeFinder() {
        #expect(sortedNames(.name, facts) == ["a.png", "b 9.txt", "b 10.txt", "gone.mov"])
    }

    @Test func kindGroupsThenSortsByName() {
        #expect(sortedNames(.kind, facts) == ["b 9.txt", "b 10.txt", "a.png", "gone.mov"])
    }

    @Test func sizePutsLargestFirstAndUnknownLast() {
        #expect(sortedNames(.size, facts) == ["a.png", "b 9.txt", "b 10.txt", "gone.mov"])
    }
}

struct ShelfStoreTests {
    private let folder = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("shelf-\(UUID().uuidString.prefix(8))")

    /// Written by the version of `ShelfStore` that kept a single shelf.
    private let singleShelfJSON = #"""
        {"items":[{"addedAt":819292800,"id":"AD5938A1-D224-45CA-88F7-1437E6854607",\#
        "url":"file:\/\/\/Users\/me\/Desktop\/hero%20final@2x.png"},\#
        {"addedAt":819292800,"id":"7F11D346-BA2F-4D03-BF8B-A170D95683B5",\#
        "url":"file:\/\/\/Users\/me\/notes.txt"}],"sort":"size"}
        """#

    private func writeSingleShelf(_ json: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: folder.appendingPathComponent("Shelf.json"))
    }

    @Test func roundTripsTheBoard() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ShelfStore(folder: folder)
        var board = ShelfBoard()
        board.add([URL(fileURLWithPath: "/Users/me/a.png")])
        let first = board.activeID
        board.addShelf(named: "Invoices")
        board.setPinned(true, board.activeID)
        board.setSort(.size, board.activeID)
        board.select(first)
        try store.save(board)
        #expect(try store.load() == board)
    }

    @Test func nothingSavedGivesOneEmptyShelf() throws {
        let store = ShelfStore(folder: folder)
        #expect(try store.load().shelves.count == 1)
        #expect(try store.load().fileCount == 0)
        #expect(try store.setAsideUnreadable() == nil)
    }

    @Test(arguments: ["Shelves.json", "Shelf.json"])
    func anUnreadableListIsKeptWhenANewOneIsSaved(name: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let damaged = Data(#"{"items":[{"url":"file:///Users/me/a.png"#.utf8)
        try damaged.write(to: folder.appendingPathComponent(name))
        let store = ShelfStore(folder: folder)
        #expect(throws: (any Error).self) { try store.load() }

        let kept = try #require(try store.setAsideUnreadable())
        try store.save(ShelfBoard())
        #expect(try Data(contentsOf: kept) == damaged)
        #expect(try store.load().shelves.count == 1)
    }

    @Test func wrapsTheSingleShelfAsOnePinnedShelf() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeSingleShelf(singleShelfJSON)
        let board = try ShelfStore(folder: folder).load()
        #expect(board.shelves.count == 1)
        #expect(board.active.name == "Shelf")
        #expect(board.active.pinned)
        #expect(board.active.sort == .size)
        #expect(board.items.map(\.url.path)
            == ["/Users/me/Desktop/hero final@2x.png", "/Users/me/notes.txt"])
        #expect(board.items[0].id.uuidString == "AD5938A1-D224-45CA-88F7-1437E6854607")
    }

    @Test func readsTheSingleShelfOnlyUntilTheBoardIsSaved() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeSingleShelf(singleShelfJSON)
        let store = ShelfStore(folder: folder)
        var board = try store.load()
        board.clear(board.activeID)
        try store.save(board)
        #expect(try store.load() == board)
    }
}

struct ShelfBoardTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private var later: Date { start.addingTimeInterval(3600) }

    private func url(_ path: String) -> URL { URL(fileURLWithPath: path) }

    private func names(_ board: ShelfBoard) -> [String] { board.shelves.map(\.name) }

    @Test func startsWithOneUnpinnedShelf() {
        let board = ShelfBoard()
        #expect(names(board) == ["Shelf"])
        #expect(!board.active.pinned)
    }

    @Test func anUnknownActiveShelfFallsBackToTheFirst() {
        let shelves = [Shelf(name: "A"), Shelf(name: "B")]
        #expect(ShelfBoard(shelves: shelves, activeID: UUID()).active.name == "A")
        #expect(ShelfBoard(shelves: shelves, activeID: shelves[1].id).active.name == "B")
    }

    @Test func addsToTheActiveShelfUnlessToldOtherwise() {
        var board = ShelfBoard()
        let first = board.activeID
        board.addShelf()
        board.add([url("/a")])
        board.add([url("/b")], to: first)
        #expect(board.active.items.map(\.name) == ["a"])
        #expect(board.shelves[0].items.map(\.name) == ["b"])
        #expect(board.fileCount == 2)
    }

    @Test func newShelvesGetNamesNotInUse() {
        var board = ShelfBoard()
        board.addShelf()
        board.addShelf()
        board.delete(board.shelves[1].id)
        board.addShelf()
        #expect(names(board) == ["Shelf", "Shelf 3", "Shelf 4"])
        board.addShelf(named: "Clipboard")
        board.addShelf(named: "Clipboard")
        #expect(names(board).suffix(2) == ["Clipboard", "Clipboard 2"])
        #expect(board.active.name == "Clipboard 2")
    }

    @Test func movesItemsBetweenShelvesWithoutDuplicates() {
        var board = ShelfBoard()
        let source = board.activeID
        let added = board.add([url("/a"), url("/b"), url("/c")], now: start)
        let target = board.addShelf(now: start)
        board.add([url("/b")], now: start)

        board.move([added[0].id, added[1].id], to: target, now: later)
        #expect(board.shelves[0].items.map(\.name) == ["c"])
        #expect(board.shelves[1].items.map(\.name) == ["b", "a"])
        #expect(board.shelves[1].items[1] == added[0])
        #expect(board.shelves[1].clockStartedAt == later)
        #expect(board.shelves[0].clockStartedAt == start)
        #expect(board.shelves[0].id == source)
    }

    @Test func movingToTheSameOrAMissingShelfChangesNothing() {
        var board = ShelfBoard()
        let added = board.add([url("/a")], now: start)
        let before = board
        board.move([added[0].id], to: board.activeID, now: later)
        board.move([added[0].id], to: UUID(), now: later)
        #expect(board == before)
    }

    @Test func restoreLeavesItemsThatMovedSince() {
        var board = ShelfBoard()
        let first = board.activeID
        let before = board.add([url("/a"), url("/b"), url("/c")])
        let second = board.addShelf()
        let shelf = board.shelves[0]
        board.select(first)
        board.remove([before[0].id])
        board.move([before[1].id], to: second)
        board.restore(shelf)
        #expect(board.shelves[0].items == [before[0], before[2]])
        #expect(board.shelves[1].items == [before[1]])
    }

    @Test func restoreStartsTheClockAgain() {
        var board = ShelfBoard()
        board.add([url("/a")], now: start)
        let before = board.active
        board.clear(board.activeID, now: start)
        board.restore(before, now: later)
        #expect(board.active.items == before.items)
        #expect(board.active.clockStartedAt == later)
    }

    @Test func restoreBringsBackAShelfThatIsGone() {
        var board = ShelfBoard()
        board.addShelf(named: "Invoices")
        board.add([url("/a"), url("/b")], now: start)
        let before = board.active
        board.delete(before.id)
        board.restore(before, now: later)
        #expect(board.active.id == before.id)
        #expect(board.active.name == "Invoices")
        #expect(board.active.items == before.items)
        #expect(board.active.clockStartedAt == later)
    }

    @Test func aSecondShelfStartsTheClockOfALoneEmptyOne() {
        var board = ShelfBoard(shelves: [Shelf(createdAt: start)])
        board.addShelf(now: later)
        #expect(board.shelves.map(\.clockStartedAt) == [later, later])
    }

    @Test func deletingShowsTheNeighborAndNeverLeavesNone() {
        var board = ShelfBoard()
        let first = board.activeID
        let second = board.addShelf()
        board.add([url("/a")])
        board.delete(second)
        #expect(board.activeID == first)
        board.delete(first)
        #expect(names(board) == ["Shelf"])
        #expect(board.activeID != first)
        #expect(!board.active.pinned)
    }

    @Test func deletingAnotherShelfKeepsTheActiveOne() {
        var board = ShelfBoard()
        let first = board.activeID
        let second = board.addShelf()
        board.delete(first)
        #expect(board.activeID == second)
    }

    @Test func renamingTrimsAndIgnoresABlankName() {
        var board = ShelfBoard()
        board.rename(board.activeID, to: "  Invoices ")
        #expect(board.active.name == "Invoices")
        board.rename(board.activeID, to: "   ")
        #expect(board.active.name == "Invoices")
    }

    @Test func unpinningAndEmptyingRestartTheClock() {
        var board = ShelfBoard()
        let id = board.activeID
        let added = board.add([url("/a")], now: start)
        board.setPinned(true, id, now: later)
        #expect(board.active.clockStartedAt == start)
        board.setPinned(false, id, now: later)
        #expect(board.active.clockStartedAt == later)

        let evenLater = later.addingTimeInterval(60)
        board.remove([added[0].id], now: evenLater)
        #expect(board.active.clockStartedAt == evenLater)
        board.clear(id, now: evenLater.addingTimeInterval(60))
        #expect(board.active.clockStartedAt == evenLater)
    }

    @Test func aRenamedFileFollowsOnEveryShelf() {
        var board = ShelfBoard()
        board.add([url("/x/old")])
        board.addShelf()
        board.add([url("/x/old")])
        board.relocate(from: url("/x/old"), to: url("/x/new"))
        #expect(board.items.map(\.name) == ["new", "new"])
    }
}

struct ShelfRenameTests {
    private let file = URL(fileURLWithPath: "/f/Report.pdf")

    private func rename(_ name: String, existing: Set<String> = []) -> Result<URL, ShelfRename.Problem> {
        ShelfRename.destination(for: file, newName: name) { existing.contains($0.path) }
    }

    @Test func movesWithinTheSameFolder() {
        #expect(rename("  Final.pdf ") == .success(URL(fileURLWithPath: "/f/Final.pdf")))
    }

    @Test func sameNameIsANoOp() {
        #expect(rename("Report.pdf") == .success(file))
    }

    @Test func rejectsEmptySlashAndDots() {
        #expect(rename("   ") == .failure(.empty))
        #expect(rename("a/b.pdf") == .failure(.slash))
        #expect(rename("..") == .failure(.reserved))
    }

    @Test func refusesANameThatIsTaken() {
        #expect(rename("Other.pdf", existing: ["/f/Other.pdf"]) == .failure(.taken("Other.pdf")))
    }

    /// The caller decides whether a same-named file is another file; a change of case on a
    /// case-insensitive disk finds the file itself, which the caller does not count.
    @Test func changeOfCaseFollowsTheCallersAnswer() {
        #expect(rename("report.pdf") == .success(URL(fileURLWithPath: "/f/report.pdf")))
        #expect(rename("report.pdf", existing: ["/f/report.pdf"]) == .failure(.taken("report.pdf")))
    }
}
