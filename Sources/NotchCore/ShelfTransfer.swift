import Foundation

public struct ShelfMove: Equatable, Sendable {
    public let from: URL
    public let to: URL

    public init(from: URL, to: URL) {
        self.from = from
        self.to = to
    }
}

extension [ShelfMove] {
    /// The moves that put every file back, last one first.
    public var undone: [ShelfMove] {
        reversed().map { ShelfMove(from: $0.to, to: $0.from) }
    }
}

/// Files to move or copy into one folder. Nothing there is ever overwritten.
public struct ShelfTransfer: Equatable, Sendable {
    public enum Kind: Sendable {
        case move
        case copy
    }

    /// What happens to a file whose name is taken in the folder.
    public enum Taken: Sendable {
        case keepBoth
        case skip
    }

    public struct Plan: Equatable, Sendable {
        public var moves: [ShelfMove] = []
        /// Left where they are because their name is taken.
        public var skipped: [URL] = []
        /// Files to move that are in the folder already.
        public var alreadyThere: [URL] = []
        /// Folders that would end up inside themselves.
        public var insideItself: [URL] = []
    }

    public struct Outcome: Equatable, Sendable {
        public var done: [ShelfMove] = []
        public var failures: [ShelfFileFailure] = []
        public var wasCancelled = false

        public init() {}
    }

    public let kind: Kind
    public let files: [URL]
    public let folder: URL

    public init(kind: Kind, files: [URL], folder: URL) {
        self.kind = kind
        self.files = files
        self.folder = folder
    }

    /// Where each file goes. Two files of the same name count as taken too: the first one gets
    /// the name. `isTaken` says whether something is at a URL already.
    public func plan(_ taken: Taken, isTaken: (URL) -> Bool) -> Plan {
        var plan = Plan()
        // Lowercased, as most Mac disks keep only one of "A.png" and "a.png".
        var claimed: Set<String> = []
        let folderPath = Shelf.key(folder)
        for file in files {
            let path = Shelf.key(file)
            if folderPath == path || folderPath.hasPrefix(path + "/") {
                plan.insideItself.append(file)
                continue
            }
            if kind == .move, Shelf.key(file.deletingLastPathComponent()) == folderPath {
                plan.alreadyThere.append(file)
                continue
            }
            func isUsed(_ name: String) -> Bool {
                claimed.contains(name.lowercased())
                    || isTaken(folder.appendingPathComponent(name))
            }
            var name = file.lastPathComponent
            if isUsed(name) {
                guard taken == .keepBoth else {
                    plan.skipped.append(file)
                    continue
                }
                name = ShelfFileName.free(name, isTaken: isUsed)
            }
            claimed.insert(name.lowercased())
            plan.moves.append(ShelfMove(from: file, to: folder.appendingPathComponent(name)))
        }
        return plan
    }

    /// Carries out the moves one by one. A failure does not stop the rest; cancelling the task
    /// does, after the file it is on.
    @concurrent
    public static func perform(_ moves: [ShelfMove], kind: Kind) async -> Outcome {
        var outcome = Outcome()
        for move in moves {
            if Task.isCancelled {
                outcome.wasCancelled = true
                break
            }
            do {
                switch kind {
                case .move: try FileManager.default.moveItem(at: move.from, to: move.to)
                case .copy: try copy(move)
                }
                outcome.done.append(move)
            } catch {
                outcome.failures.append(ShelfFileFailure(move.from, error))
            }
        }
        return outcome
    }

    /// Copies under a hidden name first, so a copy that stops halfway never looks finished.
    private static func copy(_ move: ShelfMove) throws {
        let fileManager = FileManager.default
        let partial = move.to.deletingLastPathComponent()
            .appendingPathComponent(".shiba-copy-\(UUID().uuidString)")
        do {
            try fileManager.copyItem(at: move.from, to: partial)
            try fileManager.moveItem(at: partial, to: move.to)
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
    }
}
