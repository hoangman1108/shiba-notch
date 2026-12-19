import Foundation

/// A folder of files the app wrote for the shelf. They exist only for the shelf, so they are
/// deleted once no shelf lists them; files anywhere else never are.
public struct ShelfOwnFiles: Sendable {
    public let folder: URL

    /// The attribute on every file the app put here, holding the file's inode number: a file
    /// someone else put in the folder, a copy of one of these included, has no mark or another
    /// number. Files already on disk carry it, so a new name would orphan them.
    private let markName: String

    public init(folder: URL, markName: String) {
        self.folder = folder
        self.markName = markName
    }

    /// Writes `data` under `name`, or under "name 2" and so on when that is taken.
    public func save(_ data: Data, name: String) throws -> URL {
        let target = try freeURL(for: name)
        try data.write(to: target, options: .withoutOverwriting)
        try mark(target)
        return target
    }

    /// Moves a finished file in, under its own name or the next free one.
    public func adopt(_ file: URL) throws -> URL {
        let target = try freeURL(for: file.lastPathComponent)
        try FileManager.default.moveItem(at: file, to: target)
        do {
            try mark(target)
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
        return target
    }

    /// True only for a file the app put here that is still directly inside the folder.
    public func owns(_ url: URL) -> Bool {
        let parent = url.standardizedFileURL.deletingLastPathComponent()
        guard parent.resolvingSymlinksInPath().path
                == folder.standardizedFileURL.resolvingSymlinksInPath().path,
              let inode = Self.inode(of: url) else { return false }
        return mark(on: url) == inode
    }

    /// Files from here that `old` listed and `new` no longer does. An item that stays, on any
    /// shelf and under any name, keeps its file.
    public func dropped(from old: ShelfBoard, to new: ShelfBoard) -> [URL] {
        let keptIDs = Set(new.items.map(\.id))
        let gone = old.items.filter { !keptIDs.contains($0.id) && owns($0.url) }
        return Self.files(gone.map(\.url), notIn: new.items)
    }

    public static func files(_ files: [URL], notIn items: [ShelfItem]) -> [URL] {
        let listed = Set(items.map(\.url.standardizedFileURL.path))
        return files.filter { !listed.contains($0.standardizedFileURL.path) }
    }

    /// Deletes one of the app's files and leaves anything else alone.
    public func delete(_ url: URL) throws {
        guard owns(url) else { return }
        try FileManager.default.removeItem(at: url)
    }

    func removeLeftovers(listed items: [ShelfItem], olderThan cutoff: Date) throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        let listed = Set(items.map { Shelf.key($0.url) })
        let files = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)
        for file in files where !listed.contains(Shelf.key(file)) {
            let values = try file.resourceValues(forKeys: [.attributeModificationDateKey])
            guard let changed = values.attributeModificationDate, changed < cutoff else { continue }
            try delete(file)
        }
    }

    /// Writing the mark again updates the file's attribute date and leaves its own dates alone.
    func noteKept(_ url: URL) throws {
        if owns(url) { try mark(url) }
    }

    private func freeURL(for name: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(ShelfFileName.free(name) {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        })
    }

    private func mark(_ url: URL) throws {
        let value = Self.inode(of: url).map { Array(String($0).utf8) } ?? []
        guard setxattr(url.path, markName, value, value.count, 0, XATTR_NOFOLLOW) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private func mark(on url: URL) -> UInt64? {
        var value = [UInt8](repeating: 0, count: 32)
        let length = getxattr(url.path, markName, &value, value.count, 0, XATTR_NOFOLLOW)
        guard length > 0 else { return nil }
        return UInt64(String(decoding: value.prefix(length), as: UTF8.self))
    }

    private static func inode(of url: URL) -> UInt64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
    }
}
