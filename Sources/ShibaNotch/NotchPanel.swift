import AppKit
import SwiftUI

final class NotchPanel: NSPanel {
    var allowsKey = false

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 32),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

/// Clicks on a non-key panel must act on the first click instead of only focusing it.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct NotchGeometry: Equatable {
    static let wingWidth: CGFloat = 30
    static let expandedSize = CGSize(width: 560, height: 420)
    static let fallbackNotch = CGSize(width: 200, height: 32)

    let screenTop: CGFloat
    let notchCenterX: CGFloat
    let notchSize: CGSize

    @MainActor
    static func current() -> NotchGeometry? {
        if let screen = NSScreen.screens.first(where: hasNotch),
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return NotchGeometry(
                screenTop: screen.frame.maxY,
                notchCenterX: screen.frame.minX + left.width + width / 2,
                notchSize: CGSize(width: width, height: screen.safeAreaInsets.top)
            )
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        return NotchGeometry(
            screenTop: screen.frame.maxY,
            notchCenterX: screen.frame.midX,
            notchSize: fallbackNotch
        )
    }

    @MainActor
    private static func hasNotch(_ screen: NSScreen) -> Bool {
        screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
    }

    /// Dots go on wings beside the notch: pixels under the camera housing are not visible.
    func collapsedFrame(showWings: Bool) -> NSRect {
        let width = notchSize.width + (showWings ? 2 * Self.wingWidth : 0)
        return frame(width: width, height: notchSize.height)
    }

    func expandedFrame() -> NSRect {
        let width = max(Self.expandedSize.width, notchSize.width + 2 * Self.wingWidth)
        return frame(width: width, height: max(Self.expandedSize.height, notchSize.height))
    }

    private func frame(width: CGFloat, height: CGFloat) -> NSRect {
        NSRect(x: notchCenterX - width / 2, y: screenTop - height, width: width, height: height)
    }
}

@MainActor
@Observable
final class NotchLayout {
    var isExpanded = false
    var notchSize = NotchGeometry.fallbackNotch
}

@MainActor
final class NotchPanelController {
    enum Expansion: Equatable {
        case collapsed
        case hover
        case hotKey
        case approval
    }

    let panel = NotchPanel()
    let layout = NotchLayout()
    private let model: AppModel
    private var expansion = Expansion.collapsed
    private var geometry: NotchGeometry?
    private var collapseTask: Task<Void, Never>?
    private var screenObserver: (any NSObjectProtocol)?

    private static let autoCollapseDelay: Duration = .seconds(4)

    init(model: AppModel) {
        self.model = model
        let root = NotchRootView(
            model: model,
            layout: layout,
            onHover: { [weak self] inside in self?.hoverChanged(inside) },
            onCollapse: { [weak self] in self?.collapse() }
        )
        let hostingView = FirstMouseHostingView(rootView: root)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        model.onNewApproval = { [weak self] in self?.approvalArrived() }
        model.onApprovalsCleared = { [weak self] in self?.approvalsCleared() }
        model.onSessionsChanged = { [weak self] in self?.applyFrame(animated: false) }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
        reposition()
        panel.orderFrontRegardless()
    }

    isolated deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    var isShown: Bool { panel.isVisible }

    func setShown(_ shown: Bool) {
        if shown {
            reposition()
            panel.orderFrontRegardless()
        } else {
            collapse()
            panel.orderOut(nil)
        }
    }

    func toggleFromHotKey() {
        if expansion == .hotKey {
            collapse()
        } else {
            if !panel.isVisible { panel.orderFrontRegardless() }
            expand(.hotKey)
        }
    }

    private func hoverChanged(_ inside: Bool) {
        if inside, expansion == .collapsed {
            expand(.hover)
        } else if !inside, expansion == .hover {
            collapse()
        }
    }

    private func approvalArrived() {
        collapseTask?.cancel()
        switch expansion {
        case .collapsed, .hover:
            expand(.approval)
        case .hotKey, .approval:
            break
        }
    }

    private func approvalsCleared() {
        guard expansion == .approval else { return }
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.autoCollapseDelay)
            } catch {
                return
            }
            guard let self, expansion == .approval, model.approvals.isEmpty else { return }
            collapse()
        }
    }

    private func expand(_ reason: Expansion) {
        expansion = reason
        panel.allowsKey = reason == .hotKey
        layout.isExpanded = true
        applyFrame(animated: true)
        if reason == .hotKey {
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func collapse() {
        collapseTask?.cancel()
        collapseTask = nil
        expansion = .collapsed
        panel.allowsKey = false
        // Reordering hands key status back to the active app; resignKey() must not be called.
        if panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        layout.isExpanded = false
        applyFrame(animated: true)
    }

    private func reposition() {
        geometry = NotchGeometry.current()
        if let geometry { layout.notchSize = geometry.notchSize }
        applyFrame(animated: false)
    }

    private func applyFrame(animated: Bool) {
        guard let geometry else { return }
        let target = layout.isExpanded
            ? geometry.expandedFrame()
            : geometry.collapsedFrame(showWings: !model.sessions.isEmpty)
        guard target != panel.frame else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated, !reduceMotion else {
            panel.setFrame(target, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().setFrame(target, display: true)
        }
    }
}
