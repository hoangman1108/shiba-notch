import NotchCore
import SwiftUI

/// Every tab the panel will have. A tab whose feature has not shipped stays declared but is
/// left out of `shipped`, so the bar never offers an empty screen.
enum PanelTab: Hashable, CaseIterable {
    case inbox
    case sessions
    case prs
    case chat
    case servers
    case usage
    case cleaner
    case device

    static let shipped: [PanelTab] = [.inbox, .sessions, .prs, .chat, .cleaner]

    var isShipped: Bool { Self.shipped.contains(self) }

    var title: String {
        switch self {
        case .inbox: "Inbox"
        case .sessions: "Sessions"
        case .prs: "PRs"
        case .chat: "Chat"
        case .servers: "Servers"
        case .usage: "Usage"
        case .cleaner: "Cleaner"
        case .device: "Simulator"
        }
    }

    /// Icon tabs sit at the trailing end of the bar; the rest are text tabs.
    var symbol: String? {
        switch self {
        case .cleaner: "internaldrive"
        case .device: "iphone"
        default: nil
        }
    }
}

struct TabCount: Equatable {
    var value = 0
    /// Orange filled badge: the user is blocking an agent.
    var isUrgent = false
}

/// Text tabs with a secondary count, then the hot-key hint, then icon tabs. The selected pill
/// moves without animation: the bar is switched tens of times a day.
struct PanelTabBar: View {
    @Binding var selection: PanelTab
    let counts: [PanelTab: TabCount]
    let showsHotKeyHint: Bool

    private var textTabs: [PanelTab] { PanelTab.shipped.filter { $0.symbol == nil } }
    private var iconTabs: [PanelTab] { PanelTab.shipped.filter { $0.symbol != nil } }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(textTabs, id: \.self) { tab in
                TextTabButton(
                    tab: tab,
                    count: counts[tab],
                    isSelected: selection == tab
                ) { selection = tab }
            }
            Spacer(minLength: 8)
            if showsHotKeyHint { hotKeyHint }
            ForEach(iconTabs, id: \.self) { tab in
                IconTabButton(tab: tab, isSelected: selection == tab) { selection = tab }
            }
        }
        .padding(.horizontal, 4)
        .transaction { $0.animation = nil }
    }

    private var hotKeyHint: some View {
        HStack(spacing: 3) {
            Text(HotKey.symbols)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text("for keyboard")
                .font(.system(size: 10))
                .foregroundStyle(Theme.textTertiary)
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.trailing, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Press \(HotKey.spokenName) to open the panel from the keyboard")
    }
}

private func tabFill(isSelected: Bool, isHovered: Bool) -> Color {
    if isSelected { return Theme.surfaceControl }
    return isHovered ? Theme.surfaceTabHover : Theme.surfaceNone
}

private struct TextTabButton: View {
    let tab: PanelTab
    /// Nil for a tab that never counts anything, so it reserves no slot.
    let count: TabCount?
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(tab.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                countSlot
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(tabFill(isSelected: isSelected, isHovered: isHovered)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { isHovered = $0 }
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Always laid out at the width of "99+", so a count appearing or growing never moves the
    /// tabs after it.
    @ViewBuilder private var countSlot: some View {
        if let count {
            ZStack(alignment: .leading) {
                urgentBadge("99+").hidden()
                countLabel(count)
            }
            .animation(.smooth(duration: 0.2), value: count)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func countLabel(_ count: TabCount) -> some View {
        let text = count.value > 99 ? "99+" : "\(count.value)"
        Group {
            if count.isUrgent {
                urgentBadge(text)
            } else {
                Text(text)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .contentTransition(.numericText(value: Double(count.value)))
        .opacity(count.value > 0 ? 1 : 0)
    }

    private func urgentBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(Theme.badgeUrgentLabel)
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 16)
            .background(Capsule().fill(Theme.badgeUrgent))
    }

    private var spokenLabel: String {
        guard let count, count.value > 0 else { return tab.title }
        return count.isUrgent
            ? "\(tab.title), \(count.value) waiting on you" : "\(tab.title), \(count.value)"
    }
}

private struct IconTabButton: View {
    let tab: PanelTab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.symbol ?? "questionmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                .frame(width: 26, height: 22)
                .background(Capsule().fill(tabFill(isSelected: isSelected, isHovered: isHovered)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { isHovered = $0 }
        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
