import Foundation
import Testing

@testable import NotchCore

@Suite struct HeaderSummaryTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func session(_ id: String, _ phase: AgentPhase) -> AgentSession {
        AgentSession(id: id, cwd: "/tmp/\(id)", phase: phase, lastEventAt: now)
    }

    @Test func noSessionsIsAllQuiet() {
        #expect(HeaderSummary.text(sessions: [], waitingCount: 0) == "All quiet")
    }

    @Test func idleSessionsAreAllQuiet() {
        let sessions = [session("a", .idle)]
        #expect(HeaderSummary.text(sessions: sessions, waitingCount: 0) == "All quiet")
    }

    @Test func needsYouLeadsWorking() {
        let sessions = [session("a", .waitingForApproval), session("b", .working),
                        session("c", .working)]
        #expect(HeaderSummary.text(sessions: sessions, waitingCount: 1)
            == "1 needs you · 2 working")
    }

    @Test func twoApprovalsFromOneSessionCountBoth() {
        let sessions = [session("a", .waitingForApproval)]
        #expect(HeaderSummary.text(sessions: sessions, waitingCount: 2) == "2 needs you")
    }

    @Test func questionPhaseCountsWithoutABrokerEntry() {
        let sessions = [session("a", .needsInput)]
        #expect(HeaderSummary.text(sessions: sessions, waitingCount: 0) == "1 needs you")
    }
}

@Suite struct InboxFeedTests {
    let base = Date(timeIntervalSince1970: 1_000_000)

    func approval(at offset: TimeInterval) -> PendingApproval {
        PendingApproval(
            id: UUID(), sessionId: "s", cwd: "/tmp/app", toolName: "Bash", summary: "ls",
            createdAt: base.addingTimeInterval(offset),
            deadline: base.addingTimeInterval(offset + 60)
        )
    }

    func completion(_ session: String, at offset: TimeInterval) -> Completion {
        Completion(
            sessionId: session, project: "app", summary: nil, duration: 30,
            finishedAt: base.addingTimeInterval(offset), focus: FocusTarget()
        )
    }

    func pr(_ number: Int, role: PRRole = .authored, draft: Bool = false,
            ci: CIState = .failing, updated: TimeInterval? = 0) -> PullRequest {
        PullRequest(
            repo: "o/r", number: number, title: "t", url: URL(string: "https://x.test")!,
            isDraft: draft, role: role, ciState: ci,
            updatedAt: updated.map { base.addingTimeInterval($0) }
        )
    }

    @Test func mixesKindsNewestFirst() {
        let old = approval(at: 0)
        let items = InboxFeed.items(
            approvals: [old],
            completions: [completion("s2", at: 20)],
            prs: [pr(1, updated: 10)]
        )
        #expect(items.map(\.id) == ["completion-s2", "ci-o/r#1", "approval-\(old.id)"])
    }

    @Test func onlyOwnReadyFailingPRsCount() {
        let prs = [
            pr(1), pr(2, role: .reviewRequested), pr(3, draft: true), pr(4, ci: .passing),
            pr(5, role: .watchedRepo),
        ]
        let items = InboxFeed.items(approvals: [], completions: [], prs: prs)
        #expect(items.map(\.id) == ["ci-o/r#1"])
    }

    @Test func unknownPRUpdateSortsLast() {
        let items = InboxFeed.items(
            approvals: [], completions: [completion("s", at: -100)], prs: [pr(1, updated: nil)]
        )
        #expect(items.map(\.id) == ["completion-s", "ci-o/r#1"])
    }

    @Test func onlyApprovalsBlock() {
        #expect(InboxItem.approval(approval(at: 0)).isBlocking)
        #expect(!InboxItem.completion(completion("s", at: 0)).isBlocking)
        #expect(!InboxItem.failingCI(pr(1)).isBlocking)
    }

    @Test func completionsKeepOnePerSessionAndCap() {
        var store = InboxCompletions()
        store.add(completion("a", at: 0))
        store.add(completion("a", at: 5))
        #expect(store.entries.map(\.finishedAt) == [base.addingTimeInterval(5)])
        for index in 0..<15 { store.add(completion("s\(index)", at: Double(index))) }
        #expect(store.entries.count == InboxCompletions.capacity)
        #expect(store.entries.last?.sessionId == "s14")
        store.remove(sessionId: "s14")
        #expect(!store.entries.contains { $0.sessionId == "s14" })
    }
}

@Suite struct FocusAppNameTests {
    @Test func namesTheTerminalTheSessionRunsIn() {
        #expect(SessionFocuser.appName(for: FocusTarget(termProgram: "ghostty")) == "Ghostty")
        #expect(SessionFocuser.appName(for: FocusTarget(termProgram: "iTerm.app")) == "iTerm")
    }

    @Test func desktopAndUnknownOpenClaude() {
        let desktop = FocusTarget(hostSessionId: "local_abc", entrypoint: "claude-desktop")
        #expect(SessionFocuser.appName(for: desktop) == "Claude")
        #expect(SessionFocuser.appName(for: FocusTarget(termProgram: "weird")) == "Claude")
    }

    @Test func tmuxWithoutKnownTerminalSaysTmux() {
        let target = FocusTarget(termProgram: "tmux", tmuxPane: "%3")
        #expect(SessionFocuser.appName(for: target) == "tmux")
    }
}
