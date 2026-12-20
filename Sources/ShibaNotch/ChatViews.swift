import NotchCore
import SwiftUI

/// The Chat tab: pick an agent and model, ask, and the newest chats under it.
struct ChatSection: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NewChatCard(model: model)
            if let notice = model.chatFieldNotices[nil] { ErrorBanner(text: notice) }
            if !model.chat.unreadableFiles.isEmpty {
                ErrorBanner(
                    text: "\(model.chat.unreadableFiles.count) chat file(s) couldn't be "
                        + "read and are left as they are in Application Support.")
            }
            if let error = model.chat.saveError { ErrorBanner(text: error) }
            if let notice = model.chatNotice { ErrorBanner(text: notice) }
            if model.chat.chats.isEmpty {
                ChatEmptyState()
            } else {
                ChatList(model: model)
            }
        }
        .task {
            await model.refreshChatProjects()
            await model.lockChatsOpenedInDesktop()
        }
    }
}

private struct NewChatCard: View {
    let model: AppModel

    private var projectName: String { model.chatProject?.lastPathComponent ?? "the project" }

    private var placeholder: String {
        switch model.chatMode {
        case .chat: "Ask \(model.chatAgent.displayName) a quick question"
        case .ask: "Ask about \(projectName)"
        case .code: "Tell Claude what to do in \(projectName)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 2) {
                ForEach(ChatAgent.allCases, id: \.self) { agent in
                    ChoiceChip(title: agent.displayName, isSelected: model.chatAgent == agent) {
                        model.selectChatAgent(agent)
                    }
                }
                Spacer(minLength: 8)
                ModelMenu(model: model)
            }
            HStack(spacing: 2) {
                ForEach(ChatMode.allCases, id: \.self) { mode in
                    let blocker = mode == .code ? model.codeModeBlocker : nil
                    ChoiceChip(title: mode.displayName, isSelected: model.chatMode == mode) {
                        model.selectChatMode(mode)
                    }
                    .disabled(blocker != nil)
                    .help(blocker ?? ModeNote.summary(mode))
                }
                Spacer(minLength: 8)
                if model.chatMode.needsProject { ProjectMenu(model: model) }
            }
            if let note = ModeNote.text(
                mode: model.chatMode, agent: model.chatAgent, project: projectName)
            {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
            }
            ChatField(
                model: model, chatID: nil,
                text: Binding(get: { model.newChatDraft }, set: { model.newChatDraft = $0 }),
                placeholder: placeholder,
                sendTitle: model.chatMode == .code ? "Start" : "Ask"
            ) { model.startChat() }
        }
        .padding(8)
        .background(CardBackground())
    }
}

/// What a mode may do, said where the user picks it.
enum ModeNote {
    static func summary(_ mode: ChatMode) -> String {
        switch mode {
        case .chat: "Answers from what the model knows, with no access to your files"
        case .ask: "Reads a project's files to answer, and changes nothing"
        case .code: "A full Claude Code session in a project; edits wait for your OK"
        }
    }

    static func text(mode: ChatMode, agent: ChatAgent, project: String) -> String? {
        switch (mode, agent) {
        case (.chat, _):
            nil
        case (.ask, .claude):
            "Claude can read and search files in \(project). It can't change them or run "
                + "commands, and can't read outside the folder."
        case (.ask, .codex):
            "Codex reads with its shell, so it can also read files outside \(project). Its "
                + "sandbox blocks every change."
        case (.code, _):
            "Runs with your Claude Code settings in \(project). Each edit or command your "
                + "settings don't already allow waits for your OK in the notch."
        }
    }
}

private struct ProjectMenu: View {
    let model: AppModel

    var body: some View {
        Menu {
            ForEach(model.chatProjects, id: \.path) { project in
                Button(project.name) { model.chatProject = project.url }
                    .help(project.path)
            }
            if !model.chatProjects.isEmpty { Divider() }
            Button("Choose Folder…") { model.pickChatProject() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "folder").font(.system(size: 10, weight: .semibold))
                Text(model.chatProject?.lastPathComponent ?? "Choose project")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: 200)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 8)
        .help(model.chatProject?.path ?? "Folder for new Ask and Code chats")
        .accessibilityLabel("Project, \(model.chatProject?.lastPathComponent ?? "none")")
    }
}

/// Same pill as the tab bar, so the two read as one family of choices.
private struct ChoiceChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    private var color: Color {
        if !isEnabled { return Theme.textTertiary }
        return isSelected ? Theme.textPrimary : Theme.textSecondary
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(isSelected ? Theme.surfaceControl : Theme.surfaceNone))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ModelMenu: View {
    let model: AppModel

    var body: some View {
        Menu {
            Button("Default") { model.chatModel = nil }
            if !model.chatModelOptions.isEmpty { Divider() }
            ForEach(model.chatModelOptions, id: \.id) { option in
                Button(option.label) { model.chatModel = option.id }
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.chatModelLabel(model.chatModel, agent: model.chatAgent))
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.textSecondary)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 8)
        .help("Model for new chats")
        .accessibilityLabel(
            "Model, \(model.chatModelLabel(model.chatModel, agent: model.chatAgent))")
    }
}

/// A one-to-five line field with its send button; Return sends, Option-Return breaks a line.
/// The paperclip adds files to the draft of `chatID` (the new-chat card for `nil`).
struct ChatField: View {
    let model: AppModel
    let chatID: UUID?
    @Binding var text: String
    let placeholder: String
    let sendTitle: String
    /// Inset darker inside a card; the card fill where it sits straight on the panel.
    var fill = Theme.surfaceCode
    let onSend: () -> Void
    @FocusState private var focused: Bool
    @State private var pasteMonitor = PasteMonitor()
    @State private var dropTargeted = false

    private var attachments: [ChatAttachment] { model.chatAttachments(for: chatID) }

    private var canSend: Bool {
        !ChatDraft(text: text, attachments: attachments).isEmpty
            && !model.isImportingChatAttachments(for: chatID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !attachments.isEmpty {
                AttachmentChips(
                    attachments: attachments, store: model.chat.attachmentStore,
                    onOpen: { model.previewChatAttachment($0, among: attachments) },
                    onRemove: { model.removeChatAttachment($0, from: chatID) })
                .padding(.top, 4)
            }
            fieldRow
        }
        .padding(.leading, 4)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Theme.actionApprove, lineWidth: dropTargeted ? 1.5 : 0))
        .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted) { providers in
            Task { await model.dropChatAttachments(providers, for: chatID) }
            return true
        }
        .onChange(of: model.chatFieldFocusRequest) { focused = true }
        .onAppear { pasteMonitor.start { focused && model.pasteChatAttachments(for: chatID) } }
        .task { if model.takeFieldFocus() { focused = true } }
        .onDisappear { pasteMonitor.stop() }
    }

    private var fieldRow: some View {
        HStack(alignment: .bottom, spacing: 4) {
            Button {
                model.pickChatAttachments(for: chatID)
            } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle())
            .help("Attach images, PDFs or text files")
            .accessibilityLabel("Attach files")
            TextField(placeholder, text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .lineLimit(1...5)
                .focused($focused)
                .onSubmit { if canSend { onSend() } }
                .padding(.vertical, 3)
            Button(sendTitle, action: onSend)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .disabled(!canSend)
        }
    }
}

private struct ChatEmptyState: View {
    @AppStorage(AvatarTheme.defaultsKey) private var theme: AvatarTheme = .zoo

    var body: some View {
        VStack(spacing: 10) {
            PixelSpriteView(sprite: theme.runner, playback: .still)
                .frame(width: 48, height: 24)
                .accessibilityHidden(true)
            Text("Ask a quick question, or about a project")
                .font(.system(size: 13, weight: .semibold))
            Text(
                "Replies come from the Claude or Codex command line tool already installed on "
                    + "this Mac. Chat runs in an empty folder with no tools. Ask reads the "
                    + "project you pick and changes nothing. Code is a full Claude Code session "
                    + "in it. Chats are kept in a folder on this Mac."
            )
            .font(.system(size: 11))
            .foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

private struct ChatList: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CapsSectionHeader(title: "Chats", count: model.chat.chats.count)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.chat.chats) { chat in
                    ChatRow(
                        chat: chat,
                        modelLabel: model.chatModelLabel(chat.model, agent: chat.agent),
                        isAnswering: model.chatActivity(chat.id) != nil
                    ) { model.selectedChatID = chat.id }
                }
            }
        }
    }
}

private struct ChatRow: View {
    let chat: Chat
    let modelLabel: String
    let isAnswering: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: chat.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text(ChatLabels.subtitle(chat, modelLabel: modelLabel))
                            .foregroundStyle(Theme.textSecondary)
                        if isAnswering {
                            Text("·").foregroundStyle(Theme.textTertiary)
                            Text("Answering").foregroundStyle(Theme.statusWorkingText)
                        } else if chat.isInDesktop {
                            Text("·").foregroundStyle(Theme.textTertiary)
                            Text("In Claude Desktop").foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AgeText(since: chat.updatedAt)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(hovering ? Theme.surfaceHover : Theme.surfaceNone)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the chat")
    }
}

enum ChatLabels {
    /// "Ask · shiba-notch · Claude · Opus"; a plain chat leaves out the mode and folder.
    static func subtitle(_ chat: Chat, modelLabel: String) -> String {
        var parts = [chat.agent.displayName, modelLabel]
        if chat.effectiveMode != .chat {
            parts.insert(chat.effectiveMode.displayName, at: 0)
            if let project = chat.project { parts.insert(project.lastPathComponent, at: 1) }
        }
        return parts.joined(separator: " · ")
    }
}
