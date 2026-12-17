import Foundation

/// The file operations the Cleaner needs, so tests can run every action against a fake.
public protocol FileSystem: Sendable {
    func exists(_ path: String) -> Bool
    func isExecutable(_ path: String) -> Bool
    /// Full paths of the directory's direct children, hidden ones included.
    func contents(of directory: String) throws -> [String]
    func resolvingSymlinks(_ path: String) -> String
    /// Moves the item to the user's Trash; never deletes in place.
    func trash(_ path: String) throws
}

public struct LocalFileSystem: FileSystem {
    public init() {}

    public func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    public func isExecutable(_ path: String) -> Bool {
        FileManager.default.isExecutableFile(atPath: path)
    }

    public func contents(of directory: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory)
            .map { (directory as NSString).appendingPathComponent($0) }
    }

    public func resolvingSymlinks(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    public func trash(_ path: String) throws {
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
    }
}
