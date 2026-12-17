import AppKit
import NotchCore

extension AppModel {
    static func chatConfiguration() -> ChatRunner.Configuration {
        ChatRunner.Configuration(
            store: ChatStore(directory: ChatStore.defaultDirectory),
            workspace: ChatStore.defaultWorkspace,
            resolveExecutable: { await ChatExecutableLocator.locate($0.executableName) },
            codexDefaultModel: { ChatModelCatalog.codexDefaultModel() })
    }

    var chatModelOptions: [ChatModelOption] {
        switch chatAgent {
        case .claude: ChatModelCatalog.claude
        case .codex: codexModels
        }
    }

    func chatModelLabel(_ id: String?, agent: ChatAgent) -> String {
        guard let id else { return "Default" }
        let options = agent == .claude ? ChatModelCatalog.claude : codexModels
        return options.first { $0.id == id }?.label ?? id
    }

    func chatActivity(_ id: UUID) -> ChatActivity? {
        #if DEBUG
            if let staged = stagedChatActivities[id] { return staged }
        #endif
        return chat.activities[id]
    }

    func selectChatAgent(_ agent: ChatAgent) {
        guard agent != chatAgent else { return }
        chatAgent = agent
        chatModel = nil
    }

    func startChat() {
        guard let id = chat.startChat(agent: chatAgent, model: chatModel, text: newChatDraft)
        else { return }
        newChatDraft = ""
        selectedChatID = id
    }

    func sendChat(_ id: UUID) {
        let text = chatDrafts[id] ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        chat.send(text, to: id)
        chatDrafts[id] = nil
    }

    /// Puts a queued message that was not sent back in the field, ahead of anything typed since.
    func restoreReturnedChatDraft(_ id: UUID) {
        guard let returned = chat.takeReturnedDraft(id) else { return }
        let typed = chatDrafts[id] ?? ""
        chatDrafts[id] = typed.isEmpty ? returned : returned + "\n\n" + typed
    }

    func deleteChat(_ id: UUID) {
        chat.delete(id)
        chatDrafts[id] = nil
        try? FileManager.default.removeItem(at: Self.terminalScriptURL(for: id))
        if selectedChatID == id { selectedChatID = nil }
    }

    /// Opens the default app for `.command` files (Terminal unless the user changed it) on a
    /// script that resumes this chat in the interactive CLI. A script file avoids the
    /// Automation permission that scripting a terminal would need.
    func continueChatInTerminal(_ id: UUID) {
        guard let chat = chat.chat(id),
            let command = ChatCommand.terminalCommand(
                for: chat, workspace: ChatStore.defaultWorkspace)
        else {
            chatNotice = "This chat has no CLI session yet. Send a message first."
            return
        }
        let url = Self.terminalScriptURL(for: id)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "#!/bin/zsh -l\n\(command)\n".write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o700], ofItemAtPath: url.path)
        } catch {
            chatNotice = "Couldn't write the Terminal script: \(error.localizedDescription)"
            return
        }
        chatNotice =
            NSWorkspace.shared.open(url) ? nil : "macOS couldn't open \(url.lastPathComponent)."
    }

    /// Kept out of the chat folder, which stays empty for the CLIs.
    private static func terminalScriptURL(for id: UUID) -> URL {
        ChatStore.defaultDirectory.deletingLastPathComponent()
            .appendingPathComponent("terminal", isDirectory: true)
            .appendingPathComponent("continue-\(id.uuidString).command")
    }
}
