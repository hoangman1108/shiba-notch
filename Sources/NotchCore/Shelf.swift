import Foundation

/// One file collected on the shelf. The shelf keeps a reference, never a copy: the file stays
/// where it was, and taking it off the shelf leaves it there.
public struct ShelfItem: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var url: URL
    public let addedAt: Date

    public init(id: UUID = UUID(), url: URL, addedAt: Date = Date()) {
        self.id = id
        self.url = url
        self.addedAt = addedAt
    }

    public var name: String { url.lastPathComponent }

    /// The folder it came from, with the home folder written as `~`.
    public func folder(home: String = NSHomeDirectory()) -> String {
        let parent = url.deletingLastPathComponent().path
        guard parent == home || parent.hasPrefix(home + "/") else { return parent }
        return "~" + parent.dropFirst(home.count)
    }
}

/// What the shelf reads about a file to sort and show it. `size` is nil for a folder or a file
/// that is gone.
public struct ShelfFileFacts: Equatable, Sendable {
    public var exists: Bool
    public var kind: String
    public var size: Int64?

    public init(exists: Bool, kind: String, size: Int64?) {
        self.exists = exists
        self.kind = kind
        self.size = size
    }

    public static let missing = ShelfFileFacts(exists: false, kind: "", size: nil)
}

public enum ShelfSort: String, Codable, CaseIterable, Sendable {
    case added
    case name
    case kind
    case size

    public var title: String {
        switch self {
        case .added: "Date Added"
        case .name: "Name"
        case .kind: "Kind"
        case .size: "Size"
        }
    }
}

/// A named set of files gathered to move or send together, and the order they are shown in.
public struct Shelf: Codable, Sendable, Equatable, Identifiable {
    public static let defaultName = "Shelf"

    public let id: UUID
    public fileprivate(set) var name: String
    /// A pinned shelf is kept until the user deletes it.
    public fileprivate(set) var pinned: Bool
    public let createdAt: Date
    /// When the auto-clear clock last started: at creation, when files arrive, when the shelf
    /// is unpinned and when its last file leaves.
    public fileprivate(set) var clockStartedAt: Date
    public private(set) var items: [ShelfItem]
    public var sort: ShelfSort

    public init(
        id: UUID = UUID(), name: String = Shelf.defaultName, pinned: Bool = false,
        createdAt: Date = Date(), items: [ShelfItem] = [], sort: ShelfSort = .added
    ) {
        self.id = id
        self.name = name
        self.pinned = pinned
        self.createdAt = createdAt
        clockStartedAt = createdAt
        self.items = items
        self.sort = sort
    }

    public var isEmpty: Bool { items.isEmpty }

    /// Adds the file URLs not already on the shelf, in the order given; anything that is not a
    /// file URL is skipped. Returns the items it added.
    @discardableResult
    public mutating func add(_ urls: [URL], now: Date = Date()) -> [ShelfItem] {
        receive(
            urls.filter(\.isFileURL).map { ShelfItem(url: $0.standardizedFileURL, addedAt: now) },
            now: now)
    }

    /// Takes the items whose files are not on the shelf yet and returns them.
    @discardableResult
    fileprivate mutating func receive(_ arriving: [ShelfItem], now: Date) -> [ShelfItem] {
        var known = Set(items.map { Self.key($0.url) })
        let added = arriving.filter { known.insert(Self.key($0.url)).inserted }
        guard !added.isEmpty else { return [] }
        items.append(contentsOf: added)
        clockStartedAt = now
        return added
    }

    public mutating func remove(_ ids: Set<UUID>, now: Date = Date()) {
        guard !items.isEmpty else { return }
        items.removeAll { ids.contains($0.id) }
        if items.isEmpty { clockStartedAt = now }
    }

    public mutating func removeAll(now: Date = Date()) {
        remove(Set(items.map(\.id)), now: now)
    }

    /// Undoes a removal: `previous` comes back in its old order, and files added since stay last.
    /// The auto-clear clock starts again, or an old shelf would be cleared right after Undo.
    public mutating func restore(_ previous: [ShelfItem], now: Date = Date()) {
        guard !previous.isEmpty else { return }
        clockStartedAt = now
        let restored = Set(previous.map { Self.key($0.url) })
        items = previous + items.filter { !restored.contains(Self.key($0.url)) }
    }

    /// After a rename on disk, every item for the old file points at the new one.
    public mutating func relocate(from old: URL, to new: URL) {
        relocate([ShelfMove(from: old, to: new)])
    }

    public mutating func relocate(_ moves: [ShelfMove]) {
        relocate(Self.targets(moves))
    }

    /// One pass over the items however many files moved: working out a key reads the disk.
    fileprivate mutating func relocate(_ targets: [String: URL]) {
        for index in items.indices {
            if let target = targets[Self.key(items[index].url)] { items[index].url = target }
        }
    }

    static func targets(_ moves: [ShelfMove]) -> [String: URL] {
        Dictionary(
            moves.map { (key($0.from), $0.to.standardizedFileURL) },
            uniquingKeysWith: { first, _ in first })
    }

    /// Items in the current sort. Date Added keeps the order they arrived in; Kind and Size put
    /// files they know nothing about (folders, missing files) last; ties fall back to the name.
    public func sorted(facts: (ShelfItem) -> ShelfFileFacts) -> [ShelfItem] {
        let byName: (ShelfItem, ShelfItem) -> Bool = {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        switch sort {
        case .added:
            return items
        case .name:
            return items.sorted(by: byName)
        case .kind:
            let kinds = Dictionary(uniqueKeysWithValues: items.map { ($0.id, facts($0).kind) })
            return items.sorted { a, b in
                let ka = kinds[a.id] ?? "", kb = kinds[b.id] ?? ""
                // A missing file has no kind; it goes last, not first.
                if ka.isEmpty != kb.isEmpty { return !ka.isEmpty }
                if ka != kb { return ka.localizedStandardCompare(kb) == .orderedAscending }
                return byName(a, b)
            }
        case .size:
            let sizes = Dictionary(uniqueKeysWithValues: items.map { ($0.id, facts($0).size) })
            return items.sorted { a, b in
                switch (sizes[a.id] ?? nil, sizes[b.id] ?? nil) {
                case let (sa?, sb?) where sa != sb: return sa > sb
                case (.some, nil): return true
                case (nil, .some): return false
                default: return byName(a, b)
                }
            }
        }
    }

    /// When auto-clear is due; nil when it never is. A shelf with files waits out `lifetime`, an
    /// empty one `emptyLifetime`, and a nil interval means that kind is never cleared.
    public func clearDate(lifetime: TimeInterval?, emptyLifetime: TimeInterval?) -> Date? {
        guard !pinned, let interval = isEmpty ? emptyLifetime : lifetime else { return nil }
        return clockStartedAt.addingTimeInterval(interval)
    }

    static func key(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

/// How long files stay on a shelf that is not pinned.
public enum ShelfLifetime: String, CaseIterable, Sendable {
    case hour
    case day
    case week
    case never

    public static let defaultsKey = "shelfLifetime"

    public var interval: TimeInterval? {
        switch self {
        case .hour: 60 * 60
        case .day: 24 * 60 * 60
        case .week: 7 * 24 * 60 * 60
        case .never: nil
        }
    }

    public var title: String {
        switch self {
        case .hour: "After 1 hour"
        case .day: "After 24 hours"
        case .week: "After 7 days"
        case .never: "Never"
        }
    }
}

/// Every shelf and the one on screen. There is always at least one shelf, and the active one is
/// always among them.
public struct ShelfBoard: Codable, Sendable, Equatable {
    public private(set) var shelves: [Shelf]
    public private(set) var activeID: UUID

    public init(shelves: [Shelf] = [], activeID: UUID? = nil) {
        let kept = shelves.isEmpty ? [Shelf()] : shelves
        self.shelves = kept
        self.activeID = kept.contains { $0.id == activeID } ? activeID ?? kept[0].id : kept[0].id
    }

    private enum CodingKeys: String, CodingKey {
        case shelves
        case activeID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            shelves: try container.decode([Shelf].self, forKey: .shelves),
            activeID: try container.decodeIfPresent(UUID.self, forKey: .activeID))
    }

    public var active: Shelf { shelves.first { $0.id == activeID } ?? shelves[0] }
    public var items: [ShelfItem] { shelves.flatMap(\.items) }
    public var fileCount: Int { shelves.reduce(0) { $0 + $1.items.count } }

    public mutating func select(_ id: UUID) {
        if shelves.contains(where: { $0.id == id }) { activeID = id }
    }

    /// Makes an empty shelf and shows it. A name already in use gets a number; with no name it
    /// is "Shelf 2", "Shelf 3" and so on.
    @discardableResult
    public mutating func addShelf(named name: String? = nil, now: Date = Date()) -> UUID {
        let taken = Set(shelves.map(\.name))
        let base = name ?? Shelf.defaultName
        var number = name == nil ? shelves.count + 1 : 1
        var title: String { number == 1 ? base : "\(base) \(number)" }
        while taken.contains(title) { number += 1 }
        // A lone empty shelf is kept however old it is, so its wait starts only now.
        if shelves.count == 1, shelves[0].isEmpty { shelves[0].clockStartedAt = now }
        let shelf = Shelf(name: title, createdAt: now)
        shelves.append(shelf)
        activeID = shelf.id
        return shelf.id
    }

    /// The shelf files meant for `id` go on: the active one when that shelf is gone by now.
    public func landingID(for id: UUID) -> UUID {
        index(of: id) == nil ? activeID : id
    }

    /// Adds files to one shelf, or to the active one. Returns the items it added.
    @discardableResult
    public mutating func add(
        _ urls: [URL], to id: UUID? = nil, now: Date = Date()
    ) -> [ShelfItem] {
        guard let index = index(of: id ?? activeID) else { return [] }
        return shelves[index].add(urls, now: now)
    }

    /// Moves items from any shelf onto `target`. A file already there leaves its old shelf
    /// without showing up twice.
    public mutating func move(_ ids: Set<UUID>, to target: UUID, now: Date = Date()) {
        guard let destination = index(of: target) else { return }
        var moving: [ShelfItem] = []
        for source in shelves.indices where source != destination {
            moving += shelves[source].items.filter { ids.contains($0.id) }
            shelves[source].remove(ids, now: now)
        }
        shelves[destination].receive(moving, now: now)
    }

    public mutating func remove(_ ids: Set<UUID>, now: Date = Date()) {
        for index in shelves.indices { shelves[index].remove(ids, now: now) }
    }

    public mutating func clear(_ id: UUID, now: Date = Date()) {
        guard let index = index(of: id) else { return }
        shelves[index].removeAll(now: now)
    }

    /// Undoes a removal from one shelf, which comes back too if it is gone by now. Items that
    /// moved to another shelf since stay there.
    public mutating func restore(_ previous: Shelf, now: Date = Date()) {
        let elsewhere = Set(shelves.filter { $0.id != previous.id }.flatMap(\.items).map(\.id))
        let items = previous.items.filter { !elsewhere.contains($0.id) }
        guard !items.isEmpty else { return }
        if index(of: previous.id) == nil {
            var shelf = previous
            shelf.removeAll()
            // Deleting the only shelf left this blank one in its place.
            if shelves.count == 1, shelves[0].isEmpty, shelves[0].name == Shelf.defaultName {
                shelves = []
            }
            let place = shelves.firstIndex { $0.createdAt > shelf.createdAt }
            shelves.insert(shelf, at: place ?? shelves.endIndex)
        }
        guard let index = index(of: previous.id) else { return }
        shelves[index].restore(items, now: now)
        activeID = previous.id
    }

    /// Takes the shelf away and shows its neighbor. Deleting the only shelf leaves a new one.
    public mutating func delete(_ id: UUID, now: Date = Date()) {
        guard let index = index(of: id) else { return }
        shelves.remove(at: index)
        if shelves.isEmpty { shelves = [Shelf(createdAt: now)] }
        if activeID == id { activeID = shelves[min(index, shelves.count - 1)].id }
    }

    /// A blank name keeps the old one.
    public mutating func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = index(of: id) else { return }
        shelves[index].name = trimmed
    }

    /// Unpinning restarts the auto-clear clock, so an old shelf is not emptied on the spot.
    public mutating func setPinned(_ pinned: Bool, _ id: UUID, now: Date = Date()) {
        guard let index = index(of: id), shelves[index].pinned != pinned else { return }
        shelves[index].pinned = pinned
        if !pinned { shelves[index].clockStartedAt = now }
    }

    public mutating func setSort(_ sort: ShelfSort, _ id: UUID) {
        guard let index = index(of: id) else { return }
        shelves[index].sort = sort
    }

    /// After a rename on disk: the file may sit on more than one shelf.
    public mutating func relocate(from old: URL, to new: URL) {
        relocate([ShelfMove(from: old, to: new)])
    }

    public mutating func relocate(_ moves: [ShelfMove]) {
        let targets = Shelf.targets(moves)
        for index in shelves.indices { shelves[index].relocate(targets) }
    }

    /// The shelves auto-clear has something to do for. The only shelf is kept, so once it is
    /// empty it is never due.
    public func expired(
        now: Date, lifetime: TimeInterval?, emptyLifetime: TimeInterval?
    ) -> [Shelf] {
        shelves.filter { shelf in
            guard shelves.count > 1 || !shelf.isEmpty,
                  let due = shelf.clearDate(lifetime: lifetime, emptyLifetime: emptyLifetime)
            else { return false }
            return due <= now
        }
    }

    /// Removes the shelves that are due. If that is all of them, the active one stays, empty.
    public mutating func clearExpired(
        now: Date, lifetime: TimeInterval?, emptyLifetime: TimeInterval?
    ) {
        var due = expired(now: now, lifetime: lifetime, emptyLifetime: emptyLifetime).map(\.id)
        if due.count == shelves.count {
            clear(activeID, now: now)
            due.removeAll { $0 == activeID }
        }
        for id in due { delete(id, now: now) }
    }

    /// For a changed setting: shelves it would clear at once wait out the new time from now.
    public mutating func restartExpired(
        now: Date, lifetime: TimeInterval?, emptyLifetime: TimeInterval?
    ) {
        let due = expired(now: now, lifetime: lifetime, emptyLifetime: emptyLifetime).map(\.id)
        for id in due {
            guard let index = index(of: id) else { continue }
            shelves[index].clockStartedAt = now
        }
    }

    private func index(of id: UUID) -> Int? {
        shelves.firstIndex { $0.id == id }
    }
}

/// Checks a new name typed for a shelf file and works out where the file moves to.
public enum ShelfRename {
    public enum Problem: Error, Equatable, Sendable {
        case empty
        case slash
        case reserved
        case taken(String)

        public var message: String {
            switch self {
            case .empty: "A file name can't be empty."
            case .slash: "A file name can't contain “/”."
            case .reserved: "“.” and “..” can't be used as a file name."
            case .taken(let name): "There is already a file named “\(name)” in that folder."
            }
        }
    }

    /// The URL the file at `url` gets when renamed to `newName`, trimmed of surrounding spaces.
    /// The same name returns `url` itself, so the caller can skip the move. `isTaken` says
    /// whether a different file already has the target's name: on a case-insensitive disk a
    /// change of case finds the file itself there, which does not count.
    public static func destination(
        for url: URL, newName: String, isTaken: (URL) -> Bool
    ) -> Result<URL, Problem> {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .failure(.empty) }
        if name.contains("/") { return .failure(.slash) }
        if name == "." || name == ".." { return .failure(.reserved) }
        if name == url.lastPathComponent { return .success(url) }
        let target = url.deletingLastPathComponent().appendingPathComponent(name)
        if isTaken(target) { return .failure(.taken(name)) }
        return .success(target)
    }
}

/// Saves the shelves between launches, as JSON beside the app's other files.
public struct ShelfStore: Sendable {
    public let fileURL: URL
    /// The single shelf the first version of the Shelf tab saved. Read only until `fileURL`
    /// exists, and left on disk.
    private let singleShelfURL: URL
    /// What was copied without being a file: images and text.
    public let clipboard: ShelfOwnFiles
    /// Zips.
    public let made: ShelfOwnFiles
    /// The list that could be neither read nor set aside, which `save` must not replace.
    private var unreadableList: URL?

    public init(folder: URL = NotchPaths.shelfFolder) {
        fileURL = folder.appendingPathComponent("Shelves.json")
        singleShelfURL = folder.appendingPathComponent("Shelf.json")
        clipboard = ShelfOwnFiles(
            folder: folder.appendingPathComponent("Clipboard"),
            markName: "dev.shiba.notch.clipboard")
        made = ShelfOwnFiles(
            folder: folder.appendingPathComponent("Made"), markName: "dev.shiba.notch.made")
    }

    private static let unreadableMark = " unreadable "

    private var savedURL: URL? {
        [fileURL, singleShelfURL].first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// One empty shelf when nothing was saved. Throws when a saved list can't be read: call
    /// `setAsideUnreadable` before saving, or the list is lost.
    public func load() throws -> ShelfBoard {
        guard let savedURL else { return ShelfBoard() }
        let data = try Data(contentsOf: savedURL)
        guard savedURL == singleShelfURL else {
            return try JSONDecoder().decode(ShelfBoard.self, from: data)
        }
        // Pinned, so files gathered before auto-clear existed are not cleared by it.
        let saved = try JSONDecoder().decode(SingleShelf.self, from: data)
        return ShelfBoard(shelves: [Shelf(pinned: true, items: saved.items, sort: saved.sort)])
    }

    /// Renames the list `load` could not read, so it can still be repaired by hand. When that
    /// fails, `save` throws from then on.
    @discardableResult
    public mutating func setAsideUnreadable() throws -> URL? {
        guard let savedURL else { return nil }
        let name = savedURL.deletingPathExtension().lastPathComponent
        let target = savedURL.deletingLastPathComponent()
            .appendingPathComponent(
                "\(name)\(Self.unreadableMark)\(UUID().uuidString.prefix(8)).json")
        do {
            try FileManager.default.moveItem(at: savedURL, to: target)
        } catch {
            unreadableList = savedURL
            throw error
        }
        return target
    }

    public func save(_ board: ShelfBoard) throws {
        if let unreadableList { throw UnreadableListInPlace(list: unreadableList) }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(board).write(to: fileURL, options: .atomic)
    }

    /// The app's own files that `old` listed and `new` no longer does.
    public func dropped(from old: ShelfBoard, to new: ShelfBoard) -> [URL] {
        clipboard.dropped(from: old, to: new) + made.dropped(from: old, to: new)
    }

    /// Deletes the app's own files that no shelf lists and that left the shelves before `cutoff`:
    /// a reply held them when the app quit. Does nothing while an unreadable list is set aside,
    /// as that list may still name them.
    public func removeLeftovers(listed items: [ShelfItem], olderThan cutoff: Date) throws {
        let folder = fileURL.deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        let saved = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        guard !saved.contains(where: { $0.contains(Self.unreadableMark) }) else { return }
        for files in [clipboard, made] {
            try files.removeLeftovers(listed: items, olderThan: cutoff)
        }
    }

    /// Starts the clock `removeLeftovers` goes by, for a file kept after it left the shelves.
    public func noteKept(_ url: URL) throws {
        try clipboard.noteKept(url)
        try made.noteKept(url)
    }

    /// Deletes one of the app's own files and leaves anything else alone.
    public func delete(_ url: URL) throws {
        try clipboard.delete(url)
        try made.delete(url)
    }

    public struct UnreadableListInPlace: LocalizedError {
        let list: URL

        public var errorDescription: String? {
            "“\(list.lastPathComponent)” can't be read and would be overwritten."
        }
    }

    private struct SingleShelf: Decodable {
        let items: [ShelfItem]
        let sort: ShelfSort
    }
}
