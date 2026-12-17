import Foundation

/// Whether Claude Code's own trust prompt was accepted for a folder. `claude -p` skips that
/// prompt, and a Code chat loads the project's settings, so an untrusted clone's hooks would
/// run shell commands on the first message with no approval.
public enum ClaudeTrust {
    public static let defaultFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude.json")

    /// True when the folder or a folder above it is marked `hasTrustDialogAccepted`, as the
    /// interactive CLI treats it. Reads the file, so call it off the main actor.
    public static func isTrusted(_ folder: URL, file: URL = defaultFile) -> Bool {
        guard let data = try? Data(contentsOf: file),
            let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let projects = root["projects"] as? [String: Any]
        else { return false }
        var candidate = folder.standardizedFileURL
        while true {
            let entry = projects[candidate.path] as? [String: Any]
            if entry?["hasTrustDialogAccepted"] as? Bool == true { return true }
            guard candidate.path != "/" else { return false }
            candidate.deleteLastPathComponent()
        }
    }
}
