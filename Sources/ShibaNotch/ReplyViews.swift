import NotchCore
import SwiftUI

/// The agent detail's message field and the "Sent from the notch" list under it. Images and
/// files pasted or dropped on the field ride along as absolute paths in the message.
struct ReplySection: View {
    let model: AppModel
    let session: AgentSession
    @FocusState private var fieldFocused: Bool
    @State private var pasteMonitor = PasteMonitor()
    @State private var dropTargeted = false
    @State private var problem: String?

    private var canSend: Bool { model.messagingSocket(for: session.id) != nil }

    /// Kept on the model so Before/After's Attach to reply can add to it.
    private var draft: Binding<String> {
        Binding(
            get: { model.replyDrafts[session.id] ?? "" },
            set: { model.replyDrafts[session.id] = $0.isEmpty ? nil : $0 })
    }

    private var attachments: [ReplyAttachment] { model.replyAttachments[session.id] ?? [] }

    private var hasContent: Bool {
        !attachments.isEmpty
            || !draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !attachments.isEmpty {
                AttachmentStrip(attachments: attachments, remove: removeAttachment)
            }
            field
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.statusDangerText)
                    .lineLimit(3)
                    .padding(.horizontal, 8)
            }
            if canSend {
                Text("Claude receives this as a message from another session.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 8)
            } else {
                Text("Replies work once this session runs the updated hook. "
                    + "Send it one prompt after updating.")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 8)
            }
            SentFromNotchList(
                model: model, items: model.outbox.items(for: session.id), phase: session.phase)
        }
        .onAppear {
            pasteMonitor.start(isActive: { fieldFocused && canSend }, onPaste: add)
        }
        .onDisappear { pasteMonitor.stop() }
    }

    private var field: some View {
        HStack(spacing: 6) {
            TextField("Message \(session.displayName), or paste an image", text: draft)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($fieldFocused)
                .onSubmit(send)
                // A hover-opened panel cannot take typing; pin it like the hot key does.
                .simultaneousGesture(TapGesture().onEnded {
                    model.onPinForTyping?()
                    fieldFocused = true
                })
            Button("Send", action: send)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .disabled(!hasContent)
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Theme.surfaceCard))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(Theme.actionApprove, lineWidth: dropTargeted ? 1.5 : 0))
        .disabled(!canSend)
        .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted) { providers in
            guard canSend else { return false }
            Task { @MainActor in
                var results: [Result<ReplyAttachment, AttachmentRejection>] = []
                for provider in providers {
                    if let result = await AttachmentSources.dropped(provider) {
                        results.append(result)
                    }
                }
                add(results)
            }
            return true
        }
    }

    private func add(_ results: [Result<ReplyAttachment, AttachmentRejection>]) {
        // A drop can finish loading after the session ended and its drafts were cleared.
        guard model.sessions.contains(where: { $0.id == session.id }) else { return }
        let merged = AttachmentIntake.merge(results, into: attachments)
        model.replyAttachments[session.id] = merged.attachments.isEmpty ? nil : merged.attachments
        problem = merged.rejections.first?.localizedDescription
    }

    private func removeAttachment(_ id: UUID) {
        let remaining = attachments.filter { $0.id != id }
        model.replyAttachments[session.id] = remaining.isEmpty ? nil : remaining
        problem = nil
    }

    private func send() {
        guard hasContent else { return }
        do {
            guard try model.send(draft.wrappedValue, attachments: attachments, to: session.id)
                != nil else { return }
        } catch {
            problem = "Could not save the attachments: \(error.localizedDescription)"
            return
        }
        draft.wrappedValue = ""
        model.replyAttachments[session.id] = nil
        problem = nil
    }
}

private struct SentFromNotchList: View {
    let model: AppModel
    let items: [OutboxItem]
    let phase: AgentPhase

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CapsSectionHeader(title: "Sent from the notch", count: items.count)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items.reversed()) { row($0) }
                }
            }
        }
    }

    private func row(_ item: OutboxItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    if !item.text.isEmpty {
                        Text(verbatim: item.text)
                            .font(.system(size: 12))
                            .lineLimit(2)
                    }
                    if !item.attachments.isEmpty {
                        attachmentsLine(item.attachments)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if item.state == .queued {
                    Button("Cancel") { model.cancelMessage(item.id) }
                        .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                }
            }
            status(item)
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func status(_ item: OutboxItem) -> some View {
        switch item.state {
        case .queued:
            label("Scheduled for \(item.sendAt.formatted(date: .omitted, time: .shortened))",
                  icon: "clock", color: Theme.textSecondary)
        case .sending:
            label("Sending…", icon: "arrow.up.circle", color: Theme.textSecondary)
        case .delivered:
            label(Outbox.deliveredLabel(phase: phase),
                  icon: phase == .working ? "tray.full" : "checkmark", color: Theme.textSecondary)
        case .pickedUp:
            label("Picked up", icon: "checkmark.circle.fill", color: Theme.statusSuccess)
        case let .failed(reason):
            label(reason, icon: "exclamationmark.triangle.fill", color: Theme.statusDangerText)
        }
    }

    private func attachmentsLine(_ attachments: [SentAttachment]) -> some View {
        let images = attachments.filter { $0.kind == .image }.count
        let files = attachments.count - images
        let parts = [
            images > 0 ? (images == 1 ? "1 image" : "\(images) images") : nil,
            files > 0 ? (files == 1 ? "1 file" : "\(files) files") : nil,
        ].compactMap(\.self)
        return Label(parts.joined(separator: ", "), systemImage: "paperclip")
            .font(.system(size: 11))
            .foregroundStyle(Theme.textSecondary)
            .help(attachments.map(\.path).joined(separator: "\n"))
    }

    private func label(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 10))
            .foregroundStyle(color)
            .lineLimit(2)
    }
}
