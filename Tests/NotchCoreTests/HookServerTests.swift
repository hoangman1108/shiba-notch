import Darwin
import Foundation
import Testing

@testable import NotchCore

private struct RawResponse {
    let status: Int
    let body: Data
    var text: String { String(decoding: body, as: UTF8.self) }
}

private struct ClientError: Error, CustomStringConvertible {
    let description: String
}

private enum UnixClient {
    static func connectSocket(_ path: String) throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw ClientError(description: "socket() failed") }
        var noSigPipe: Int32 = 1
        setsockopt(
            descriptor,
            SOL_SOCKET,
            SO_NOSIGPIPE,
            &noSigPipe,
            socklen_t(MemoryLayout<Int32>.size)
        )
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            close(descriptor)
            throw ClientError(description: "connect(\(path)) failed: errno \(errno)")
        }
        return descriptor
    }

    static func write(_ data: Data, to descriptor: Int32) throws {
        var offset = 0
        while offset < data.count {
            let written = data[offset...].withUnsafeBytes {
                Darwin.write(descriptor, $0.baseAddress, $0.count)
            }
            guard written > 0 else {
                throw ClientError(description: "write failed: errno \(errno)")
            }
            offset += written
        }
    }

    static func readAll(_ descriptor: Int32) -> Data {
        var result = Data()
        var chunk = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(descriptor, &chunk, chunk.count)
            guard count > 0 else { return result }
            result.append(contentsOf: chunk[0..<count])
        }
    }

    /// Blocking I/O runs on a Dispatch thread: parked on the cooperative pool it would starve the
    /// server's own tasks once enough tests run in parallel.
    static func send(_ raw: Data, to path: String) async throws -> RawResponse {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(
                    with: Result {
                        let descriptor = try connectSocket(path)
                        defer { close(descriptor) }
                        try write(raw, to: descriptor)
                        return try parse(readAll(descriptor))
                    }
                )
            }
        }
    }

    static func sendHalfClosed(_ raw: Data, to path: String) async throws -> RawResponse {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(
                    with: Result {
                        let descriptor = try connectSocket(path)
                        defer { close(descriptor) }
                        try write(raw, to: descriptor)
                        shutdown(descriptor, SHUT_WR)
                        return try parse(readAll(descriptor))
                    }
                )
            }
        }
    }

    static func request(_ method: String, _ target: String, body: String = "", to path: String)
        async throws -> RawResponse
    {
        let head =
            "\(method) \(target) HTTP/1.1\r\nHost: localhost\r\n"
            + "Content-Length: \(body.utf8.count)\r\n\r\n"
        return try await send(Data((head + body).utf8), to: path)
    }

    static func parse(_ data: Data) throws -> RawResponse {
        guard let split = data.range(of: Data("\r\n\r\n".utf8)) else {
            throw ClientError(description: "no response head in \(data.count) bytes")
        }
        let head = String(decoding: data[..<split.lowerBound], as: UTF8.self)
        let parts = head.split(separator: " ")
        guard parts.count >= 2, let status = Int(parts[1]) else {
            throw ClientError(description: "bad status line: \(head)")
        }
        return RawResponse(status: status, body: Data(data[split.upperBound...]))
    }
}

private actor EventLog {
    private(set) var events: [HookEvent] = []
    func append(_ event: HookEvent) { events.append(event) }
}

private struct Harness {
    let server: HookServer
    let broker = ApprovalBroker()
    let events = EventLog()
    let directory: URL
    var socketPath: String { directory.appendingPathComponent("n.sock").path }

    init(
        window: Duration = .seconds(30), codeChat: Bool = false,
        directory: URL = Harness.uniqueDirectory()
    ) {
        self.directory = directory
        let log = events
        server = HookServer(
            socketURL: directory.appendingPathComponent("n.sock"),
            broker: broker,
            approvalWindow: window,
            windowOverride: { _ in codeChat ? window : nil },
            onEvent: { await log.append($0) },
            snapshot: { Data(#"{"sessions":[]}"#.utf8) },
            summarize: { tool, _ in "summary of \(tool)" }
        )
    }

    /// Unix socket paths are capped near 104 bytes, so keep the per-test directory name short.
    static func uniqueDirectory() -> URL {
        let name = "sn-" + UUID().uuidString.prefix(8)
        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
    }

    func cleanUp() {
        server.stop()
        try? FileManager.default.removeItem(at: directory)
    }
}

private let bashEvent = #"""
    {"hook_event_name":"PermissionRequest","session_id":"s1","cwd":"/tmp/p",
    "tool_name":"Bash","tool_input":{"command":"ls"}}
    """#

private let suggestingEvent = #"""
    {"hook_event_name":"PermissionRequest","session_id":"s1","cwd":"/tmp/p",
    "tool_name":"Bash","tool_input":{"command":"npm run dev"},
    "permission_suggestions":[{"type":"addRules","behavior":"allow",
    "destination":"localSettings","rules":[{"toolName":"Bash","ruleContent":"npm run dev"}]}]}
    """#

private let askEvent = #"""
    {"hook_event_name":"PreToolUse","session_id":"s1","cwd":"/tmp/p",
    "tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which color?",
    "header":"Color","multiSelect":false,"options":[{"label":"Red","description":"r"},
    {"label":"Blue","description":"b"}]}]}}
    """#

private let askInput = try! HookEvent.decode(Data(askEvent.utf8)).toolInput!

@Suite struct HTTPRequestParserTests {
    private func parse(_ text: String) throws(HTTPParseError) -> HTTPParseResult {
        try HTTPRequestParser.parse(Data(text.utf8))
    }

    private func parseError(_ text: String) -> HTTPParseError? {
        do {
            _ = try parse(text)
            return nil
        } catch {
            return error
        }
    }

    @Test func completeRequestWithBody() throws {
        let result = try parse("POST /event?x=1 HTTP/1.1\r\ncontent-LENGTH: 2\r\n\r\n{}")
        let expected = HTTPRequest(
            method: "POST",
            path: "/event",
            headers: ["content-length": "2"],
            body: Data("{}".utf8)
        )
        #expect(result == .complete(expected))
    }

    @Test func incompleteUntilHeadersAndBodyArrive() throws {
        let full = "POST /event HTTP/1.1\r\nContent-Length: 5\r\n\r\nhello"
        for cut in [10, full.utf8.count - 1] {
            #expect(try HTTPRequestParser.parse(Data(full.utf8.prefix(cut))) == .incomplete)
        }
        guard case .complete(let request) = try parse(full) else {
            Issue.record("expected a complete request")
            return
        }
        #expect(request.body == Data("hello".utf8))
    }

    @Test func missingContentLengthMeansEmptyBody() throws {
        guard case .complete(let request) = try parse("GET /state HTTP/1.1\r\nHost: x\r\n\r\n")
        else {
            Issue.record("expected a complete request")
            return
        }
        #expect(request.body.isEmpty)
        #expect(request.headers["host"] == "x")
    }

    @Test func bytesAfterTheBodyAreIgnored() throws {
        guard
            case .complete(let request) = try parse(
                "POST /e HTTP/1.1\r\nContent-Length: 1\r\n\r\nab"
            )
        else {
            Issue.record("expected a complete request")
            return
        }
        #expect(request.body == Data("a".utf8))
    }

    @Test(arguments: ["-1", "abc", "+5", "", "99999999999999999999999"])
    func invalidContentLengthIs400(value: String) {
        let error = parseError("POST /e HTTP/1.1\r\nContent-Length: \(value)\r\n\r\n")
        #expect(error?.status == 400)
    }

    @Test func conflictingContentLengthsAre400() {
        let error = parseError(
            "POST /e HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\nab"
        )
        #expect(error?.status == 400)
    }

    @Test(arguments: [
        "GARBAGE\r\n\r\n", "GET noslash HTTP/1.1\r\n\r\n", "GET / FTP/1\r\n\r\n",
        "GET / HTTP/1.1\r\nno-colon-here\r\n\r\n",
    ])
    func malformedHeadIs400(text: String) {
        #expect(parseError(text)?.status == 400)
    }

    @Test func declaredBodyOverCapIs413BeforeItArrives() {
        let error = parseError("POST /e HTTP/1.1\r\nContent-Length: \(1 << 20)\r\n\r\n")
        #expect(error?.status == 413)
    }

    @Test func endlessHeadersAre413() {
        let error = parseError("GET / HTTP/1.1\r\nX: " + String(repeating: "a", count: 1 << 20))
        #expect(error?.status == 413)
    }

    @Test func chunkedBodyIs501() {
        let error = parseError("POST /e HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n")
        #expect(error?.status == 501)
    }

    @Test func responseCarriesLengthAndCloses() {
        let text = String(
            decoding: HTTPResponse.json(200, Data("{}".utf8)).serialized(),
            as: UTF8.self
        )
        #expect(
            text == "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
                + "Content-Length: 2\r\nConnection: close\r\n\r\n{}"
        )
    }
}

@Suite struct HookResponseTests {
    private func object(_ decision: ApprovalDecision) throws -> NSDictionary {
        let data = HookServer.hookResponse(for: decision)
        return try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    @Test func allow() throws {
        let expected: NSDictionary = [
            "hookSpecificOutput": [
                "hookEventName": "PermissionRequest", "decision": ["behavior": "allow"],
            ]
        ]
        #expect(try object(.allow) == expected)
    }

    @Test func denyCarriesTheMessage() throws {
        let decision: NSDictionary = ["behavior": "deny", "message": "Denied from ShibaNotch"]
        let expected: NSDictionary = [
            "hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]
        ]
        #expect(try object(.deny) == expected)
    }

    @Test func passthroughIsExactlyEmptyObject() {
        #expect(HookServer.hookResponse(for: .passthrough) == Data("{}".utf8))
    }

    @Test func aChipAnswerNeverApprovesAPermission() {
        #expect(HookServer.hookResponse(for: .answer("Blue")) == Data("{}".utf8))
    }

    @Test(arguments: [ApprovalDecision.allow, .deny, .passthrough, .answer("Green")])
    func questionWithoutAnOptionAnswerIsEmptyObject(decision: ApprovalDecision) {
        let data = HookServer.questionResponse(for: decision, toolInput: askInput)

        #expect(data == Data("{}".utf8))
    }
}

@Suite struct HookServerSocketTests {
    private func started(
        window: Duration = .seconds(30), codeChat: Bool = false
    ) throws -> Harness {
        let harness = Harness(window: window, codeChat: codeChat)
        try harness.server.start()
        return harness
    }

    @Test func eventIsDecodedForwardedAndAnsweredWithEmptyObject() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let body =
            #"{"hook_event_name":"Stop","session_id":"s1","cwd":"/p","#
            + #""last_assistant_message":"done"}"#

        let response = try await UnixClient.request(
            "POST",
            "/event",
            body: body,
            to: harness.socketPath
        )

        #expect(response.status == 200)
        #expect(response.text == "{}")
        let events = await harness.events.events
        #expect(events.map(\.hookEventName) == ["Stop"])
        #expect(events.first?.lastAssistantMessage == "done")
    }

    @Test(arguments: ["/event", "/approval"])
    func malformedJSONIs400WithAMessage(route: String) async throws {
        let harness = try started()
        defer { harness.cleanUp() }

        let response = try await UnixClient.request(
            "POST",
            route,
            body: "{nope",
            to: harness.socketPath
        )

        #expect(response.status == 400)
        #expect(response.text.contains("invalid hook event JSON"))
        #expect(await harness.events.events.isEmpty)
    }

    @Test(arguments: [ApprovalDecision.allow, .deny])
    func approvalWaitsForTheNotchAnswer(decision: ApprovalDecision) async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let path = harness.socketPath
        let reply = Task {
            try await UnixClient.request("POST", "/approval", body: bashEvent, to: path)
        }
        try await HookFixtures.waitUntil { await harness.broker.pending().count == 1 }

        let pending = try #require(await harness.broker.pending().first)
        #expect(pending.toolName == "Bash")
        #expect(pending.summary == "summary of Bash")
        #expect(pending.sessionId == "s1")
        #expect(pending.deadline.timeIntervalSince(pending.createdAt) == 30)
        #expect(await harness.events.events.map(\.hookEventName) == ["PermissionRequest"])
        await harness.broker.resolve(id: pending.id, decision: decision)

        let response = try await reply.value
        #expect(response.status == 200)
        #expect(response.body == HookServer.hookResponse(for: decision))
    }

    @Test func alwaysAllowInRepoRepliesWithClaudeCodesOwnRule() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let path = harness.socketPath
        let reply = Task {
            try await UnixClient.request("POST", "/approval", body: suggestingEvent, to: path)
        }
        try await HookFixtures.waitUntil { await harness.broker.pending().count == 1 }

        let pending = try #require(await harness.broker.pending().first)
        let rule = try #require(pending.repoRule)
        #expect(rule.rules == ["Bash(npm run dev)"])
        await harness.broker.resolve(id: pending.id, decision: .allowInRepo)

        let response = try await reply.value
        #expect(response.status == 200)
        #expect(response.body == HookServer.hookResponse(for: .allowInRepo, repoRule: rule))
    }

    @Test func unansweredApprovalRepliesExactlyEmptyObject() async throws {
        let harness = try started(window: .milliseconds(100))
        defer { harness.cleanUp() }

        let response = try await UnixClient.request(
            "POST",
            "/approval",
            body: bashEvent,
            to: harness.socketPath
        )

        #expect(response.status == 200)
        #expect(response.text == "{}")
    }

    @Test func approvalWithoutToolNameIs400() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let body = #"{"hook_event_name":"PermissionRequest","session_id":"s1","cwd":"/p"}"#

        let response = try await UnixClient.request(
            "POST",
            "/approval",
            body: body,
            to: harness.socketPath
        )

        #expect(response.status == 400)
        #expect(await harness.broker.pending().isEmpty)
    }

    @Test func publicInitSummarizesWithApprovalFormatter() async throws {
        let directory = Harness.uniqueDirectory()
        let broker = ApprovalBroker()
        let server = HookServer(
            socketURL: directory.appendingPathComponent("n.sock"),
            broker: broker,
            approvalWindow: .seconds(30),
            onEvent: { _ in },
            snapshot: { Data() }
        )
        try server.start()
        defer {
            server.stop()
            try? FileManager.default.removeItem(at: directory)
        }
        let path = directory.appendingPathComponent("n.sock").path
        let reply = Task {
            try await UnixClient.request("POST", "/approval", body: bashEvent, to: path)
        }
        try await HookFixtures.waitUntil { await broker.pending().count == 1 }

        let pending = try #require(await broker.pending().first)
        let input = JSONValue.object(["command": .string("ls")])
        #expect(pending.summary == ApprovalFormatter.summary(toolName: "Bash", toolInput: input))
        await broker.resolve(id: pending.id, decision: .allow)
        #expect(try await reply.value.status == 200)
    }

    @Test func clientHangingUpReleasesItsApproval() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let descriptor = try UnixClient.connectSocket(harness.socketPath)
        let head = "POST /approval HTTP/1.1\r\nContent-Length: \(bashEvent.utf8.count)\r\n\r\n"
        try UnixClient.write(Data((head + bashEvent).utf8), to: descriptor)
        try await HookFixtures.waitUntil { await harness.broker.pending().count == 1 }

        close(descriptor)

        try await HookFixtures.waitUntil { await harness.broker.pending().isEmpty }
    }

    @Test func halfClosedClientIsTreatedAsGoneAndGetsEmptyObject() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let path = harness.socketPath
        let head = "POST /approval HTTP/1.1\r\nContent-Length: \(bashEvent.utf8.count)\r\n\r\n"
        let clock = ContinuousClock()
        let began = clock.now

        let response = try await UnixClient.sendHalfClosed(Data((head + bashEvent).utf8), to: path)

        #expect(clock.now - began < .seconds(5))
        #expect(response.status == 200)
        #expect(response.text == "{}")
        #expect(await harness.broker.pending().isEmpty)
    }

    @Test func cancelAllThenStopStillRepliesEmptyObject() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let path = harness.socketPath
        let reply = Task {
            try await UnixClient.request("POST", "/approval", body: bashEvent, to: path)
        }
        try await HookFixtures.waitUntil { await harness.broker.pending().count == 1 }

        await harness.broker.cancelAll()
        harness.server.stop()

        let response = try await reply.value
        #expect(response.status == 200)
        #expect(response.text == "{}")
    }

    @Test func stateReturnsTheSnapshot() async throws {
        let harness = try started()
        defer { harness.cleanUp() }

        let response = try await UnixClient.request("GET", "/state", to: harness.socketPath)

        #expect(response.status == 200)
        #expect(response.text == #"{"sessions":[]}"#)
    }

    @Test(arguments: [
        ("GET", "/nope"), ("GET", "/event"), ("POST", "/state"), ("DELETE", "/approval"),
    ])
    func unknownRoutesAre404(method: String, target: String) async throws {
        let harness = try started()
        defer { harness.cleanUp() }

        let response = try await UnixClient.request(method, target, to: harness.socketPath)

        #expect(response.status == 404)
    }

    @Test func oversizedBodyIs413() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let head = "POST /event HTTP/1.1\r\nContent-Length: \(2 << 20)\r\n\r\n"

        let response = try await UnixClient.send(Data(head.utf8), to: harness.socketPath)

        #expect(response.status == 413)
    }

    @Test func bodySentInPiecesIsReassembled() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let body =
            #"{"hook_event_name":"UserPromptSubmit","session_id":"s","cwd":"/p","prompt":""#
            + String(repeating: "x", count: 200_000) + #""}"#
        let head = "POST /event HTTP/1.1\r\nContent-Length: \(body.utf8.count)\r\n\r\n"

        let response = try await UnixClient.send(Data((head + body).utf8), to: harness.socketPath)

        #expect(response.status == 200)
        #expect(await harness.events.events.first?.prompt?.count == 200_000)
    }

    @Test func socketIsOwnerOnlyAndRemovedOnStop() throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let manager = FileManager.default
        let socketMode = try manager.attributesOfItem(atPath: harness.socketPath)[.posixPermissions]
        let directoryMode = try manager.attributesOfItem(atPath: harness.directory.path)[
            .posixPermissions
        ]
        #expect(socketMode as? Int == 0o600)
        #expect(directoryMode as? Int == 0o700)

        harness.server.stop()
        harness.server.stop()

        #expect(!manager.fileExists(atPath: harness.socketPath))
    }

    @Test func existingLooseDirectoryIsTightenedToOwnerOnly() throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        let manager = FileManager.default
        try manager.createDirectory(
            at: harness.directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o755]
        )

        try harness.server.start()

        let mode = try manager.attributesOfItem(atPath: harness.directory.path)[.posixPermissions]
        #expect(mode as? Int == 0o700)
    }

    @Test func secondInstanceOnTheSamePathIsRefused() throws {
        let first = try started()
        defer { first.cleanUp() }
        let second = Harness(directory: first.directory)

        #expect(throws: HookServerError.anotherInstanceRunning(path: first.socketPath)) {
            try second.server.start()
        }
        second.server.stop()
        #expect(FileManager.default.fileExists(atPath: first.socketPath))
    }

    @Test func staleSocketIsReplaced() async throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try FileManager.default.createDirectory(
            at: harness.directory,
            withIntermediateDirectories: true
        )
        try bindAndAbandonSocket(at: harness.socketPath)

        try harness.server.start()

        let response = try await UnixClient.request("GET", "/state", to: harness.socketPath)
        #expect(response.status == 200)
    }

    @Test func regularFileAtTheSocketPathIsNeverDeleted() throws {
        let harness = Harness()
        defer { harness.cleanUp() }
        try FileManager.default.createDirectory(
            at: harness.directory,
            withIntermediateDirectories: true
        )
        try Data("keep me".utf8).write(to: URL(fileURLWithPath: harness.socketPath))

        #expect(throws: HookServerError.notASocket(path: harness.socketPath)) {
            try harness.server.start()
        }
        #expect(
            try Data(contentsOf: URL(fileURLWithPath: harness.socketPath)) == Data("keep me".utf8)
        )
    }

    @Test func overlongSocketPathIsRefused() {
        let directory = Harness.uniqueDirectory().appendingPathComponent(
            String(repeating: "d", count: 120)
        )
        let harness = Harness(directory: directory)

        #expect(throws: HookServerError.pathTooLong(path: harness.socketPath)) {
            try harness.server.start()
        }
    }

    @Test func hookScriptRelaysTheNotchAnswer() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let home = try HookScript.home(linkingTo: harness.socketPath, in: harness.directory)
        let script = Task { try await HookScript.run(["approval"], stdin: bashEvent, home: home) }
        try await HookFixtures.waitUntil { await harness.broker.pending().count == 1 }
        let pending = try #require(await harness.broker.pending().first)
        await harness.broker.resolve(id: pending.id, decision: .deny)

        let result = try await script.value
        #expect(result.status == 0)
        #expect(
            result.stdout == String(decoding: HookServer.hookResponse(for: .deny), as: UTF8.self)
                + "\n"
        )
    }

    @Test func hookScriptForwardsEventsSilently() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let home = try HookScript.home(linkingTo: harness.socketPath, in: harness.directory)
        let event = #"{"hook_event_name":"SessionEnd","session_id":"s","cwd":"/p","reason":"exit"}"#

        let result = try await HookScript.run(["event"], stdin: event, home: home)

        #expect(result == HookScript.Result(status: 0, stdout: ""))
        #expect(await harness.events.events.first?.reason == "exit")
    }

    @Test func hookScriptFallsBackWhenTheAppIsNotRunning() async throws {
        let home = Harness.uniqueDirectory()
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let approval = try await HookScript.run(["approval"], stdin: bashEvent, home: home)
        let event = try await HookScript.run(["event"], stdin: "{}", home: home)

        #expect(approval == HookScript.Result(status: 0, stdout: "{}\n"))
        #expect(event == HookScript.Result(status: 0, stdout: ""))
    }

    @Test func unwritableParentDirectoryFailsFastWithTheReason() throws {
        let parent = Harness.uniqueDirectory()
        let harness = Harness(directory: parent.appendingPathComponent("d"))
        let manager = FileManager.default
        try manager.createDirectory(at: parent, withIntermediateDirectories: true)
        try manager.setAttributes([.posixPermissions: 0o500], ofItemAtPath: parent.path)
        defer {
            try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
            harness.cleanUp()
            try? manager.removeItem(at: parent)
        }
        let clock = ContinuousClock()
        let began = clock.now

        let error = #expect(throws: HookServerError.self) { try harness.server.start() }

        #expect(clock.now - began < .seconds(2))
        #expect(error.map { "\($0)" }?.contains("Permission denied") == true)
    }

    @Test func questionHookNeverHoldsAnOrdinarySession() async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let response = try await UnixClient.request(
            "POST", "/question", body: askEvent, to: harness.socketPath)
        #expect(response.text == "{}")
        #expect(await harness.broker.pending().isEmpty)
    }

    @Test(arguments: [
        (ApprovalDecision.answer("Blue"), "Blue"), (.typedAnswer(" Green "), "Green"),
        (.answer("Nope"), nil), (.passthrough, nil), (.allow, nil),
    ] as [(ApprovalDecision, String?)])
    func permissionRequestCarriesTheAnswer(decision: ApprovalDecision, answer: String?) async throws {
        let harness = try started()
        defer { harness.cleanUp() }
        let path = harness.socketPath
        let body = askEvent.replacingOccurrences(of: "PreToolUse", with: "PermissionRequest")
        let reply = Task { try await UnixClient.request("POST", "/approval", body: body, to: path) }
        try await HookFixtures.waitUntil { await harness.broker.pending().count == 1 }
        let pending = try #require(await harness.broker.pending().first)
        #expect(pending.question?.options == ["Red", "Blue"])
        await harness.broker.resolve(id: pending.id, decision: decision)

        let json = try JSONDecoder().decode(JSONValue.self, from: try await reply.value.body)
        let output = json["hookSpecificOutput"]
        #expect(output?["decision"]?["updatedInput"]?["answers"]?["Which color?"]?.stringValue == answer)
        #expect(output?["decision"]?["updatedInput"]?["questions"] == (answer == nil ? nil : askInput["questions"]))
        #expect(output?["decision"]?["behavior"]?.stringValue == (answer == nil ? nil : "allow"))
        #expect(output?["hookEventName"]?.stringValue == (answer == nil ? nil : "PermissionRequest"))
    }

    @Test func codeChatPermissionRequestForAQuestionPassesThroughAtOnce() async throws {
        let harness = try started(codeChat: true)
        defer { harness.cleanUp() }
        let body = askEvent.replacingOccurrences(of: "PreToolUse", with: "PermissionRequest")
        let clock = ContinuousClock()
        let began = clock.now

        let response = try await UnixClient.request(
            "POST",
            "/approval",
            body: body,
            to: harness.socketPath
        )

        #expect(clock.now - began < .seconds(5))
        #expect(response.status == 200)
        #expect(response.text == "{}")
        #expect(await harness.broker.pending().isEmpty)
        #expect(await harness.events.events.map(\.hookEventName) == ["PermissionRequest"])
    }

    @Test func questionWaitsForAChipAndEchoesTheInput() async throws {
        let harness = try started(codeChat: true)
        defer { harness.cleanUp() }
        let path = harness.socketPath
        let reply = Task {
            try await UnixClient.request("POST", "/question", body: askEvent, to: path)
        }
        try await HookFixtures.waitUntil { await harness.broker.pending().count == 1 }

        let pending = try #require(await harness.broker.pending().first)
        #expect(pending.toolName == "AskUserQuestion")
        #expect(pending.summary == "Which color?")
        #expect(pending.question?.options == ["Red", "Blue"])
        #expect(pending.deadline.timeIntervalSince(pending.createdAt) == 30)
        await harness.broker.resolve(id: pending.id, decision: .answer("Blue"))

        let response = try await reply.value
        #expect(response.status == 200)
        #expect(response.body == AskedQuestion.hookResponse(answer: "Blue", toolInput: askInput))
        #expect(await harness.events.events.isEmpty)
    }

    @Test func questionWithoutChipsRepliesAtOnce() async throws {
        let harness = try started(codeChat: true)
        defer { harness.cleanUp() }
        let multi = askEvent.replacingOccurrences(
            of: #""multiSelect":false"#,
            with: #""multiSelect":true"#
        )
        let otherTool = askEvent.replacingOccurrences(of: "AskUserQuestion", with: "Bash")

        for body in [multi, otherTool] {
            let response = try await UnixClient.request(
                "POST",
                "/question",
                body: body,
                to: harness.socketPath
            )
            #expect(response.status == 200)
            #expect(response.text == "{}")
        }
        #expect(await harness.broker.pending().isEmpty)
    }

    @Test func unansweredQuestionRepliesExactlyEmptyObject() async throws {
        let harness = try started(window: .milliseconds(100), codeChat: true)
        defer { harness.cleanUp() }

        let response = try await UnixClient.request(
            "POST",
            "/question",
            body: askEvent,
            to: harness.socketPath
        )

        #expect(response.status == 200)
        #expect(response.text == "{}")
    }

    @Test func hookScriptRelaysTheChipAnswer() async throws {
        let harness = try started(codeChat: true)
        defer { harness.cleanUp() }
        let home = try HookScript.home(linkingTo: harness.socketPath, in: harness.directory)
        let script = Task { try await HookScript.run(["question"], stdin: askEvent, home: home) }
        try await HookFixtures.waitUntil { await harness.broker.pending().count == 1 }
        let pending = try #require(await harness.broker.pending().first)
        await harness.broker.resolve(id: pending.id, decision: .answer("Red"))

        let result = try await script.value
        let expected = try #require(AskedQuestion.hookResponse(answer: "Red", toolInput: askInput))
        #expect(result.status == 0)
        #expect(result.stdout == String(decoding: expected, as: UTF8.self) + "\n")
    }

    @Test func hookScriptQuestionFallsBackWhenTheAppIsNotRunning() async throws {
        let home = Harness.uniqueDirectory()
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let result = try await HookScript.run(["question"], stdin: askEvent, home: home)

        #expect(result == HookScript.Result(status: 0, stdout: "{}\n"))
    }

    private func bindAndAbandonSocket(at path: String) throws {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        close(descriptor)
        guard result == 0 else {
            throw ClientError(description: "bind(\(path)) failed: errno \(errno)")
        }
    }
}

enum HookScript {
    struct Result: Equatable {
        let status: Int32
        let stdout: String
    }

    static let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("hooks/notch-hook.sh")

    /// The script's real socket path under a temp HOME is past the Unix path limit, so the test
    /// HOME holds a symlink to the short socket and the script runs with a relative HOME.
    static func home(linkingTo socketPath: String, in directory: URL) throws -> URL {
        let home = directory.appendingPathComponent("h")
        let appSupport = home.appendingPathComponent("Library/Application Support/ShibaNotch")
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: appSupport.appendingPathComponent("notch.sock").path,
            withDestinationPath: socketPath
        )
        return home
    }

    /// `env` is merged over the fixed HOME and PATH, so a test can also replace PATH.
    static func run(
        _ arguments: [String],
        stdin: String,
        home: URL,
        env: [String: String] = [:]
    ) async throws -> Result {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(with: Swift.Result {
                    try runBlocking(arguments, stdin, home, env)
                })
            }
        }
    }

    private static func runBlocking(
        _ arguments: [String],
        _ stdin: String,
        _ home: URL,
        _ env: [String: String]
    ) throws -> Result {
        let process = Process()
        process.executableURL = url
        process.arguments = arguments
        process.currentDirectoryURL = home
        process.environment = ["HOME": ".", "PATH": "/usr/bin:/bin"].merging(env) { $1 }
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(Data(stdin.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Result(
            status: process.terminationStatus,
            stdout: String(decoding: data, as: UTF8.self)
        )
    }
}
