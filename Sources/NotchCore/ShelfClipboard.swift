import Foundation

/// Files written for what was copied without being a file: images and text. They exist only for
/// the shelf, so they are deleted once no shelf lists them; files anywhere else never are.
public struct ShelfClipboard: Sendable {
    public enum Content: Equatable, Sendable {
        case files([URL])
        case text(String)
        /// PNG data.
        case image(Data)
        /// Marked as secret by the app it was copied from, usually a password manager.
        case concealed
        case nothing
    }

    /// What a password manager puts on the pasteboard beside a password (nspasteboard.org).
    public static let concealedType = "org.nspasteboard.ConcealedType"

    /// On every file `save` writes, with the file's inode number: a file someone else put in the
    /// folder, a copy of a saved one included, has no mark or another number.
    private static let markName = "dev.shiba.notch.clipboard"

    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// Files win over the names Finder copies with them, and text over the picture that
    /// spreadsheets and slides copy with it, as when pasting into a chat.
    public static func content(
        types: Set<String>, files: [URL], text: String?, image: () -> Data?
    ) -> Content {
        if types.contains(concealedType) { return .concealed }
        if !files.isEmpty { return .files(files) }
        if let text, !text.isEmpty { return .text(text) }
        return image().map(Content.image) ?? .nothing
    }

    /// Writes `data` under `name`, or under "name 2" and so on when that is taken.
    public func save(_ data: Data, name: String, fileExtension: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var number = 1
        var target: URL {
            let title = number == 1 ? name : "\(name) \(number)"
            return folder.appendingPathComponent("\(title).\(fileExtension)")
        }
        while FileManager.default.fileExists(atPath: target.path) { number += 1 }
        let saved = target
        try data.write(to: saved, options: .withoutOverwriting)
        try mark(saved)
        return saved
    }

    /// True only for a file `save` wrote that is still directly inside the folder.
    public func owns(_ url: URL) -> Bool {
        let parent = url.standardizedFileURL.deletingLastPathComponent()
        guard parent.resolvingSymlinksInPath().path
                == folder.standardizedFileURL.resolvingSymlinksInPath().path,
              let inode = Self.inode(of: url) else { return false }
        return Self.mark(on: url) == inode
    }

    private func mark(_ url: URL) throws {
        let value = Self.inode(of: url).map { Array(String($0).utf8) } ?? []
        guard setxattr(url.path, Self.markName, value, value.count, 0, XATTR_NOFOLLOW) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func mark(on url: URL) -> UInt64? {
        var value = [UInt8](repeating: 0, count: 32)
        let length = getxattr(url.path, markName, &value, value.count, 0, XATTR_NOFOLLOW)
        guard length > 0 else { return nil }
        return UInt64(String(decoding: value.prefix(length), as: UTF8.self))
    }

    private static func inode(of url: URL) -> UInt64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
    }

    /// Saved files that `old` listed and `new` no longer does. An item that stays, on any shelf
    /// and under any name, keeps its file.
    public func dropped(from old: ShelfBoard, to new: ShelfBoard) -> [URL] {
        let keptIDs = Set(new.items.map(\.id))
        let gone = old.items.filter { !keptIDs.contains($0.id) && owns($0.url) }
        return Self.files(gone.map(\.url), notIn: new.items)
    }

    public static func files(_ files: [URL], notIn items: [ShelfItem]) -> [URL] {
        let listed = Set(items.map(\.url.standardizedFileURL.path))
        return files.filter { !listed.contains($0.standardizedFileURL.path) }
    }

    /// Deletes a saved file and leaves anything else alone.
    public func delete(_ url: URL) throws {
        guard owns(url) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
