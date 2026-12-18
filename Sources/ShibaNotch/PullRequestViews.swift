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

/// Open first, then Draft, within the selected tab. Rows sort like PRService (role, newest update,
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
    var isLoading = false
    var isRefreshing = false
    var onRefresh: () -> Void = {}
    @AppStorage("pullRequestTab") private var tab: PRTab = .mine

    var body: some View {
        let shown = tab.filter(prs)
        let groups = prGrouping(shown)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: "Pull requests", count: prs.count)
                Spacer(minLength: 8)
                PRRefreshButton(isRefreshing: isRefreshing || isLoading, action: onRefresh)
                PRTabBar(selection: $tab, prs: prs)
            }
            if groups.isEmpty {
                if isLoading {
                    PRLoadingRow()
                } else {
                    EmptyStateRow(title: tab.emptyTitle, subtitle: tab.emptySubtitle)
                }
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

/// Stands in for the empty state, at its height, until the first gh fetch answers.
private struct PRLoadingRow: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
                .frame(width: glyphColumnWidth, height: glyphColumnWidth)
            VStack(alignment: .leading, spacing: 2) {
                Text("Loading pull requests")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text("Asking gh for yours and the ones waiting on your review.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct PRRefreshButton: View {
    let isRefreshing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isRefreshing {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(width: 22, height: 22)
            .background(Circle().fill(Theme.surfaceCard))
            .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(isRefreshing)
        .panelHint("Refresh pull requests")
        .accessibilityLabel(isRefreshing ? "Refreshing pull requests" : "Refresh pull requests")
    }
}

/// Review keeps its count in the attention color while non-zero, so waiting reviews show from
/// the Mine tab too.
private struct PRTabBar: View {
    @Binding var selection: PRTab
    let prs: [PullRequest]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(PRTab.allCases, id: \.self) { tab in
                tabButton(tab, count: tab.filter(prs).count)
            }
        }
        .padding(2)
        .background(Capsule().fill(Theme.surfaceCard))
    }

    private func tabButton(_ tab: PRTab, count: Int) -> some View {
        let isSelected = tab == selection
        return Button {
            selection = tab
        } label: {
            HStack(spacing: 4) {
                Text(tab.title)
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(countColor(tab, count: count))
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule().fill(isSelected ? Theme.surfaceControl : Theme.surfaceNone))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("\(tab.title), \(count) pull requests")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func countColor(_ tab: PRTab, count: Int) -> Color {
        tab == .review && count > 0 ? Theme.statusAttention : Theme.textTertiary
    }
}

extension PRTab {
    var title: String {
        switch self {
        case .mine: "Mine"
        case .review: "Need my review"
        }
    }

    var emptyTitle: String {
        switch self {
        case .mine: "No open pull requests"
        case .review: "No reviews waiting"
        }
    }

    var emptySubtitle: String {
        switch self {
        case .mine: "Pull requests you opened land here."
        case .review: "Review requests and ready pull requests in watched repos land here."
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
            // The status icon takes the 28pt avatar column, so PR and session titles share one edge.
            HStack(alignment: .center, spacing: 10) {
                ReadinessIcon(readiness: pr.readiness).frame(width: glyphColumnWidth)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title
                    Spacer(minLength: 8)
                    CappedWidth(maxWidth: 140) {
                        Text(pr.repoName)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .layoutPriority(1)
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
        .buttonStyle(PressScaleStyle(scale: 0.985))
        .onHover { isHovering = $0 }
        .pointerStyle(.link)
        .panelHint("\(pr.id): \(pr.title)")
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
        var parts = [
            "\(repoName) pull request \(pr.number)\(state): \(pr.title).",
            pr.readiness.label + ".", ci + ".",
        ]
        if pr.role == .reviewRequested { parts.append("Review requested.") }
        return parts.joined(separator: " ")
    }
}

/// Exact check counts and the merge reason live in the VoiceOver label, not on screen.
private struct ReadinessIcon: View {
    let readiness: PRReadiness

    var body: some View {
        TablerIcon(glyph: readiness.glyph)
            .foregroundStyle(readiness.color)
            .animation(.easeOut(duration: 0.2), value: readiness)
            .accessibilityHidden(true)
    }
}

extension PRReadiness {
    var glyph: TablerGlyph {
        switch self {
        case .ready: .circleCheck
        case .waiting, .needsFix, .draft: .gitMerge
        case .running: .clock
        case .noCI: .circle
        }
    }

    var color: Color {
        switch self {
        case .ready, .waiting: Theme.statusSuccess
        case .needsFix: Theme.statusDanger
        case .running: Theme.statusWorking
        case .noCI, .draft: Theme.textTertiary
        }
    }

    var label: String {
        switch self {
        case .ready: "Ready to merge"
        case .waiting: "Not mergeable yet"
        case .needsFix: "CI failing or conflicting"
        case .running: "CI running"
        case .noCI: "No CI"
        case .draft: "Draft"
        }
    }
}

extension PullRequest {
    var repoName: String { repo.split(separator: "/").last.map(String.init) ?? repo }
}

extension CIState {
    var symbol: String {
        switch self {
        case .none: "circle"
        case .pending: "clock.fill"
        case .passing: "checkmark.circle.fill"
        case .failing: "xmark.circle.fill"
        }
    }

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
