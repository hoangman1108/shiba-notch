import Foundation
import Testing

@testable import NotchCore

private let hasDitto = FileManager.default.isExecutableFile(atPath: "/usr/bin/ditto")

/// Leaves half a zip behind and fails, as `ditto` does on a file it can't read.
private struct FailingRunner: CommandRunner {
    let error: any Error

    func run(_ executable: String, _ arguments: [String]) async throws -> Data {
        try Data("half".utf8).write(to: URL(fileURLWithPath: arguments[arguments.count - 1]))
        throw error
    }
}

struct ShelfZipTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("shelf-zip-\(UUID().uuidString.prefix(8))")
    private var made: ShelfOwnFiles { ShelfStore(folder: root).made }

    private func file(_ path: String, _ text: String = "x") throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    /// The zip's files and their text, by path inside it.
    private func unzipped(_ zip: URL) async throws -> [String: String] {
        let out = root.appendingPathComponent("unzipped-\(UUID().uuidString)")
        _ = try await ProcessRunner().run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
        var found: [String: String] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: out.path) {
            let url = out.appendingPathComponent(path)
            found[path] = try? String(contentsOf: url, encoding: .utf8)
        }
        return found
    }

    @Test func namesTheZipAfterOneFileOrTheCount() {
        let file = URL(fileURLWithPath: "/Users/me/a.png")
        #expect(ShelfZip.name(for: [file]) == "a.png.zip")
        #expect(ShelfZip.name(for: [file, file, file]) == "Archive (3 files).zip")
    }

    @Test(.enabled(if: hasDitto))
    func aFileIsZippedWithoutTheFolderItIsIn() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try file("Desktop/-a $(x).txt", "one")
        let zip = try await ShelfZip.make([source], in: made)
        #expect(zip.deletingLastPathComponent().path == made.folder.path)
        #expect(made.owns(zip))
        #expect(try await unzipped(zip) == ["-a $(x).txt": "one"])
    }

    @Test(.enabled(if: hasDitto))
    func aFolderStaysOneFolder() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let inner = try file("photos/a.txt", "one")
        let zip = try await ShelfZip.make([inner.deletingLastPathComponent()], in: made)
        #expect(zip.lastPathComponent == "photos.zip")
        #expect(try await unzipped(zip) == ["photos/a.txt": "one"])
    }

    @Test(.enabled(if: hasDitto))
    func filesOfOneNameAllGetIn() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let files = [try file("one/a.txt", "1"), try file("two/a.txt", "2")]
        let zip = try await ShelfZip.make(files, in: made)
        #expect(try await unzipped(zip) == [
            "Archive (2 files)/a.txt": "1", "Archive (2 files)/a 2.txt": "2",
        ])
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(try await ShelfZip.make(files, in: made).lastPathComponent
            == "Archive (2 files) 2.zip")
    }

    @Test(arguments: [
        ("ditto: /Users/me/in: out/./b.txt: Permission denied\nditto: more",
         ShelfFileFailure(name: "b.txt", reason: "Permission denied")),
        ("ditto: Cannot get the real path for source",
         ShelfFileFailure(name: "a.txt", reason: "Cannot get the real path for source")),
    ])
    func aFailureNamesTheFileAndLeavesNoZip(
        stderr: String, failure: ShelfFileFailure
    ) async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try file("a.txt")
        let runner = FailingRunner(error: ProcessRunnerError.nonZeroExit(
            command: "ditto", code: 1, stderr: stderr))
        await #expect(throws: failure) {
            try await ShelfZip.make([source], in: made, runner: runner)
        }
        #expect(!FileManager.default.fileExists(atPath: made.folder.path))
    }

    @Test func aMissingFileAmongSeveralIsNamed() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let files = [try file("a.txt"), root.appendingPathComponent("gone.txt")]
        let failure = await #expect(throws: ShelfFileFailure.self) {
            try await ShelfZip.make(files, in: made)
        }
        #expect(failure?.name == "gone.txt")
    }

    @Test func cancellingIsNotReportedAsAFailure() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try file("a.txt")
        await #expect(throws: CancellationError.self) {
            try await ShelfZip.make(
                [source], in: made, runner: FailingRunner(error: CancellationError()))
        }
        #expect(!FileManager.default.fileExists(atPath: made.folder.path))
    }
}
