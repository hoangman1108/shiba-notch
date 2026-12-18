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
                .padding(.horizontal, SessionPRButton.inset)
        case let .failed(message)?:
            Text("PR ?").foregroundStyle(Theme.textSecondary).fixedSize().help(message)
                .padding(.horizontal, SessionPRButton.inset)
        case .pending?, nil:
            EmptyView()
        }
    }
}

/// Second line of a session row: the branch (or detached commit) in a mono chip.
struct SessionBranchLine: View {
    let git: GitContext

    var body: some View {
        let label = git.branch ?? git.detachedSHA ?? "detached"
        Self.chip(label).help(label)
    }

    /// Holds the line's height while git resolves, so the rows below do not move when it lands.
    static var placeholder: some View {
        chip("main").hidden().accessibilityHidden(true)
    }

    private static func chip(_ label: String) -> some View {
        Text(label)
            .font(.caption2.monospaced())
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(Theme.surfaceControl))
    }
}

private struct SessionPRButton: View {
    /// Room for the hover capsule; the plain labels take the same inset so their text lines up.
    static let inset: CGFloat = 4
    let pr: SessionPR
    @State private var isHovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(pr.url)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: pr.ciState.symbol)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(ciColor)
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
            .padding(.horizontal, Self.inset)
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
