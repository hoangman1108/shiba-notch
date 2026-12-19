#if DEBUG
import AppKit
import NotchCore
import SwiftUI

/// Renders the notchless pill, collapsed and expanded, over light and dark desktops, for
/// checking the pill by eye. Writes to the given folder, never to docs/images.
@MainActor
enum PillShots {
    static let flag = "--pill-shots"

    /// A 1440×900 display with a 24pt menu bar and no notch.
    private static let geometry = NotchGeometry.choose(from: [
        ScreenSnapshot(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 876))
    ])!

    static func run(outputDirectory: URL) {
        do {
            try FileManager.default.createDirectory(
                at: outputDirectory, withIntermediateDirectories: true)
            for tone in [ShotTone.light, .dark] {
                for scene in Scene.allCases {
                    let name = "pill-\(scene.rawValue)-\(tone == .light ? "light" : "dark").png"
                    let url = outputDirectory.appendingPathComponent(name)
                    let backdrop = ShotBackdrop(
                        size: scene.canvasSize, tone: tone,
                        menuBarHeight: PillMetrics.defaultMenuBarHeight
                    ) { scene.view(geometry: geometry) }
                    try ReadmeShots.capture(backdrop, size: scene.canvasSize).write(to: url)
                    print("wrote \(url.path)")
                }
            }
        } catch {
            FileHandle.standardError.write(Data("pill-shots failed: \(error)\n".utf8))
            exit(1)
        }
    }

    @MainActor
    private enum Scene: String, CaseIterable {
        case idle
        case collapsed
        case limit
        case banner
        case expanded

        var canvasSize: CGSize {
            switch self {
            case .idle, .collapsed, .limit: CGSize(width: 760, height: 72)
            case .banner: CGSize(width: 760, height: 140)
            case .expanded: CGSize(width: 760, height: 470)
            }
        }

        func view(geometry: NotchGeometry) -> AnyView {
            switch self {
            case .idle:
                let layout = NotchLayout()
                layout.geometry = geometry
                return AnyView(NotchRootView(
                    model: AppModel(), layout: layout, onCollapse: {},
                    onOpenApprovals: {}, onOpenSessions: {},
                    onShowChanges: { _ in }
                ).frame(
                    width: geometry.panelFrame().width, height: geometry.panelFrame().height))
            case .collapsed: return AnyView(ShotScene.wings.notchView(geometry: geometry))
            case .limit: return AnyView(ShotScene.limitRing.notchView(geometry: geometry))
            case .banner: return AnyView(ShotScene.approval.notchView(geometry: geometry))
            case .expanded: return AnyView(ShotScene.agents.notchView(geometry: geometry))
            }
        }
    }
}
#endif
