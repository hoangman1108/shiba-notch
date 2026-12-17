import Foundation

/// Who sent a `shiba` request: the Claude Code session id when the CLI ran inside one
/// (`CLAUDE_CODE_SESSION_ID`, the same id hooks report), and the directory it ran in.
public struct AgentOrigin: Sendable, Equatable {
    public let sessionId: String?
    public let cwd: String

    public init(sessionId: String?, cwd: String) {
        self.sessionId = sessionId
        self.cwd = cwd
    }
}

/// A request to one of the `shiba` routes, checked but with its files not yet copied.
public enum AgentPost: Sendable, Equatable {
    /// `before` is nil for an After-only proof.
    case proof(origin: AgentOrigin, before: String?, after: String, title: String?, url: URL?)
    case notify(origin: AgentOrigin, title: String, body: String?, project: String?)
    case files(origin: AgentOrigin, paths: [String])

    public var origin: AgentOrigin {
        switch self {
        case let .proof(origin, _, _, _, _), let .notify(origin, _, _, _),
            let .files(origin, _):
            origin
        }
    }

    /// The paths whose files the server copies before handing the request to the app.
    public var paths: [String] {
        switch self {
        case let .proof(_, before, after, _, _): [before, after].compactMap(\.self)
        case .notify: []
        case let .files(_, paths): paths
        }
    }
}

public struct AgentPostError: Error, Equatable, Sendable, CustomStringConvertible {
    public let description: String
}

/// Parses the JSON bodies `hooks/shiba` posts to `/proof`, `/notify` and `/files`.
public enum AgentPostParser {
    public static let maxTitleLength = 200
    public static let maxBodyLength = 2_000

    private struct Body: Decodable {
        let sessionId: String?
        let cwd: String?
        let before: String?
        let after: String?
        let title: String?
        let body: String?
        let project: String?
        let url: String?
        let files: [String]?

        enum CodingKeys: String, CodingKey {
            case sessionId = "session_id"
            case cwd, before, after, title, body, project, url, files
        }
    }

    public static func parse(route: String, body data: Data) throws(AgentPostError) -> AgentPost {
        let body: Body
        do {
            body = try JSONDecoder().decode(Body.self, from: data)
        } catch {
            throw AgentPostError(description: "invalid JSON: \(error.localizedDescription)")
        }
        let origin = try origin(of: body)
        switch route {
        case "/proof": return try proof(body, origin: origin)
        case "/notify": return try notify(body, origin: origin)
        case "/files": return try files(body, origin: origin)
        default: throw AgentPostError(description: "no agent route \(route)")
        }
    }

    private static func origin(of body: Body) throws(AgentPostError) -> AgentOrigin {
        guard let cwd = body.cwd, cwd.hasPrefix("/") else {
            throw AgentPostError(description: "cwd must be an absolute path")
        }
        let session = body.sessionId.flatMap { $0.isEmpty ? nil : $0 }
        return AgentOrigin(sessionId: session, cwd: cwd)
    }

    private static func proof(_ body: Body, origin: AgentOrigin) throws(AgentPostError)
        -> AgentPost
    {
        guard let after = body.after, !after.isEmpty else {
            throw AgentPostError(description: "a proof needs an after image")
        }
        var url: URL?
        if let raw = body.url, !raw.isEmpty {
            guard let parsed = URL(string: raw), ["http", "https"].contains(parsed.scheme)
            else { throw AgentPostError(description: "url must be http or https: \(raw)") }
            url = parsed
        }
        let title = try text(body.title, field: "title", limit: maxTitleLength)
        let before = body.before.flatMap { $0.isEmpty ? nil : $0 }
        return .proof(origin: origin, before: before, after: after, title: title, url: url)
    }

    private static func notify(_ body: Body, origin: AgentOrigin) throws(AgentPostError)
        -> AgentPost
    {
        guard let title = try text(body.title, field: "title", limit: maxTitleLength) else {
            throw AgentPostError(description: "notify needs a title")
        }
        return .notify(
            origin: origin, title: title,
            body: try text(body.body, field: "body", limit: maxBodyLength),
            project: try text(body.project, field: "project", limit: maxTitleLength))
    }

    private static func files(_ body: Body, origin: AgentOrigin) throws(AgentPostError)
        -> AgentPost
    {
        let paths = (body.files ?? []).filter { !$0.isEmpty }
        guard !paths.isEmpty else { throw AgentPostError(description: "no files given") }
        guard paths.count <= AgentFileStore.maxFiles else {
            throw AgentPostError(
                description: "\(paths.count) files; at most \(AgentFileStore.maxFiles) at once")
        }
        return .files(origin: origin, paths: paths)
    }

    /// Trimmed; nil when absent or blank, an error when too long.
    private static func text(_ value: String?, field: String, limit: Int)
        throws(AgentPostError) -> String?
    {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
            !trimmed.isEmpty
        else { return nil }
        guard trimmed.count <= limit else {
            throw AgentPostError(description: "\(field) is longer than \(limit) characters")
        }
        return trimmed
    }
}

/// Which live session a `shiba` request belongs to.
public enum AgentSessionMatcher {
    /// The session with the request's id; else the live session whose cwd (or worktree root)
    /// is the deepest folder containing the request's cwd, the most recently active on a tie;
    /// else nil.
    public static func match(
        _ origin: AgentOrigin, sessions: [AgentSession], worktreeRoots: [String: String] = [:]
    ) -> AgentSession? {
        let live = sessions.filter { $0.phase != .ended }
        if let id = origin.sessionId, let exact = live.first(where: { $0.id == id }) {
            return exact
        }
        let target = normalized(origin.cwd)
        var best: (session: AgentSession, depth: Int)?
        for session in live {
            let folders = [session.cwd, worktreeRoots[session.cwd]].compactMap(\.self)
            let depths = folders.map(normalized).filter { contains($0, target) }.map(\.count)
            guard let depth = depths.max() else { continue }
            if let current = best,
                (current.depth, current.session.lastEventAt) >= (depth, session.lastEventAt)
            {
                continue
            }
            best = (session, depth)
        }
        return best?.session
    }

    private static func normalized(_ path: String) -> String {
        let standard = (path as NSString).standardizingPath
        return standard == "/" ? standard : standard.trimmingSuffix("/")
    }

    private static func contains(_ folder: String, _ path: String) -> Bool {
        path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
