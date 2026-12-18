import Foundation

/// Finds chats Claude Desktop has taken over, from the transcripts the CLI and Desktop both
/// write under `~/.claude/projects`. Catches a chat moved before the notch recorded moves, or
/// resumed in Desktop some other way. Reads files, so call it off the main actor.
public enum DesktopHandoffScan {
    static let desktopMarker = Data(#""entrypoint":"claude-desktop""#.utf8)

    /// The ids, of `sessionIDs`, whose transcript holds a line Claude Desktop wrote. The
    /// project folder's name encodes a path, so every folder is tried rather than re-encoded.
    public static func sessionsInDesktop(
        _ sessionIDs: Set<String>, projectsFolder: URL, fileManager: FileManager = .default
    ) -> Set<String> {
        guard !sessionIDs.isEmpty else { return [] }
        let folders =
            (try? fileManager.contentsOfDirectory(
                at: projectsFolder, includingPropertiesForKeys: nil)) ?? []
        var found: Set<String> = []
        for folder in folders {
            for id in sessionIDs.subtracting(found) {
                let url = folder.appendingPathComponent("\(id).jsonl")
                guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else {
                    continue
                }
                if data.range(of: desktopMarker) != nil { found.insert(id) }
            }
        }
        return found
    }
}
