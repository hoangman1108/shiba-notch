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
