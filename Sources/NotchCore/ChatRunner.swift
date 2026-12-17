import Foundation
import Observation

/// What a chat shows while its answer streams. Present only while a CLI run is live.
public struct ChatActivity: Equatable, Sendable {
    public var text = ""
    /// A message typed while this answer streams; it is sent when the answer finishes.
    public var queued: String?
    fileprivate var needsBreak = false
    fileprivate var failure: ChatFailure?
    /// An error line that may be followed by a finished turn; it counts only on a failed exit.
    fileprivate var warning: ChatFailure?
    fileprivate var stopRequested = false

    public init(text: String = "", queued: String? = nil) {
        self.text = text
        self.queued = queued
    }

    fileprivate mutating func startBlock() {
        needsBreak = !text.isEmpty
    }

    fileprivate mutating func appendDelta(_ delta: String) {
        if needsBreak { text += "\n\n" }
        needsBreak = false
        text += delta
    }

    fileprivate mutating func appendMessage(_ message: String) {
        text += text.isEmpty ? message : "\n\n" + message
    }
}

/// Runs chats against the agents' own CLIs: one process per message, in a neutral folder,
/// streaming into `activities` and saving each finished message to `store`.
@MainActor @Observable
public final class ChatRunner {
    public struct Configuration: Sendable {
        public var store: ChatStore
        public var workspace: URL
        public var environment: [String: String]
        public var resolveExecutable: @Sendable (ChatAgent) async -> String?
        public var codexDefaultModel: @Sendable () -> String?

        public init(
            store: ChatStore, workspace: URL,
            environment: [String: String] = ProcessInfo.processInfo.environment,
            resolveExecutable: @escaping @Sendable (ChatAgent) async -> String?,
            codexDefaultModel: @escaping @Sendable () -> String? = { nil }
        ) {
            self.store = store
            self.workspace = workspace
            self.environment = environment
            self.resolveExecutable = resolveExecutable
            self.codexDefaultModel = codexDefaultModel
        }
    }

    public private(set) var chats: [Chat] = []
    public private(set) var activities: [UUID: ChatActivity] = [:]
    /// A queued message that was not sent (Stop, or the answer failed), handed back to the
    /// composer once. See `takeReturnedDraft`.
    public private(set) var returnedDrafts: [UUID: String] = [:]
    public private(set) var unreadableFiles: [URL] = []
    public private(set) var saveError: String?

    @ObservationIgnored private let configuration: Configuration
    @ObservationIgnored private var processes: [UUID: ChatProcess] = [:]
    /// Found once per agent; a login-shell lookup costs a shell start.
    @ObservationIgnored private var executables: [ChatAgent: String] = [:]

    public init(configuration: Configuration) {
        self.configuration = configuration
        let loaded = configuration.store.loadAll()
        chats = loaded.chats
        unreadableFiles = loaded.unreadable
    }

    public func chat(_ id: UUID) -> Chat? { chats.first { $0.id == id } }

    public func isAnswering(_ id: UUID) -> Bool { activities[id] != nil }

    /// Starts a chat with its first message. Returns `nil` for blank text.
    @discardableResult
    public func startChat(agent: ChatAgent, model: String?, text: String, now: Date = .now) -> UUID?
    {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let chat = Chat(agent: agent, model: model, createdAt: now)
        chats.insert(chat, at: 0)
        send(text, to: chat.id, now: now)
        return chat.id
    }

    /// Sends now, or queues behind the answer that is streaming.
    public func send(_ text: String, to id: UUID, now: Date = .now) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, chat(id) != nil else { return }
        if var activity = activities[id] {
            activity.queued = activity.queued.map { $0 + "\n\n" + trimmed } ?? trimmed
            activities[id] = activity
            return
        }
        update(id, now: now) {
            $0.messages.append(ChatMessage(role: .user, text: trimmed, at: now))
        }
        activities[id] = ChatActivity()
        Task { await run(id, prompt: trimmed, allowRestart: true) }
    }

    public func stop(_ id: UUID) {
        guard activities[id] != nil else { return }
        activities[id]?.stopRequested = true
        processes[id]?.terminate()
    }

    /// Stops every run and saves partial answers, then waits for the processes to go, so a
    /// CLI that ignores SIGTERM is killed before the app quits rather than orphaned.
    public func stopAll() async {
        let running = Array(processes.values)
        for id in Array(activities.keys) {
            activities[id]?.stopRequested = true
            finish(id, now: .now)
        }
        for process in running {
            await process.terminateAndWait()
        }
    }

    public func delete(_ id: UUID) {
        stop(id)
        activities[id] = nil
        returnedDrafts[id] = nil
        chats.removeAll { $0.id == id }
        do {
            try configuration.store.delete(id)
        } catch {
            saveError = "Couldn't delete the chat file: \(error.localizedDescription)"
        }
    }

    public func takeReturnedDraft(_ id: UUID) -> String? {
        returnedDrafts.removeValue(forKey: id)
    }

    // MARK: Running

    private func run(_ id: UUID, prompt: String, allowRestart: Bool) async {
        guard let chat = chat(id) else { return }
        guard let executable = await executable(for: chat.agent) else {
            fail(id, .binaryMissing(chat.agent))
            return
        }
        guard activities[id]?.stopRequested == false else {
            finish(id, now: .now)
            return
        }
        let process: ChatProcess
        do {
            process = try ChatProcess.launch(
                executable: executable, arguments: arguments(for: chat),
                directory: try workspace(), environment: environment(executable: executable),
                input: Data(prompt.utf8))
        } catch ChatProcessError.spawnFailed(_, let code) where code == ENOENT {
            executables[chat.agent] = nil
            fail(id, .binaryMissing(chat.agent))
            return
        } catch {
            fail(id, .other(error.localizedDescription))
            return
        }
        processes[id] = process
        if chat.agent == .claude, !chat.sessionStarted { update(id) { $0.sessionStarted = true } }
        for await line in process.lines {
            for event in ChatStreamParser.parse(line, agent: chat.agent, model: chat.model) {
                apply(event, to: id)
            }
        }
        let exit = await process.exit()
        processes[id] = nil
        if allowRestart, chat.agent == .claude, activities[id]?.stopRequested == false,
            exit.stderr.contains("No conversation found")
        {
            // The CLI lost the session file; start it again under the same id.
            update(id) { $0.sessionStarted = false }
            activities[id]?.failure = nil
            await run(id, prompt: prompt, allowRestart: false)
            return
        }
        if activities[id]?.failure == nil, activities[id]?.stopRequested == false, exit.status != 0
        {
            let failure =
                activities[id]?.warning
                ?? .other("\(chat.agent.displayName) stopped with exit code \(exit.status).")
            activities[id]?.failure = failure
        }
        finish(id, now: .now)
    }

    private func executable(for agent: ChatAgent) async -> String? {
        if let known = executables[agent] { return known }
        let found = await configuration.resolveExecutable(agent)
        executables[agent] = found
        return found
    }

    private func arguments(for chat: Chat) -> [String] {
        switch chat.agent {
        case .claude:
            ChatCommand.claudeArguments(
                sessionID: chat.sessionID ?? chat.id.uuidString.lowercased(),
                resume: chat.sessionStarted, model: chat.model)
        case .codex:
            ChatCommand.codexArguments(
                threadID: chat.sessionStarted ? chat.sessionID : nil,
                model: chat.model ?? configuration.codexDefaultModel(),
                workspace: configuration.workspace)
        }
    }

    private func workspace() throws -> URL {
        try FileManager.default.createDirectory(
            at: configuration.workspace, withIntermediateDirectories: true)
        return configuration.workspace
    }

    /// The CLI may itself call `node` or other tools from the folder it lives in.
    private func environment(executable: String) -> [String: String] {
        var environment = configuration.environment
        let folder = (executable as NSString).deletingLastPathComponent
        let inherited = environment["PATH"].map { ":" + $0 } ?? ""
        environment["PATH"] = folder + ":" + ChatExecutableLocator.searchPath + inherited
        return environment
    }

    // Mutates through the dictionary in place: copying the activity out and back would copy
    // the whole answer on every token.
    private func apply(_ event: ChatStreamEvent, to id: UUID) {
        guard activities[id] != nil else { return }
        switch event {
        case .session(let sessionID):
            if chat(id)?.agent == .codex {
                update(id) {
                    $0.sessionID = sessionID
                    $0.sessionStarted = true
                }
            }
        case .blockStart:
            activities[id]?.startBlock()
        case .textDelta(let text):
            activities[id]?.appendDelta(text)
        case .message(let text):
            activities[id]?.appendMessage(text)
        case .failure(let failure):
            if activities[id]?.failure == nil { activities[id]?.failure = failure }
        case .warning(let failure):
            if activities[id]?.warning == nil { activities[id]?.warning = failure }
        }
    }

    private func fail(_ id: UUID, _ failure: ChatFailure) {
        activities[id]?.failure = failure
        finish(id, now: .now)
    }

    /// Saves the answer, then sends the queued message only if the answer finished cleanly.
    private func finish(_ id: UUID, now: Date) {
        guard let activity = activities.removeValue(forKey: id) else { return }
        processes[id] = nil
        let text = activity.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let status: ChatMessageStatus =
            activity.failure != nil ? .failed : activity.stopRequested ? .stopped : .done
        let message = ChatMessage(
            role: .assistant, text: text, status: status,
            errorMessage: activity.failure?.message, at: now)
        update(id, now: now) { $0.messages.append(message) }
        guard let queued = activity.queued else { return }
        if status == .done {
            send(queued, to: id, now: now)
        } else {
            returnedDrafts[id] = queued
        }
    }

    private func update(_ id: UUID, now: Date? = nil, _ change: (inout Chat) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        change(&chats[index])
        let chat: Chat
        if let now {
            chats[index].updatedAt = now
            chat = chats.remove(at: index)
            chats.insert(chat, at: 0)
        } else {
            chat = chats[index]
        }
        do {
            try configuration.store.save(chat)
            saveError = nil
        } catch {
            saveError = "Couldn't save the chat: \(error.localizedDescription)"
        }
    }
}

/// Finds a CLI the way a login shell would. An app opened from Finder gets a bare PATH, and
/// both CLIs install into `~/.local/bin` by default.
public enum ChatExecutableLocator {
    static let searchPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"

    public static func locate(_ name: String) async -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        for folder in folders {
            let path = "\(folder)/\(name)"
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return await loginShellLookup(name)
    }

    private static func loginShellLookup(_ name: String) async -> String? {
        let runner = ProcessRunner(timeout: .seconds(5))
        guard let data = try? await runner.run("/bin/zsh", ["-lc", "command -v -- \(name)"])
        else { return nil }
        let path = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path)
            ? path : nil
    }
}
