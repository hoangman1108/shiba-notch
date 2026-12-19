import Foundation

/// Zips files into the folder of files the shelf makes, never next to the originals.
public enum ShelfZip {
    private static let ditto = "/usr/bin/ditto"
    /// Long enough for tens of gigabytes; the runner's own default suits a network call.
    public static let timeout: Duration = .seconds(60 * 60)

    public static func name(for files: [URL]) -> String {
        files.count == 1 ? "\(files[0].lastPathComponent).zip" : "\(archiveName(files.count)).zip"
    }

    private static func archiveName(_ count: Int) -> String { "Archive (\(count) files)" }

    /// The zip is built in a scratch folder and moved to `made` once it is whole.
    @concurrent
    public static func make(
        _ files: [URL], in made: ShelfOwnFiles,
        runner: some CommandRunner = ProcessRunner(timeout: timeout)
    ) async throws -> URL {
        let fileManager = FileManager.default
        let scratch = fileManager.temporaryDirectory
            .appendingPathComponent("ShibaNotch-zip-\(UUID().uuidString)")
        let zip = scratch.appendingPathComponent(name(for: files))
        do {
            try fileManager.createDirectory(at: scratch, withIntermediateDirectories: true)
            defer { try? fileManager.removeItem(at: scratch) }
            let source = files.count == 1 ? files[0] : try gather(files, in: scratch)
            _ = try await runner.run(ditto, arguments(zipping: source, to: zip))
            try Task.checkCancellation()
            return try made.adopt(zip)
        } catch let error as CancellationError {
            throw error
        } catch let failure as ShelfFileFailure {
            throw failure
        } catch {
            throw failure(
                error, zipping: files.count == 1 ? files[0].lastPathComponent : zip.lastPathComponent)
        }
    }

    /// `--keepParent` keeps a folder as one folder in the zip. For a file it would add the
    /// folder the file is in.
    private static func arguments(zipping source: URL, to zip: URL) -> [String] {
        var isFolder: ObjCBool = false
        _ = FileManager.default.fileExists(atPath: source.path, isDirectory: &isFolder)
        return ["-c", "-k", "--sequesterRsrc"] + (isFolder.boolValue ? ["--keepParent"] : [])
            + [source.path, zip.path]
    }

    /// `ditto` zips one source only, so several files are copied into one folder first. On the
    /// same APFS disk the copies take no space.
    private static func gather(_ files: [URL], in scratch: URL) throws -> URL {
        let folder = scratch.appendingPathComponent(archiveName(files.count))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let plan = ShelfTransfer(kind: .copy, files: files, folder: folder)
            .plan(.keepBoth) { _ in false }
        for move in plan.moves {
            try Task.checkCancellation()
            do {
                try FileManager.default.copyItem(at: move.from, to: move.to)
            } catch {
                throw ShelfFileFailure(move.from, error)
            }
        }
        return folder
    }

    /// `ditto` says "ditto: /path/to/file: Permission denied", so the file it stopped at is named
    /// rather than the folder it was in.
    private static func failure(_ error: any Error, zipping name: String) -> ShelfFileFailure {
        guard case let ProcessRunnerError.nonZeroExit(_, _, stderr, _) = error,
              let line = stderr.split(separator: "\n").first
        else { return ShelfFileFailure(name: name, reason: error.localizedDescription) }
        let said = line.hasPrefix("ditto: ") ? line.dropFirst("ditto: ".count) : line
        guard said.hasPrefix("/"), let colon = said.range(of: ": ", options: .backwards) else {
            return ShelfFileFailure(name: name, reason: String(said))
        }
        let file = URL(fileURLWithPath: String(said[..<colon.lowerBound]))
        return ShelfFileFailure(
            name: file.lastPathComponent, reason: String(said[colon.upperBound...]))
    }
}
