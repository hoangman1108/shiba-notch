import Foundation
import NotchCore
import os

/// A session's latest turn diff with what the Changes header names: the prompt and its end.
struct TurnChanges: Equatable {
    let diff: TurnDiff
    let prompt: String?
    let finishedAt: Date
}

private struct FinishedTurn {
    let id = UUID()
    /// `AgentSession.turn`, which the Stop's completion carries too.
    let turn: Int
    let prompt: String?
    let at: Date
}

/// What the agent detail's Changes section has to show for one session.
enum TurnChangesState: Equatable {
    case none
    case reading(previous: TurnChanges?)
    case failed(String)
    case ready(TurnChanges)

    var isReading: Bool {
        if case .reading = self { return true }
        return false
    }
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
            // Read now: the next prompt can land while git still runs.
            let turn = FinishedTurn(
                turn: sessions.first { $0.id == event.sessionId }?.turn ?? 0,
                prompt: turnPrompts[event.sessionId], at: Date())
            readingTurnDiffs[event.sessionId] = turn.id
            Task { await finishTurnDiff(sessionId: event.sessionId, turn: turn) }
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
        if readingTurnDiffs[sessionId] != nil { return .reading(previous: latest) }
        if let error = turnDiffErrors[sessionId] { return .failed(error) }
        return latest.map(TurnChangesState.ready) ?? .none
    }

    /// The banner's diff summary and thumbnails open the agent detail only while the session
    /// is live, since its diff and captures are discarded at SessionEnd.
    func canShowChanges(sessionId: String) -> Bool {
        (turnChanges[sessionId] != nil || !captures(for: sessionId).isEmpty)
            && isLive(sessionId)
    }

    private func isLive(_ sessionId: String) -> Bool {
        sessions.contains { $0.id == sessionId }
    }

    /// Called after the panel expands: `panelWillExpand` clears the selection.
    func showChanges(sessionId: String) {
        guard canShowChanges(sessionId: sessionId) else { return }
        panelTab = .sessions
        selectedAgentID = sessionId
    }

    private func forgetTurnChanges(_ sessionId: String) {
        turnChanges[sessionId] = nil
        turnPrompts[sessionId] = nil
        turnDiffErrors[sessionId] = nil
        readingTurnDiffs[sessionId] = nil
    }

    /// Only the latest Stop's task writes the view state; an overlapped one would show
    /// `.none` or an older diff while the newer one still runs.
    private func finishTurnDiff(sessionId: String, turn: FinishedTurn) async {
        var isLatest: Bool { readingTurnDiffs[sessionId] == turn.id }
        defer { if isLatest { readingTurnDiffs[sessionId] = nil } }
        do {
            let diff = try await turnDiffs.stopped(sessionId: sessionId)
            // The tracker drops the previous diff on Stop and keeps none after a SessionEnd
            // mid-diff, so the view mirrors what it stored: a stored diff can show patches.
            let stored = await turnDiffs.latestDiff(for: sessionId)
            // An overtaken Stop of the same turn holds fewer edits than the one that ran after,
            // so it only fills a banner the later Stop has not (it may still fail).
            if let diff {
                completions.attach(
                    diff.summary, sessionId: sessionId, turn: turn.turn, replacing: isLatest)
            }
            guard isLatest, isLive(sessionId) else { return }
            turnDiffErrors[sessionId] = nil
            if stored != turnChanges[sessionId]?.diff {
                turnChanges[sessionId] = stored.map {
                    TurnChanges(diff: $0, prompt: turn.prompt, finishedAt: turn.at)
                }
            }
        } catch {
            let reason = error.localizedDescription
            if isLatest, isLive(sessionId) {
                turnChanges[sessionId] = nil
                turnDiffErrors[sessionId] = reason
            }
            Self.turnDiffLog.error(
                "Turn diff for \(sessionId, privacy: .public) failed: \(reason, privacy: .public)")
        }
    }
}
