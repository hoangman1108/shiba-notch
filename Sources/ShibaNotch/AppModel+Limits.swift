import Foundation
import NotchCore
import os

extension AppModel {
    private static let limitsInterval: Duration = .seconds(5 * 60)
    /// With no session running the limits barely move, so they are read less often.
    private static let idleLimitsAge: TimeInterval = 30 * 60
    /// A failed read keeps the last numbers this long.
    private static let staleLimitsAge: TimeInterval = 60 * 60
    private static let tokenRefreshEvents: Set = ["SessionStart", "UserPromptSubmit", "Stop"]
    nonisolated private static let limitsLog = Logger(
        subsystem: "dev.shiba.notch", category: "limits")

    func startLimitsPolling() {
        limitsTask?.cancel()
        limitsTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshLimits()
                do {
                    try await Task.sleep(for: Self.limitsInterval)
                } catch {
                    return
                }
            }
        }
    }

    private func refreshLimits() async {
        let now = Date()
        let age = limitsReadAt.map { now.timeIntervalSince($0) } ?? .infinity
        guard !activeSessions.isEmpty || age >= Self.idleLimitsAge else {
            planLimits = planLimits.compactMap { $0.current(at: now) }
            return
        }
        limitsReadAt = now
        async let claude = Self.readClaudeLimits()
        async let codex = Task.detached(priority: .utility) {
            CodexLimitsReader.read(codexHome: ChatModelCatalog.codexHome)
        }.value
        let read = await (claude: claude, codex: codex)
        guard !Task.isCancelled else { return }
        let kept = planLimits.first { $0.agent == .claude }
            .flatMap { now.timeIntervalSince($0.readAt) < Self.staleLimitsAge ? $0 : nil }
        let claudeLimits: AgentLimits? =
            switch read.claude {
            case .success(let limits): limits
            case .failure: kept
            }
        planLimits = [claudeLimits, read.codex].compactMap { $0?.current(at: Date()) }
        offerLimitAlert()
    }

    private nonisolated static func readClaudeLimits() async -> Result<AgentLimits?, any Error> {
        guard let claude = await ChatExecutableLocator.locate(ChatAgent.claude.executableName)
        else { return .failure(ClaudeLimitsError.cliNotFound) }
        do {
            return .success(try await ClaudeLimitsReader.read(
                executable: claude, directory: FileManager.default.temporaryDirectory,
                environment: ProcessInfo.processInfo.environment))
        } catch {
            limitsLog.error(
                "Could not read Claude's limits: \(error.localizedDescription, privacy: .public)")
            return .failure(error)
        }
    }

    /// Left for the next read while the panel is open, which shows the limits already, or while
    /// a banner that ranks higher would cover it for its whole time.
    private func offerLimitAlert() {
        guard !isPanelExpanded() else { return }
        let working = Dictionary(
            sessions.filter { $0.phase == .working }.map { ($0.agent, 1) }, uniquingKeysWith: +)
        guard let alert = LimitAlert.next(
            in: planLimits, announced: announcedLimits, working: working),
            NotchBanner.current(
                approvals: approvals, completions: completions, alertsEnabled: alertsEnabled,
                limitAlert: alert) == .limit(alert)
        else { return }
        announcedLimits.insert(alert.key)
        limitAlert = alert
        onNewBanner?()
        limitAlertTask?.cancel()
        limitAlertTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(LimitAlert.displaySeconds))
            } catch {
                return
            }
            self?.dismissLimitAlert()
        }
    }

    func dismissLimitAlert() {
        limitAlertTask?.cancel()
        guard let current = limitAlert else { return }
        let wasShowing = banner == .limit(current)
        limitAlert = nil
        // Clearing collapses the notch, which would take the keyboard from a covering approval.
        if wasShowing { onBannerCleared?() }
    }

    /// The window the header shows at any level; the wings show it only from the warning step.
    var fullestLimit: AgentLimitWindow? {
        PlanLimits.ringWindow(in: planLimits, running: Set(activeSessions.map(\.agent)))
    }

    func showSessionsTab() {
        selectedAgentID = nil
        panelTab = .sessions
    }

    func refreshTokens(for event: HookEvent) async {
        guard Self.tokenRefreshEvents.contains(event.hookEventName),
            let session = sessions.first(where: { $0.id == event.sessionId }),
            let path = session.transcriptPath
        else { return }
        let total = await tokenCounter.total(transcriptAt: path, agent: session.agent)
        guard sessions.contains(where: { $0.id == session.id }) else { return }
        if sessionTokens[session.id] != total { sessionTokens[session.id] = total }
    }

    /// Drops the counts of sessions that are gone.
    func pruneTokens(keeping live: [AgentSession]) {
        let ids = Set(live.map(\.id))
        sessionTokens = sessionTokens.filter { ids.contains($0.key) }
        let paths = Set(live.compactMap(\.transcriptPath))
        Task { await tokenCounter.retain(transcripts: paths) }
    }
}
