import Foundation
import NotchCore
import os

extension AppModel {
    nonisolated private static let captureLog = Logger(
        subsystem: "dev.shiba.notch", category: "before-after")

    /// Captures run in tasks: one takes 0.4 to 5 s and the hook server answers a hook only
    /// after `handle` returns, which would hold Claude's turn.
    func trackCaptures(for event: HookEvent, now: Date) {
        let sessionId = event.sessionId
        switch event.hookEventName {
        case "UserPromptSubmit":
            guard beforeCaptures[sessionId] == nil,
                  turnCaptures.openTurn(for: sessionId) == nil
            else { return }
            let prompt = event.prompt
            let root = projectRoot(for: event.cwd)
            beforeCaptures[sessionId] = Task {
                await captureBefore(sessionId: sessionId, prompt: prompt, root: root)
                beforeCaptures[sessionId] = nil
            }
        case "Stop":
            let pending = beforeCaptures[sessionId]
            let root = projectRoot(for: event.cwd)
            Task {
                await pending?.value
                await captureAfter(sessionId: sessionId, root: root, stoppedAt: now)
            }
        case "SessionEnd":
            forgetCaptures(sessionIds: [sessionId])
        default:
            break
        }
    }

    func forgetCaptures(sessionIds: some Sequence<String>) {
        for id in sessionIds {
            beforeCaptures.removeValue(forKey: id)?.cancel()
            turnCaptures.sessionEnded(id)
        }
    }

    func captures(for sessionId: String) -> [TurnCapture] {
        turnCaptures.turns(for: sessionId)
    }

    /// The Finished banner's thumbnails: only the pair of the turn that banner is about.
    func capturePair(for completion: Completion) -> TurnCapture? {
        turnCaptures.pair(for: completion.sessionId, stoppedAt: completion.finishedAt)
    }

    private func isLive(session sessionId: String) -> Bool {
        sessions.contains { $0.id == sessionId }
    }

    /// Adds the PNG's path to the session's message draft; Claude reads the file from there.
    func attachToReply(_ file: URL, sessionId: String) {
        let draft = replyDrafts[sessionId] ?? ""
        let separator = draft.isEmpty || draft.hasSuffix(" ") ? "" : " "
        replyDrafts[sessionId] = draft + separator + "Screenshot: \(file.path)"
    }

    private func projectRoot(for cwd: String) -> String {
        gitContexts[cwd]?.worktreeRoot ?? cwd
    }

    private func captureBefore(sessionId: String, prompt: String?, root: String) async {
        guard let url = await resolveURL(sessionId: sessionId, prompt: prompt, root: root),
              !Task.isCancelled,
              let turn = turnCaptures.begin(
                  sessionId: sessionId, url: url, prompt: prompt, at: Date())
        else { return }
        await capture(url, slot: .before, sessionId: sessionId, turn: turn)
    }

    /// A server started during the turn still gets an After, next to a Before that says why
    /// it is missing.
    private func captureAfter(sessionId: String, root: String, stoppedAt: Date) async {
        // The session may have ended while this waited on its Before.
        guard isLive(session: sessionId) else { return }
        if turnCaptures.openTurn(for: sessionId) == nil {
            guard let url = await resolveURL(sessionId: sessionId, prompt: nil, root: root),
                  turnCaptures.begin(
                      sessionId: sessionId, url: url, prompt: turnPrompts[sessionId],
                      at: Date(), before: .failed("No server when the prompt was sent")) != nil,
                  isLive(session: sessionId)
            else { return }
        }
        guard let turn = turnCaptures.finish(sessionId: sessionId, at: stoppedAt) else { return }
        await capture(turn.url, slot: .after, sessionId: sessionId, turn: turn.id)
        await diff(sessionId: sessionId, turn: turn.id)
    }

    private func resolveURL(sessionId: String, prompt: String?, root: String) async -> URL? {
        let listeners = await Task.detached { ListeningPorts().listeners() }.value
        return DevServerURL.choose(
            prompt: prompt, remembered: turnCaptures.lastURL(for: sessionId),
            listeners: listeners, projectRoot: root)
    }

    private func capture(_ url: URL, slot: CaptureSlot, sessionId: String, turn: UUID) async {
        let result: Result<PageCapture, CaptureFailure>
        do {
            let page = try await snapshotter.capture(url)
            result = .success(PageCapture(
                png: page.png, finalURL: page.finalURL, statusCode: page.statusCode,
                isComplete: page.isComplete))
        } catch {
            result = .failure(CaptureFailure(error.message))
            Self.captureLog.error(
                "Capture of port \(url.port ?? 0) failed: \(error.message, privacy: .public)")
        }
        do {
            try turnCaptures.record(
                result, slot: slot, sessionId: sessionId, turn: turn, at: Date())
        } catch {
            Self.captureLog.error("Saving a capture failed: \(error.localizedDescription)")
            try? turnCaptures.record(
                .failure(CaptureFailure("Could not save the capture")), slot: slot,
                sessionId: sessionId, turn: turn, at: Date())
        }
    }

    private func diff(sessionId: String, turn id: UUID) async {
        guard let turn = turnCaptures.turns(for: sessionId).first(where: { $0.id == id }),
              let before = turn.before.shot?.file, let after = turn.after?.shot?.file
        else { return }
        let differ = pixelDiff
        let result = await Task.detached { () -> Result<PixelDiffResult, PixelDiffError> in
            guard let old = try? Data(contentsOf: before), let new = try? Data(contentsOf: after)
            else { return .failure(.unreadableImage) }
            do throws(PixelDiffError) {
                return .success(try differ.compare(before: old, after: new))
            } catch {
                return .failure(error)
            }
        }.value
        do {
            try turnCaptures.recordDiff(result, sessionId: sessionId, turn: id)
        } catch {
            Self.captureLog.error(
                "Saving the changes overlay failed: \(error.localizedDescription)")
        }
    }
}
