import Foundation
import Testing
@testable import NotchCore

private func pr(
    draft: Bool = false, ci: CIState, merge: String?
) -> PullRequest {
    PullRequest(
        repo: "o/r", number: 1, title: "t", url: URL(string: "https://github.com/o/r/pull/1")!,
        isDraft: draft, role: .authored, ciState: ci, mergeStateStatus: merge)
}

@Suite struct PRReadinessTests {
    @Test func onlyCleanIsReady() {
        #expect(pr(ci: .passing, merge: "CLEAN").readiness == .ready)
        #expect(pr(ci: .none, merge: "CLEAN").readiness == .ready)
    }

    @Test(arguments: ["BLOCKED", "BEHIND", "UNKNOWN", "HAS_HOOKS"])
    func greenCIThatCannotMergeYetWaits(merge: String) {
        #expect(pr(ci: .passing, merge: merge).readiness == .waiting)
    }

    @Test func missingMergeStateNeverClaimsReady() {
        #expect(pr(ci: .passing, merge: nil).readiness == .waiting)
        #expect(pr(ci: .none, merge: nil).readiness == .noCI)
    }

    @Test func failingCIConflictOrUnstableNeedAFix() {
        #expect(pr(ci: .failing, merge: "BLOCKED").readiness == .needsFix)
        #expect(pr(ci: .passing, merge: "DIRTY").readiness == .needsFix)
        #expect(pr(ci: .passing, merge: "UNSTABLE").readiness == .needsFix)
    }

    @Test func conflictBeatsRunningCI() {
        #expect(pr(ci: .pending, merge: "DIRTY").readiness == .needsFix)
        #expect(pr(ci: .pending, merge: "BLOCKED").readiness == .running)
        #expect(pr(ci: .pending, merge: "UNSTABLE").readiness == .running)
    }

    @Test func draftsStayDraftWhateverTheirCI() {
        #expect(pr(draft: true, ci: .failing, merge: "DIRTY").readiness == .draft)
        #expect(pr(draft: true, ci: .passing, merge: "CLEAN").readiness == .draft)
    }

    @Test func noCIWithoutCleanIsNoCI() {
        #expect(pr(ci: .none, merge: "BLOCKED").readiness == .noCI)
    }
}
