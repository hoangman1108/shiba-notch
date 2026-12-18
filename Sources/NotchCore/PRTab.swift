/// The two pull request lists: what shiba authored, and what shiba should look at (review
/// requests, plus other people's ready PRs in watched repos).
public enum PRTab: String, CaseIterable, Sendable {
    case mine
    case review

    public func includes(_ pr: PullRequest) -> Bool {
        switch pr.role {
        case .authored: self == .mine
        case .reviewRequested, .watchedRepo: self == .review
        }
    }

    public func filter(_ prs: [PullRequest]) -> [PullRequest] {
        prs.filter(includes)
    }
}

extension PullRequest {
    /// Whether this PR is waiting on shiba, so the PRs tab badge counts work, not inventory:
    /// a review request, or a ready PR of shiba's with failing CI, requested changes or open
    /// threads. Watched-repo PRs stay listed but never count, since nobody asked shiba.
    public var needsMyAction: Bool {
        switch role {
        case .reviewRequested:
            true
        case .watchedRepo:
            false
        case .authored:
            !isDraft
                && (ciState == .failing
                    || reviewDecision == "CHANGES_REQUESTED"
                    || (unresolvedThreads ?? 0) > 0)
        }
    }
}
