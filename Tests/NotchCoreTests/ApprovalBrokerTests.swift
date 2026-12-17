import Foundation
import Testing

@testable import NotchCore

enum HookFixtures {
    static func approval(
        id: UUID = UUID(),
        tool: String = "Bash",
        expiresIn seconds: TimeInterval = 30
    ) -> PendingApproval {
        let now = Date()
        return PendingApproval(
            id: id,
            sessionId: "session-1",
            cwd: "/tmp/project",
            toolName: tool,
            summary: "\(tool) summary",
            createdAt: now,
            deadline: now.addingTimeInterval(seconds)
        )
    }

    static func waitUntil(
        timeout: Duration = .seconds(5),
        _ condition: @Sendable () async -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let limit = clock.now.advanced(by: timeout)
        while await !condition() {
            guard clock.now < limit else {
                Issue.record("condition not met within \(timeout)")
                return
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

@Suite struct ApprovalBrokerTests {
    @Test func resolveAnswersTheWaitingRequest() async throws {
        let broker = ApprovalBroker()
        let approval = HookFixtures.approval()
        let waiter = Task { await broker.request(approval) }
        try await HookFixtures.waitUntil { await broker.pending() == [approval] }

        #expect(await broker.resolve(id: approval.id, decision: .allow))
        #expect(await waiter.value == .allow)
        #expect(await broker.pending().isEmpty)
    }

    @Test func secondResolveForSameIdReturnsFalse() async throws {
        let broker = ApprovalBroker()
        let approval = HookFixtures.approval()
        let waiter = Task { await broker.request(approval) }
        try await HookFixtures.waitUntil { await broker.pending().count == 1 }

        #expect(await broker.resolve(id: approval.id, decision: .deny))
        #expect(await !broker.resolve(id: approval.id, decision: .allow))
        #expect(await waiter.value == .deny)
    }

    @Test func resolveUnknownIdReturnsFalse() async {
        let broker = ApprovalBroker()
        #expect(await !broker.resolve(id: UUID(), decision: .allow))
    }

    @Test func deadlineAnswersPassthroughAndExpiresTheId() async {
        let broker = ApprovalBroker()
        let approval = HookFixtures.approval(expiresIn: 0.05)

        #expect(await broker.request(approval) == .passthrough)
        #expect(await broker.pending().isEmpty)
        #expect(await !broker.resolve(id: approval.id, decision: .allow))
    }

    @Test func pastDeadlineReturnsImmediatelyWithoutListingIt() async {
        let broker = ApprovalBroker()
        #expect(await broker.request(HookFixtures.approval(expiresIn: -1)) == .passthrough)
        #expect(await broker.pending().isEmpty)
    }

    @Test func duplicateIdDoesNotReplaceTheWaitingRequest() async throws {
        let broker = ApprovalBroker()
        let approval = HookFixtures.approval()
        let first = Task { await broker.request(approval) }
        try await HookFixtures.waitUntil { await broker.pending().count == 1 }

        #expect(await broker.request(approval) == .passthrough)
        #expect(await broker.pending() == [approval])
        await broker.resolve(id: approval.id, decision: .allow)
        #expect(await first.value == .allow)
    }

    @Test func resolveRacingTheDeadlineResumesExactlyOnce() async throws {
        for _ in 0..<50 {
            let broker = ApprovalBroker()
            let approval = HookFixtures.approval(expiresIn: 0.01)
            let waiter = Task { await broker.request(approval) }
            try await Task.sleep(for: .milliseconds(Int.random(in: 5...15)))
            let resolved = await broker.resolve(id: approval.id, decision: .allow)
            let decision = await waiter.value
            #expect(decision == (resolved ? .allow : .passthrough))
            #expect(await broker.pending().isEmpty)
        }
    }

    @Test func cancelAllAnswersEveryWaiterWithPassthrough() async throws {
        let broker = ApprovalBroker()
        let first = HookFixtures.approval(tool: "Bash")
        let second = HookFixtures.approval(tool: "Write")
        let waiters = [first, second].map { approval in
            Task { await broker.request(approval) }
        }
        try await HookFixtures.waitUntil { await broker.pending().count == 2 }

        await broker.cancelAll()
        for waiter in waiters {
            #expect(await waiter.value == .passthrough)
        }
        #expect(await broker.pending().isEmpty)
        #expect(await !broker.resolve(id: first.id, decision: .allow))
    }

    @Test func cancellingTheCallerAnswersPassthroughAndRemovesIt() async throws {
        let broker = ApprovalBroker()
        let approval = HookFixtures.approval()
        let waiter = Task { await broker.request(approval) }
        try await HookFixtures.waitUntil { await broker.pending().count == 1 }

        waiter.cancel()
        #expect(await waiter.value == .passthrough)
        try await HookFixtures.waitUntil { await broker.pending().isEmpty }
        #expect(await !broker.resolve(id: approval.id, decision: .allow))
    }

    @Test func alreadyCancelledCallerStillGetsPassthrough() async throws {
        let broker = ApprovalBroker()
        let approval = HookFixtures.approval()
        let waiter = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await broker.request(approval)
        }
        #expect(await waiter.value == .passthrough)
        try await HookFixtures.waitUntil { await broker.pending().isEmpty }
    }

    @Test func changesYieldsTheFullListOnEveryChange() async throws {
        let broker = ApprovalBroker()
        let first = HookFixtures.approval(tool: "Bash")
        let second = HookFixtures.approval(tool: "Edit")
        var iterator = broker.changes.makeAsyncIterator()
        #expect(await iterator.next() == [])

        let firstWaiter = Task { await broker.request(first) }
        #expect(await iterator.next() == [first])
        let secondWaiter = Task { await broker.request(second) }
        #expect(await iterator.next() == [first, second])

        await broker.resolve(id: first.id, decision: .allow)
        #expect(await iterator.next() == [second])
        await broker.resolve(id: second.id, decision: .deny)
        #expect(await iterator.next() == [])
        #expect(await firstWaiter.value == .allow)
        #expect(await secondWaiter.value == .deny)
    }
}
