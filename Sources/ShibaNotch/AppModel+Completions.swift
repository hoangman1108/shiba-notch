import Foundation
import NotchCore

extension AppModel {
    func noteCompletion(for event: HookEvent, before: AgentSession?, now: Date) {
        if event.hookEventName == "UserPromptSubmit" {
            inboxCompletions.remove(sessionId: event.sessionId)
        }
        if event.hookEventName == "UserPromptSubmit", !completions.isEmpty {
            completions.remove(sessionId: event.sessionId)
            if completions.isEmpty { onBannerCleared?() }
            return
        }
        guard let completion = CompletionDetector.completion(for: event, before: before, now: now)
        else { return }
        present(completion, now: now)
    }

    /// Lists the completion in the Inbox and shows its banner unless the user is already
    /// looking at the notch.
    func present(_ completion: Completion, now: Date) {
        inboxCompletions.add(completion)
        let added = completions.add(
            completion,
            now: now,
            approvalPending: !approvals.isEmpty || isAwaitingApproval,
            panelExpanded: isPanelExpanded()
        )
        guard added else { return }
        scheduleCompletionExpiry()
        if alertsEnabled { onNewBanner?() }
    }

    /// `approvals` trails the broker by one stream step; a session's phase covers that gap.
    private var isAwaitingApproval: Bool {
        sessions.contains { $0.phase == .waitingForApproval }
    }

    /// Open works from the copied focus target, so it still works after SessionEnd.
    func openCompletion(_ completion: Completion) {
        inboxCompletions.remove(sessionId: completion.sessionId)
        completions.clear()
        completionExpiryTask?.cancel()
        focus(target: completion.focus, agent: completion.agent)
    }

    func setBannerHovered(_ hovered: Bool) {
        guard hovered != completions.isHovered else { return }
        completions.setHovered(hovered, now: Date())
        if !hovered { scheduleCompletionExpiry() }
    }

    func setAlertsEnabled(_ enabled: Bool) {
        alertsEnabled = enabled
        if !enabled { onBannerCleared?() }
    }

    private func scheduleCompletionExpiry() {
        completionExpiryTask?.cancel()
        guard let deadline = completions.deadline else { return }
        let delay = max(0, deadline.timeIntervalSinceNow)
        completionExpiryTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            self?.expireCompletions()
        }
    }

    private func expireCompletions() {
        guard completions.expire(now: Date()) else { return }
        onBannerCleared?()
    }
}
