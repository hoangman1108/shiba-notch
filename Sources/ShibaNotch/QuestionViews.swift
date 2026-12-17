import NotchCore
import SwiftUI

/// One chip per option, "Something else…" for a typed answer, and "In app", which hands the
/// question back so Claude Code shows its own prompt with each option's description.
struct QuestionChips: View {
    enum Layout {
        /// One row at natural width; the banner checks it fits before showing it.
        case row
        /// One full-width chip per line, wrapping long labels, for the panel card.
        case list
    }

    let approval: PendingApproval
    let question: AskedQuestion
    let layout: Layout
    let decide: (UUID, ApprovalDecision) -> Void
    let somethingElse: () -> Void

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        switch layout {
        case .row:
            HStack(spacing: 6) {
                ForEach(question.options, id: \.self) { label in
                    chip(label) { Text(verbatim: label).lineLimit(1) }
                }
                somethingElseButton
                inAppButton
            }
            .fixedSize()
        case .list:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(question.options, id: \.self) { label in
                    chip(label) {
                        Text(verbatim: label)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                HStack(spacing: 6) {
                    somethingElseButton
                    inAppButton
                }
            }
        }
    }

    private func chip(_ label: String, @ViewBuilder text: () -> some View) -> some View {
        Button { decide(approval.id, .answer(label)) } label: { text() }
            .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            .help(label)
            .accessibilityLabel("Answer \(label) in \(project)")
    }

    private var somethingElseButton: some View {
        Button("Something else…", action: somethingElse)
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .help("Type your own answer")
            .accessibilityLabel("Type your own answer in \(project)")
    }

    private var inAppButton: some View {
        Button("In app") { decide(approval.id, .passthrough) }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .help("Answer in Claude instead")
            .accessibilityLabel("Answer in Claude instead")
    }
}

/// The banner body for a waiting question, on two rows of fixed height: the question, then
/// its chips. Chips that do not fit on one row fall back to a button that opens the panel.
struct QuestionBannerContent: View {
    let approval: PendingApproval
    let question: AskedQuestion
    let othersCount: Int
    let decide: (UUID, ApprovalDecision) -> Void
    let onOpen: () -> Void
    let appName: String?
    let openSession: () -> Void
    let onTyping: (Bool) -> Void

    @State private var typing = false

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ToolTile(toolName: approval.toolName)
                VStack(alignment: .leading, spacing: 2) {
                    titleLine
                    Text(verbatim: question.question)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textCode)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(question.question)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let appName { openInButton(appName) }
                CountdownRing(createdAt: approval.createdAt, deadline: approval.deadline)
            }
            if typing {
                TypedAnswerField(approval: approval, decide: decide) { setTyping(false) }
            } else {
                ViewThatFits(in: .horizontal) {
                    QuestionChips(
                        approval: approval, question: question, layout: .row, decide: decide,
                        somethingElse: { setTyping(true) })
                    Button("Answer", action: onOpen)
                        .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
                        .help("Show the whole question")
                }
            }
        }
        .onChange(of: approval.id) { setTyping(false) }
    }

    private func setTyping(_ value: Bool) {
        guard typing != value else { return }
        typing = value
        onTyping(value)
    }

    private func openInButton(_ appName: String) -> some View {
        Button(action: openSession) {
            HStack(spacing: 3) {
                Text("Open in \(appName)")
                Image(systemName: "arrow.up.forward").font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 11))
            .foregroundStyle(Theme.textSecondary)
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .pointerStyle(.link)
        .help("Answer in \(appName) instead")
    }

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Claude asks")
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
}

/// The panel card for a waiting question: the full question text and its chips.
struct QuestionRow: View {
    let approval: PendingApproval
    let question: AskedQuestion
    let decide: (UUID, ApprovalDecision) -> Void

    @State private var typing = false

    private var project: String { URL(fileURLWithPath: approval.cwd).lastPathComponent }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                ToolTile(toolName: approval.toolName)
                VStack(alignment: .leading, spacing: 0) {
                    Text(project)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(question.header ?? "Question")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                CountdownRing(createdAt: approval.createdAt, deadline: approval.deadline)
            }
            Text(verbatim: question.question)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(4)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if typing {
                TypedAnswerField(approval: approval, decide: decide) { typing = false }
            } else {
                QuestionChips(
                    approval: approval, question: question, layout: .list, decide: decide,
                    somethingElse: { typing = true })
            }
        }
        .padding(8)
        .background(CardBackground())
    }
}

/// "Something else…": the typed text goes back as the question's answer.
private struct TypedAnswerField: View {
    let approval: PendingApproval
    let decide: (UUID, ApprovalDecision) -> Void
    let cancel: () -> Void

    var body: some View {
        InlineNoteField(
            placeholder: "Your answer",
            sendTitle: "Answer",
            allowsBlank: false,
            send: { decide(approval.id, .typedAnswer($0)) },
            cancel: cancel
        )
    }
}
