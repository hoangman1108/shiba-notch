/// What the PR list shows for a pull request: one icon for CI and merge state together.
public enum PRReadiness: Sendable, Hashable, CaseIterable {
    /// GitHub says it can merge now (`mergeStateStatus` CLEAN).
    case ready
    /// CI is green but something else holds the merge: review, an out-of-date branch, a rule.
    case waiting
    /// CI failed or the branch conflicts with its base.
    case needsFix
    case running
    case noCI
    case draft
}

extension PullRequest {
    /// Draft first, then what needs fixing, so green never sits on a PR that cannot merge.
    /// Only GitHub's CLEAN earns `.ready`; UNKNOWN (still computing) or nil stays `.waiting`.
    public var readiness: PRReadiness {
        if isDraft { return .draft }
        switch (ciState, mergeStateStatus) {
        case (.failing, _), (_, "DIRTY"): return .needsFix
        // GitHub calls a still-running optional check UNSTABLE too, so running CI goes first.
        case (.pending, _): return .running
        case (_, "UNSTABLE"): return .needsFix
        case (_, "CLEAN"): return .ready
        case (.none, _): return .noCI
        case (.passing, _): return .waiting
        }
    }
}
