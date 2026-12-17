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
        if let problem = chat.attachmentStore.problem(with: newChatAttachments, agent: chatAgent) {
            chatNotice = problem.message
            return
        }
        guard
            let id = chat.startChat(
                agent: chatAgent, model: chatModel, text: newChatDraft,
                attachments: newChatAttachments)
        else { return }
        newChatDraft = ""
        newChatAttachments = []
        chatNotice = nil
        selectedChatID = id
    }

    func sendChat(_ id: UUID) {
        let draft = ChatDraft(text: chatDrafts[id] ?? "", attachments: chatAttachments(for: id))
        guard !draft.isEmpty, let agent = chat.chat(id)?.agent else { return }
        // A message typed while an answer streams joins the queued one, so the limit counts both.
        let queued = chat.activities[id]?.queued?.attachments ?? []
        if let problem = chat.attachmentStore.problem(
            with: queued + draft.attachments, agent: agent)
        {
            chatNotice = problem.message
            return
        }
        chatNotice = nil
        chat.send(draft.text, attachments: draft.attachments, to: id)
        chatDrafts[id] = nil
        chatDraftAttachments[id] = nil
    }

    /// Puts a queued message that was not sent back in the field, ahead of anything typed since.
    func restoreReturnedChatDraft(_ id: UUID) {
        guard let returned = chat.takeReturnedDraft(id) else { return }
        let merged = returned.appending(
            ChatDraft(text: chatDrafts[id] ?? "", attachments: chatAttachments(for: id)))
        chatDrafts[id] = merged.text.isEmpty ? nil : merged.text
        chatDraftAttachments[id] = merged.attachments.isEmpty ? nil : merged.attachments
    }

    /// The files waiting in a field: a thread's composer, or the new-chat card for `nil`.
    func chatAttachments(for id: UUID?) -> [ChatAttachment] {
        guard let id else { return newChatAttachments }
        return chatDraftAttachments[id] ?? []
    }

    private func setChatAttachments(_ attachments: [ChatAttachment], for id: UUID?) {
        if let id {
            chatDraftAttachments[id] = attachments.isEmpty ? nil : attachments
        } else {
            newChatAttachments = attachments
        }
    }

    func removeChatAttachment(_ attachment: ChatAttachment, from id: UUID?) {
        setChatAttachments(chatAttachments(for: id).filter { $0.id != attachment.id }, for: id)
        chat.attachmentStore.discard([attachment])
    }

    /// Quick Look over the files of one message or draft, starting at `attachment`; the arrow
    /// keys move between them. The notch stays pinned while the preview is up, and hands
    /// activation back once it collapses.
    func previewChatAttachment(_ attachment: ChatAttachment, among attachments: [ChatAttachment]) {
        let store = chat.attachmentStore
        let present = attachments.filter {
            FileManager.default.fileExists(atPath: store.url(for: $0).path)
        }
        guard let index = present.firstIndex(of: attachment) else {
            chatNotice = "\(attachment.name) is no longer on this Mac."
            return
        }
        onPinForTyping?()
        rememberFrontApp()
        QuickLookPreview.shared.show(present.map(store.url(for:)), at: index)
    }

    private func rememberFrontApp() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            appBeforeActivation = front
        }
    }

    /// The panel stays open while the picker is up: pinning ignores the pointer leaving, and
    /// the picker sits above the notch's window level. The app is an accessory app, so it
    /// activates first or the picker opens behind the frontmost app.
    func pickChatAttachments(for id: UUID?) {
        onPinForTyping?()
        rememberFrontApp()
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Attach images, PDFs or text files"
        panel.prompt = "Attach"
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.begin { [weak self] response in
            let urls = response == .OK ? panel.urls : []
            Task { @MainActor in
                self?.onPickerClosed?()
                await self?.importChatAttachments(urls, for: id)
            }
        }
    }

    /// Command-V with files or a copied image on the pasteboard attaches them to the draft of
    /// `id`; text is left to the field. Returns whether the paste was taken.
    func pasteChatAttachments(for id: UUID?) -> Bool {
        let pasteboard = NSPasteboard.general
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options)
            as? [URL] ?? []
        let png = pasteboard.data(forType: .png)
        let image = png.map { ($0, "png") } ?? pasteboard.data(forType: .tiff).map { ($0, "tiff") }
        let action = AttachmentIntake.pasteAction(
            hasFileURLs: !urls.isEmpty, hasImage: image != nil,
            hasText: pasteboard.string(forType: .string) != nil)
        guard action == .attach else { return false }
        if !urls.isEmpty {
            Task { await importChatAttachments(urls, for: id) }
        } else if let (data, ext) = image {
            pasteChatImage(data, extension: ext, for: id)
        }
        return true
    }

    /// The store imports files, so the copied image goes through a temporary one.
    private func pasteChatImage(_ data: Data, extension ext: String, for id: UUID?) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShibaNotch-paste-\(UUID().uuidString)")
        let file = folder.appendingPathComponent("Pasted image.\(ext)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file)
        } catch {
            chatNotice = "Could not read the copied image: \(error.localizedDescription)"
            return
        }
        Task {
            await importChatAttachments([file], for: id)
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// Copies the files in off the main actor (an image may be converted to PNG), keeping the
    /// message under the per-message total; each file that can't be attached gets a line.
    func importChatAttachments(_ urls: [URL], for id: UUID?) async {
        guard !urls.isEmpty else { return }
        chatImports.insert(id)
        defer { chatImports.remove(id) }
        let store = chat.attachmentStore
        let results = await Task.detached(priority: .userInitiated) {
            urls.map { url in Result { try store.importFile(url) } }
        }.value
        // The chat may have been deleted while the picker was up.
        if let id, chat.chat(id) == nil {
            store.discard(results.compactMap { try? $0.get() })
            return
        }
        var attachments = chatAttachments(for: id)
        var problems: [String] = []
        for result in results {
            switch result {
            case .success(let attachment):
                let total = attachments.reduce(0) { $0 + $1.byteCount } + attachment.byteCount
                if total > ChatAttachmentStore.messageLimit {
                    store.discard([attachment])
                    problems.append("\(attachment.name) would take this message over 20 MB.")
                } else {
                    attachments.append(attachment)
                }
            case .failure(let error):
                problems.append(
                    (error as? ChatAttachmentError)?.message ?? error.localizedDescription)
            }
        }
        setChatAttachments(attachments, for: id)
        if !problems.isEmpty { chatNotice = problems.joined(separator: " ") }
        chatFieldFocusRequest += 1
    }

    func deleteChat(_ id: UUID) {
        chat.delete(id)
        chat.attachmentStore.discard(chatAttachments(for: id))
        chatDraftAttachments[id] = nil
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
