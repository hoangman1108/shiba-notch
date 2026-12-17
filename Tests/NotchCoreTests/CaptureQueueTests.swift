import Foundation
import Testing

@testable import NotchCore

/// A job body that stays running until the test releases it.
@MainActor
private final class Latch {
    private var continuation: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        isOpen = true
        continuation?.resume()
        continuation = nil
    }
}

@MainActor
@Suite struct CaptureQueueTests {
    @Test func jobsOfASessionRunInHookOrderEvenWhenTheFirstIsSlow() async {
        let queue = CaptureQueue()
        let slowBefore = Latch()
        var log: [String] = []
        queue.enqueue(sessionId: "s1") { _ in
            log.append("before 1 start")
            await slowBefore.wait()
            log.append("before 1 end")
        }
        queue.enqueue(sessionId: "s1") { _ in log.append("after 1") }
        let last = queue.enqueue(sessionId: "s1") { _ in log.append("before 2") }
        await Task.yield()
        await Task.yield()
        #expect(log == ["before 1 start"])

        slowBefore.open()
        await last.value
        #expect(log == ["before 1 start", "before 1 end", "after 1", "before 2"])
    }

    @Test func sessionsDoNotWaitForEachOther() async {
        let queue = CaptureQueue()
        let stuck = Latch()
        queue.enqueue(sessionId: "s1") { _ in await stuck.wait() }
        var ran = false
        await queue.enqueue(sessionId: "s2") { _ in ran = true }.value
        #expect(ran)
        stuck.open()
    }

    @Test func aFileWriteAfterTheHookFlagsTheCapture() async {
        let queue = CaptureQueue()
        queue.noteToolUse(sessionId: "s1", toolName: "Edit")
        let gate = Latch()
        var edited: [Bool] = []
        let job = queue.enqueue(sessionId: "s1") { ticket in
            edited.append(queue.editedSince(ticket))
            await gate.wait()
            edited.append(queue.editedSince(ticket))
        }
        await Task.yield()
        queue.noteToolUse(sessionId: "s1", toolName: "Read")
        queue.noteToolUse(sessionId: "s2", toolName: "Write")
        queue.noteToolUse(sessionId: "s1", toolName: nil)
        await Task.yield()
        queue.noteToolUse(sessionId: "s1", toolName: "Bash")
        gate.open()
        await job.value
        #expect(edited == [false, true])
    }

    @Test func jobsQueuedBeforeSessionEndNeverStart() async {
        let queue = CaptureQueue()
        let running = Latch()
        var log: [String] = []
        let first = queue.enqueue(sessionId: "s1") { _ in
            log.append("first")
            await running.wait()
        }
        let queued = queue.enqueue(sessionId: "s1") { _ in log.append("queued") }
        await Task.yield()
        queue.sessionEnded("s1")
        running.open()
        await first.value
        await queued.value
        await queue.enqueue(sessionId: "s1") { _ in log.append("new session") }.value
        #expect(log == ["first", "new session"])
    }

    @Test func waitReturnsAtTheTimeoutWhileTheJobKeepsRunning() async {
        let queue = CaptureQueue()
        let gate = Latch()
        var finished = false
        let job = queue.enqueue(sessionId: "s1") { _ in
            await gate.wait()
            finished = true
        }
        let clock = ContinuousClock()
        let waited = await clock.measure { await queue.wait(for: job, upTo: .milliseconds(50)) }
        #expect(waited < .seconds(2))
        #expect(!finished)
        gate.open()
        await job.value
        #expect(finished)
    }

    @Test func waitReturnsAsSoonAsTheJobFinishes() async {
        let queue = CaptureQueue()
        let job = queue.enqueue(sessionId: "s1") { _ in }
        let clock = ContinuousClock()
        let waited = await clock.measure { await queue.wait(for: job, upTo: .seconds(30)) }
        #expect(waited < .seconds(5))
    }
}
