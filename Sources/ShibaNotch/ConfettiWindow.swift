import AppKit
import NotchCore
import SwiftUI

/// A click-through window over the top of the screen, since the confetti flies wider than the
/// notch panel. It closes itself once the last piece has faded.
@MainActor
enum ConfettiWindow {
    static func fire() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let geometry = NotchGeometry.current() else { return }
        let size = ConfettiBurst.canvasSize
        let window = NSPanel(
            contentRect: CGRect(
                x: geometry.centerX - size.width / 2, y: geometry.screenTop - size.height,
                width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // One below the notch panel, so pieces come out from behind it.
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        var generator = SystemRandomNumberGenerator()
        window.contentView = NSHostingView(rootView: ConfettiView(
            burst: ConfettiBurst(using: &generator), start: Date(),
            notchWidth: geometry.bannerWidth,
            notchBottom: geometry.topInset + geometry.collapsedHeight))
        window.orderFrontRegardless()
        Task {
            try? await Task.sleep(for: .seconds(ConfettiBurst.duration))
            window.close()
        }
    }
}

private struct ConfettiView: View {
    let burst: ConfettiBurst
    let start: Date
    let notchWidth: CGFloat
    let notchBottom: CGFloat

    var body: some View {
        TimelineView(.animation) { timeline in
            ConfettiFrame(
                burst: burst, time: timeline.date.timeIntervalSince(start),
                notchWidth: notchWidth, notchBottom: notchBottom)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The burst at one moment, so the README image can hold a frame still.
struct ConfettiFrame: View {
    let burst: ConfettiBurst
    let time: TimeInterval
    let notchWidth: CGFloat
    let notchBottom: CGFloat

    var body: some View {
        Canvas { context, size in
            context.opacity = ConfettiBurst.opacity(at: time)
            for piece in burst.pieces {
                guard let center = burst.position(of: piece, at: time, notchWidth: notchWidth)
                else { continue }
                let rect = CGRect(
                    x: size.width / 2 + center.x - piece.size.width / 2,
                    y: notchBottom + center.y - piece.size.height / 2,
                    width: piece.size.width, height: piece.size.height)
                context.fill(Path(rect), with: .color(Color(piece.color)))
            }
        }
    }
}

extension Color {
    fileprivate init(_ color: PixelColor) {
        self.init(
            .sRGB, red: Double(color.red) / 255, green: Double(color.green) / 255,
            blue: Double(color.blue) / 255)
    }
}
