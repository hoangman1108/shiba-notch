import NotchCore
import SwiftUI

/// Fills the dead space beside the camera housing: the mark and a one-line summary on the
/// left, settings on the right, the way Dynamic Island does. Nothing draws under the housing.
struct HeaderBand: View {
    let model: AppModel
    let notchWidth: CGFloat
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            identity
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 20)
            Color.clear.frame(width: notchWidth)
            HStack(spacing: 4) {
                if let limit = model.fullestLimit {
                    HeaderLimitButton(limit: limit) { model.showSessionsTab() }
                }
                SettingsButton { model.openSettings() }
            }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 14)
        }
        .frame(height: height)
    }

    private var identity: some View {
        let parts = model.headerSummaryParts
        return HStack(spacing: 8) {
            LogoMark()
            ViewThatFits(in: .horizontal) {
                summary(parts.isEmpty ? HeaderSummary.quiet : parts.joined(separator: " · "))
                summary(parts.first ?? HeaderSummary.quiet)
            }
            .foregroundStyle(model.isAnyoneWaiting ? Theme.statusAttention : Theme.textPrimary)
            .animation(.easeOut(duration: 0.2), value: parts)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(parts.isEmpty ? HeaderSummary.quiet : parts.joined(separator: ", "))
    }

    private func summary(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .lineLimit(1)
            .fixedSize()
            .contentTransition(reduceMotion ? .opacity : .numericText())
    }
}

/// A dachshund chasing an iced matcha, or a beer in the hours set in Settings. The header only
/// exists while the panel is expanded, so the run cycle never plays behind a collapsed notch.
private struct LogoMark: View {
    @AppStorage(HeaderDrink.beerFromKey) private var beerFrom = HeaderDrink.defaultBeerFrom
    @AppStorage(HeaderDrink.beerUntilKey) private var beerUntil = HeaderDrink.defaultBeerUntil

    var body: some View {
        // 1.5pt per art pixel (3 device pixels at 2x) makes the 10-row sprites cap-height tall.
        HStack(spacing: 3) {
            TimelineView(.everyMinute) { context in
                PixelSpriteView(
                    sprite: HeaderDrink.sprite(
                        at: context.date, beerFrom: beerFrom, beerUntil: beerUntil),
                    isAnimating: false
                )
            }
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
        .buttonStyle(PressScaleStyle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        .help("Settings")
        .accessibilityLabel("Settings")
    }
}
