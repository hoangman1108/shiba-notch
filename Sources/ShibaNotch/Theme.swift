import AppKit
import SwiftUI

/// Semantic color roles for the notch. Views reference only these, never raw colors.
/// The panel is always dark; contrast notes are WCAG 2.x ratios against the stated surface.
enum Theme {
    // Pure black so the panel blends into the hardware notch.
    static let notchBackground = Color.black
    static let surfaceCard = Color.white.opacity(0.08)
    static let surfaceCardRing = Color.white.opacity(0.08)
    static let surfaceHover = Color.white.opacity(0.10)
    static let surfaceNone = Color.clear
    static let surfaceControl = Color.white.opacity(0.12)
    static let surfaceBadge = Color.white.opacity(0.15)
    static let separator = Color.white.opacity(0.08)

    static let textPrimary = Color.white
    // Composites to #B2B2B2 9.96:1 on black, #B9B9B9 9.32:1 on the card, 9.03:1 on hover.
    static let textSecondary = Color.white.opacity(0.70)

    static let statusWorking = Color(nsColor: .systemBlue)
    static let statusAttention = Color(nsColor: .systemOrange)
    static let statusNeutral = Color(nsColor: .systemGray)
    static let statusSuccess = Color(nsColor: .systemGreen)
    static let statusDanger = Color(nsColor: .systemRed)
    static let statusWarning = Color(nsColor: .systemYellow)
    static let statusWarningFill = Color(nsColor: .systemYellow).opacity(0.12)

    // Same hues as the status colors, lighter for caption-size text: #64B5FF 9.6:1 on black,
    // #FF7373 7.95:1 on black and 6.95:1 on the card.
    static let statusWorkingText = Color(red: 0x64 / 255, green: 0xB5 / 255, blue: 1)
    static let statusDangerText = Color(red: 1, green: 0x73 / 255, blue: 0x73 / 255)

    // #1A7F37: white label 5.08:1. System green would measure 2.02:1.
    static let actionApprove = Color(red: 0x1A / 255, green: 0x7F / 255, blue: 0x37 / 255)
    static let actionLabel = Color.white

    static let fadeMask = LinearGradient(
        colors: [.black, .clear],
        startPoint: .top,
        endPoint: .bottom
    )
}
