import Foundation

/// A checked `shiba` request with its files already copied into the store, in `post.paths`
/// order.
public struct AgentDelivery: Sendable, Equatable {
    public let post: AgentPost
    public let files: [StoredAgentFile]
    public let receivedAt: Date

    public init(post: AgentPost, files: [StoredAgentFile], receivedAt: Date) {
        self.post = post
        self.files = files
        self.receivedAt = receivedAt
    }
}

/// What the app did with a delivery, sent back to the CLI as JSON.
public struct AgentReceipt: Sendable, Equatable, Encodable {
    public enum Shown: String, Sendable, Encodable {
        /// In the session's Before/After viewer.
        case proof
        /// As a Files card in the Inbox.
        case files
        /// As a Finished banner and Inbox card.
        case notice
    }

    public let sessionId: String?
    public let shownAs: Shown

    public init(sessionId: String?, shownAs: Shown) {
        self.sessionId = sessionId
        self.shownAs = shownAs
    }

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case shownAs = "shown_as"
    }
}

/// The `/proof`, `/notify` and `/files` routes: where copies go and who shows them.
public struct AgentRoutes: Sendable {
    public typealias Deliver = @Sendable (AgentDelivery) async -> AgentReceipt

    public static let paths: Set = ["/proof", "/notify", "/files"]

    let store: AgentFileStore
    let deliver: Deliver

    public init(store: AgentFileStore, deliver: @escaping Deliver) {
        self.store = store
        self.deliver = deliver
    }

    /// Files are copied before the app sees the request, so a bad path fails the whole request
    /// and nothing half-sent reaches the UI.
    func handle(route: String, body: Data) async -> HTTPResponse {
        let post: AgentPost
        do {
            post = try AgentPostParser.parse(route: route, body: body)
        } catch {
            return .error(400, error.description)
        }
        let files: [StoredAgentFile]
        do {
            files = post.paths.isEmpty ? [] : try store.ingest(post.paths)
        } catch {
            return .error(error.status, error.description)
        }
        // The CLI gave up (curl's --max-time) and reported a failure; delivering now would
        // show a card the agent is about to send again.
        if Task.isCancelled, let first = files.first {
            store.remove(folderOf: first.file)
            return .error(503, "the request was cancelled")
        }
        if case .proof = post, let document = files.first(where: { !$0.kind.isImage }) {
            store.remove(folderOf: document.file)
            return .error(415, "\(document.originalName): proof takes PNG, JPEG or HEIC images")
        }
        let receipt = await deliver(AgentDelivery(post: post, files: files, receivedAt: Date()))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(receipt) else {
            return .error(500, "could not encode the receipt")
        }
        return .json(200, data)
    }
}
