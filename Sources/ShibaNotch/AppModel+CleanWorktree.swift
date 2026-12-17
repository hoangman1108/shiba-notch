import Foundation
import NotchCore

/// A linked worktree whose session ended. The reducer drops the session at SessionEnd, so this
/// keeps what "Clean worktree" needs once its PR merges, which is usually later.
struct EndedWorktree: Identifiable, Equatable {
    var id: String { git.worktreeRoot }
    let projectName: String
    let git: GitContext
    let endedAt: Date
}

struct CleanableWorktree: Equatable {
    let row: WorktreeRow
    let pr: SessionPR
}

extension AppModel {
    private static let maxEndedWorktrees = 20

    /// Ended worktrees to list: the cleanable ones, then those just cleaned this panel visit.
    var readyToClean: [EndedWorktree] {
        endedWorktrees.filter {
            cleanableWorktrees[$0.id] != nil || freedWorktrees.keys.contains($0.id)
        }
    }

    func noteEndedWorktree(for event: HookEvent, now: Date) {
        guard event.hookEventName == "SessionEnd", let git = gitContexts[event.cwd],
            git.isLinkedWorktree
        else { return }
        let ended = EndedWorktree(
            projectName: URL(fileURLWithPath: git.worktreeRoot).lastPathComponent,
            git: git, endedAt: now)
        endedWorktrees.removeAll { $0.id == ended.id }
        endedWorktrees.insert(ended, at: 0)
        endedWorktrees = Array(endedWorktrees.prefix(Self.maxEndedWorktrees))
        Task { await refreshCleanableWorktrees() }
    }

    /// Runs on SessionEnd and on every PR poll. Only a merged PR costs a worktree inspection.
    func refreshCleanableWorktrees() async {
        endedWorktrees.removeAll {
            !freedWorktrees.keys.contains($0.id)
                && !FileManager.default.fileExists(atPath: $0.git.worktreeRoot)
        }
        let listed = Set(endedWorktrees.map(\.id))
        cleanableWorktrees = cleanableWorktrees.filter { listed.contains($0.key) }
        for ended in endedWorktrees where !freedWorktrees.keys.contains(ended.id) {
            let cleanable = await cleanable(ended)
            // A removal or a newer SessionEnd may have landed during the await.
            guard !freedWorktrees.keys.contains(ended.id),
                endedWorktrees.contains(ended)
            else { continue }
            if cleanableWorktrees[ended.id] != cleanable {
                cleanableWorktrees[ended.id] = cleanable
            }
        }
    }

    func askCleanWorktree(_ worktree: CleanableWorktree) {
        cleaner.askRemoveMeasured(worktree.row)
    }

    func worktreeRemoved(path: String, freed: DiskUsage?) {
        guard endedWorktrees.contains(where: { $0.id == path }) else { return }
        cleanableWorktrees[path] = nil
        freedWorktrees[path] = freed
    }

    /// The "freed" rows last until the panel next opens.
    func clearFreedWorktrees() {
        endedWorktrees.removeAll { freedWorktrees.keys.contains($0.id) }
        for id in freedWorktrees.keys { cleanableWorktrees[id] = nil }
        freedWorktrees = [:]
    }

    private func cleanable(_ ended: EndedWorktree) async -> CleanableWorktree? {
        guard let prLookup, let repo = ended.git.repoSlug, let branch = ended.git.branch else {
            return nil
        }
        let pr: SessionPR
        do {
            guard let found = try await prLookup.pullRequest(repo: repo, branch: branch),
                found.state == .merged
            else { return nil }
            pr = found
        } catch {
            // PRLookup backs off after a failure; keep the last answer until it retries.
            return cleanableWorktrees[ended.id]
        }
        guard let row = await cleaner.worktreeRow(at: ended.git.worktreeRoot) else { return nil }
        let eligible = CleanWorktree.isEligible(
            sessionEnded: true, pr: .linked(pr), row: row, inUse: cleaner.isInUse(row))
        return eligible ? CleanableWorktree(row: row, pr: pr) : nil
    }
}
