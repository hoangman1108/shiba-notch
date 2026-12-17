import Foundation
import NotchCore
import os

/// A session's latest turn diff with what the Changes header names: the prompt and its end.
struct TurnChanges: Equatable {
    let diff: TurnDiff
    let prompt: String?
    let finishedAt: Date
}

/// What the agent detail's Changes section has to show for one session.
enum TurnChangesState: Equatable {
    case none
    case reading(previous: TurnChanges?)
    case failed(String)
    case ready(TurnChanges)
}

extension AppModel {
    nonisolated private static let turnDiffLog = Logger(
        subsystem: "dev.shiba.notch", category: "turn-diff")

    /// UserPromptSubmit waits for the snapshot so the hook answers only after it is written,
    /// and Claude's first edit cannot land in it. Stop diffs in the background.
    func trackTurnDiff(for event: HookEvent) async {
        switch event.hookEventName {
        case "UserPromptSubmit":
            if let prompt = event.prompt { turnPrompts[event.sessionId] = prompt }
            await turnDiffs.promptSubmitted(sessionId: event.sessionId, cwd: event.cwd)
        case "Stop":
            readingTurnDiffs.insert(event.sessionId)
            Task { await finishTurnDiff(sessionId: event.sessionId, at: Date()) }
        case "SessionEnd":
            forgetTurnChanges(event.sessionId)
            await turnDiffs.sessionEnded(sessionId: event.sessionId)
        default:
            break
        }
    }

    func forgetTurnDiffs(sessionIds: some Sequence<String>) {
        for id in sessionIds {
            forgetTurnChanges(id)
            Task { await turnDiffs.sessionEnded(sessionId: id) }
        }
    }

    func turnChangesState(for sessionId: String) -> TurnChangesState {
        let latest = turnChanges[sessionId]
        if readingTurnDiffs.contains(sessionId) { return .reading(previous: latest) }
        if let error = turnDiffErrors[sessionId] { return .failed(error) }
        return latest.map(TurnChangesState.ready) ?? .none
    }

    /// The banner's diff summary opens the agent detail only while the session is live, since
    /// its diff is discarded at SessionEnd.
    func canShowChanges(sessionId: String) -> Bool {
        turnChanges[sessionId] != nil && isLive(sessionId)
    }

    private func isLive(_ sessionId: String) -> Bool {
        sessions.contains { $0.id == sessionId }
    }

    /// Called after the panel expands: `panelWillExpand` clears the selection.
    func showChanges(sessionId: String) {
        guard canShowChanges(sessionId: sessionId) else { return }
        panelTab = .agents
        selectedAgentID = sessionId
    }

    private func forgetTurnChanges(_ sessionId: String) {
        turnChanges[sessionId] = nil
        turnPrompts[sessionId] = nil
        turnDiffErrors[sessionId] = nil
        readingTurnDiffs.remove(sessionId)
    }

    private func finishTurnDiff(sessionId: String, at finishedAt: Date) async {
        defer { readingTurnDiffs.remove(sessionId) }
        do {
            let diff = try await turnDiffs.stopped(sessionId: sessionId)
            // The tracker drops the previous diff on Stop and keeps none after a SessionEnd
            // mid-diff, so the view mirrors what it stored: a stored diff can show patches.
            let stored = await turnDiffs.latestDiff(for: sessionId)
            if let diff { completions.attach(diff.summary, sessionId: sessionId) }
            guard isLive(sessionId) else { return }
            turnDiffErrors[sessionId] = nil
            if stored != turnChanges[sessionId]?.diff {
                turnChanges[sessionId] = stored.map {
                    TurnChanges(diff: $0, prompt: turnPrompts[sessionId], finishedAt: finishedAt)
                }
            }
        } catch {
            let reason = error.localizedDescription
            if isLive(sessionId) {
                turnChanges[sessionId] = nil
                turnDiffErrors[sessionId] = reason
            }
            Self.turnDiffLog.error(
                "Turn diff for \(sessionId, privacy: .public) failed: \(reason, privacy: .public)")
        }
    }
}
