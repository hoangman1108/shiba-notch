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
        try data.write(to: target, options: .withoutOverwriting)
        return target
    }

    /// True only for something directly inside the folder, not for a path that merely starts
    /// like it or climbs out of it.
    public func owns(_ url: URL) -> Bool {
        let parent = url.standardizedFileURL.deletingLastPathComponent()
        return parent.resolvingSymlinksInPath().path
            == folder.standardizedFileURL.resolvingSymlinksInPath().path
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

    /// Deletes a saved file. Anything outside the folder, and any folder, is left alone.
    public func delete(_ url: URL) throws {
        var isFolder: ObjCBool = false
        guard owns(url),
              FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder),
              !isFolder.boolValue else { return }
        try FileManager.default.removeItem(at: url)
    }
}
