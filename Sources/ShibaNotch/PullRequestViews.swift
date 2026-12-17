import AppKit
import NotchCore
import SwiftUI

enum PRGroupKind: String {
    case open
    case draft

    var title: String {
        switch self {
        case .open: "Open"
        case .draft: "Draft"
        }
    }
}

/// Open first, then Draft, across all roles. Rows sort like PRService (role, newest update,
/// id), a total order, so rows never reshuffle when only CI changes.
func prGrouping(_ prs: [PullRequest]) -> [(kind: PRGroupKind, prs: [PullRequest])] {
    let sorted = prs.sorted(by: prSortsBefore)
    let groups: [(kind: PRGroupKind, prs: [PullRequest])] = [
        (.open, sorted.filter { !$0.isDraft }),
        (.draft, sorted.filter(\.isDraft)),
    ]
    return groups.filter { !$0.prs.isEmpty }
}

private func prSortsBefore(_ lhs: PullRequest, _ rhs: PullRequest) -> Bool {
    let lhsRank = roleRank(lhs.role)
    let rhsRank = roleRank(rhs.role)
    if lhsRank != rhsRank { return lhsRank < rhsRank }
    switch (lhs.updatedAt, rhs.updatedAt) {
    case let (left?, right?) where left != right: return left > right
    case (.some, .none): return true
    case (.none, .some): return false
    default: return lhs.id < rhs.id
    }
}

private func roleRank(_ role: PRRole) -> Int {
    switch role {
    case .reviewRequested: 0
    case .authored: 1
    case .watchedRepo: 2
    }
}

struct PullRequestsSection: View {
    let prs: [PullRequest]

    var body: some View {
        let groups = prGrouping(prs)
        VStack(alignment: .leading, spacing: 2) {
            SectionHeader(title: "Pull requests", count: prs.count)
            if groups.isEmpty {
                EmptyStateRow(
                    kind: .caughtUp,
                    title: "No open pull requests",
                    subtitle: "Yours, review requests and watched repos land here."
                )
            }
            // 12 between groups, half the 24 between sections, so Open and Draft read as
            // parts of one pull request block.
            VStack(alignment: .leading, spacing: 12) {
                ForEach(groups, id: \.kind) { group in
                    // Lazy because watched repos can list many open PRs.
                    LazyVStack(alignment: .leading, spacing: 2) {
                        PRGroupHeader(
                            title: group.kind.title,
                            count: group.prs.count,
                            failing: group.prs.filter { $0.ciState == .failing }.count
                        )
                        ForEach(group.prs) { pr in
                            PullRequestRow(pr: pr)
                        }
                    }
                }
            }
        }
    }
}

struct PRGroupHeader: View {
    let title: String
    let count: Int
    let failing: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text("\(count)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Theme.textTertiary)
            if failing > 0 {
                Text(verbatim: "·")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                HStack(spacing: 3) {
                    Image(systemName: "xmark.circle.fill").imageScale(.small)
                    Text("\(failing) failing")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.statusDangerText)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isHeader)
    }

    private var accessibilityText: String {
        let noun = count == 1 ? "pull request" : "pull requests"
        let base = "\(title), \(count) \(noun)"
        return failing > 0 ? "\(base), \(failing) failing" : base
    }
}

struct PullRequestRow: View {
    let pr: PullRequest
    @State private var isHovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(pr.url)
        } label: {
            // The CI dot takes the 28pt avatar column, so PR and session titles share one edge.
            HStack(alignment: .center, spacing: 10) {
                CIDot(pr: pr).frame(width: glyphColumnWidth)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title
                    Spacer(minLength: 8)
                    Text(pr.repoName)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovering ? Theme.surfaceHover : Theme.surfaceNone)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .onHover { isHovering = $0 }
        .pointerStyle(.link)
        .help("\(pr.id): \(pr.title)")
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Opens in browser")
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(pr.title)
                .font(.system(size: 12))
                .foregroundStyle(pr.isDraft ? Theme.textSecondary : Theme.textPrimary)
                .lineLimit(1)
                .layoutPriority(1)
            Text(verbatim: "#\(pr.number)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
                .fixedSize()
            if pr.role == .reviewRequested {
                Text("Review")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.statusAttention)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Theme.statusAttentionFill))
                    .fixedSize()
            }
        }
    }

    private var accessibilityText: String {
        let repoName = pr.repoName
        let state = pr.isDraft ? ", draft" : ""
        var ci = pr.ciState.label
        if pr.checksTotal > 0 {
            let passed = min(pr.checksPassed, pr.checksTotal)
            ci += ", \(passed) of \(pr.checksTotal) checks passed"
        }
        var parts = ["\(repoName) pull request \(pr.number)\(state): \(pr.title).", ci + "."]
        if pr.role == .reviewRequested { parts.append("Review requested.") }
        return parts.joined(separator: " ")
    }
}

/// Exact check counts live in the tooltip and the VoiceOver label, not on screen.
private struct CIDot: View {
    let pr: PullRequest

    var body: some View {
        Group {
            if pr.ciState == .none {
                Circle().strokeBorder(pr.ciState.color, lineWidth: 1)
            } else {
                Circle().fill(pr.ciState.color)
            }
        }
        .frame(width: 8, height: 8)
        .animation(.easeOut(duration: 0.2), value: pr.ciState)
        .help(pr.ciTooltip)
        .accessibilityHidden(true)
    }
}

extension PullRequest {
    var repoName: String { repo.split(separator: "/").last.map(String.init) ?? repo }

    var ciTooltip: String {
        guard checksTotal > 0 else { return ciState.label }
        return "\(ciState.label): \(min(checksPassed, checksTotal)) of \(checksTotal) checks passed"
    }
}

extension CIState {
    /// Running uses the working hue, not yellow: yellow means "needs you".
    var color: Color {
        switch self {
        case .none: Theme.textTertiary
        case .pending: Theme.statusWorking
        case .passing: Theme.statusSuccess
        case .failing: Theme.statusDanger
        }
    }

    var label: String {
        switch self {
        case .none: "No CI"
        case .pending: "CI running"
        case .passing: "CI passing"
        case .failing: "CI failing"
        }
    }
}
