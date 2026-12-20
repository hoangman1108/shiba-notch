import NotchCore
import SwiftUI

extension LimitLevel {
    /// On black: white 21:1, yellow 14.9:1, red text 7.95:1.
    var color: Color {
        switch self {
        case .normal: Theme.textPrimary
        case .warning: Theme.statusWarning
        case .critical: Theme.statusDangerText
        }
    }
}

/// How much of a limit is used, as an arc from the top, clockwise.
struct LimitRing: View {
    let percent: Int
    let diameter: CGFloat
    var lineWidth: CGFloat = 2

    private var fraction: CGFloat { CGFloat(min(max(percent, 0), 100)) / 100 }

    var body: some View {
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round)
        ZStack {
            Circle().stroke(Theme.progressTrack, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(LimitLevel(percent: percent).color, style: style)
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

/// "82%" in its level's color, beside a ring or bar.
struct LimitPercent: View {
    let percent: Int
    var size: CGFloat = 10

    var body: some View {
        Text(verbatim: "\(percent)%")
            .font(.system(size: size, weight: .semibold).monospacedDigit())
            .foregroundStyle(LimitLevel(percent: percent).color)
            .fixedSize()
    }
}

/// The header's reading of the limit closest to running out; opens the Sessions tab, whose
/// footer has all of them.
struct HeaderLimitButton: View {
    let limit: AgentLimitWindow
    let action: () -> Void

    private var summary: String {
        let period = limit.window.kind == .week ? "weekly" : "5-hour"
        return "\(limit.agent.displayName) \(period) limit, \(limit.window.percent)% used"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                LimitRing(percent: limit.window.percent, diameter: 12)
                LimitPercent(percent: limit.window.percent, size: 11)
            }
            .frame(height: 22)
            .padding(.horizontal, 4)
            .contentShape(.rect)
        }
        .buttonStyle(PressScaleStyle())
        .help(summary)
        .accessibilityLabel(summary)
    }
}

/// The line under the Sessions tab that folds `LimitsDetails`. Folded, it keeps each agent's
/// fullest window in view.
struct LimitsFooter: View {
    static let expandedKey = "planLimitsExpanded"

    let limits: [AgentLimits]
    @AppStorage(LimitsFooter.expandedKey) private var isExpanded = true
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.separator).frame(height: 1)
            Button { isExpanded.toggle() } label: {
                header
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .onHover { isHovering = $0 }
            .accessibilityLabel("Limits")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed, \(foldedSummary)")
            .accessibilityHint(isExpanded ? "Hides the limits" : "Shows the limits")
        }
        .padding(.horizontal, 8)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Limits")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovering ? Theme.textPrimary : Theme.textSecondary)
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(isHovering ? Theme.textPrimary : Theme.textTertiary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
            Spacer(minLength: 8)
            HStack(spacing: 14) {
                ForEach(fullest, id: \.agent) { limit in
                    HStack(spacing: 5) {
                        AgentLogo(agent: limit.agent)
                        LimitRing(percent: limit.window.percent, diameter: 10, lineWidth: 1.5)
                        LimitPercent(percent: limit.window.percent)
                    }
                }
            }
            .opacity(isExpanded ? 0 : 1)
        }
        .frame(height: 16)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isExpanded)
    }

    private var fullest: [AgentLimitWindow] {
        limits.compactMap { agent in
            agent.windows.max { $0.percent < $1.percent }
                .map { AgentLimitWindow(agent: agent.agent, window: $0) }
        }
    }

    private var foldedSummary: String {
        fullest.map { "\($0.agent.displayName) \($0.window.percent)% used" }
            .joined(separator: ", ")
    }
}

/// A row of limits per agent, under `LimitsFooter`. Folded, it stays laid out but takes no more
/// than the panel's bottom margin, so the rows fade while the panel's edge closes over them.
struct LimitsDetails: View {
    private static let foldedHeight: CGFloat = 6

    let limits: [AgentLimits]
    @AppStorage(LimitsFooter.expandedKey) private var isExpanded = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let kinds = PlanLimits.kinds(in: limits)
        // Text columns take the width they need and the bars share the rest, so no clock format
        // cuts a reset time short.
        Grid(alignment: .leading, horizontalSpacing: 7, verticalSpacing: 8) {
            ForEach(limits, id: \.agent) { agent in
                GridRow {
                    AgentLogo(agent: agent.agent).padding(.trailing, 5)
                    ForEach(kinds, id: \.self) { kind in
                        LimitCells(
                            kind: kind, window: agent.windows.first { $0.kind == kind },
                            isLast: kind == kinds.last)
                    }
                }
            }
        }
        .font(.system(size: 10).monospacedDigit())
        .padding(.horizontal, 8)
        .padding(.bottom, 16)
        .fixedSize(horizontal: false, vertical: true)
        .opacity(isExpanded ? 1 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isExpanded)
        .frame(height: isExpanded ? nil : Self.foldedHeight, alignment: .top)
        .allowsHitTesting(isExpanded)
        .accessibilityHidden(!isExpanded)
    }
}

/// The grid columns of one window: its name, bar, percentage and reset time. Blank when the
/// agent did not report that window.
private struct LimitCells: View {
    let kind: LimitWindow.Kind
    let window: LimitWindow?
    let isLast: Bool

    private var blank: some View {
        Text(verbatim: "").accessibilityHidden(true)
    }

    var body: some View {
        if let window {
            Text(kind == .week ? "Week" : "5h")
                .foregroundStyle(Theme.textSecondary)
                .fixedSize()
            LimitBar(percent: window.percent)
            LimitPercent(percent: window.percent).gridColumnAlignment(.trailing)
            Text("resets \(LimitReset.label(window.resetsAt, now: Date()))")
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
                .padding(.trailing, isLast ? 0 : 10)
        } else {
            // One cell per column, and only the bar's may stretch: anything else flexible here
            // takes width from the other rows' bars.
            blank
            Color.clear.frame(height: 4).accessibilityHidden(true)
            blank
            blank
        }
    }
}

private struct LimitBar: View {
    let percent: Int

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.progressTrack)
                Capsule()
                    .fill(LimitLevel(percent: percent).color)
                    .frame(width: proxy.size.width * CGFloat(min(max(percent, 0), 100)) / 100)
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// Warns that a plan limit is close, or reached.
struct LimitBanner: View {
    let alert: LimitAlert
    let showSessions: () -> Void
    let dismiss: () -> Void

    private var detail: String {
        let reset = "Resets \(LimitReset.label(alert.window.resetsAt, now: Date()))."
        return [reset, alert.workingLabel].compactMap(\.self).joined(separator: " ")
    }
    @AppStorage(AvatarTheme.defaultsKey) private var theme: AvatarTheme = .zoo

    var body: some View {
        HStack(spacing: 10) {
            if alert.isReached {
                PixelSpriteView(sprite: theme.sprite(for: .idle), playback: .loop)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
            } else {
                LimitRing(percent: alert.window.percent, diameter: 24, lineWidth: 3)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(alert.title).font(.system(size: 12, weight: .semibold))
                    Text(alert.scope)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(detail)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", action: dismiss)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            Button("Show sessions", action: showSessions)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
        }
        .padding(.horizontal, 14)
        .frame(height: NotchGeometry.bannerContentHeight)
        .accessibilityElement(children: .contain)
    }
}
