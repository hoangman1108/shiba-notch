import Foundation
import NotchCore
import Testing

struct CompletionSummaryTests {
    @Test func missingOrBlankMessageHasNoSummary() {
        #expect(CompletionSummary.make(from: nil) == nil)
        #expect(CompletionSummary.make(from: "") == nil)
        #expect(CompletionSummary.make(from: "  \n\t\n ") == nil)
    }

    @Test func takesTheFirstSentence() {
        let message = "Fixed the hover race. Then I ran the tests and all 180 passed."
        #expect(CompletionSummary.make(from: message) == "Fixed the hover race.")
    }

    @Test func takesTheFirstNonEmptyLineOfMultilineText() {
        let message = "\n\n  Updated AppModel.swift and bumped to 1.2\nSecond line\nThird"
        let expected = "Updated AppModel.swift and bumped to 1.2"
        #expect(CompletionSummary.make(from: message) == expected)
    }

    @Test func skipsMarkdownMarkersAndCodeFences() {
        let message = "```swift\nlet x = 1. y\n```\n## **Done**: build is green\n- more"
        #expect(CompletionSummary.make(from: message) == "Done: build is green")
    }

    @Test func numberedListMarkerDoesNotEndTheSentence() {
        let summary = CompletionSummary.make(from: "1. Added the toggle. 2. Wired it")
        #expect(summary == "Added the toggle.")
    }

    @Test func longTextIsCutAtAWordWithinTheLimit() throws {
        let message = String(repeating: "word ", count: 60)
        let summary = try #require(CompletionSummary.make(from: message))
        #expect(summary.count <= 80)
        #expect(summary.hasSuffix("…"))
        #expect(!summary.contains("wor…"))
    }

    @Test func oneLongWordIsHardCut() throws {
        let summary = try #require(CompletionSummary.make(from: String(repeating: "x", count: 300)))
        #expect(summary.count == 80)
    }

    @Test(arguments: [
        (0.0, "0s"), (19.6, "20s"), (59.0, "59s"), (60.0, "1m 00s"), (185.0, "3m 05s"),
        (3599.0, "59m 59s"), (4320.0, "1h 12m"), (-5.0, "0s"),
    ])
    func formatsDuration(seconds: Double, expected: String) {
        #expect(CompletionSummary.duration(seconds) == expected)
    }
}

struct CompletionDetectorTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func session(startedAt: Date?) -> AgentSession {
        AgentSession(
            id: "s1", cwd: "/Users/me/shiba-notch", phase: .working, lastEventAt: start,
            turnStartedAt: startedAt,
            focus: FocusTarget(hostSessionId: "local_abc", entrypoint: "claude-desktop")
        )
    }

    private func stop(_ message: String? = "All done. Extra.") -> HookEvent {
        HookEvent(
            hookEventName: "Stop", sessionId: "s1", cwd: "/Users/me/shiba-notch",
            lastAssistantMessage: message
        )
    }

    @Test func longTurnProducesACompletion() throws {
        let now = start.addingTimeInterval(95)
        let completion = try #require(CompletionDetector.completion(
            for: stop(), before: session(startedAt: start), now: now
        ))
        #expect(completion.project == "shiba-notch")
        #expect(completion.summary == "All done.")
        #expect(completion.duration == 95)
        #expect(completion.focus.hostSessionId == "local_abc")
    }

    @Test func turnUnderTheThresholdIsIgnored() {
        let now = start.addingTimeInterval(CompletionDetector.minimumTurn - 0.5)
        #expect(CompletionDetector.completion(
            for: stop(), before: session(startedAt: start), now: now
        ) == nil)
    }

    @Test func turnExactlyAtTheThresholdAlerts() {
        let now = start.addingTimeInterval(CompletionDetector.minimumTurn)
        #expect(CompletionDetector.completion(
            for: stop(), before: session(startedAt: start), now: now
        ) != nil)
    }

    @Test func unknownTurnStartIsIgnored() {
        let now = start.addingTimeInterval(500)
        #expect(CompletionDetector.completion(
            for: stop(), before: session(startedAt: nil), now: now
        ) == nil)
        #expect(CompletionDetector.completion(for: stop(), before: nil, now: now) == nil)
    }

    @Test func missingMessageStillAlertsWithoutSummary() throws {
        let completion = try #require(CompletionDetector.completion(
            for: stop(nil), before: session(startedAt: start), now: start.addingTimeInterval(60)
        ))
        #expect(completion.summary == nil)
    }

    @Test func otherEventsNeverAlert() {
        let event = HookEvent(hookEventName: "Notification", sessionId: "s1", cwd: "/x")
        #expect(CompletionDetector.completion(
            for: event, before: session(startedAt: start), now: start.addingTimeInterval(60)
        ) == nil)
    }

    @Test func reducerTimesTheTurnFromThePromptAndAlertsOnce() {
        var sessions: [String: AgentSession] = [:]
        let prompt = HookEvent(hookEventName: "UserPromptSubmit", sessionId: "s1", cwd: "/x/p")
        let tool = HookEvent(
            hookEventName: "PreToolUse", sessionId: "s1", cwd: "/x/p", toolName: "Bash"
        )
        SessionReducer.apply(prompt, to: &sessions, now: start)
        SessionReducer.apply(tool, to: &sessions, now: start.addingTimeInterval(10))
        #expect(sessions["s1"]?.turnStartedAt == start)

        let firstStop = start.addingTimeInterval(40)
        let completion = CompletionDetector.completion(
            for: stop(), before: sessions["s1"], now: firstStop
        )
        #expect(completion?.duration == 40)
        #expect(completion?.turn == 1)
        SessionReducer.apply(stop(), to: &sessions, now: firstStop)
        #expect(sessions["s1"]?.turnStartedAt == nil)
        #expect(sessions["s1"]?.turn == 1)

        let secondStop = start.addingTimeInterval(80)
        #expect(CompletionDetector.completion(
            for: stop(), before: sessions["s1"], now: secondStop
        ) == nil)
    }
}

struct CompletionQueueTests {
    private let now = Date(timeIntervalSince1970: 5_000)
    private let display = CompletionQueue.displaySeconds

    private func banner(_ approvals: [PendingApproval], _ queue: CompletionQueue) -> NotchBanner? {
        NotchBanner.current(approvals: approvals, completions: queue, alertsEnabled: true)
    }

    private func completion(_ session: String, summary: String? = nil) -> Completion {
        Completion(
            sessionId: session, turn: 1, project: session, summary: summary, duration: 60,
            finishedAt: now, focus: FocusTarget()
        )
    }

    private func approval() -> PendingApproval {
        PendingApproval(
            id: UUID(), sessionId: "other", cwd: "/x", toolName: "Bash", summary: "ls",
            createdAt: now, deadline: now.addingTimeInterval(30)
        )
    }

    private func queue(_ sessions: String...) -> CompletionQueue {
        var queue = CompletionQueue()
        for session in sessions {
            queue.add(completion(session), now: now, approvalPending: false, panelExpanded: false)
        }
        return queue
    }

    @Test func onlyAQuestionApprovalMakesAQuestionBanner() {
        let question = AskedQuestion(question: "Which?", header: nil, options: ["A", "B"])
        let plain = approval()
        let asking = PendingApproval(
            id: UUID(), sessionId: "other", cwd: "/x", toolName: "AskUserQuestion",
            summary: "Which?", createdAt: now, deadline: now.addingTimeInterval(30),
            question: question
        )

        #expect(banner([asking], queue())?.isQuestion == true)
        #expect(banner([plain], queue())?.isQuestion == false)
        #expect(banner([], queue("s1"))?.isQuestion == false)
    }

    @Test func showsTheLatestAndCountsTheRest() {
        let queue = queue("a", "b", "c")
        #expect(queue.latest?.sessionId == "c")
        #expect(queue.othersCount == 2)
        #expect(banner([], queue) == .completion(completion("c"), othersCount: 2))
    }

    @Test func sameSessionFinishingAgainReplacesItsEntry() {
        var queue = queue("a", "b")
        let newer = completion("a", summary: "second turn")
        queue.add(newer, now: now, approvalPending: false, panelExpanded: false)
        #expect(queue.entries.map(\.sessionId) == ["b", "a"])
        #expect(queue.latest == newer)
        #expect(queue.othersCount == 1)
    }

    @Test func dismissesAfterTheDisplayTime() {
        var queue = queue("a")
        let early = queue.expire(now: now.addingTimeInterval(display - 0.1))
        #expect(!early)
        let onTime = queue.expire(now: now.addingTimeInterval(display))
        #expect(onTime)
        #expect(queue.isEmpty)
    }

    @Test func eachNewCompletionRestartsTheTimer() {
        var queue = queue("a")
        let later = now.addingTimeInterval(5)
        queue.add(completion("b"), now: later, approvalPending: false, panelExpanded: false)
        let expired = queue.expire(now: now.addingTimeInterval(display))
        #expect(!expired)
        #expect(queue.deadline == later.addingTimeInterval(display))
    }

    @Test func staysWhileHoveredThenLingers() {
        var queue = queue("a")
        queue.setHovered(true, now: now.addingTimeInterval(1))
        let pastDeadline = now.addingTimeInterval(60)
        let whileHovered = queue.expire(now: pastDeadline)
        #expect(!whileHovered)
        queue.setHovered(false, now: pastDeadline)
        let onLeave = queue.expire(now: pastDeadline)
        #expect(!onLeave)
        let afterLinger = pastDeadline.addingTimeInterval(CompletionQueue.lingerSeconds)
        let lingered = queue.expire(now: afterLinger)
        #expect(lingered)
    }

    @Test func leavingEarlyKeepsTheOriginalDeadline() {
        var queue = queue("a")
        queue.setHovered(true, now: now)
        queue.setHovered(false, now: now.addingTimeInterval(1))
        #expect(queue.deadline == now.addingTimeInterval(display))
    }

    @Test func approvalArrivingMidBannerReplacesIt() {
        var queue = queue("a", "b")
        let pending = approval()
        #expect(banner([pending], queue) == .approval(pending, waitingCount: 1))
        queue.approvalArrived()
        #expect(queue.isEmpty)
        #expect(banner([], queue) == nil)
    }

    @Test func completionWhileApprovalWaitsOrPanelIsOpenIsDropped() {
        var queue = CompletionQueue()
        let duringApproval = queue.add(
            completion("a"), now: now, approvalPending: true, panelExpanded: false
        )
        #expect(!duringApproval)
        let whileOpen = queue.add(
            completion("a"), now: now, approvalPending: false, panelExpanded: true
        )
        #expect(!whileOpen)
        #expect(queue.isEmpty)
    }

    @Test func newPromptInTheSessionRemovesItsEntry() {
        var queue = queue("a", "b")
        queue.remove(sessionId: "b")
        #expect(queue.entries.map(\.sessionId) == ["a"])
        queue.remove(sessionId: "a")
        #expect(queue.isEmpty)
        #expect(queue.deadline == nil)
    }

    @Test func disabledAlertsShowNoBanner() {
        let disabled = NotchBanner.current(
            approvals: [], completions: queue("a"), alertsEnabled: false
        )
        #expect(disabled == nil)
    }
}
