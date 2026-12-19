import Foundation
import Testing

@testable import NotchCore

struct SessionTokensTests {
    private func claude(_ id: String, output: Int) -> String {
        """
        {"type":"assistant","message":{"id":"\(id)","usage":{"input_tokens":2,\
        "cache_creation_input_tokens":100,"cache_read_input_tokens":90000,\
        "output_tokens":\(output)}}}

        """
    }

    private func withTranscript(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tokens-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder.appendingPathComponent("session.jsonl"))
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    @Test func aMessageOnSeveralLinesCountsOnceAndCacheReadsDoNot() async throws {
        try await withTranscript { file in
            let line = claude("m1", output: 8)
            try Data((line + line + claude("m2", output: 18)).utf8).write(to: file)
            let total = await SessionTokenCounter().total(
                transcriptAt: file.path, agent: .claude)
            #expect(total == 230)
        }
    }

    @Test func laterReadsAddOnlyWhatIsNew() async throws {
        try await withTranscript { file in
            let counter = SessionTokenCounter()
            try Data(claude("m1", output: 8).utf8).write(to: file)
            #expect(await counter.total(transcriptAt: file.path, agent: .claude) == 110)

            let next = claude("m2", output: 8)
            try append(String(next.prefix(40)), to: file)
            #expect(await counter.total(transcriptAt: file.path, agent: .claude) == 110)
            try append(String(next.dropFirst(40)), to: file)
            #expect(await counter.total(transcriptAt: file.path, agent: .claude) == 220)
        }
    }

    @Test func aRewrittenTranscriptIsCountedAfresh() async throws {
        try await withTranscript { file in
            let counter = SessionTokenCounter()
            try Data((claude("m1", output: 8) + claude("m2", output: 8)).utf8).write(to: file)
            _ = await counter.total(transcriptAt: file.path, agent: .claude)
            try Data(claude("m3", output: 8).utf8).write(to: file)
            #expect(await counter.total(transcriptAt: file.path, agent: .claude) == 110)
        }
    }

    @Test func subagentsCountTowardTheirSession() async throws {
        try await withTranscript { file in
            try Data(claude("m1", output: 8).utf8).write(to: file)
            let folder = file.deletingPathExtension().appendingPathComponent("subagents")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(claude("a1", output: 8).utf8)
                .write(to: folder.appendingPathComponent("agent-a.jsonl"))
            let total = await SessionTokenCounter().total(
                transcriptAt: file.path, agent: .claude)
            #expect(total == 220)
        }
    }

    @Test func codexReportsARunningTotal() async throws {
        func line(_ input: Int) -> String {
            """
            {"payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\
            \(input),"cached_input_tokens":100,"output_tokens":50}}}}

            """
        }
        try await withTranscript { file in
            try Data((line(200) + line(400)).utf8).write(to: file)
            let total = await SessionTokenCounter().total(transcriptAt: file.path, agent: .codex)
            #expect(total == 350)
        }
    }

    @Test func aMissingOrEmptyTranscriptHasNoTotal() async throws {
        try await withTranscript { file in
            let counter = SessionTokenCounter()
            #expect(await counter.total(transcriptAt: file.path, agent: .claude) == nil)
            try Data().write(to: file)
            #expect(await counter.total(transcriptAt: file.path, agent: .claude) == nil)
        }
    }
}
