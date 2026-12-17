import Foundation

/// Whether a session card offers "Clean worktree".
public enum CleanWorktree {
    /// True only when the session has ended, its linked PR is merged (a closed PR, which
    /// `WorktreeSafety` also accepts, does not count here), and the Cleaner would remove the
    /// worktree. `row` is `WorktreeScanner.inspect` for the session's worktree root, nil for a
    /// main checkout; `inUse` is `WorktreeUsage.isInUse` over the sessions still live.
    public static func isEligible(
        sessionEnded: Bool, pr: PRLinkState?, row: WorktreeRow?, inUse: Bool
    ) -> Bool {
        guard sessionEnded, case let .linked(linked)? = pr, linked.state == .merged,
            let row
        else { return false }
        return WorktreeSafety.verdict(for: row, inUse: inUse).isSafe
    }
}
