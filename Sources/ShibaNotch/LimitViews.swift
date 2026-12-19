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

/// Every agent's limits, pinned under the Sessions tab. Folded, its header keeps each agent's
/// fullest window in view.
struct LimitsFooter: View {
    let limits: [AgentLimits]
    @AppStorage("planLimitsExpanded") private var isExpanded = true

    var body: some View {
        VStack(spacing: 8) {
            Rectangle().fill(Theme.separator).frame(height: 1)
            Button { isExpanded.toggle() } label: {
                header.contentShape(.rect)
            }
            .buttonStyle(PressScaleStyle(scale: 0.985))
            .pointerStyle(.link)
            .accessibilityLabel("Limits")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed, \(foldedSummary)")
            .accessibilityHint(isExpanded ? "Hides the limits" : "Shows the limits")
            if isExpanded {
                // Text columns take the width they need and the bars share the rest, so no
                // clock format cuts a reset time short.
                Grid(alignment: .leading, horizontalSpacing: 7, verticalSpacing: 8) {
                    ForEach(limits, id: \.agent) { AgentLimitsRow(limits: $0) }
                }
            }
        }
        .padding(.horizontal, 8)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Limits")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
            Spacer(minLength: 8)
            if !isExpanded {
                HStack(spacing: 14) {
                    ForEach(fullest, id: \.agent) { limit in
                        HStack(spacing: 5) {
                            AgentLogo(agent: limit.agent)
                            LimitRing(percent: limit.window.percent, diameter: 10, lineWidth: 1.5)
                            LimitPercent(percent: limit.window.percent)
                        }
                    }
                }
            }
        }
        .frame(height: 16)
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

private struct AgentLimitsRow: View {
    let limits: AgentLimits

    var body: some View {
        GridRow {
            AgentLogo(agent: limits.agent).padding(.trailing, 5)
            LimitCells(label: "5h", window: limits.fiveHour, empty: "no window open")
            LimitCells(label: "Week", window: limits.week, empty: "not reported")
        }
        .font(.system(size: 10).monospacedDigit())
    }
}

/// The grid columns of one window: its name, bar, percentage and reset time.
private struct LimitCells: View {
    let label: String
    let window: LimitWindow?
    let empty: String

    var body: some View {
        Text(label).foregroundStyle(Theme.textSecondary).fixedSize()
        if let window {
            LimitBar(percent: window.percent)
            LimitPercent(percent: window.percent).gridColumnAlignment(.trailing)
            Text("resets \(LimitReset.label(window.resetsAt, now: Date()))")
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
                .padding(.trailing, window.kind == .fiveHour ? 10 : 0)
        } else {
            // Every column is filled, so the bars still stretch when no agent has this window.
            LimitBar(percent: 0)
            Text(verbatim: "–").foregroundStyle(Theme.textTertiary).accessibilityHidden(true)
            Text(empty)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize()
                .padding(.trailing, 10)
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

    var body: some View {
        HStack(spacing: 10) {
            if alert.isReached {
                PixelSpriteView(sprite: .otterSleep, isAnimating: true)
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
