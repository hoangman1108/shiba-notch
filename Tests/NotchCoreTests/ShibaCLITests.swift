import Foundation
import Testing

@testable import NotchCore

private actor DeliveryLog {
    private(set) var deliveries: [AgentDelivery] = []

    func record(_ delivery: AgentDelivery) {
        deliveries.append(delivery)
    }
}

/// Runs `hooks/shiba` against a real `HookServer` on a scratch socket, with a scratch store and
/// a fake app that records what it was handed.
private final class CLIHarness {
    struct Run {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    static let script = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("hooks/shiba")

    let directory: URL
    let project: URL
    let store: AgentFileStore
    let log = DeliveryLog()
    private var server: HookServer?

    /// `shownAs` is what the fake app answers for every request.
    init(
        running: Bool = true, shownAs: AgentReceipt.Shown = .proof,
        simulatorRoute: SimulatorRoute? = nil
    ) throws {
        directory = try AgentFixtures.scratch("cli")
        project = directory.appendingPathComponent("proj")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        store = AgentFileStore(root: directory.appendingPathComponent("store"))
        let socket = directory.appendingPathComponent("n.sock")
        _ = try HookScript.home(linkingTo: socket.path, in: directory)
        guard running else { return }
        let log = log
        let server = HookServer(
            socketURL: socket, broker: ApprovalBroker(), approvalWindow: .seconds(5),
            onEvent: { _ in }, snapshot: { Data("{}".utf8) },
            agentRoutes: AgentRoutes(store: store) { delivery in
                await log.record(delivery)
                return AgentReceipt(sessionId: "s1", shownAs: shownAs)
            },
            simulatorRoute: simulatorRoute)
        try server.start()
        self.server = server
    }

    deinit {
        server?.stop()
        try? FileManager.default.removeItem(at: directory)
    }

    func file(_ name: String, _ data: Data) throws -> String {
        try data.write(to: project.appendingPathComponent(name))
        return name
    }

    /// Runs in `proj/` with HOME relative to it, which keeps the socket path short.
    func run(_ arguments: [String], env: [String: String] = [:]) async throws -> Run {
        let project = project
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(with: Result {
                    let process = Process()
                    process.executableURL = Self.script
                    process.arguments = arguments
                    process.currentDirectoryURL = project
                    process.environment = ["HOME": "../h", "PATH": "/usr/bin:/bin"]
                        .merging(env) { $1 }
                    let out = Pipe()
                    let err = Pipe()
                    process.standardOutput = out
                    process.standardError = err
                    try process.run()
                    let stdout = out.fileHandleForReading.readDataToEndOfFile()
                    let stderr = err.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    return Run(
                        status: process.terminationStatus,
                        stdout: String(decoding: stdout, as: UTF8.self),
                        stderr: String(decoding: stderr, as: UTF8.self))
                })
            }
        }
    }

    /// The project folder as the script's `$PWD` and `realpath` see it.
    /// Foundation's own resolver drops `/private`, which `realpath` keeps.
    var projectPath: String {
        guard let resolved = realpath(project.path, nil) else { return project.path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

@Suite(.timeLimit(.minutes(1))) struct ShibaCLITests {
    @Test func proofSendsBothImagesWithTheSessionFromTheEnvironment() async throws {
        let harness = try CLIHarness()
        let before = try harness.file("before.png", AgentFixtures.png)
        let after = try harness.file("after shot.png", AgentFixtures.png)
        let run = try await harness.run(
            ["proof", before, after, "--title", "Dark header", "--url", "http://localhost:3000/"],
            env: ["CLAUDE_CODE_SESSION_ID": "abc-123"])
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("Before/After viewer"))
        let delivery = try #require(await harness.log.deliveries.first)
        let root = harness.projectPath
        #expect(delivery.post == .proof(
            origin: AgentOrigin(sessionId: "abc-123", cwd: root),
            before: "\(root)/before.png", after: "\(root)/after shot.png", title: "Dark header",
            url: URL(string: "http://localhost:3000/")))
        #expect(delivery.files.count == 2)
        #expect(delivery.files.allSatisfy { $0.file.path.hasPrefix(harness.store.root.path) })
        #expect(try Data(contentsOf: delivery.files[1].file) == AgentFixtures.png)
    }

    @Test func afterOnlyProofWithoutASessionSaysWhereItWent() async throws {
        let harness = try CLIHarness(shownAs: .files)
        let after = try harness.file("after.jpg", AgentFixtures.jpeg)
        let run = try await harness.run(["proof", after])
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("sent to the Inbox as a Photos card"))
        let delivery = try #require(await harness.log.deliveries.first)
        #expect(delivery.post.origin == AgentOrigin(sessionId: nil, cwd: harness.projectPath))
        guard case let .proof(_, before, _, title, url) = delivery.post else {
            Issue.record("expected a proof, got \(delivery.post)")
            return
        }
        #expect(before == nil && title == nil && url == nil)
    }

    @Test func notifySendsTitleBodyAndProject() async throws {
        let harness = try CLIHarness(shownAs: .notice)
        let run = try await harness.run(
            ["notify", "Build green", "--body", "214 tests", "--project", "acme"])
        #expect(run.status == 0, "\(run.stderr)")
        let delivery = try #require(await harness.log.deliveries.first)
        #expect(delivery.post == .notify(
            origin: AgentOrigin(sessionId: nil, cwd: harness.projectPath), title: "Build green",
            body: "214 tests", project: "acme"))
        #expect(delivery.files.isEmpty)
    }

    @Test func sendTakesImagesAndPDFs() async throws {
        let harness = try CLIHarness(shownAs: .files)
        let png = try harness.file("a.png", AgentFixtures.png)
        let pdf = try harness.file("report.pdf", AgentFixtures.pdf)
        let heic = try harness.file("phone.HEIC", AgentFixtures.heic)
        let run = try await harness.run(["send", png, pdf, heic])
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("Sent 3 file(s)"))
        let delivery = try #require(await harness.log.deliveries.first)
        #expect(delivery.files.map(\.kind) == [.png, .pdf, .heic])
    }

    @Test func notRunningExitsThreeWithAClearMessage() async throws {
        let harness = try CLIHarness(running: false)
        let run = try await harness.run(["notify", "hi"])
        #expect(run.status == 3)
        #expect(run.stderr.contains("ShibaNotch is not running"))
    }

    @Test(arguments: [
        (["proof"], "proof takes an after image"),
        (["proof", "a.png", "b.png", "c.png"], "proof takes an after image"),
        (["proof", "doc.pdf"], "proof takes PNG, JPEG or HEIC"),
        (["proof", "anim.gif"], "only PNG, JPEG, HEIC files"),
        (["send", "anim.gif"], "only PNG, JPEG, HEIC or PDF files"),
        (["proof", "a.png", "--url", "file:///etc/passwd"], "--url must start with http"),
        (["proof", "a.png", "--title"], "--title needs a value"),
        (["proof", "missing.png"], "missing.png does not exist"),
        (["notify"], "notify needs a title"),
        (["send"], "send needs at least one file"),
        (["frobnicate"], "unknown command frobnicate"),
    ])
    func badArgumentsExitTwoAndSendNothing(arguments: [String], message: String) async throws {
        let harness = try CLIHarness()
        _ = try harness.file("a.png", AgentFixtures.png)
        _ = try harness.file("b.png", AgentFixtures.png)
        _ = try harness.file("c.png", AgentFixtures.png)
        _ = try harness.file("doc.pdf", AgentFixtures.pdf)
        _ = try harness.file("anim.gif", AgentFixtures.gif)
        let run = try await harness.run(arguments)
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains(message), "\(run.stderr)")
        #expect(await harness.log.deliveries.isEmpty)
    }

    @Test func fileOverTheLimitIsRefusedBeforeSending() async throws {
        let harness = try CLIHarness()
        let name = try harness.file("big.png", AgentFixtures.png)
        let handle = try FileHandle(forWritingTo: harness.project.appendingPathComponent(name))
        try handle.truncate(atOffset: UInt64(AgentFileStore.maxFileBytes + 1))
        try handle.close()
        let run = try await harness.run(["send", name])
        #expect(run.status == 2)
        #expect(run.stderr.contains("the limit is \(AgentFileStore.maxFileBytes)"))
        #expect(await harness.log.deliveries.isEmpty)
    }

    @Test func appRefusalIsReportedWithItsReason() async throws {
        let harness = try CLIHarness()
        let fake = try harness.file("fake.png", AgentFixtures.gif)
        let run = try await harness.run(["proof", fake])
        #expect(run.status == 1)
        #expect(run.stderr.contains("(415)"), "\(run.stderr)")
        #expect(run.stderr.contains("is not a PNG, JPEG, HEIC or PDF file"), "\(run.stderr)")
        #expect(await harness.log.deliveries.isEmpty)
        let left = try? FileManager.default.contentsOfDirectory(atPath: harness.store.root.path)
        #expect(left?.isEmpty ?? true)
    }

    @Test func pdfRenamedToPNGIsNotAProof() async throws {
        let harness = try CLIHarness()
        let disguised = try harness.file("page.png", AgentFixtures.pdf)
        let run = try await harness.run(["proof", disguised])
        #expect(run.status == 1)
        #expect(run.stderr.contains("proof takes PNG, JPEG or HEIC images"), "\(run.stderr)")
        let left = try? FileManager.default.contentsOfDirectory(atPath: harness.store.root.path)
        #expect(left?.isEmpty ?? true)
    }

    @Test func helpPrintsUsage() async throws {
        let harness = try CLIHarness(running: false)
        let run = try await harness.run(["--help"])
        #expect(run.status == 0)
        #expect(run.stdout.contains("shiba proof <before.png> <after.png>"))
        #expect(run.stdout.contains("CLAUDE_CODE_SESSION_ID"))
    }
}

@Suite struct AgentRouteServerTests {
    @Test func agentRoutesAnswer503WhenTheAppServesNone() async throws {
        let server = HookServer(
            socketURL: URL(fileURLWithPath: "/unused.sock"), broker: ApprovalBroker(),
            approvalWindow: .seconds(1), onEvent: { _ in }, snapshot: { Data() })
        let request = HTTPRequest(
            method: "POST", path: "/proof", headers: [:], body: Data(#"{"cwd":"/p"}"#.utf8))
        let response = await server.route(request)
        #expect(response.status == 503)
    }
}

@Suite(.timeLimit(.minutes(1))) struct SimShotCLITests {
    private static func harness(_ fake: FakeSimctl) throws -> CLIHarness {
        try CLIHarness(simulatorRoute: SimulatorRoute(
            simctl: Simctl(runner: fake), isInstalled: { true }, shownDevice: { nil },
            taken: { _, _ in }))
    }

    @Test func simShotPrintsTheAbsolutePathItWrote() async throws {
        let fake = FakeSimctl { args in args.first == "list" ? SimctlFixtures.devices : "" }
        let harness = try Self.harness(fake)
        let run = try await harness.run(["sim-shot", "home.png"])
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout == "\(harness.projectPath)/home.png\n")
        #expect(fake.recorded.last?.last == "\(harness.projectPath)/home.png")
    }

    @Test func simShotWithoutAFileWritesOneInTMPDIR() async throws {
        let fake = FakeSimctl { args in args.first == "list" ? SimctlFixtures.devices : "" }
        let harness = try Self.harness(fake)
        let run = try await harness.run(["sim-shot"], env: ["TMPDIR": harness.projectPath])
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.hasPrefix("\(harness.projectPath)/shiba-sim-"))
        #expect(run.stdout.hasSuffix(".png\n"))
    }

    @Test func simShotReportsNoSimulator() async throws {
        let harness = try Self.harness(FakeSimctl { _ in SimctlFixtures.noneBooted })
        let run = try await harness.run(["sim-shot", "home.png"])
        #expect(run.status == 1)
        #expect(run.stderr.contains("(409): No simulator is running."))
    }

    @Test func simShotRefusesOtherFormats() async throws {
        let harness = try Self.harness(FakeSimctl { _ in "" })
        let run = try await harness.run(["sim-shot", "home.jpg"])
        #expect(run.status == 2)
        #expect(run.stderr.contains("sim-shot writes PNG files"))
    }
}
