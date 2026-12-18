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

    @Test func mineHoldsOnlyAuthored() {
        let prs = [pr(1, .authored), pr(2, .reviewRequested), pr(3, .watchedRepo)]
        #expect(PRTab.mine.filter(prs).map(\.number) == [1])
    }

    @Test func reviewHoldsReviewRequestsAndWatched() {
        let prs = [pr(1, .authored), pr(2, .reviewRequested), pr(3, .watchedRepo)]
        #expect(PRTab.review.filter(prs).map(\.number) == [2, 3])
    }

    @Test func everyPRLandsInExactlyOneTab() {
        for role in [PRRole.authored, .reviewRequested, .watchedRepo] {
            let matches = PRTab.allCases.filter { $0.includes(pr(1, role)) }
            #expect(matches.count == 1)
        }
    }

    private func authored(
        draft: Bool = false, ci: CIState = .passing, decision: String? = nil, threads: Int? = 0
    ) -> PullRequest {
        var pr = PullRequest(
            repo: "acme/web", number: 1, title: "PR 1",
            url: URL(string: "https://github.com/acme/web/pull/1")!,
            isDraft: draft, role: .authored, ciState: ci, reviewDecision: decision
        )
        pr.unresolvedThreads = threads
        return pr
    }

    @Test func reviewRequestNeedsAction() {
        #expect(pr(1, .reviewRequested).needsMyAction)
    }

    @Test func watchedRepoNeverNeedsAction() {
        #expect(!pr(1, .watchedRepo).needsMyAction)
    }

    @Test func greenAuthoredPRNeedsNothing() {
        #expect(!authored().needsMyAction)
        #expect(!authored(decision: "APPROVED", threads: nil).needsMyAction)
    }

    @Test func authoredPRNeedsActionWhenBlockedOnShiba() {
        #expect(authored(ci: .failing).needsMyAction)
        #expect(authored(decision: "CHANGES_REQUESTED").needsMyAction)
        #expect(authored(threads: 2).needsMyAction)
    }

    @Test func draftNeverNeedsAction() {
        #expect(!authored(draft: true, ci: .failing, threads: 3).needsMyAction)
    }
}
