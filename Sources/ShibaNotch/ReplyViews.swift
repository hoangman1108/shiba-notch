import NotchCore
import SwiftUI

/// The agent detail's message field and the "Sent from the notch" list under it.
struct ReplySection: View {
    let model: AppModel
    let session: AgentSession
    @FocusState private var fieldFocused: Bool

    private var canSend: Bool { model.messagingSocket(for: session.id) != nil }

    /// Kept on the model so Before/After's Attach to reply can add to it.
    private var draft: Binding<String> {
        Binding(
            get: { model.replyDrafts[session.id] ?? "" },
            set: { model.replyDrafts[session.id] = $0.isEmpty ? nil : $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            field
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
            SentFromNotchList(model: model, items: model.outbox.items(for: session.id))
        }
    }

    private var field: some View {
        HStack(spacing: 6) {
            TextField("Message \(session.displayName)", text: draft)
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
                .disabled(
                    draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Theme.surfaceCard))
        .disabled(!canSend)
    }

    private func send() {
        guard model.send(draft.wrappedValue, to: session.id) != nil else { return }
        draft.wrappedValue = ""
    }
}

private struct SentFromNotchList: View {
    let model: AppModel
    let items: [OutboxItem]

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
                Text(verbatim: item.text)
                    .font(.system(size: 12))
                    .lineLimit(2)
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
            label("Delivered, waiting for Claude", icon: "checkmark", color: Theme.textSecondary)
        case .pickedUp:
            label("Picked up", icon: "checkmark.circle.fill", color: Theme.statusSuccess)
        case let .failed(reason):
            label(reason, icon: "exclamationmark.triangle.fill", color: Theme.statusDangerText)
        }
    }

    private func label(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 10))
            .foregroundStyle(color)
            .lineLimit(2)
    }
}
