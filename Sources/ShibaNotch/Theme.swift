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
    // Black over the card composites to #0B0B0B; textCode reads 14.12:1 on it.
    static let surfaceCode = Color.black.opacity(0.45)
    static let surfaceAvatar = Color.white.opacity(0.10)
    // Decorative track (1.44-1.64:1); state always rides on the colored arc drawn over it.
    static let progressTrack = Color.white.opacity(0.16)
    static let separator = Color.white.opacity(0.08)

    static let textPrimary = Color.white
    // Composites to #B2B2B2 9.96:1 on black, #B9B9B9 9.32:1 on the card, 9.03:1 on hover.
    static let textSecondary = Color.white.opacity(0.70)
    // #808080 5.28:1 on black, 5.30:1 on the card, 5.22:1 on hover.
    static let textTertiary = Color.white.opacity(0.50)
    static let textCode = Color.white.opacity(0.85)

    static let statusWorking = Color(nsColor: .systemBlue)
    static let statusAttention = Color(nsColor: .systemOrange)
    // Orange text on this fill: 7.93:1 over black, 6.02:1 over hover.
    static let statusAttentionFill = Color(nsColor: .systemOrange).opacity(0.18)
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

    // #1A7F37: white label 5.08:1. System green would measure 2.02:1.
    static let actionApprove = Color(red: 0x1A / 255, green: 0x7F / 255, blue: 0x37 / 255)
    static let actionLabel = Color.white

    // Chromatic entries stay >= 29 degrees (HSL) from every status hue, stone is near-neutral,
    // so a repo badge never reads as a state.
    // Letters on fill measure 7.1-11.5:1 across black, card and hover.
    static let monogramPalette: [(fill: Color, text: Color)] = [
        (fill: hex(0x8B5CF6).opacity(0.24), text: hex(0xC4B5FD)),
        (fill: hex(0xD946EF).opacity(0.24), text: hex(0xF0ABFC)),
        (fill: hex(0xEC4899).opacity(0.24), text: hex(0xF9A8D4)),
        (fill: hex(0x14B8A6).opacity(0.24), text: hex(0x5EEAD4)),
        (fill: hex(0x78716C).opacity(0.24), text: hex(0xD6D3D1)),
    ]

    static let fadeMask = LinearGradient(
        colors: [.black, .clear],
        startPoint: .top,
        endPoint: .bottom
    )

    private static func hex(_ value: UInt32) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
