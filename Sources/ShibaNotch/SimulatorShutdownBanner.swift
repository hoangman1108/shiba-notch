import NotchCore
import SwiftUI

/// Asks, after Simulator.app quit, whether to shut down the devices it left booted.
struct SimulatorShutdownBanner: View {
    let offer: SimulatorShutdownOffer
    let shutDown: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ToolTile(symbol: "iphone")
            VStack(alignment: .leading, spacing: 2) {
                Text(offer.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(offer.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(
                        offer.error == nil ? Theme.textSecondary : Theme.statusDangerText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Not now", action: dismiss)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            Button(offer.isShuttingDown ? "Shutting down…" : "Shut down", action: shutDown)
                .buttonStyle(ActionButtonStyle(fill: Theme.actionApprove))
                .disabled(offer.isShuttingDown)
                .accessibilityLabel(
                    "Shut down \(offer.devices.map(\.name).joined(separator: ", "))")
        }
        .padding(.horizontal, 14)
        .frame(height: NotchGeometry.bannerContentHeight)
        .accessibilityElement(children: .contain)
    }
}
