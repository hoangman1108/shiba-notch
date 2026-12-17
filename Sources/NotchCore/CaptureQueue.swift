import Foundation

/// Runs each session's Before and After captures one after another, in the order their hooks
/// arrived, and notes file-writing tools that start while a capture runs.
///
/// The order keeps turns apart. A Stop's After always runs after the Before of the prompt that
/// opened its turn, and before the Before of the next prompt, however long each capture takes.
/// So a job can read "the open turn" when it runs and get the turn its hook belongs to.
@MainActor
public final class CaptureQueue {
    /// What a job knows about the hook that queued it.
    public struct Ticket: Sendable, Equatable {
        public let sessionId: String
        let hookIndex: Int
    }

    /// Tools that can change the files a dev server serves. Bash is included because builds,
    /// codegen and `sed -i` run through it.
    public static let fileWritingTools: Set<String> = [
        "Edit", "Write", "MultiEdit", "NotebookEdit", "Bash",
    ]

    private struct Chain {
        let token: UUID
        var tail: Task<Void, Never>
        var pending: Int
    }

    private var chains: [String: Chain] = [:]
    private var lastWrite: [String: Int] = [:]
    private var hookCount = 0

    public init() {}

    /// Queues `job` after the session's earlier jobs. A job queued before `sessionEnded` does
    /// not start after it.
    @discardableResult
    public func enqueue(
        sessionId: String, _ job: @escaping @MainActor (Ticket) async -> Void
    ) -> Task<Void, Never> {
        hookCount += 1
        let ticket = Ticket(sessionId: sessionId, hookIndex: hookCount)
        let previous = chains[sessionId]
        let token = previous?.token ?? UUID()
        let task = Task { @MainActor in
            await previous?.tail.value
            if chains[sessionId]?.token == token, !Task.isCancelled {
                await job(ticket)
            }
            jobFinished(sessionId: sessionId, token: token)
        }
        chains[sessionId] = Chain(token: token, tail: task, pending: (previous?.pending ?? 0) + 1)
        return task
    }

    /// Call for every PreToolUse.
    public func noteToolUse(sessionId: String, toolName: String?) {
        guard let toolName, Self.fileWritingTools.contains(toolName) else { return }
        hookCount += 1
        lastWrite[sessionId] = hookCount
    }

    /// Whether a file-writing tool started after the ticket's hook arrived.
    public func editedSince(_ ticket: Ticket) -> Bool {
        (lastWrite[ticket.sessionId] ?? 0) > ticket.hookIndex
    }

    public func sessionEnded(_ sessionId: String) {
        chains.removeValue(forKey: sessionId)?.tail.cancel()
        lastWrite[sessionId] = nil
    }

    /// Waits for `task` until `timeout` passes, whichever comes first. The task keeps running.
    public func wait(for task: Task<Void, Never>, upTo timeout: Duration) async {
        let gate = Gate()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            gate.continuation = continuation
            Task { @MainActor in
                await task.value
                gate.open()
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                gate.open()
            }
        }
    }

    private func jobFinished(sessionId: String, token: UUID) {
        guard var chain = chains[sessionId], chain.token == token else { return }
        chain.pending -= 1
        chains[sessionId] = chain.pending == 0 ? nil : chain
    }
}

/// Resumes a continuation once, from whichever of two tasks gets there first.
@MainActor
private final class Gate {
    var continuation: CheckedContinuation<Void, Never>?

    func open() {
        continuation?.resume()
        continuation = nil
    }
}
