import Darwin
import Foundation

/// The file types `shiba proof` and `shiba send` accept, told apart by their first bytes.
public enum AgentFileKind: String, Sendable, Equatable, Codable {
    case png
    case jpeg
    case heic
    case pdf

    public var isImage: Bool { self != .pdf }

    /// The extension a stored copy gets, whatever the sent file was called.
    var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        case .pdf: "pdf"
        }
    }

    /// PNG and JPEG signatures, `%PDF-`, and an ISO-BMFF `ftyp` box with a HEIF brand.
    static func sniff(_ head: Data) -> AgentFileKind? {
        let bytes = [UInt8](head.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return .png }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return .jpeg }
        if bytes.starts(with: Array("%PDF-".utf8)) { return .pdf }
        guard bytes.count == 12, bytes[4..<8].elementsEqual("ftyp".utf8) else { return nil }
        let brand = String(decoding: bytes[8..<12], as: UTF8.self)
        return heifBrands.contains(brand) ? .heic : nil
    }

    private static let heifBrands: Set = ["heic", "heix", "heim", "heis", "hevc", "hevx", "mif1"]
}

/// One file the app copied out of an agent's request.
public struct StoredAgentFile: Sendable, Equatable, Identifiable {
    public var id: URL { file }
    public let file: URL
    /// The name the agent's file had, for the card; the copy is named by its index.
    public let originalName: String
    public let kind: AgentFileKind
    public let byteCount: Int
}

public enum AgentFileError: Error, Equatable, Sendable, CustomStringConvertible {
    case notAbsolute(String)
    case missing(String)
    case notRegularFile(String)
    case tooLarge(String, bytes: Int)
    case unsupportedType(String)
    case unreadable(String, reason: String)
    case storeFailed(String)

    /// The HTTP status the hook server answers with.
    public var status: Int {
        switch self {
        case .notAbsolute, .notRegularFile: 400
        case .missing: 404
        case .tooLarge: 413
        case .unsupportedType: 415
        case .unreadable, .storeFailed: 500
        }
    }

    public var description: String {
        switch self {
        case let .notAbsolute(path):
            "\(path) is not an absolute path"
        case let .missing(path):
            "\(path) does not exist"
        case let .notRegularFile(path):
            "\(path) is not a regular file (symlinks, folders and devices are refused)"
        case let .tooLarge(path, bytes):
            "\(path) is \(bytes) bytes; the limit is \(AgentFileStore.maxFileBytes) bytes"
        case let .unsupportedType(path):
            "\(path) is not a PNG, JPEG, HEIC or PDF file"
        case let .unreadable(path, reason):
            "could not read \(path): \(reason)"
        case let .storeFailed(reason):
            "could not save the file: \(reason)"
        }
    }
}

/// Where the app keeps copies of files agents send, one random folder per request.
///
/// The root and every folder in it are 0700 and every copy 0600. The sent file is copied,
/// never referenced, so the agent can delete or overwrite its own file right after sending.
/// Its type comes from its first bytes, not its name.
public struct AgentFileStore: Sendable {
    public static let maxFileBytes = 25 * 1024 * 1024
    public static let maxFiles = 10

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/ShibaNotch/agent-files")
    }

    /// Copies every path into one new folder. Nothing is kept when any path fails.
    public func ingest(_ paths: [String]) throws(AgentFileError) -> [StoredAgentFile] {
        let folder = try makeFolder()
        var stored: [StoredAgentFile] = []
        do {
            for (index, path) in paths.enumerated() {
                stored.append(try copy(path, into: folder, index: index))
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return stored
    }

    /// Deletes one request's folder. Anything but a direct child of the root is left alone.
    public func remove(folderOf file: URL) {
        let folder = file.deletingLastPathComponent().standardizedFileURL
        guard folder.deletingLastPathComponent().path == root.standardizedFileURL.path else {
            return
        }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Deletes every stored file, for a launch with "Keep agent screenshots" off.
    public func removeAll() {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeFolder() throws(AgentFileError) -> URL {
        let manager = FileManager.default
        let folder = root.appendingPathComponent(UUID().uuidString)
        do {
            try manager.createDirectory(
                at: root, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            // createDirectory applies the mode only to directories it creates.
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
            try manager.createDirectory(
                at: folder, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
        } catch {
            throw .storeFailed(error.localizedDescription)
        }
        return folder
    }

    private func copy(_ path: String, into folder: URL, index: Int)
        throws(AgentFileError) -> StoredAgentFile
    {
        let data = try Self.read(path)
        guard let kind = AgentFileKind.sniff(data) else { throw .unsupportedType(path) }
        let file = folder.appendingPathComponent("\(index + 1).\(kind.fileExtension)")
        guard FileManager.default.createFile(
            atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
        else { throw .storeFailed("writing \(file.lastPathComponent) failed") }
        return StoredAgentFile(
            file: file, originalName: URL(fileURLWithPath: path).lastPathComponent, kind: kind,
            byteCount: data.count)
    }

    /// O_NOFOLLOW refuses a symlink, O_NONBLOCK keeps a FIFO from hanging the open, and the
    /// fstat on the open descriptor checks the file that is read, not whatever the path names
    /// a moment later. Reading one byte past the limit catches a file that grew after fstat.
    static func read(_ path: String) throws(AgentFileError) -> Data {
        guard path.hasPrefix("/") else { throw .notAbsolute(path) }
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            switch errno {
            case ENOENT: throw .missing(path)
            case ELOOP: throw .notRegularFile(path)
            default: throw .unreadable(path, reason: String(cString: strerror(errno)))
            }
        }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            throw .unreadable(path, reason: String(cString: strerror(errno)))
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw .notRegularFile(path) }
        guard info.st_size <= maxFileBytes else { throw .tooLarge(path, bytes: Int(info.st_size)) }
        let data = try readAll(descriptor, path: path)
        guard data.count <= maxFileBytes else { throw .tooLarge(path, bytes: data.count) }
        return data
    }

    private static func readAll(_ descriptor: Int32, path: String) throws(AgentFileError) -> Data {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 1 << 16)
        while data.count <= maxFileBytes {
            let count = Darwin.read(descriptor, &chunk, chunk.count)
            if count == 0 { break }
            guard count > 0 else {
                throw .unreadable(path, reason: String(cString: strerror(errno)))
            }
            data.append(contentsOf: chunk[0..<count])
        }
        return data
    }
}
