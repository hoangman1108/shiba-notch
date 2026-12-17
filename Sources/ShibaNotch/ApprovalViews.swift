import NotchCore
import SwiftUI

struct ApprovalRow: View {
    let approval: PendingApproval
    let isFirst: Bool
    let decide: (UUID, ApprovalDecision) -> Void

    @State private var writingNote = false
    @FocusedValue(\.noteFieldFocused) private var typingNote

    /// Shortcuts belong to the first card, and to no card while any note field has focus.
    private var hasShortcuts: Bool { isFirst && typingNote != true }

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            codeBlock
            if writingNote {
                InlineNoteField(
                    placeholder: "Tell Claude why, or what to do instead",
                    sendTitle: "Deny",
                    allowsBlank: true,
                    send: { decide(approval.id, .denyWithNote($0)) },
                    cancel: { writingNote = false }
                )
            } else {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    denyWithNoteButton
                    denyButton
                    allowButton
                }
            }
        }
        .padding(8)
        .background(CardBackground())
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            ToolTile(toolName: approval.toolName)
            VStack(alignment: .leading, spacing: 0) {
                Text(project)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(approval.toolName)
                    .font(.system(size: 10).monospaced())
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            CountdownRing(createdAt: approval.createdAt, deadline: approval.deadline)
        }
    }

    private var codeBlock: some View {
        commandText
            .font(.system(size: 11).monospaced())
            .foregroundStyle(Theme.textCode)
            .lineLimit(3)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.surfaceCode)
            )
    }

    private var commandText: Text {
        guard approval.toolName == "Bash" else { return Text(verbatim: approval.summary) }
        let prompt = Text(verbatim: "$ ").foregroundStyle(Theme.textTertiary)
        return Text("\(prompt)\(Text(verbatim: approval.summary))")
    }

    private var denyWithNoteButton: some View {
        Button("Deny…") { writingNote = true }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .help("Deny and tell Claude why")
            .accessibilityLabel("Deny \(approval.toolName) in \(project) with a note")
    }

    /// Only the first card's Allow is filled: it is the one Cmd+Return answers.
    @ViewBuilder private var allowButton: some View {
        let fill = isFirst ? Theme.actionApprove : Theme.surfaceControl
        let button = Button("Allow") { decide(approval.id, .allow) }
            .buttonStyle(ActionButtonStyle(fill: fill))
            .accessibilityLabel("Allow \(approval.toolName) in \(project)")
        if hasShortcuts {
            button.keyboardShortcut(.return, modifiers: .command).help("Allow (Command-Return)")
        } else {
            button
        }
    }

    @ViewBuilder private var denyButton: some View {
        let button = Button("Deny") { decide(approval.id, .deny) }
            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            .accessibilityLabel("Deny \(approval.toolName) in \(project)")
        if hasShortcuts {
            button.keyboardShortcut(.delete, modifiers: .command).help("Deny (Command-Delete)")
        } else {
            button
        }
    }
}
