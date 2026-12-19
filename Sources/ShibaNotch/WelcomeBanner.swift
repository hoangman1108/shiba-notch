import NotchCore
import SwiftUI

struct WelcomeBanner: View {
    let welcome: Welcome
    let connect: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            PixelSpriteView(sprite: .beerDrink, isAnimating: true)
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(welcome.title)
                    .font(.system(size: 12, weight: .semibold))
                Text(welcome.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(welcome.offersConnect ? "Not now" : "Got it", action: dismiss)
                .buttonStyle(ActionButtonStyle(fill: Theme.surfaceControl))
            if welcome.offersConnect {
                Button("Connect…", action: connect)
                    .buttonStyle(ActionButtonStyle(fill: Theme.actionApprove))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: NotchGeometry.bannerContentHeight)
        .accessibilityElement(children: .contain)
    }
}
