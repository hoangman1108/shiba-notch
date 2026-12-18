import NotchCore
import SwiftUI

/// One agent, pushed over the Sessions tab: who it is, where it stands, a field to message it,
/// what the notch sent it, and its recent tool calls.
struct AgentDetailView: View {
    let model: AppModel
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            BackButton(title: "Sessions") { model.selectedAgentID = nil }
            VStack(alignment: .leading, spacing: 8) {
                AgentDetailHeader(
                    session: session,
                    appName: model.focusAppName(sessionID: session.id)
                ) { model.focus(sessionID: session.id) }
                if let message = session.lastMessage { lastMessage(message) }
            }
            ReplySection(model: model, session: session)
            BeforeAfterSection(model: model, sessionId: session.id)
            ActivitySection(entries: Array(model.activityLog.recent(for: session.id).reversed()))
        }
    }

    private func lastMessage(_ message: String) -> some View {
        Text(verbatim: message)
            .font(.system(size: 12))
            .foregroundStyle(session.lastMessageIsPrompt ? Theme.textUserPrompt : Theme.textCode)
            .lineLimit(4)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
    }
}

struct BackButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .help("Back (Escape)")
        .accessibilityLabel("Back to \(title.lowercased())")
    }
}

private struct AgentDetailHeader: View {
    let session: AgentSession
    let appName: String?
    let onOpen: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SessionAvatar(phase: session.phase, isAnimating: true)
                .frame(width: glyphColumnWidth, height: glyphColumnWidth)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(session.agent.productName).foregroundStyle(Theme.textSecondary)
                    Text("·").foregroundStyle(Theme.textTertiary)
                    Text(session.phase.label).foregroundStyle(session.phase.textColor)
                    Text("·").foregroundStyle(Theme.textTertiary)
                    AgeText(since: session.lastEventAt)
                }
                .font(.system(size: 11))
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Open session", action: onOpen)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                .help(appName.map { "Open in \($0)" } ?? "Open session")
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .contain)
    }
}

/// Newest first, "Editing Navigation.swift" with the tool tag and its age.
private struct ActivitySection: View {
    let entries: [ToolActivity]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CapsSectionHeader(title: "Activity", count: entries.count)
            if entries.isEmpty {
                Text("No tool calls yet")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 8)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        row(entry)
                    }
                }
            }
        }
    }

    private func row(_ entry: ToolActivity) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: entry.label)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)
            ToolTagChip(tool: entry.tool)
            Spacer(minLength: 8)
            AgeText(since: entry.at)
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }
}

/// Mote-style caps header in tertiary text: "ACTIVITY 12".
struct CapsSectionHeader: View {
    let title: String
    let count: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
            if let count {
                Text("\(count)").font(.system(size: 10).monospacedDigit())
            }
        }
        .foregroundStyle(Theme.textTertiary)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(.isHeader)
    }
}
