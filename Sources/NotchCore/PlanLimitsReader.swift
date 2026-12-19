import Foundation

public enum ClaudeLimitsError: LocalizedError, Equatable {
    case cliNotFound
    case noReport

    public var errorDescription: String? {
        switch self {
        case .cliNotFound: "Could not find the `claude` command."
        case .noReport: "`claude` ended without reporting its plan limits."
        }
    }
}

/// Reads Claude's plan limits from the `claude` CLI's `get_usage` control request, the one
/// behind its `/usage` screen. No message is sent, so reading uses none of the limit.
public enum ClaudeLimitsReader {
    static let timeout: Duration = .seconds(30)
    private static let requestID = "plan-limits"

    /// No settings means no hooks, so this run never shows up as a session in the notch.
    static let arguments = [
        "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
        "--no-session-persistence", "--tools", "", "--strict-mcp-config", "--setting-sources", "",
    ]

    static let input = Data(
        """
        {"type":"control_request","request_id":"init","request":{"subtype":"initialize"}}
        {"type":"control_request","request_id":"\(requestID)",\
        "request":{"subtype":"get_usage","skip_behaviors":true}}

        """.utf8)

    /// Nil when the CLI has no plan limits to report: an API key, Bedrock, or a CLI too old to
    /// know the request. Throws when it ends without an answer.
    public static func read(
        executable: String, directory: URL, environment: [String: String], now: Date = Date()
    ) async throws -> AgentLimits? {
        let process = try ChatProcess.launch(
            executable: executable, arguments: arguments, directory: directory,
            environment: ChatCommand.cliEnvironment(
                environment, executable: executable, mode: .chat),
            input: input)
        let watchdog = Task {
            try await Task.sleep(for: timeout)
            await process.terminateAndWait()
        }
        defer { watchdog.cancel() }
        var report: Report?
        for await line in process.lines {
            if let found = parse(Data(line.utf8), now: now) { report = found }
        }
        _ = await process.exit()
        switch report {
        case .limits(let limits): return limits
        case .noPlanLimits: return nil
        case .unavailable, nil: throw ClaudeLimitsError.noReport
        }
    }

    enum Report: Equatable {
        case limits(AgentLimits)
        case noPlanLimits
        /// The plan has limits, but the CLI could not get them this time.
        case unavailable
    }

    private struct Reply: Decodable {
        let type: String
        let response: Response

        struct Response: Decodable {
            let requestID: String
            let response: Body?

            enum CodingKeys: String, CodingKey {
                case requestID = "request_id"
                case response
            }
        }

        struct Body: Decodable {
            let rateLimits: Limits?
            let hasPlanLimits: Bool?
            enum CodingKeys: String, CodingKey {
                case rateLimits = "rate_limits"
                case hasPlanLimits = "rate_limits_available"
            }
        }

        struct Limits: Decodable {
            let fiveHour: Window?
            let week: Window?
            enum CodingKeys: String, CodingKey {
                case fiveHour = "five_hour"
                case week = "seven_day"
            }
        }

        struct Window: Decodable {
            let utilization: Double?
            let resetsAt: String?
            enum CodingKeys: String, CodingKey {
                case utilization
                case resetsAt = "resets_at"
            }

            func window(_ kind: LimitWindow.Kind) -> LimitWindow? {
                guard let utilization, let resetsAt, let date = Self.date(resetsAt) else {
                    return nil
                }
                return LimitWindow(kind: kind, used: utilization, resetsAt: date)
            }

            /// The server writes some times with fractions of a second and some without.
            private static func date(_ text: String) -> Date? {
                (try? Date(text, strategy: .iso8601))
                    ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(
                        includingFractionalSeconds: true)))
            }
        }
    }

    /// Nil for a line that does not answer the request.
    static func parse(_ line: Data, now: Date) -> Report? {
        guard let reply = try? JSONDecoder().decode(Reply.self, from: line),
            reply.type == "control_response", reply.response.requestID == requestID
        else { return nil }
        guard let body = reply.response.response, body.hasPlanLimits != false else {
            return .noPlanLimits
        }
        guard let limits = body.rateLimits else {
            return body.hasPlanLimits == true ? .unavailable : .noPlanLimits
        }
        let read = AgentLimits(
            agent: .claude, fiveHour: limits.fiveHour?.window(.fiveHour),
            week: limits.week?.window(.week), readAt: now
        ).current(at: now)
        return read.map(Report.limits) ?? .noPlanLimits
    }
}

/// Reads Codex's plan limits from the newest report in its session files: Codex writes what the
/// server reported after every answer, so the numbers are as fresh as its last turn.
public enum CodexLimitsReader {
    /// The last report sits near the end of the file.
    static let tailBytes = 256 * 1024
    /// A fresh session has no report until its first answer, and an old one can be touched
    /// without a new report, so several files are compared.
    static let filesTried = 10

    public static func read(codexHome: URL, now: Date = Date()) -> AgentLimits? {
        let sessions = codexHome.appendingPathComponent("sessions", isDirectory: true)
        return newestSessions(in: sessions).prefix(filesTried)
            .compactMap { latest(in: FileTail.read($0, bytes: tailBytes)) }
            .max { $0.readAt < $1.readAt }?
            .current(at: now)
    }

    private static func newestSessions(in folder: URL) -> [URL] {
        let files = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        return (files?.compactMap { $0 as? URL } ?? [])
            .filter { $0.pathExtension == "jsonl" }
            .compactMap { url -> (URL, Date)? in
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                return values?.contentModificationDate.map { (url, $0) }
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    private struct Line: Decodable {
        let timestamp: String
        let payload: Payload

        struct Payload: Decodable {
            let rateLimits: Limits?
            enum CodingKeys: String, CodingKey { case rateLimits = "rate_limits" }
        }

        struct Limits: Decodable {
            let primary: Window?
            let secondary: Window?
        }

        struct Window: Decodable {
            let usedPercent: Double
            let windowMinutes: Int
            let resetsAt: TimeInterval
            enum CodingKeys: String, CodingKey {
                case usedPercent = "used_percent"
                case windowMinutes = "window_minutes"
                case resetsAt = "resets_at"
            }
        }
    }

    private static let marker = Data(#""rate_limits":{"#.utf8)
    private static let fiveHourMinutes = 300
    private static let weekMinutes = 10_080

    static func latest(in data: Data) -> AgentLimits? {
        for line in data.split(separator: UInt8(ascii: "\n")).reversed() {
            guard line.range(of: marker) != nil,
                let decoded = try? JSONDecoder().decode(Line.self, from: Data(line)),
                let limits = decoded.payload.rateLimits
            else { continue }
            let windows = [limits.primary, limits.secondary].compactMap(\.self)
            let found = AgentLimits(
                agent: .codex,
                fiveHour: window(.fiveHour, minutes: fiveHourMinutes, in: windows),
                week: window(.week, minutes: weekMinutes, in: windows),
                readAt: (try? Date(
                    decoded.timestamp,
                    strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
                    ?? .distantPast)
            if !found.windows.isEmpty { return found }
        }
        return nil
    }

    /// Matched by length: which of primary and secondary is the week depends on the plan.
    private static func window(
        _ kind: LimitWindow.Kind, minutes: Int, in windows: [Line.Window]
    ) -> LimitWindow? {
        windows.first { $0.windowMinutes == minutes }.flatMap {
            LimitWindow(
                kind: kind, used: $0.usedPercent,
                resetsAt: Date(timeIntervalSince1970: $0.resetsAt))
        }
    }
}

enum FileTail {
    /// Empty when the file cannot be read.
    static func read(_ url: URL, bytes: Int) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return Data() }
        let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        guard (try? handle.seek(toOffset: start)) != nil else { return Data() }
        return (try? handle.readToEnd()) ?? Data()
    }
}
