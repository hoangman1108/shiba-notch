import NotchCore
import SwiftUI

/// The slim strip under the notch for the oldest pending approval. Answering here never opens
/// the full panel; the "…" menu does (on Inbox), or brings up the session's own app. No keyboard
/// shortcuts: the banner takes key status from the user's app only while a deny note or typed
/// answer is being written. The hot-key panel's Inbox keeps Command-Return and Command-Delete.
struct ApprovalBanner: View {
    let approval: PendingApproval
    let waitingCount: Int
    let decide: (UUID, ApprovalDecision) -> Void
    let onOpen: () -> Void
    /// "Ghostty" when the session is known; nil hides "Open in …".
    let appName: String?
    let openSession: () -> Void
    /// True while a note field is up, so the panel can take the keyboard.
    var onTyping: (Bool) -> Void = { _ in }

    @State private var writingNote = false

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }
    private var othersCount: Int { max(0, waitingCount - 1) }

    var body: some View {
        Group {
            if let question = approval.question {
                QuestionBannerContent(
                    approval: approval,
                    question: question,
                    othersCount: othersCount,
                    decide: decide,
                    onOpen: onOpen,
                    appName: appName,
                    openSession: openSession,
                    onTyping: onTyping
                )
            } else {
                permissionContent
            }
        }
        .padding(.horizontal, 14)
        .frame(height: NotchGeometry.bannerContentHeight(isQuestion: approval.question != nil))
        .onChange(of: approval.id) {
            // Also when the old banner was a question whose typed-answer field went with it.
            writingNote = false
            onTyping(false)
        }
    }

    private var permissionContent: some View {
        HStack(spacing: 10) {
            ToolTile(toolName: approval.toolName)
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                if writingNote {
                    InlineNoteField(
                        placeholder: "Tell Claude why, or what to do instead",
                        sendTitle: "Deny",
                        allowsBlank: true,
                        send: denyWithNote,
                        cancel: { setWritingNote(false) }
                    )
                } else {
                    commandLine
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CountdownRing(createdAt: approval.createdAt, deadline: approval.deadline)
            if !writingNote {
                moreButton
                denyButton
                allowButton
            }
        }
    }

    private func setWritingNote(_ writing: Bool) {
        guard writingNote != writing else { return }
        writingNote = writing
        onTyping(writing)
    }

    private func denyWithNote(_ note: String) {
        setWritingNote(false)
        decide(approval.id, .denyWithNote(note))
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(ApprovalFormatter.prompt(toolName: approval.toolName))
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
            Text(project)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
            if othersCount > 0 {
                Text("+\(othersCount)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.statusAttention)
                    .fixedSize()
                    .accessibilityLabel("\(othersCount) more waiting")
            }
        }
    }

    private var commandLine: some View {
        Text(verbatim: approval.toolName == "Bash" ? "$ \(approval.summary)" : approval.summary)
            .font(.system(size: 11).monospaced())
            .foregroundStyle(Theme.textCode)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(approval.summary)
    }

    private var moreButton: some View {
        Menu {
            Button("Deny…") { setWritingNote(true) }
                .help("Deny and tell Claude why")
            if let rule = approval.repoRule, let label = Self.ruleLabel(rule) {
                Button("Always allow \(label) in this repo") {
                    decide(approval.id, .allowInRepo)
                }
            }
            Button("Show everything waiting", action: onOpen)
            if let appName {
                Button("Open in \(appName)", action: openSession)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PressScaleStyle())
        .fixedSize()
        .help("More")
        .accessibilityLabel("More actions")
    }

    /// nil when the rules do not fit a menu item: saving a rule the user could not read
    /// is worse than answering in Claude Code.
    static func ruleLabel(_ rule: RepoAllowRule) -> String? {
        let text = rule.rules.joined(separator: ", ")
        return text.count > 48 ? nil : text
    }

    private var allowButton: some View {
        Button("Allow") { decide(approval.id, .allow) }
            .buttonStyle(ActionButtonStyle(fill: Theme.actionApprove))
            .accessibilityLabel("Allow \(approval.toolName) in \(project)")
    }

    private var denyButton: some View {
        Button("Deny") { decide(approval.id, .deny) }
            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            .accessibilityLabel("Deny \(approval.toolName) in \(project)")
    }
}
