import AppKit
import NotchCore
import SwiftUI

/// Right end of a session row's title line: the branch's PR, "no PR", or nothing to show.
struct SessionPRStatus: View {
    let link: SessionLink

    var body: some View {
        content.font(.caption)
    }

    @ViewBuilder private var content: some View {
        switch link.pr {
        case let .linked(pr)?:
            SessionPRButton(pr: pr)
        case .none?:
            Text("no PR").foregroundStyle(Theme.textSecondary).fixedSize()
        case let .failed(message)?:
            Text("PR ?").foregroundStyle(Theme.textSecondary).fixedSize().help(message)
        case .pending?, nil:
            EmptyView()
        }
    }
}

/// Second line of a session row: branch chip on the left, time since the last event on the right.
struct SessionMetaLine: View {
    let link: SessionLink?
    let lastEventAt: Date

    var body: some View {
        HStack(spacing: 6) {
            if let link { branchChip(link.git) }
            Spacer(minLength: 8)
            // Minute resolution, so a 30 s tick keeps it current without per-second redraws.
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(ShortAge.format(since: lastEventAt, now: context.date))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize()
            }
            .help(lastEventAt.formatted(date: .omitted, time: .shortened))
        }
        .font(.caption2)
    }

    private func branchChip(_ git: GitContext) -> some View {
        let label = git.branch ?? git.detachedSHA ?? "detached"
        return Text(label)
            .font(.caption2.monospaced())
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(Theme.surfaceControl))
            .help(label)
    }
}

private struct SessionPRButton: View {
    let pr: SessionPR
    @State private var isHovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(pr.url)
        } label: {
            HStack(spacing: 4) {
                Circle().fill(ciColor).frame(width: 6, height: 6)
                Text(verbatim: "#\(pr.number)").monospacedDigit()
                if pr.state != .open {
                    Text(pr.state.rawValue).foregroundStyle(Theme.textSecondary)
                }
                if let threads = pr.unresolvedThreads, threads > 0 {
                    Text(threads == 1 ? "1 thread" : "\(threads) threads")
                        .foregroundStyle(Theme.statusAttention)
                }
            }
            .fixedSize()
            .padding(.horizontal, 4)
            .background(
                Capsule().fill(isHovering ? Theme.surfaceHover : Theme.surfaceNone)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .pointerStyle(.link)
        .accessibilityLabel(accessibilityText)
    }

    private var ciColor: Color {
        switch pr.ciState {
        case .passing: Theme.statusSuccess
        case .failing: Theme.statusDanger
        case .pending: Theme.statusWarning
        case .none: Theme.statusNeutral
        }
    }

    private var accessibilityText: String {
        var parts = ["Open pull request \(pr.number)", pr.state.rawValue, pr.ciState.label]
        if let threads = pr.unresolvedThreads, threads > 0 {
            parts.append("\(threads) unresolved threads")
        }
        return parts.joined(separator: ", ")
    }
}
