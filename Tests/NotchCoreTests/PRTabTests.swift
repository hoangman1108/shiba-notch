import Foundation
import NotchCore
import Testing

struct PRTabTests {
    private func pr(_ number: Int, _ role: PRRole) -> PullRequest {
        PullRequest(
            repo: "acme/web", number: number, title: "PR \(number)",
            url: URL(string: "https://github.com/acme/web/pull/\(number)")!,
            isDraft: false, role: role
        )
    }

    @Test func mineHoldsAuthoredAndWatched() {
        let prs = [pr(1, .authored), pr(2, .reviewRequested), pr(3, .watchedRepo)]
        #expect(PRTab.mine.filter(prs).map(\.number) == [1, 3])
    }

    @Test func reviewHoldsOnlyReviewRequests() {
        let prs = [pr(1, .authored), pr(2, .reviewRequested), pr(3, .watchedRepo)]
        #expect(PRTab.review.filter(prs).map(\.number) == [2])
    }

    @Test func everyPRLandsInExactlyOneTab() {
        for role in [PRRole.authored, .reviewRequested, .watchedRepo] {
            let matches = PRTab.allCases.filter { $0.includes(pr(1, role)) }
            #expect(matches.count == 1)
        }
    }
}
