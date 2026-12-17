import Darwin
import Foundation
import Testing

@testable import NotchCore

/// First bytes of each accepted type, enough for the sniffer.
enum AgentFixtures {
    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data("rest".utf8)
    static let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0]) + Data("rest".utf8)
    static let heic = Data([0, 0, 0, 24]) + Data("ftypheic".utf8) + Data("rest".utf8)
    static let pdf = Data("%PDF-1.7\n".utf8)
    static let gif = Data("GIF89a......".utf8)

    /// A short scratch folder, removed by the caller.
    static func scratch(_ prefix: String) throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("\(prefix)-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func mode(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }
}

@Suite struct AgentFileKindTests {
    @Test func sniffsByContentNotName() {
        #expect(AgentFileKind.sniff(AgentFixtures.png) == .png)
        #expect(AgentFileKind.sniff(AgentFixtures.jpeg) == .jpeg)
        #expect(AgentFileKind.sniff(AgentFixtures.heic) == .heic)
        #expect(AgentFileKind.sniff(AgentFixtures.pdf) == .pdf)
        #expect(AgentFileKind.sniff(AgentFixtures.gif) == nil)
        #expect(AgentFileKind.sniff(Data()) == nil)
        let mp4 = Data([0, 0, 0, 24]) + Data("ftypisom".utf8)
        #expect(AgentFileKind.sniff(mp4) == nil)
    }
}

@Suite final class AgentFileStoreTests {
    let scratch: URL
    let store: AgentFileStore

    init() throws {
        scratch = try AgentFixtures.scratch("store")
        store = AgentFileStore(root: scratch.appendingPathComponent("agent-files"))
    }

    deinit {
        try? FileManager.default.removeItem(at: scratch)
    }

    func write(_ data: Data, _ name: String) throws -> String {
        let url = scratch.appendingPathComponent(name)
        try data.write(to: url)
        return url.path
    }

    @Test func copiesIntoPrivateFoldersNamedByType() throws {
        let png = try write(AgentFixtures.png, "shot.PNG")
        let pdf = try write(AgentFixtures.pdf, "report.bin")
        let stored = try store.ingest([png, pdf])
        #expect(stored.map(\.kind) == [.png, .pdf])
        #expect(stored.map(\.file.lastPathComponent) == ["1.png", "2.pdf"])
        #expect(stored.map(\.originalName) == ["shot.PNG", "report.bin"])
        #expect(try Data(contentsOf: stored[0].file) == AgentFixtures.png)
        #expect(try AgentFixtures.mode(store.root) == 0o700)
        #expect(try AgentFixtures.mode(stored[0].file.deletingLastPathComponent()) == 0o700)
        #expect(try AgentFixtures.mode(stored[0].file) == 0o600)
        try FileManager.default.removeItem(atPath: png)
        #expect(FileManager.default.fileExists(atPath: stored[0].file.path))
    }

    @Test func widensNothingOnAnExistingRoot() throws {
        try FileManager.default.createDirectory(
            at: store.root, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o755])
        _ = try store.ingest([try write(AgentFixtures.png, "a.png")])
        #expect(try AgentFixtures.mode(store.root) == 0o700)
    }

    @Test func oneBadFileKeepsNothing() throws {
        let good = try write(AgentFixtures.png, "a.png")
        let bad = try write(AgentFixtures.gif, "b.png")
        #expect(throws: AgentFileError.unsupportedType(bad)) { try store.ingest([good, bad]) }
        let left = try FileManager.default.contentsOfDirectory(atPath: store.root.path)
        #expect(left.isEmpty)
    }

    @Test func refusesWhatIsNotAPlainFile() throws {
        let target = try write(AgentFixtures.png, "real.png")
        let link = scratch.appendingPathComponent("link.png").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: target)
        let fifo = scratch.appendingPathComponent("pipe.png").path
        #expect(mkfifo(fifo, 0o600) == 0)
        #expect(throws: AgentFileError.notRegularFile(link)) { try AgentFileStore.read(link) }
        #expect(throws: AgentFileError.notRegularFile(fifo)) { try AgentFileStore.read(fifo) }
        #expect(throws: AgentFileError.notRegularFile(scratch.path)) {
            try AgentFileStore.read(scratch.path)
        }
        #expect(throws: AgentFileError.notAbsolute("rel.png")) {
            try AgentFileStore.read("rel.png")
        }
        let missing = scratch.appendingPathComponent("none.png").path
        #expect(throws: AgentFileError.missing(missing)) { try AgentFileStore.read(missing) }
    }

    @Test func refusesAFileOverTheLimit() throws {
        let path = try write(AgentFixtures.png, "big.png")
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        try handle.truncate(atOffset: UInt64(AgentFileStore.maxFileBytes + 1))
        try handle.close()
        #expect(throws: AgentFileError.tooLarge(path, bytes: AgentFileStore.maxFileBytes + 1)) {
            try AgentFileStore.read(path)
        }
        #expect(AgentFileError.tooLarge(path, bytes: 1).status == 413)
        #expect(AgentFileError.unsupportedType(path).status == 415)
    }

    @Test func removesOnlyItsOwnFolders() throws {
        let stored = try store.ingest([try write(AgentFixtures.png, "a.png")])
        let outside = try write(AgentFixtures.png, "keep.png")
        store.remove(folderOf: URL(fileURLWithPath: outside))
        #expect(FileManager.default.fileExists(atPath: outside))
        store.remove(folderOf: stored[0].file)
        let folder = stored[0].file.deletingLastPathComponent()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        store.removeAll()
        #expect(!FileManager.default.fileExists(atPath: store.root.path))
    }
}
