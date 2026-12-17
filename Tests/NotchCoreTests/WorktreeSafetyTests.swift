import Foundation
import Testing
@testable import NotchCore

@Suite struct WorktreeSafetyTests {
    @Test(arguments: [PRState.merged, .closed])
    func mergedOrClosedCleanPushedIdleIsSafe(_ state: PRState) {
        let pr = WorktreePRState(FakePRs.pr(7, state))
        #expect(WorktreeSafety.verdict(for: safeRow(pr: pr), inUse: false) == .safe)
    }

    /// One condition broken at a time: each must keep the worktree and name only its reason.
    @Test(arguments: [
        (safeRow(dirty: 3), KeepReason.dirty(3)),
        (safeRow(dirty: nil), .statusUnknown),
        (safeRow(unpushed: .count(2)), .unpushed(2)),
        (safeRow(unpushed: .noUpstream), .noUpstream),
        (safeRow(unpushed: .upstreamGone), .upstreamGone),
        (safeRow(unpushed: .unknown("x")), .unpushedUnknown),
        (safeRow(pr: .open(FakePRs.pr(1, .open))), .prOpen),
        (safeRow(pr: .none), .noPR),
        (safeRow(pr: .unknown("offline")), .prUnknown),
        (safeRow(pr: .notApplicable), .noPR),
        (safeRow(locked: true), .locked),
        (safeRow(prunable: true), .prunable),
    ])
    func eachBrokenConditionKeepsIt(_ row: WorktreeRow, _ reason: KeepReason) {
        #expect(WorktreeSafety.verdict(for: row, inUse: false) == .kept([reason]))
    }

    @Test(arguments: [PRState.merged, .closed])
    func goneUpstreamAtTheFinishedPRHeadIsSafe(_ state: PRState) {
        let pr = WorktreePRState(FakePRs.pr(5, state, head: "c0ffee"))
        let row = safeRow(unpushed: .upstreamGone, pr: pr)
        #expect(WorktreeSafety.verdict(for: row, inUse: false) == .safe)
    }

    @Test(arguments: [
        (UnpushedState.upstreamGone, WorktreePRState.merged(FakePRs.pr(5, .merged, head: "beef")),
         [KeepReason.upstreamGone]),
        (.upstreamGone, .merged(FakePRs.pr(5, .merged)), [.upstreamGone]),
        (.upstreamGone, .open(FakePRs.pr(5, .open, head: "c0ffee")), [.upstreamGone, .prOpen]),
        (.noUpstream, .merged(FakePRs.pr(5, .merged, head: "c0ffee")), [.noUpstream]),
        (.count(2), .merged(FakePRs.pr(5, .merged, head: "c0ffee")), [.unpushed(2)]),
    ])
    func prHeadProvesOnlyAGoneUpstream(
        _ unpushed: UnpushedState, _ pr: WorktreePRState, _ reasons: [KeepReason]
    ) {
        let row = safeRow(unpushed: unpushed, pr: pr)
        #expect(WorktreeSafety.verdict(for: row, inUse: false) == .kept(reasons))
    }

    @Test func liveSessionKeepsIt() {
        #expect(WorktreeSafety.verdict(for: safeRow(), inUse: true) == .kept([.sessionActive]))
    }

    @Test func detachedHeadIsNeverSafe() {
        let row = safeRow(branch: nil, unpushed: .notApplicable, pr: .notApplicable)
        #expect(WorktreeSafety.verdict(for: row, inUse: false) == .kept([.detached]))
    }

    @Test func reasonsAccumulate() {
        let row = safeRow(dirty: 1, unpushed: .count(4), pr: .open(FakePRs.pr(1, .open)))
        #expect(WorktreeSafety.verdict(for: row, inUse: true)
            == .kept([.dirty(1), .unpushed(4), .prOpen, .sessionActive]))
    }

    @Test func labelsReadAsTheSpecShowsThem() {
        #expect(KeepReason.dirty(3).label == "dirty: 3 files")
        #expect(KeepReason.prOpen.label == "PR open")
        #expect(KeepReason.sessionActive.label == "session active")
    }
}

@Suite struct WorktreeUsageTests {
    private let fs = FakeFileSystem()

    @Test func sessionInsideTheWorktreeCounts() {
        #expect(WorktreeUsage.isInUse("/w/a", sessionPaths: ["/w/a/apps/web"], fileSystem: fs))
        #expect(WorktreeUsage.isInUse("/w/a/", sessionPaths: ["/w/a"], fileSystem: fs))
    }

    @Test func siblingWithSharedPrefixDoesNotCount() {
        #expect(!WorktreeUsage.isInUse("/w/a", sessionPaths: ["/w/ab", "/w"], fileSystem: fs))
    }

    @Test func symlinkedSessionPathCounts() {
        fs.state.withLock { $0.symlinks["/tmp"] = "/private/tmp" }
        #expect(WorktreeUsage.isInUse(
            "/private/tmp/w", sessionPaths: ["/tmp/w/src"], fileSystem: fs))
    }
}
