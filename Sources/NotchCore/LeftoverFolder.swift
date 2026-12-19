import Foundation

/// Clears a temporary folder an earlier run left behind without making the caller wait.
enum LeftoverFolder {
    /// Renames the folder at once, so this run can write to its path, and deletes it in the
    /// background: thousands of small files take seconds, longer than a hook waits for the app.
    static func discard(_ folder: URL) {
        let parent = folder.deletingLastPathComponent()
        let prefix = folder.lastPathComponent + "-old-"
        let renamed = parent.appendingPathComponent(prefix + UUID().uuidString)
        try? FileManager.default.moveItem(at: folder, to: renamed)
        Task.detached(priority: .utility) { deleteAll(in: parent, prefix: prefix) }
    }

    /// Every renamed folder, since a quit may have cut an earlier deletion short.
    static func deleteAll(in parent: URL, prefix: String) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? []
        for name in names where name.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: parent.appendingPathComponent(name))
        }
    }
}
