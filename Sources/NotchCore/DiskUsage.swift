import Foundation

public struct DiskUsage: Sendable, Equatable {
    public let kilobytes: Int64
    /// `<path>/node_modules`, when that child exists.
    public let nodeModulesKilobytes: Int64?

    public init(kilobytes: Int64, nodeModulesKilobytes: Int64? = nil) {
        self.kilobytes = kilobytes
        self.nodeModulesKilobytes = nodeModulesKilobytes
    }

    public var bytes: Int64 { kilobytes * 1024 }
}

public enum DiskUsageProbe {
    /// One `du -k -d 1` pass yields both the total and the node_modules child, so a 7 G
    /// worktree is walked once. du runs directly, not under a shell, so cancelling the scan
    /// kills the walk itself.
    public static func measure(_ path: String, runner: any CommandRunner) async -> DiskUsage? {
        let data: Data
        do {
            data = try await runner.run("/usr/bin/du", ["-k", "-d", "1", "--", path])
        } catch let ProcessRunnerError.nonZeroExit(_, 1, _, stdout) {
            // du exits 1 after any unreadable file yet still prints the total it could read.
            data = stdout
        } catch {
            return nil
        }
        return parse(String(decoding: data, as: UTF8.self), path: path)
    }

    static func parse(_ output: String, path: String) -> DiskUsage? {
        let target = path.hasSuffix("/") && path.count > 1 ? String(path.dropLast()) : path
        var total: Int64?
        var nodeModules: Int64?
        for line in output.split(whereSeparator: \.isNewline) {
            guard let tab = line.firstIndex(of: "\t"), let size = Int64(line[..<tab]) else {
                continue
            }
            let entry = String(line[line.index(after: tab)...])
            if entry == target { total = size }
            if entry == target + "/node_modules" { nodeModules = size }
        }
        return total.map { DiskUsage(kilobytes: $0, nodeModulesKilobytes: nodeModules) }
    }
}
