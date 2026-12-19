import Foundation
import Observation

/// What a chat shows while its answer streams. Present only while a CLI run is live.
public struct ChatActivity: Equatable, Sendable {
    public var text = ""
    /// A message typed while this answer streams; it is sent when the answer finishes.
    public var queued: ChatDraft?
    /// The tool in use since the last text, such as Read or Bash.
    public var tool: String?
    /// Code mode: the tool waiting for an answer in the notch.
    public var awaitingApproval: String?
    fileprivate var needsBreak = false
    fileprivate var failure: ChatFailure?
    /// An error line that may be followed by a finished turn; it counts only on a failed exit.
    fileprivate var warning: ChatFailure?
    fileprivate var stopRequested = false

    public init(
        text: String = "", queued: ChatDraft? = nil, tool: String? = nil,
        awaitingApproval: String? = nil
    ) {
        self.text = text
        self.queued = queued
        self.tool = tool
        self.awaitingApproval = awaitingApproval
    }

    fileprivate mutating func startBlock() {
        needsBreak = !text.isEmpty
    }

    fileprivate mutating func appendDelta(_ delta: String) {
        tool = nil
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
        public var attachments: ChatAttachmentStore
        public var workspace: URL
        public var environment: [String: String]
        public var resolveExecutable: @Sendable (ChatAgent) async -> String?
        public var codexDefaultModel: @Sendable () -> String?
        /// Where Claude Code records which folders the user trusted; Code mode needs one.
        public var claudeTrustFile: URL

        public init(
            store: ChatStore, attachments: ChatAttachmentStore? = nil, workspace: URL,
            environment: [String: String] = ProcessInfo.processInfo.environment,
            resolveExecutable: @escaping @Sendable (ChatAgent) async -> String?,
            codexDefaultModel: @escaping @Sendable () -> String? = { nil },
            claudeTrustFile: URL = ClaudeTrust.defaultFile
        ) {
            self.claudeTrustFile = claudeTrustFile
            self.store = store
            self.attachments =
                attachments
                ?? ChatAttachmentStore(
                    directory: store.directory.deletingLastPathComponent()
                        .appendingPathComponent("chat-attachments", isDirectory: true))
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
    public private(set) var returnedDrafts: [UUID: ChatDraft] = [:]
    public private(set) var unreadableFiles: [URL] = []
    public private(set) var saveError: String?

    /// Sendable, so views can import a picked file off the main actor.
    public nonisolated let attachmentStore: ChatAttachmentStore
    @ObservationIgnored private let configuration: Configuration
    @ObservationIgnored private var processes: [UUID: ChatProcess] = [:]
    /// When each Code chat's last run ended, so its trailing SessionEnd hook still counts as
    /// the chat's.
    @ObservationIgnored private var codeRunEndedAt: [UUID: Date] = [:]
    static let codeSessionGrace: TimeInterval = 15
    /// Found once per agent; a login-shell lookup costs a shell start.
    @ObservationIgnored private var executables: [ChatAgent: String] = [:]

    public init(configuration: Configuration) {
        self.configuration = configuration
        attachmentStore = configuration.attachments
        let loaded = configuration.store.loadAll()
        chats = loaded.chats
        unreadableFiles = loaded.unreadable
    }

    /// Removes attachment files no chat refers to. Only the app's own launch calls this, after
    /// other copies have quit: a second runner (a screenshot run) would otherwise delete the
    /// files of a draft in the running app. An unreadable chat file may still refer to files,
    /// so nothing is pruned then.
    public func pruneAttachments() {
        guard unreadableFiles.isEmpty else { return }
        attachmentStore.prune(keeping: Set(chats.flatMap(Self.storedNames)))
    }

    private static func storedNames(_ chat: Chat) -> [String] {
        chat.messages.flatMap { $0.attachments ?? [] }.map(\.storedName)
    }

    public func chat(_ id: UUID) -> Chat? { chats.first { $0.id == id } }

    /// The Code chat whose CLI session this is, while the chat runs it. Its hooks reach the
    /// notch like any session's, but it runs one process per message and the user watches it
    /// in the Chat tab. Once idle, the same id may be resumed in Terminal (Continue in
    /// Terminal), and that interactive session is the user's own again.
    public func codeChat(owning sessionID: String, now: Date = .now) -> Chat? {
        guard
            let chat = chats.first(where: {
                $0.effectiveMode == .code && $0.sessionID == sessionID
            })
        else { return nil }
        if activities[chat.id] != nil { return chat }
        guard let ended = codeRunEndedAt[chat.id] else { return nil }
        return now.timeIntervalSince(ended) < Self.codeSessionGrace ? chat : nil
    }

    public func isAnswering(_ id: UUID) -> Bool { activities[id] != nil }

    public var isAnsweringAny: Bool { !activities.isEmpty }

    /// Starts a chat with its first message. Returns `nil` for a message with no text or files.
    @discardableResult
    public func startChat(
        agent: ChatAgent, model: String?, mode: ChatMode = .chat, project: URL? = nil,
        text: String, attachments: [ChatAttachment] = [], now: Date = .now
    ) -> UUID? {
        let draft = ChatDraft(text: text, attachments: attachments)
        guard !draft.isEmpty, mode.isAvailable(for: agent), !mode.needsProject || project != nil
        else { return nil }
        let chat = Chat(agent: agent, model: model, mode: mode, project: project, createdAt: now)
        chats.insert(chat, at: 0)
        send(draft, to: chat.id, now: now)
        return chat.id
    }

    /// Sends now, or queues behind the answer that is streaming.
    public func send(
        _ text: String, attachments: [ChatAttachment] = [], to id: UUID, now: Date = .now
    ) {
        send(ChatDraft(text: text, attachments: attachments), to: id, now: now)
    }

    private func send(_ draft: ChatDraft, to id: UUID, now: Date) {
        let draft = ChatDraft(
            text: draft.text.trimmingCharacters(in: .whitespacesAndNewlines),
            attachments: draft.attachments)
        guard !draft.isEmpty, let chat = chat(id), !chat.isInDesktop else { return }
        if let activity = activities[id] {
            let queued = activity.queued?.appending(draft) ?? draft
            activities[id]?.queued = queued
            return
        }
        let message = ChatMessage(
            role: .user, text: draft.text,
            attachments: draft.attachments.isEmpty ? nil : draft.attachments, at: now)
        update(id, now: now) { $0.messages.append(message) }
        activities[id] = ChatActivity()
        Task { await run(id, message: draft, allowRestart: true) }
    }

    /// `nil` takes a move back that failed. Without a new `updatedAt`: the move is not a
    /// message, so the chat keeps its place.
    public func setMovedToDesktop(_ id: UUID, at date: Date?) {
        update(id) { $0.movedToDesktopAt = date }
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
        // Files of a queued or handed-back message belong to this chat too.
        let unsent =
            (activities[id]?.queued?.attachments ?? []) + (returnedDrafts[id]?.attachments ?? [])
        stop(id)
        activities[id] = nil
        if let chat = chat(id) {
            attachmentStore.discard(chat.messages.flatMap { $0.attachments ?? [] } + unsent)
        }
        returnedDrafts[id] = nil
        chats.removeAll { $0.id == id }
        do {
            try configuration.store.delete(id)
        } catch {
            saveError = "Couldn't delete the chat file: \(error.localizedDescription)"
        }
    }

    public func takeReturnedDraft(_ id: UUID) -> ChatDraft? {
        returnedDrafts.removeValue(forKey: id)
    }

    // MARK: Running

    private func run(_ id: UUID, message: ChatDraft, allowRestart: Bool) async {
        guard let chat = chat(id) else { return }
        guard let executable = await executable(for: chat.agent) else {
            fail(id, .binaryMissing(chat.agent))
            return
        }
        let directory: URL
        do {
            directory = try self.directory(for: chat)
        } catch let failure as ChatFailure {
            fail(id, failure)
            return
        } catch {
            fail(id, .other(error.localizedDescription))
            return
        }
        if chat.effectiveMode == .code {
            let file = configuration.claudeTrustFile
            let trusted = await Task.detached(priority: .userInitiated) {
                ClaudeTrust.isTrusted(directory, file: file)
            }.value
            guard trusted else {
                fail(id, .projectUntrusted(directory.path))
                return
            }
        }
        let input: ChatInput
        do {
            input = try await Self.input(for: chat, message, store: attachmentStore)
        } catch let error as ChatAttachmentError {
            fail(id, .attachment(error))
            return
        } catch {
            fail(id, .other(error.localizedDescription))
            return
        }
        guard activities[id]?.stopRequested == false else {
            finish(id, now: .now)
            return
        }
        let process: ChatProcess
        do {
            process = try ChatProcess.launch(
                executable: executable,
                arguments: arguments(for: chat, directory: directory, input: input),
                directory: directory,
                environment: environment(executable: executable, mode: chat.effectiveMode),
                input: input.stdin)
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
            await run(id, message: message, allowRestart: false)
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

    private struct ChatInput: Sendable {
        let stdin: Data
        let images: [URL]
        /// Claude Ask and Code: the project's AGENTS.md.
        let projectNotes: String?
    }

    /// Reads and base64-encodes the files, and reads the project's notes, away from the main
    /// actor.
    private nonisolated static func input(
        for chat: Chat, _ message: ChatDraft, store: ChatAttachmentStore
    ) async throws -> ChatInput {
        let agent = chat.agent
        let project = chat.effectiveMode.needsProject ? chat.project : nil
        return try await Task.detached(priority: .userInitiated) {
            switch agent {
            case .claude:
                let line = try ChatPayload.claudeLine(
                    text: message.text, attachments: message.attachments, store: store)
                let notes = project.flatMap(ChatCommand.projectNotes(in:))
                return ChatInput(stdin: line, images: [], projectNotes: notes)
            case .codex:
                let codex = try ChatPayload.codexInput(
                    text: message.text, attachments: message.attachments, store: store)
                return ChatInput(
                    stdin: Data(codex.prompt.utf8), images: codex.images, projectNotes: nil)
            }
        }.value
    }

    private func arguments(for chat: Chat, directory: URL, input: ChatInput) -> [String] {
        switch chat.agent {
        case .claude:
            ChatCommand.claudeArguments(
                sessionID: chat.sessionID ?? chat.id.uuidString.lowercased(),
                resume: chat.sessionStarted, model: chat.model, mode: chat.effectiveMode,
                directory: directory, projectNotes: input.projectNotes)
        case .codex:
            ChatCommand.codexArguments(
                threadID: chat.sessionStarted ? chat.sessionID : nil,
                model: chat.model ?? configuration.codexDefaultModel(),
                mode: chat.effectiveMode, directory: directory, images: input.images)
        }
    }

    /// Where a chat's CLI runs, and where Continue in Terminal goes: the project for Ask and
    /// Code, which must still exist, else the shared empty chat folder.
    public func directory(for chat: Chat) throws -> URL {
        guard chat.effectiveMode.needsProject else {
            try FileManager.default.createDirectory(
                at: configuration.workspace, withIntermediateDirectories: true)
            return configuration.workspace
        }
        guard let project = chat.project else { throw ChatFailure.projectMissing("(none)") }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: project.path, isDirectory: &isDirectory),
            isDirectory.boolValue
        else { throw ChatFailure.projectMissing(project.path) }
        return project
    }

    /// The CLI may itself call `node` or other tools from the folder it lives in.
    private func environment(executable: String, mode: ChatMode) -> [String: String] {
        var environment = ChatCommand.environment(configuration.environment, mode: mode)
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
            if activities[id]?.failure == nil { activities[id]?.failure = explained(failure, id) }
        case .warning(let failure):
            if activities[id]?.warning == nil { activities[id]?.warning = failure }
        case .toolStart(let tool):
            activities[id]?.tool = tool
        case .approvalRequested(let tool):
            activities[id]?.awaitingApproval = tool
        case .approvalAnswered:
            activities[id]?.awaitingApproval = nil
        }
    }

    /// A refused request only means a refused file when the chat has files; otherwise the
    /// API's own words (such as "Prompt is too long") say more.
    private func explained(_ failure: ChatFailure, _ id: UUID) -> ChatFailure {
        guard case .fileRejected(_, let detail) = failure,
            chat(id)?.messages.contains(where: { $0.attachments?.isEmpty == false }) != true
        else { return failure }
        return .other(detail)
    }

    private func fail(_ id: UUID, _ failure: ChatFailure) {
        activities[id]?.failure = failure
        finish(id, now: .now)
    }

    /// Saves the answer, then sends the queued message only if the answer finished cleanly.
    private func finish(_ id: UUID, now: Date) {
        guard let activity = activities.removeValue(forKey: id) else { return }
        processes[id] = nil
        if chat(id)?.effectiveMode == .code { codeRunEndedAt[id] = now }
        let text = activity.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let status: ChatMessageStatus =
            activity.failure != nil ? .failed : activity.stopRequested ? .stopped : .done
        let message = ChatMessage(
            role: .assistant, text: text, status: status,
            errorMessage: activity.failure?.message, at: now)
        update(id, now: now) { $0.messages.append(message) }
        guard let queued = activity.queued else { return }
        if status == .done, chat(id)?.isInDesktop == false {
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
