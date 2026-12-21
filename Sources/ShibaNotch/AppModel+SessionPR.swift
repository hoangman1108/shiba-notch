import Foundation
import NotchCore

extension AppModel {
    /// Keyed by session id, for sessions whose cwd resolved to a git work tree.
    var sessionLinks: [String: SessionLink] {
        var links: [String: SessionLink] = [:]
        for session in sessions {
            guard let git = gitContexts[session.cwd] else { continue }
            links[session.id] = SessionLink.make(git: git, loaded: prs, lookups: prLookups)
        }
        return links
    }

    var gitPendingSessionIDs: Set<String> {
        Set(sessions.filter { !gitResolvedCwds.contains($0.cwd) }.map(\.id))
    }

    func refreshGitContext(for event: HookEvent) async {
        // The reducer already dropped the row; resolving now would re-add its cwd and run gh.
        guard event.hookEventName != "SessionEnd" else { return }
        await refreshGitContext(
            cwd: event.cwd, trigger: GitRefreshTrigger(hookEventName: event.hookEventName))
    }

    func refreshGitContext(cwd: String, trigger: GitRefreshTrigger) async {
        let context = await gitResolver.context(for: cwd, trigger: trigger)
        if gitContexts[cwd] != context { gitContexts[cwd] = context }
        if !gitResolvedCwds.contains(cwd) { gitResolvedCwds.insert(cwd) }
        if let context { await lookUpPR(for: context) }
    }

    func lookUpUnmatchedPRs() async {
        let contexts = Set(
            activeSessions.compactMap { gitContexts[$0.cwd] }.map(LookupTarget.init))
        for target in contexts {
            await lookUpPR(for: target.context)
        }
    }

    func connectCleaner() {
        cleaner.sessionPaths = { [weak self] in self?.liveSessionPaths ?? [] }
        cleaner.prLookup = { [weak self] in self?.prLookup }
        cleaner.onWorktreeRemoved = { [weak self] path, freed in
            self?.worktreeRemoved(path: path, freed: freed)
        }
    }

    /// Each live session's cwd and resolved worktree root, for the Cleaner's in-use check.
    var liveSessionPaths: [String] {
        sessions.flatMap { session in
            [session.cwd] + (gitContexts[session.cwd].map { [$0.worktreeRoot] } ?? [])
        }
    }

    func pruneGitContexts() {
        let live = Set(sessions.map(\.cwd))
        gitContexts = gitContexts.filter { live.contains($0.key) }
        gitResolvedCwds = gitResolvedCwds.intersection(live)
    }

    private func lookUpPR(for context: GitContext) async {
        guard let prLookup, let repo = context.repoSlug, let branch = context.branch,
            SessionPRMatcher.match(context, in: prs) == nil
        else { return }
        let key = SessionLink.lookupKey(repo: repo, branch: branch)
        let state: PRLinkState
        do {
            state = try await prLookup.pullRequest(repo: repo, branch: branch)
                .map(PRLinkState.linked) ?? .none
        } catch {
            state = .failed(error.localizedDescription)
        }
        if prLookups[key] != state { prLookups[key] = state }
    }
}

/// Sessions sharing a worktree share one lookup.
private struct LookupTarget: Hashable {
    let context: GitContext

    static func == (lhs: LookupTarget, rhs: LookupTarget) -> Bool {
        lhs.context.repoSlug == rhs.context.repoSlug && lhs.context.branch == rhs.context.branch
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(context.repoSlug)
        hasher.combine(context.branch)
    }
}
