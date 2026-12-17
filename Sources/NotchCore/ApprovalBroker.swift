import Foundation

/// Parks a waiting hook request until the notch answers or the deadline passes.
public actor ApprovalBroker {
    /// Emits the full pending list every time it changes, starting with the current (empty) list.
    /// Single consumer: AsyncStream delivers each element to one iterator only.
    public nonisolated let changes: AsyncStream<[PendingApproval]>

    private struct Entry {
        let approval: PendingApproval
        let continuation: CheckedContinuation<ApprovalDecision, Never>
        let timer: Task<Void, Never>
    }

    private let changesContinuation: AsyncStream<[PendingApproval]>.Continuation
    private var entries: [Entry] = []

    public init() {
        let (stream, continuation) = AsyncStream<[PendingApproval]>.makeStream()
        changes = stream
        changesContinuation = continuation
        continuation.yield([])
    }

    /// Suspends until `resolve` is called for this id or `approval.deadline` passes
    /// (then `.passthrough`).
    public func request(_ approval: PendingApproval) async -> ApprovalDecision {
        let remaining = approval.deadline.timeIntervalSinceNow
        guard remaining > 0, !contains(approval.id) else { return .passthrough }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let timer = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(remaining))
                    } catch {
                        return
                    }
                    await self?.finish(id: approval.id, decision: .passthrough)
                }
                entries.append(Entry(approval: approval, continuation: continuation, timer: timer))
                changesContinuation.yield(pending())
                // onCancel may have fired before the entry existed; it would have found nothing.
                if Task.isCancelled {
                    finish(id: approval.id, decision: .passthrough)
                }
            }
        } onCancel: {
            Task { await self.finish(id: approval.id, decision: .passthrough) }
        }
    }

    /// Returns false when nothing was waiting under this id (already answered or expired).
    @discardableResult
    public func resolve(id: UUID, decision: ApprovalDecision) -> Bool {
        finish(id: id, decision: decision)
    }

    public func pending() -> [PendingApproval] {
        entries.map(\.approval)
    }

    /// Answers every waiting request with `.passthrough` (app quitting).
    public func cancelAll() {
        for id in entries.map(\.approval.id) {
            finish(id: id, decision: .passthrough)
        }
    }

    private func contains(_ id: UUID) -> Bool {
        entries.contains { $0.approval.id == id }
    }

    /// The only place a continuation is resumed; removing the entry first makes a repeat a no-op.
    @discardableResult
    private func finish(id: UUID, decision: ApprovalDecision) -> Bool {
        guard let index = entries.firstIndex(where: { $0.approval.id == id }) else { return false }
        let entry = entries.remove(at: index)
        entry.timer.cancel()
        entry.continuation.resume(returning: decision)
        changesContinuation.yield(pending())
        return true
    }
}
