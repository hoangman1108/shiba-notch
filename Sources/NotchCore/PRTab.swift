/// The two pull request lists: what shiba owns (authored, plus watched repos) and what waits
/// on shiba's review.
public enum PRTab: String, CaseIterable, Sendable {
    case mine
    case review

    public func includes(_ pr: PullRequest) -> Bool {
        switch self {
        case .mine: pr.role != .reviewRequested
        case .review: pr.role == .reviewRequested
        }
    }

    public func filter(_ prs: [PullRequest]) -> [PullRequest] {
        prs.filter(includes)
    }
}
