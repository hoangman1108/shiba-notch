import NotchCore
import SwiftUI

/// Fills the dead space beside the camera housing with identity on the left and live counts on
/// the right, the way Dynamic Island does. Nothing draws under the housing itself.
struct HeaderBand: View {
    let model: AppModel
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            identity
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 20)
            Color.clear.frame(width: notchWidth)
            HStack(spacing: 10) {
                HeaderStats(stats: stats)
                SettingsButton { model.openSettings() }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 14)
        }
        .frame(height: height)
    }

    private var identity: some View {
        HStack(spacing: 6) {
            LogoMark()
            Text("ShibaNotch")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
        }
    }

    private var stats: [HeaderStat] {
        let working = model.sessions.filter { $0.phase == .working }.count
        let failing = model.prs.filter { !$0.isDraft && $0.ciState == .failing }.count
        let approvals = model.approvals.count
        return [
            HeaderStat(
                id: "approvals",
                symbol: "hand.raised.fill",
                color: Theme.statusAttention,
                count: approvals,
                spoken: approvals == 1 ? "1 approval waiting" : "\(approvals) approvals waiting"
            ),
            HeaderStat(
                id: "working",
                symbol: "sparkle",
                color: Theme.statusWorkingText,
                count: working,
                spoken: "\(working) working"
            ),
            HeaderStat(
                id: "failing",
                symbol: "xmark.circle.fill",
                color: Theme.statusDangerText,
                count: failing,
                spoken: failing == 1 ? "1 failing pull request" : "\(failing) failing pull requests"
            ),
        ].filter { $0.count > 0 }
    }
}

/// A dachshund chasing an iced matcha. The header only exists while the panel is expanded,
/// so the run cycle never plays behind a collapsed notch.
private struct LogoMark: View {
    var body: some View {
        // 1.5pt per art pixel (3 device pixels at 2x) makes the 10-row sprites cap-height tall.
        HStack(spacing: 3) {
            PixelSpriteView(sprite: .matchaCup, isAnimating: false)
                .frame(width: 12, height: 15)
            PixelSpriteView(sprite: .dachshundRun, isAnimating: true)
                .frame(width: 30, height: 15)
        }
        .accessibilityHidden(true)
    }
}

private struct SettingsButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovered ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: 22, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .help("Settings")
        .accessibilityLabel("Settings")
    }
}

struct HeaderStat: Identifiable {
    let id: String
    let symbol: String
    let color: Color
    let count: Int
    let spoken: String
}

private struct HeaderStats: View {
    let stats: [HeaderStat]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            ForEach(stats) { stat in
                StatChip(stat: stat).transition(chipTransition)
            }
            if stats.isEmpty {
                allQuiet.transition(chipTransition)
            }
        }
        .animation(chipAnimation, value: stats.map(\.id))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var chipAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.3, bounce: 0)
    }

    private var accessibilityText: String {
        stats.isEmpty ? "All quiet" : stats.map(\.spoken).joined(separator: ", ")
    }

    private var allQuiet: some View {
        HStack(spacing: 4) {
            Image(systemName: "moon.zzz.fill")
            Text("All quiet")
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(Theme.textSecondary)
        .lineLimit(1)
        .fixedSize()
    }

    private var chipTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .modifier(active: ChipEffect(hidden: true), identity: ChipEffect(hidden: false))
    }
}

private struct StatChip: View {
    let stat: HeaderStat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: stat.symbol).font(.system(size: 10, weight: .semibold))
            Text("\(stat.count)")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .contentTransition(
                    reduceMotion ? .opacity : .numericText(value: Double(stat.count))
                )
                .animation(.easeOut(duration: 0.2), value: stat.count)
        }
        .foregroundStyle(stat.color)
        .lineLimit(1)
        .fixedSize()
    }
}

private struct ChipEffect: ViewModifier {
    let hidden: Bool

    func body(content: Content) -> some View {
        content
            .opacity(hidden ? 0 : 1)
            .scaleEffect(hidden ? 0.25 : 1)
            .blur(radius: hidden ? 4 : 0)
    }
}
