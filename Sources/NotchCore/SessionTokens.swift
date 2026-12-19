import Foundation

/// Counts the tokens a session has used, from its transcript. Cached input is left out: every
/// request re-reads the whole conversation from the cache, which would bury the rest.
public actor SessionTokenCounter {
    private var files: [String: FileCount] = [:]

    public init() {}

    /// The session's total with its subagents', or nil when the transcript holds none.
    /// Reads only what was appended since the last call.
    public func total(transcriptAt path: String, agent: ChatAgent) -> Int? {
        var total = 0
        for file in [path] + Self.subagentTranscripts(of: path) {
            var count = files[file] ?? FileCount()
            count.read(file, agent: agent)
            files[file] = count
            total += count.total
        }
        return total > 0 ? total : nil
    }

    /// Forgets every other session's files.
    public func retain(transcripts: Set<String>) {
        let folders = Set(transcripts.map(Self.subagentFolder))
        files = files.filter {
            transcripts.contains($0.key)
                || folders.contains(($0.key as NSString).deletingLastPathComponent)
        }
    }

    private static func subagentFolder(of path: String) -> String {
        (path as NSString).deletingPathExtension + "/subagents"
    }

    private static func subagentTranscripts(of path: String) -> [String] {
        let folder = subagentFolder(of: path)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        return names.filter { $0.hasSuffix(".jsonl") }.map { "\(folder)/\($0)" }
    }
}

private struct FileCount {
    private(set) var total = 0
    private var offset: UInt64 = 0
    /// Claude writes a message as several lines, one per content block, each repeating the
    /// message's usage.
    private var counted: Set<String> = []

    private static let newline = UInt8(ascii: "\n")
    private static let chunkBytes = 4 * 1024 * 1024

    mutating func read(_ path: String, agent: ChatAgent) {
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return }
        // A shorter file was rewritten, so what was counted is no longer in it.
        if size < offset { self = FileCount() }
        guard (try? handle.seek(toOffset: offset)) != nil else { return }
        var pending = Data()
        // Without a pool per chunk every chunk stays in memory until the whole file is read.
        while autoreleasepool(invoking: {
            readChunk(from: handle, pending: &pending, agent: agent)
        }) {}
    }

    /// Whether there may be more to read.
    private mutating func readChunk(
        from handle: FileHandle, pending: inout Data, agent: ChatAgent
    ) -> Bool {
        guard let chunk = try? handle.read(upToCount: Self.chunkBytes), !chunk.isEmpty else {
            return false
        }
        pending.append(chunk)
        // The last line may still be being written; it is read next time.
        guard let end = pending.lastIndex(of: Self.newline) else { return true }
        for line in pending[..<end].split(separator: Self.newline) { count(line, agent: agent) }
        offset += UInt64(pending.distance(from: pending.startIndex, to: end) + 1)
        pending = Data(pending[(end + 1)...])
        return true
    }

    private mutating func count(_ line: Data, agent: ChatAgent) {
        switch agent {
        case .claude:
            guard let message = ClaudeLine.message(in: line),
                counted.insert(message.id).inserted
            else { return }
            total += message.usage.fresh
        case .codex:
            // Each line carries the session's running total.
            if let running = CodexLine.total(in: line) { total = running }
        }
    }
}

private struct ClaudeLine: Decodable {
    let type: String
    let message: Message

    struct Message: Decodable {
        let id: String
        let usage: Usage
    }

    struct Usage: Decodable {
        let input: Int?
        let cacheWrite: Int?
        let output: Int?

        enum CodingKeys: String, CodingKey {
            case input = "input_tokens"
            case cacheWrite = "cache_creation_input_tokens"
            case output = "output_tokens"
        }

        var fresh: Int { (input ?? 0) + (cacheWrite ?? 0) + (output ?? 0) }
    }

    private static let marker = Data(#""usage":{"#.utf8)

    static func message(in line: Data) -> Message? {
        guard line.range(of: marker) != nil,
            let decoded = try? JSONDecoder().decode(ClaudeLine.self, from: Data(line)),
            decoded.type == "assistant"
        else { return nil }
        return decoded.message
    }
}

private struct CodexLine: Decodable {
    let payload: Payload

    struct Payload: Decodable { let info: Info? }

    struct Info: Decodable {
        let total: Usage
        enum CodingKeys: String, CodingKey { case total = "total_token_usage" }
    }

    struct Usage: Decodable {
        let input: Int
        let cached: Int
        let output: Int

        enum CodingKeys: String, CodingKey {
            case input = "input_tokens"
            case cached = "cached_input_tokens"
            case output = "output_tokens"
        }
    }

    private static let marker = Data(#""total_token_usage":{"#.utf8)

    static func total(in line: Data) -> Int? {
        guard line.range(of: marker) != nil,
            let usage = (try? JSONDecoder().decode(CodexLine.self, from: Data(line)))?
                .payload.info?.total
        else { return nil }
        return max(0, usage.input - usage.cached) + usage.output
    }
}
