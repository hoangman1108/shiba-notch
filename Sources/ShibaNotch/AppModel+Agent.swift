import Foundation
import NotchCore

/// What the `shiba` CLI sends: proofs for the Before/After viewer, notices for the Finished
/// banner, files for the Inbox, and requests for a Simulator screenshot.
extension AppModel {
    func makeAgentRoutes() -> AgentRoutes {
        let store = agentFiles
        return AgentRoutes(store: store) { [weak self] delivery in
            guard let self else {
                if let file = delivery.files.first { store.remove(folderOf: file.file) }
                return AgentReceipt(sessionId: nil, shownAs: .files)
            }
            return await self.deliver(delivery)
        }
    }

    func makeSimulatorRoute() -> SimulatorRoute {
        SimulatorRoute(
            shownDevice: { [weak self] in await self?.simulator.device?.udid },
            taken: { [weak self] device, file in
                await self?.simulator.agentSaved(file, of: device)
            })
    }

    func deliver(_ delivery: AgentDelivery) -> AgentReceipt {
        let origin = delivery.post.origin
        let roots = gitContexts.mapValues(\.worktreeRoot)
        let session = AgentSessionMatcher.match(origin, sessions: sessions, worktreeRoots: roots)
        let now = delivery.receivedAt
        switch delivery.post {
        case let .proof(_, before, _, title, url):
            guard let session, let after = delivery.files.last else {
                addFilesCard(delivery.files, title: title, session: nil, cwd: origin.cwd, at: now)
                return AgentReceipt(sessionId: nil, shownAs: .files)
            }
            let proof = TurnCapture.proof(
                before: before == nil ? nil : delivery.files.first, after: after, title: title,
                url: url, receivedAt: now)
            if let dropped = turnCaptures.addProof(proof, sessionId: session.id) {
                discardAgentImages(of: dropped)
            }
            if proof.hasPair {
                Task { await self.diff(sessionId: session.id, turn: proof.id) }
            }
            return AgentReceipt(sessionId: session.id, shownAs: .proof)
        case let .notify(_, title, body, project):
            present(
                AgentNotice.completion(
                    title: title, body: body, project: project, session: session,
                    cwd: origin.cwd, now: now),
                now: now)
            return AgentReceipt(sessionId: session?.id, shownAs: .notice)
        case .files:
            addFilesCard(delivery.files, title: nil, session: session, cwd: origin.cwd, at: now)
            return AgentReceipt(sessionId: session?.id, shownAs: .files)
        }
    }

    func closeFilesCard(id: UUID) {
        guard let card = agentFileCards.remove(id: id) else { return }
        discardAgentFiles(card.files)
    }

    /// Attach to reply only works while the session the files came from is live.
    func canAttach(_ card: AgentFilesCard) -> Bool {
        guard let id = card.sessionId else { return false }
        return sessions.contains { $0.id == id }
    }

    func discardAgentImages(of proof: TurnCapture) {
        guard !keepAgentFiles, let file = proof.after?.shot?.file else { return }
        agentFiles.remove(folderOf: file)
    }

    private func discardAgentFiles(_ files: [StoredAgentFile]) {
        guard !keepAgentFiles, let file = files.first else { return }
        agentFiles.remove(folderOf: file.file)
    }

    private func addFilesCard(
        _ files: [StoredAgentFile], title: String?, session: AgentSession?, cwd: String, at: Date
    ) {
        let card = AgentFilesCard(
            sessionId: session?.id,
            project: session?.projectName ?? URL(fileURLWithPath: cwd).lastPathComponent,
            title: title, files: files, receivedAt: at)
        if let dropped = agentFileCards.add(card) { discardAgentFiles(dropped.files) }
    }
}
