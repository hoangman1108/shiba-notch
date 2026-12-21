import Foundation

/// One `~/.claude/sessions/<pid>.json`, which Claude Code keeps for each running session. The
/// format is undocumented (seen in 2.1.301 and 2.1.353), so only what a row needs is required.
public struct LiveSession: Decodable, Sendable, Equatable {
    public let pid: Int32
    public let sessionId: String
    public let cwd: String
    public var kind: String?
    public var name: String?
    public var status: String?
    /// What a `waiting` status waits for, such as "permission prompt".
    public var waitingFor: String?
    /// The process's start as `ctime` prints it, in UTC. A reused pid has another one.
    public var procStart: String?
    /// Milliseconds since 1970, as are the other times.
    public var startedAt: Double?
    public var statusUpdatedAt: Double?
    public var entrypoint: String?
    public var hostSessionId: String?
    public var messagingSocketPath: String?

    /// Nil for a status that says nothing about the turn, such as an open settings dialog.
    var phase: AgentPhase? {
        switch (status, waitingFor) {
        case ("busy", _): .working
        case ("idle", _), ("shell", _): .idle
        case ("waiting", "permission prompt"): .waitingForApproval
        case ("waiting", "input needed"): .needsInput
        default: nil
        }
    }
    /// `claude -p` also calls itself interactive. The app runs it for limits and chats.
    var isUserSession: Bool { kind == "interactive" && entrypoint != "sdk-cli" }
    var startDate: Date? { startedAt.map(Self.date) }
    var statusDate: Date? { statusUpdatedAt.map(Self.date) }

    private static func date(milliseconds: Double) -> Date {
        Date(timeIntervalSince1970: milliseconds / 1000)
    }
}

/// What the sessions folder says at one moment. Sessions it does not mention may still run: an
/// old Claude Code and Codex write no file.
public struct LiveSessionScan: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public let session: LiveSession
        public let focus: FocusTarget

        public init(session: LiveSession, focus: FocusTarget = FocusTarget()) {
            self.session = session
            self.focus = focus
        }
    }

    public var running: [String: Entry]
    /// Sessions whose file outlived the process: it crashed or was killed.
    public var crashed: Set<String>

    public init(running: [String: Entry] = [:], crashed: Set<String> = []) {
        self.running = running
        self.crashed = crashed
    }
}

public struct LiveSessionReader: Sendable {
    public typealias Presence = @Sendable (Int32) -> ProcessInspector.Presence
    public typealias Environment = @Sendable (Int32) -> [String: String]

    /// What the hook script reads for a terminal session; see `add_focus` in `notch-hook.sh`.
    public static let terminalVariables: Set = ["TERM_PROGRAM", "__CFBundleIdentifier", "TMUX_PANE"]
    /// `procStart` has whole seconds.
    static let startTolerance: TimeInterval = 2

    private let folder: URL
    private let presence: Presence
    private let environment: Environment

    public init(
        folder: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/sessions"),
        presence: @escaping Presence = ProcessInspector.presence,
        environment: @escaping Environment = {
            ProcessInspector.environment(of: $0, names: Self.terminalVariables)
        }
    ) {
        self.folder = folder
        self.presence = presence
        self.environment = environment
    }

    /// Skips files it cannot read: a changed format must leave the hooks' rows as they are.
    public func scan() -> LiveSessionScan {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)) ?? []
        var scan = LiveSessionScan()
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                let session = try? JSONDecoder().decode(LiveSession.self, from: data)
            else { continue }
            if isRunning(session) {
                scan.running[session.sessionId] = .init(session: session, focus: focus(of: session))
            } else {
                scan.crashed.insert(session.sessionId)
            }
        }
        // A resumed session has a new file beside the one its crash left behind.
        scan.crashed.subtract(scan.running.keys)
        return scan
    }

    private func isRunning(_ session: LiveSession) -> Bool {
        switch presence(session.pid) {
        case .gone: return false
        case .running(let startedAt):
            guard let startedAt, let recorded = session.procStart.flatMap(Self.parseStart) else {
                return true
            }
            return abs(startedAt.timeIntervalSince(recorded)) <= Self.startTolerance
        }
    }

    private func focus(of session: LiveSession) -> FocusTarget {
        var focus = FocusTarget(
            hostSessionId: session.hostSessionId, entrypoint: session.entrypoint,
            messagingSocket: session.messagingSocketPath)
        guard session.entrypoint != SessionFocuser.desktopEntrypoint else { return focus }
        let variables = environment(session.pid)
        focus.termProgram = variables["TERM_PROGRAM"]
        focus.appBundleId = variables["__CFBundleIdentifier"]
        focus.tmuxPane = variables["TMUX_PANE"]
        return focus
    }

    static func parseStart(_ text: String) -> Date? {
        var parts = tm()
        guard strptime(text, "%a %b %e %H:%M:%S %Y", &parts) != nil else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(timegm(&parts)))
    }
}
