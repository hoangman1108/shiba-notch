import AppKit
import NotchCore
import SwiftUI

/// One chat, pushed over the Chat tab: header with actions, the messages, the answer that is
/// streaming, and the field. The page scrolls from the bottom so the newest text stays in view.
struct ChatThreadView: View {
    let model: AppModel
    let chat: Chat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activity: ChatActivity? { model.chatActivity(chat.id) }

    private var draft: Binding<String> {
        Binding(
            get: { model.chatDrafts[chat.id] ?? "" },
            set: { model.chatDrafts[chat.id] = $0.isEmpty ? nil : $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Above the messages, so an action's hover hint is drawn over them.
            ChatThreadHeader(model: model, chat: chat, isAnswering: activity != nil)
                .zIndex(1)
            if let notice = model.chatNotice, !chat.isInDesktop { ErrorBanner(text: notice) }
            VStack(alignment: .leading, spacing: 16) {
                ForEach(chat.messages) { message in
                    switch message.role {
                    case .user:
                        UserBubble(
                            text: message.text, attachments: message.attachments ?? [],
                            store: model.chat.attachmentStore,
                            onOpen: { model.previewChatAttachment($0, among: $1) })
                    case .assistant: AnswerView(message: message)
                    }
                }
                if let activity {
                    StreamingAnswer(activity: activity) { model.stopChat(chat.id) }
                }
                // The same card as the Inbox's, without its keyboard shortcuts: Return here
                // belongs to the chat field.
                if let approval = model.pendingApproval(forChat: chat.id) {
                    ApprovalRow(approval: approval, isFirst: false) {
                        model.decide(id: $0, decision: $1)
                    }
                    .transition(reduceMotion ? .opacity : InboxSection.rowTransition)
                }
            }
            .animation(
                .strongEaseOut(0.2), value: model.pendingApproval(forChat: chat.id)?.id)
            if chat.isInDesktop {
                // By the card, whose buttons report here: the page sits at its bottom.
                if let notice = model.chatNotice { ErrorBanner(text: notice) }
                InDesktopCard(
                    hasAttachments: chat.messages.contains { !($0.attachments ?? []).isEmpty },
                    onOpenDesktop: { Task { await model.openChatInDesktop(chat.id) } },
                    onOpenTerminal: { model.continueChatInTerminal(chat.id) },
                    onDelete: { model.deleteChat(chat.id) })
            } else {
                composer
            }
        }
        .onAppear { model.restoreReturnedChatDraft(chat.id) }
        // The panel can reopen straight on a thread, so the list's check may not have run.
        .task(id: chat.id) { await model.lockChatsOpenedInDesktop() }
        .onChange(of: model.chat.returnedDrafts[chat.id]) {
            model.restoreReturnedChatDraft(chat.id)
        }
        .onDisappear { model.chatNotice = nil }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let queued = activity?.queued { QueuedNote(draft: queued) }
            if let notice = model.chatFieldNotices[chat.id] { ErrorBanner(text: notice) }
            ChatField(
                model: model, chatID: chat.id, text: draft,
                placeholder: "Message \(chat.agent.displayName)"
                    + (chat.project.map { " about \($0.lastPathComponent)" } ?? ""),
                sendTitle: activity == nil ? "Send" : "Queue",
                fill: Theme.surfaceCard
            ) { model.sendChat(chat.id) }
        }
    }
}

private struct ChatThreadHeader: View {
    let model: AppModel
    let chat: Chat
    let isAnswering: Bool
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                BackButton(title: "Chat") { model.selectedChatID = nil }
                Spacer(minLength: 8)
                if confirmingDelete { deleteConfirmation } else { actions }
            }
            .zIndex(1)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: chat.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                HStack(spacing: 4) {
                    Text(
                        ChatLabels.subtitle(
                            chat, modelLabel: model.chatModelLabel(chat.model, agent: chat.agent)))
                    Text("·").foregroundStyle(Theme.textTertiary)
                    if isAnswering {
                        Text("Answering").foregroundStyle(Theme.statusWorkingText)
                    } else if chat.isInDesktop {
                        Text("In Claude Desktop")
                    } else {
                        AgeText(since: chat.updatedAt)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .help(chat.projectPath ?? "")
            }
            .padding(.horizontal, 8)
        }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            // The interactive CLI runs with the user's full setup, whatever mode the chat had.
            IconButton(
                symbol: "apple.terminal",
                help: "Continue in Terminal, as a full \(chat.agent.displayName) session"
            ) {
                model.continueChatInTerminal(chat.id)
            }
            // While an answer streams the CLI is writing the session; two writers would clash.
            .disabled(!chat.sessionStarted || isAnswering)
            if chat.agent == .claude {
                IconButton(
                    symbol: "macwindow",
                    help: chat.isInDesktop
                        ? "Open this chat in Claude Desktop" : "Move this chat to Claude Desktop"
                ) {
                    Task { await model.openChatInDesktop(chat.id) }
                }
                // The CLI refuses a session that a running claude process still holds.
                .disabled(!chat.sessionStarted || isAnswering)
            }
            IconButton(symbol: "square.and.pencil", help: "New chat") { model.selectedChatID = nil }
            IconButton(symbol: "trash", help: "Delete chat") { confirmingDelete = true }
        }
    }

    /// Inline rather than a dialog: the panel does not take key focus, so a sheet could open
    /// behind another app.
    private var deleteConfirmation: some View {
        HStack(spacing: 6) {
            Text("Delete this chat?")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
            Button("Cancel") { confirmingDelete = false }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            Button("Delete") { model.deleteChat(chat.id) }
                .buttonStyle(ActionButtonStyle(fill: Theme.actionDestructive))
        }
    }
}

/// Takes the composer's place once the chat moved to Claude Desktop: replies there never come
/// back to the notch, so the notch only offers the places that show the latest messages.
private struct InDesktopCard: View {
    let hasAttachments: Bool
    let onOpenDesktop: () -> Void
    let onOpenTerminal: () -> Void
    let onDelete: () -> Void
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("This chat moved to Claude Desktop", systemImage: "macwindow")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            Text(
                "Replies sent there don't come back to the notch, so this copy stops at the "
                    + "move. Open it in Claude Desktop or Terminal to see the latest messages."
            )
            .font(.system(size: 11))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            if confirmingDelete { deleteConfirmation } else { actions }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
        .accessibilityElement(children: .contain)
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button("Open in Claude Desktop", action: onOpenDesktop)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            Button("Open in Terminal", action: onOpenTerminal)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            Spacer(minLength: 8)
            Button("Delete") { confirmingDelete = true }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .help(deleteNote)
        }
    }

    /// Files attached in the notch live in its own folder, and the session points at them.
    private var deleteNote: String {
        "Deletes the notch's copy. Claude Desktop keeps the conversation"
            + (hasAttachments ? ", but files attached here are removed." : ".")
    }

    private var deleteConfirmation: some View {
        HStack(spacing: 6) {
            Text("Delete the notch's copy?")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 8)
            Button("Cancel") { confirmingDelete = false }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            Button("Delete", action: onDelete)
                .buttonStyle(ActionButtonStyle(fill: Theme.actionDestructive))
        }
    }
}

private struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isEnabled ? Theme.textSecondary : Theme.textTertiary)
                .frame(width: 26, height: 22)
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .panelHint(help)
        .accessibilityLabel(help)
    }
}

private struct UserBubble: View {
    let text: String
    let attachments: [ChatAttachment]
    let store: ChatAttachmentStore
    /// The file clicked, and every file of the message for Quick Look to page through.
    let onOpen: (ChatAttachment, [ChatAttachment]) -> Void

    private var images: [ChatAttachment] { attachments.filter { $0.kind == .image } }
    private var files: [ChatAttachment] { attachments.filter { $0.kind != .image } }
    /// The order they appear in: tiles first, then chips.
    private var ordered: [ChatAttachment] { images + files }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if !images.isEmpty {
                HStack {
                    Spacer(minLength: 48)
                    AttachmentImageTiles(
                        images: images, store: store, onOpen: { onOpen($0, ordered) })
                }
            }
            if !files.isEmpty {
                HStack {
                    Spacer(minLength: 48)
                    AttachmentChips(
                        attachments: files, store: store, alignment: .trailing,
                        onOpen: { onOpen($0, ordered) })
                }
            }
            if !text.isEmpty {
                HStack {
                    Spacer(minLength: 48)
                    Text(verbatim: text)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.surfaceControl))
                }
                .accessibilityLabel("You: \(text)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct AnswerView: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !message.text.isEmpty { AnswerText(text: message.text) }
            switch message.status {
            case .done:
                if message.text.isEmpty {
                    StatusLine(symbol: "ellipsis.bubble", text: "No answer came back")
                } else {
                    CopyButton(text: message.text)
                }
            case .stopped:
                HStack(spacing: 8) {
                    StatusLine(symbol: "stop.circle", text: "Stopped")
                    if !message.text.isEmpty { CopyButton(text: message.text) }
                }
            case .failed:
                ErrorBanner(text: message.errorMessage ?? "The answer failed.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AnswerText: View {
    let text: String

    var body: some View {
        Text(Self.rendered(text))
            .font(.system(size: 12))
            .foregroundStyle(Theme.textCode)
            .lineSpacing(2)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            // Model output can hold links with any scheme; only web links open.
            .environment(\.openURL, OpenURLAction { url in
                ["http", "https"].contains(url.scheme?.lowercased() ?? "")
                    ? .systemAction : .discarded
            })
    }

    /// Inline Markdown (bold, code, links) with the line breaks kept; plain text if it fails.
    static func rendered(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

private struct StreamingAnswer: View {
    let activity: ChatActivity
    let onStop: () -> Void

    private var text: String { activity.text }

    private var status: (String, Color) {
        if let tool = activity.awaitingApproval {
            return ("\(tool) is waiting for your OK", Theme.statusInput)
        }
        if let tool = activity.tool { return ("Using \(tool)", Theme.statusWorkingText) }
        return ("Answering", Theme.statusWorkingText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Plain text while it streams: Markdown is parsed once, when the answer finishes,
            // not again for every token.
            if !text.isEmpty {
                Text(verbatim: text)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textCode)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(status.0)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(status.1)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button(action: onStop) {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .help("Stop this answer")
            }
            .padding(.horizontal, 8)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct QueuedNote: View {
    let draft: ChatDraft

    private var text: String {
        let files = draft.attachments.map(\.name).joined(separator: ", ")
        return [draft.text, files].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Queued, sends when this answer is done", systemImage: "clock")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            Text(verbatim: text)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }
}

private struct StatusLine: View {
    let symbol: String
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 11))
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 8)
    }
}

/// Copy swaps to a check for 1.5 s: scale 0.25→1, opacity, blur 4→0 on a 0.3 s spring.
private struct CopyButton: View {
    let text: String
    @State private var copied = false
    @State private var resetTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: copy) {
            HStack(spacing: 4) {
                ZStack {
                    if copied {
                        Image(systemName: "checkmark").transition(iconTransition)
                    } else {
                        Image(systemName: "doc.on.doc").transition(iconTransition)
                    }
                }
                .frame(width: 12)
                Text(copied ? "Copied" : "Copy")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(copied ? Theme.statusSuccess : Theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(copied ? "Copied" : "Copy answer")
    }

    private var iconTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .scale(scale: 0.25).combined(with: .opacity).combined(with: .blur(radius: 4))
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation(.spring(duration: 0.3, bounce: 0)) { copied = true }
        resetTask?.cancel()
        resetTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.3, bounce: 0)) { copied = false }
        }
    }
}

extension AnyTransition {
    fileprivate static func blur(radius: CGFloat) -> AnyTransition {
        .modifier(active: BlurModifier(radius: radius), identity: BlurModifier(radius: 0))
    }
}

private struct BlurModifier: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View { content.blur(radius: radius) }
}
