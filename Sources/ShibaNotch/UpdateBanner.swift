import NotchCore
import SwiftUI

struct UpdateBanner: View {
    let update: AppUpdate
    let currentVersion: String
    let install: () -> Void
    let cancel: () -> Void
    let restartNow: () -> Void
    let dismiss: () -> Void
    @AppStorage(AvatarTheme.defaultsKey) private var theme: AvatarTheme = .zoo

    var body: some View {
        HStack(spacing: 10) {
            PixelSpriteView(sprite: theme.runner.mirrored, playback: update.isBusy ? .loop : .still)
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(update.title)
                    .font(.system(size: 12, weight: .semibold))
                Text(update.detail(current: currentVersion) ?? "")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                if case .downloading(_, let percent?) = update {
                    UpdateProgressBar(percent: percent)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            buttons
        }
        .padding(.horizontal, 14)
        .frame(height: NotchGeometry.bannerContentHeight)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var buttons: some View {
        switch update {
        case .available:
            button("Not now", Theme.surfaceControl, dismiss)
            button("Update", Theme.actionApprove, install)
        case .downloading:
            button("Cancel", Theme.surfaceControl, cancel)
        case .waiting:
            button("Restart now", Theme.actionApprove, restartNow)
        case .failed:
            button("Not now", Theme.surfaceControl, dismiss)
            button("Try again", Theme.actionApprove, install)
        case .idle, .checking, .upToDate, .installing:
            EmptyView()
        }
    }

    private func button(
        _ title: String, _ fill: Color, _ action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action).buttonStyle(ActionButtonStyle(fill: fill))
    }
}

private struct UpdateProgressBar: View {
    let percent: Int

    var body: some View {
        Capsule()
            .fill(Theme.progressTrack)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(Theme.statusWorking)
                        .frame(width: proxy.size.width * CGFloat(percent) / 100)
                }
            }
            .frame(height: 3)
            .accessibilityHidden(true)
    }
}

enum AppVersion {
    static let current = Bundle.main
        .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "a local build"
}
