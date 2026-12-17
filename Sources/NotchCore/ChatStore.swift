import Foundation

/// Chat history as one JSON file per chat, `<id>.json`, in `directory`.
public struct ChatStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/ShibaNotch/chats`.
    public static var defaultDirectory: URL {
        appSupport.appendingPathComponent("chats", isDirectory: true)
    }

    /// The empty folder every chat runs in, so a CLI never starts inside a project.
    public static var defaultWorkspace: URL {
        appSupport.appendingPathComponent("chat-workspace", isDirectory: true)
    }

    private static var appSupport: URL {
        URL.applicationSupportDirectory.appendingPathComponent("ShibaNotch", isDirectory: true)
    }

    /// Newest first. A file that does not decode is skipped and reported, never deleted.
    public func loadAll() -> (chats: [Chat], unreadable: [URL]) {
        let names =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil)) ?? []
        var chats: [Chat] = []
        var unreadable: [URL] = []
        for url in names where url.pathExtension == "json" {
            if let data = try? Data(contentsOf: url),
                let chat = try? Self.decoder.decode(Chat.self, from: data)
            {
                chats.append(chat)
            } else {
                unreadable.append(url)
            }
        }
        let newestFirst = chats.sorted {
            $0.updatedAt != $1.updatedAt ? $0.updatedAt > $1.updatedAt : $0.createdAt > $1.createdAt
        }
        return (newestFirst, unreadable)
    }

    public func save(_ chat: Chat) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Self.encoder.encode(chat)
        try data.write(to: url(for: chat.id), options: .atomic)
    }

    public func delete(_ id: UUID) throws {
        let url = url(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }

    private static let dateFormat = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Fractional seconds keep two chats saved in the same second in order.
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(dateFormat))
        }
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try dateFormat.parse(text)
        }
        return decoder
    }()
}
