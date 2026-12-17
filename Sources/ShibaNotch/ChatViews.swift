import NotchCore
import SwiftUI

/// The Chat tab: pick an agent and model, ask, and the newest chats under it.
struct ChatSection: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NewChatCard(model: model)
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
    }
}

private struct NewChatCard: View {
    let model: AppModel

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
            ChatField(
                model: model, chatID: nil,
                text: Binding(get: { model.newChatDraft }, set: { model.newChatDraft = $0 }),
                placeholder: "Ask \(model.chatAgent.displayName) a quick question",
                sendTitle: "Ask"
            ) { model.startChat() }
        }
        .padding(8)
        .background(CardBackground())
    }
}

/// Same pill as the tab bar, so the two read as one family of choices.
private struct ChoiceChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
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
    var body: some View {
        VStack(spacing: 10) {
            PixelSpriteView(sprite: .dachshundRun, isAnimating: false)
                .frame(width: 48, height: 24)
                .accessibilityHidden(true)
            Text("Ask without opening a project")
                .font(.system(size: 13, weight: .semibold))
            Text(
                "The reply comes from the Claude or Codex command line tool already installed "
                    + "on this Mac, started in an empty folder. Claude runs with no tools; Codex "
                    + "runs read-only with its shell off. Chats are kept in a folder on this Mac."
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
                        Text("\(chat.agent.displayName) · \(modelLabel)")
                            .foregroundStyle(Theme.textSecondary)
                        if isAnswering {
                            Text("·").foregroundStyle(Theme.textTertiary)
                            Text("Answering").foregroundStyle(Theme.statusWorkingText)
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
