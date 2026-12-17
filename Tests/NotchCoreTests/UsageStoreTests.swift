import Foundation
import Testing
@testable import NotchCore

@Suite struct UsageStoreTests {
    private typealias F = UsageFixtures
    private let now = F.date("2026-12-17T12:00:00.000Z")

    private final class Sandbox {
        let root: URL
        var projects: URL { root.appendingPathComponent("projects") }
        var plan: URL { root.appendingPathComponent("plan-usage-history.json") }
        var cache: URL { root.appendingPathComponent("usage-cache.json") }

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("usage-\(UUID().uuidString)")
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent("projects/p/s/subagents"),
                withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        func store(cache: Bool = true) -> UsageStore {
            UsageStore(projectsRoot: projects, planURL: plan, cacheURL: cache ? self.cache : nil)
        }

        func write(_ lines: [String], to name: String, newline: Bool = true) throws {
            let text = lines.joined(separator: "\n") + (newline ? "\n" : "")
            try Data(text.utf8).write(to: projects.appendingPathComponent(name))
        }

        func append(_ text: String, to name: String) throws {
            let handle = try FileHandle(forWritingTo: projects.appendingPathComponent(name))
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
        }
    }

    @Test func countsRepeatedResponseLinesOnceAcrossFiles() async throws {
        let box = try Sandbox()
        let line = F.assistant(id: "m1", at: "2026-12-17T10:00:00.000Z")
        try box.write([line, line, F.user], to: "p/s.jsonl")
        try box.write([line, F.assistant(id: "m2", at: "2026-12-17T10:01:00.000Z")],
                      to: "p/s/subagents/agent.jsonl")
        let report = await box.store().refresh(now: now, calendar: F.utc)
        #expect(report.summary.today.total == 200)
        #expect(report.problems.isEmpty)
    }

    @Test func leavesUnfinishedLastLineForNextRead() async throws {
        let box = try Sandbox()
        let second = F.assistant(id: "m2", at: "2026-12-17T10:01:00.000Z")
        try box.write([F.assistant(id: "m1", at: "2026-12-17T10:00:00.000Z")], to: "p/s.jsonl")
        try box.append(String(second.prefix(120)), to: "p/s.jsonl")
        let store = box.store()
        #expect(await store.refresh(now: now, calendar: F.utc).summary.today.total == 100)
        try box.append(String(second.dropFirst(120)) + "\n", to: "p/s.jsonl")
        #expect(await store.refresh(now: now, calendar: F.utc).summary.today.total == 200)
    }

    @Test func rereadsReplacedFileWithoutDoubleCounting() async throws {
        let box = try Sandbox()
        let first = F.assistant(id: "m1", at: "2026-12-17T10:00:00.000Z")
        try box.write([first, F.assistant(id: "m2", at: "2026-12-17T10:01:00.000Z")],
                      to: "p/s.jsonl")
        let store = box.store()
        _ = await store.refresh(now: now, calendar: F.utc)
        try FileManager.default.removeItem(at: box.projects.appendingPathComponent("p/s.jsonl"))
        try box.write([first], to: "p/s.jsonl")
        try box.append(F.assistant(id: "m3", at: "2026-12-17T10:02:00.000Z") + "\n",
                       to: "p/s.jsonl")
        #expect(await store.refresh(now: now, calendar: F.utc).summary.today.total == 300)
    }

    @Test func relaunchResumesFromCacheWithoutRereading() async throws {
        let box = try Sandbox()
        try box.write([F.assistant(id: "m1", at: "2026-12-17T10:00:00.000Z")], to: "p/s.jsonl")
        _ = await box.store().refresh(now: now, calendar: F.utc)
        try box.append(F.assistant(id: "m2", at: "2026-12-17T10:01:00.000Z") + "\n",
                       to: "p/s.jsonl")
        let report = await box.store().refresh(now: now, calendar: F.utc)
        #expect(report.summary.today.total == 200)
    }

    @Test func skipsFilesOlderThanRetention() async throws {
        let box = try Sandbox()
        try box.write([F.assistant(id: "m1", at: "2026-12-01T10:00:00.000Z")], to: "p/old.jsonl")
        let old = now.addingTimeInterval(-9 * 86400)
        try FileManager.default.setAttributes(
            [.modificationDate: old], ofItemAtPath: box.projects.appendingPathComponent(
                "p/old.jsonl").path)
        let report = await box.store(cache: false).refresh(now: now, calendar: F.utc)
        #expect(report.summary.week.total == 0)
    }

    @Test func missingProjectsFolderIsEmptyNotAnError() async throws {
        let box = try Sandbox()
        try FileManager.default.removeItem(at: box.projects)
        let report = await box.store(cache: false).refresh(now: now, calendar: F.utc)
        #expect(report.summary.week.total == 0)
        #expect(report.summary.plan == nil)
        #expect(report.problems.isEmpty)
    }

    @Test func reportsUnsupportedPlanFile() async throws {
        let box = try Sandbox()
        try Data(#"{"version":3,"samples":[]}"#.utf8).write(to: box.plan)
        let report = await box.store(cache: false).refresh(now: now, calendar: F.utc)
        #expect(report.summary.plan == nil)
        #expect(report.problems
            == ["Plan limits unavailable: plan usage file version 3 is not supported"])
    }
}
