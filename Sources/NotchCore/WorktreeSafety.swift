import Foundation

public enum KeepReason: Sendable, Equatable {
    case detached
    case locked
    case prunable
    case dirty(Int)
    case statusUnknown
    case unpushed(Int)
    case noUpstream
    case upstreamGone
    case unpushedUnknown
    case prOpen
    case noPR
    case prUnknown
    case sessionActive

    public var label: String {
        switch self {
        case .detached: "detached HEAD"
        case .locked: "locked"
        case .prunable: "folder missing"
        case let .dirty(files): files == 1 ? "dirty: 1 file" : "dirty: \(files) files"
        case .statusUnknown: "status unknown"
        case let .unpushed(commits): "\(commits) unpushed"
        case .noUpstream: "no upstream"
        case .upstreamGone: "upstream gone"
        case .unpushedUnknown: "unpushed unknown"
        case .prOpen: "PR open"
        case .noPR: "no PR"
        case .prUnknown: "PR unknown"
        case .sessionActive: "session active"
        }
    }
}

public enum WorktreeVerdict: Sendable, Equatable {
    case safe
    case kept([KeepReason])

    public var isSafe: Bool { self == .safe }
}

public enum WorktreeSafety {
    /// Safe only when every condition is proven: PR merged or closed, clean, nothing unpushed,
    /// no live session. Anything unknown keeps the worktree, and so does "no upstream". "Upstream
    /// gone" keeps it unless HEAD is the merged or closed PR's recorded head commit.
    public static func verdict(for row: WorktreeRow, inUse: Bool) -> WorktreeVerdict {
        var reasons: [KeepReason] = []
        if row.entry.isDetached || row.entry.branch == nil { reasons.append(.detached) }
        if row.entry.isLocked { reasons.append(.locked) }
        if row.entry.isPrunable { reasons.append(.prunable) }
        switch row.dirtyFiles {
        case nil: reasons.append(.statusUnknown)
        case let files? where files > 0: reasons.append(.dirty(files))
        default: break
        }
        if let reason = unpushedReason(row.unpushed), !isPRHead(row, reason: reason) {
            reasons.append(reason)
        }
        if let reason = prReason(row.pr, hasBranch: row.entry.branch != nil) {
            reasons.append(reason)
        }
        if inUse { reasons.append(.sessionActive) }
        return reasons.isEmpty ? .safe : .kept(reasons)
    }

    /// GitHub deletes a merged PR's branch, leaving the upstream gone. When HEAD is exactly the
    /// head commit GitHub recorded for that merged or closed PR, every commit is on GitHub.
    private static func isPRHead(_ row: WorktreeRow, reason: KeepReason) -> Bool {
        guard reason == .upstreamGone, let head = row.entry.head,
            let recorded = finishedPR(row.pr)?.headRefOid
        else { return false }
        return head == recorded
    }

    private static func finishedPR(_ state: WorktreePRState) -> SessionPR? {
        switch state {
        case let .merged(pr), let .closed(pr): pr
        case .open, .none, .notApplicable, .unknown: nil
        }
    }

    private static func unpushedReason(_ state: UnpushedState) -> KeepReason? {
        switch state {
        case .count(0): nil
        case let .count(commits): .unpushed(commits)
        case .noUpstream: .noUpstream
        case .upstreamGone: .upstreamGone
        case .unknown: .unpushedUnknown
        // Detached HEAD is already a reason of its own.
        case .notApplicable: nil
        }
    }

    private static func prReason(_ state: WorktreePRState, hasBranch: Bool) -> KeepReason? {
        switch state {
        case .merged, .closed: nil
        case .open: .prOpen
        case .none: .noPR
        case .unknown: .prUnknown
        // A non-GitHub origin; detached HEAD already has a reason of its own.
        case .notApplicable: hasBranch ? .noPR : nil
        }
    }
}

public enum WorktreeUsage {
    /// A session counts when its cwd or its resolved worktree root is the worktree or sits
    /// inside it. Both are checked because the git context arrives only after a hook event.
    public static func isInUse(
        _ worktree: String, sessionPaths: [String], fileSystem: any FileSystem
    ) -> Bool {
        let root = canonical(worktree, fileSystem)
        return sessionPaths.contains { path in
            let session = canonical(path, fileSystem)
            return session == root || session.hasPrefix(root + "/")
        }
    }

    private static func canonical(_ path: String, _ fileSystem: any FileSystem) -> String {
        CacheCatalog.normalized(fileSystem.resolvingSymlinks(path))
    }
}
