import Foundation

/// Gitignored files that `git worktree remove` deletes without asking, less what an install or
/// build brings back, so the confirmation can name what is really lost.
public enum IgnoredFiles {
    /// `-z` keeps paths with spaces or non-ASCII names unquoted.
    static let arguments = [
        "ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory",
    ]

    /// Only names that tools always recreate. Generic names such as `build`, `dist` or `.cache`
    /// stay listed: people keep real files in folders called that.
    static let regenerableNames: Set<String> = [
        ".DS_Store", "node_modules", ".next", ".turbo", ".nitro", "nitrogen", ".cc-writes",
        "next-env.d.ts",
    ]

    public static func parse(_ output: String) -> [String] {
        output.split(separator: "\0").map(String.init).filter { !isRegenerable($0) }
    }

    static func isRegenerable(_ path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        if parts.last?.hasSuffix(".tsbuildinfo") == true { return true }
        return parts.contains(where: regenerableNames.contains)
    }
}
