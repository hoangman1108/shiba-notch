import AppKit
import SwiftUI

/// Semantic color roles for the notch. Views reference only these, never raw colors.
/// The panel is always dark; contrast notes are WCAG 2.x ratios against the stated surface.
enum Theme {
    // Pure black so the panel blends into the hardware notch.
    static let notchBackground = Color.black
    // A drawn pill has no hardware around it: the hairline separates it from a dark menu bar,
    // the shadow from a light one.
    static let pillEdge = Color.white.opacity(0.14)
    static let pillShadow = Color.black.opacity(0.28)
    static let surfaceCard = Color.white.opacity(0.08)
    static let surfaceCardRing = Color.white.opacity(0.08)
    static let surfaceHover = Color.white.opacity(0.10)
    static let surfaceNone = Color.clear
    static let surfaceControl = Color.white.opacity(0.12)
    static let surfaceControlHover = Color.white.opacity(0.18)
    static let surfaceTabHover = Color.white.opacity(0.06)
    // Opaque, since a hover hint sits over message text; textPrimary reads 14.1:1 on #2B2B2B.
    static let surfaceTooltip = Color(white: 0.17)
    // Black over the card composites to #0B0B0B; textCode reads 14.12:1 on it.
    static let surfaceCode = Color.black.opacity(0.45)
    // Decorative track (1.44-1.64:1); state always rides on the colored arc drawn over it.
    static let progressTrack = Color.white.opacity(0.16)
    static let separator = Color.white.opacity(0.08)
    static let imageOutline = Color.white.opacity(0.1)

    static let textPrimary = Color.white
    // Composites to #B2B2B2 9.96:1 on black, #B9B9B9 9.32:1 on the card, 9.03:1 on hover.
    static let textSecondary = Color.white.opacity(0.70)
    // #808080 5.28:1 on black, 5.30:1 on the card, 5.22:1 on hover.
    static let textTertiary = Color.white.opacity(0.50)
    static let textCode = Color.white.opacity(0.85)
    static let textUserPrompt = Color(nsColor: .systemBlue)

    static let statusWorking = Color(nsColor: .systemBlue)
    static let statusAttention = Color(nsColor: .systemOrange)
    // Same value as statusWarning today; a separate role so either can move on its own.
    static let statusInput = Color(nsColor: .systemYellow)
    static let statusNeutral = Color(nsColor: .systemGray)
    static let statusSuccess = Color(nsColor: .systemGreen)
    static let statusDanger = Color(nsColor: .systemRed)
    static let statusWarning = Color(nsColor: .systemYellow)
    static let statusWarningFill = Color(nsColor: .systemYellow).opacity(0.12)

    // Same hues as the status colors, lighter for caption-size text: #64B5FF 9.6:1 on black,
    // #FF7373 7.95:1 on black and 6.95:1 on the card.
    static let statusWorkingText = Color(red: 0x64 / 255, green: 0xB5 / 255, blue: 1)
    static let statusDangerText = Color(red: 1, green: 0x73 / 255, blue: 0x73 / 255)

    // Claude's logo: #D97757 6.7:1 on black.
    static let brandClaude = Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)

    // Line tints under textCode in the Changes diff; the +/− prefix carries the meaning too.
    static let diffAddedFill = Color(nsColor: .systemGreen).opacity(0.16)
    static let diffRemovedFill = Color(nsColor: .systemRed).opacity(0.16)

    // #1A7F37: white label 5.08:1. System green would measure 2.02:1.
    static let actionApprove = Color(red: 0x1A / 255, green: 0x7F / 255, blue: 0x37 / 255)
    // #B42318: white label 6.57:1, for actions that delete without the Trash.
    static let actionDestructive = Color(red: 0xB4 / 255, green: 0x23 / 255, blue: 0x18 / 255)
    static let actionLabel = Color.white
    // Black on system orange #FF9F0A reads 10.4:1; white would be 2.1:1.
    static let badgeUrgent = Color(nsColor: .systemOrange)
    static let badgeUrgentLabel = Color.black

    // Cleaner tiles, white text: safe #1B5E3D 7.73:1, review #7A4F10 7.11:1, has-work #8E2B2B
    // 8.30:1; tileTextSecondary composites to at least 5.23:1 on all three.
    static let tileSafe = Color(red: 0x1B / 255, green: 0x5E / 255, blue: 0x3D / 255)
    static let tileReview = Color(red: 0x7A / 255, green: 0x4F / 255, blue: 0x10 / 255)
    static let tileWork = Color(red: 0x8E / 255, green: 0x2B / 255, blue: 0x2B / 255)
    static let tileTextSecondary = Color.white.opacity(0.8)
    static let tileBadge = Color.black.opacity(0.25)
    static let tileSelectedRing = Color.white.opacity(0.9)

    static let fadeMask = LinearGradient(
        colors: [.black, .clear],
        startPoint: .top,
        endPoint: .bottom
    )
}
