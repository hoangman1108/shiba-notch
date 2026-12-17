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
    /// no live session. Anything unknown keeps the worktree; "no upstream" and "upstream gone"
    /// do not prove the commits are on the remote, so they keep it too.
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
        if let reason = unpushedReason(row.unpushed) { reasons.append(reason) }
        if let reason = prReason(row.pr, hasBranch: row.entry.branch != nil) {
            reasons.append(reason)
        }
        if inUse { reasons.append(.sessionActive) }
        return reasons.isEmpty ? .safe : .kept(reasons)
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
