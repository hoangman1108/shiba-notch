import AppKit
import NotchCore
import Quartz
import SwiftUI

final class NotchPanel: NSPanel {
    var allowsKey = false
    /// A click that needs the keyboard (a text field) landed while the panel can't take it.
    var onClickNeedingKey: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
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
        appearance = NSAppearance(named: .darkAqua)
        // The window is always expanded-size; only the visible shape may take the mouse.
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    /// With no main menu nothing maps Command-X/C/V/A/Z to the edit actions, so the panel
    /// sends them along the responder chain to the focused field.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        if let shortcut = EditShortcut.matching(
            key: event.charactersIgnoringModifiers ?? "",
            command: flags.contains(.command), shift: flags.contains(.shift),
            option: flags.contains(.option), control: flags.contains(.control)),
           NSApp.sendAction(Self.selector(for: shortcut), to: nil, from: self) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private static func selector(for shortcut: EditShortcut) -> Selector {
        switch shortcut {
        case .cut: #selector(NSText.cut(_:))
        case .copy: #selector(NSText.copy(_:))
        case .paste: #selector(NSText.paste(_:))
        case .selectAll: #selector(NSText.selectAll(_:))
        case .undo: Selector(("undo:"))
        case .redo: Selector(("redo:"))
        }
    }

    /// AppKit decides on mouse-down whether a click makes the panel key, before any SwiftUI
    /// gesture runs, so a hover-opened panel is pinned here and the same click then places
    /// the caret. SwiftUI's hosting view answers needsPanelToBecomeKey for the field under it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow, let contentView,
           contentView.hitTest(event.locationInWindow)?.needsPanelToBecomeKey == true {
            onClickNeedingKey?()
        }
        super.sendEvent(event)
    }
}

/// Clicks on a non-key panel must act on the first click instead of only focusing it.
/// The tracking area makes the app receive mouse-moved events while the pointer is over the
/// panel, where the global monitor (other apps only) cannot see them.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    private var pointerArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard pointerArea == nil else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        pointerArea = area
    }
}

struct NotchGeometry: Equatable {
    // 10pt outer inset + 16pt avatar + 12pt clear of the camera housing.
    static let wingWidth: CGFloat = 38
    static let expandedSize = CGSize(width: 560, height: 420)
    static let bannerMinWidth: CGFloat = 500
    /// Fixed, not measured: the hit rect must match the banner on the frame it appears.
    static let bannerContentHeight: CGFloat = 56
    /// A question gets a second row so its chips have the full width.
    static let questionBannerContentHeight: CGFloat = 92

    static func bannerContentHeight(isQuestion: Bool) -> CGFloat {
        isQuestion ? questionBannerContentHeight : bannerContentHeight
    }
    static let fallbackNotch = CGSize(width: 200, height: 32)
    static let detailHeightCap: CGFloat = 640
    static let detailScreenMargin: CGFloat = 80

    let screenTop: CGFloat
    let screenHeight: CGFloat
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
                screenHeight: screen.frame.height,
                notchCenterX: screen.frame.minX + left.width + width / 2,
                notchSize: CGSize(width: width, height: screen.safeAreaInsets.top)
            )
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        return NotchGeometry(
            screenTop: screen.frame.maxY,
            screenHeight: screen.frame.height,
            notchCenterX: screen.frame.midX,
            notchSize: fallbackNotch
        )
    }

    @MainActor
    private static func hasNotch(_ screen: NSScreen) -> Bool {
        screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
    }

    var expandedWidth: CGFloat {
        max(Self.expandedSize.width, notchSize.width + 2 * Self.wingWidth)
    }

    var maxExpandedHeight: CGFloat {
        max(Self.expandedSize.height, notchSize.height)
    }

    /// A pushed detail view may grow past the tab height, never closer than 80pt to the bottom.
    var detailMaxHeight: CGFloat {
        max(maxExpandedHeight, min(Self.detailHeightCap, screenHeight - Self.detailScreenMargin))
    }

    var bannerWidth: CGFloat {
        min(expandedWidth, max(Self.bannerMinWidth, collapsedWidth(showWings: true)))
    }

    func bannerHeight(isQuestion: Bool) -> CGFloat {
        min(maxExpandedHeight, notchSize.height + Self.bannerContentHeight(isQuestion: isQuestion))
    }

    /// Dots go on wings beside the notch: pixels under the camera housing are not visible.
    func collapsedWidth(showWings: Bool) -> CGFloat {
        notchSize.width + (showWings ? 2 * Self.wingWidth : 0)
    }

    /// The panel's one fixed frame; expand and collapse happen inside it in SwiftUI.
    func panelFrame() -> NSRect {
        visibleRect(width: expandedWidth, height: detailMaxHeight)
    }

    func visibleRect(width: CGFloat, height: CGFloat) -> NSRect {
        NSRect(x: notchCenterX - width / 2, y: screenTop - height, width: width, height: height)
    }
}

/// The three sizes of the one SwiftUI shape inside the fixed panel, smallest first.
enum NotchMode: Int, Comparable {
    case collapsed
    case banner
    case expanded

    static func < (lhs: NotchMode, rhs: NotchMode) -> Bool { lhs.rawValue < rhs.rawValue }
}

@MainActor
@Observable
final class NotchLayout {
    var mode = NotchMode.collapsed {
        didSet { isGrowing = mode > oldValue }
    }
    /// Growing reveals content after the shape; shrinking hides it before the shape moves.
    private(set) var isGrowing = false
    var notchSize = NotchGeometry.fallbackNotch
    var expandedWidth = NotchGeometry.expandedSize.width
    var bannerWidth = NotchGeometry.bannerMinWidth
    var bannerHeight = NotchGeometry.fallbackNotch.height + NotchGeometry.bannerContentHeight
    var questionBannerHeight =
        NotchGeometry.fallbackNotch.height + NotchGeometry.questionBannerContentHeight
    var maxExpandedHeight = NotchGeometry.expandedSize.height
    /// Also the window height, so a detail view never draws past the panel's fixed frame.
    var detailMaxHeight = NotchGeometry.expandedSize.height
    /// Measured by the expanded content so the shape hugs it; the hit rect reads the same value.
    var expandedHeight = NotchGeometry.expandedSize.height

    var isExpanded: Bool { mode == .expanded }
}

@MainActor
final class NotchPanelController {
    enum Expansion: Equatable {
        case collapsed
        /// Pending approvals rest here instead of opening the full panel.
        case banner
        case hover
        case hotKey
    }

    private enum HoverIntent {
        case expand
        case collapse
    }

    let panel = NotchPanel()
    let layout = NotchLayout()
    private let model: AppModel
    private var expansion = Expansion.collapsed
    private var geometry: NotchGeometry?
    private var hoverTask: Task<Void, Never>?
    private var hoverIntent: HoverIntent?
    private var hoverWatchTask: Task<Void, Never>?
    /// Set when a non-hover collapse leaves the pointer on the notch; cleared once it leaves.
    private var hoverSuppressed = false
    private var screenObserver: (any NSObjectProtocol)?
    private var eventMonitors: [Any] = []

    private static let hoverExpandDelay: Duration = .milliseconds(120)
    private static let hoverCollapseDelay: Duration = .milliseconds(300)
    private static let hoverWatchInterval: Duration = .milliseconds(500)

    init(model: AppModel) {
        self.model = model
        let root = NotchRootView(
            model: model,
            layout: layout,
            onCollapse: { [weak self] in self?.collapse() },
            onOpenApprovals: { [weak self] in self?.expand(.hover) },
            onShowChanges: { [weak self] sessionId in
                self?.expand(.hover)
                model.showChanges(sessionId: sessionId)
            }
        )
        let hostingView = FirstMouseHostingView(rootView: root)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        model.onNewBanner = { [weak self] in self?.bannerArrived() }
        model.onBannerCleared = { [weak self] in self?.bannerCleared() }
        model.isPanelExpanded = { [weak self] in self?.layout.isExpanded ?? false }
        model.onFocused = { [weak self] in self?.collapse() }
        model.cleaner.onPin = { [weak self] in self?.pinForConfirmation() }
        model.onPinForTyping = { [weak self] in self?.pinForConfirmation() }
        panel.onClickNeedingKey = { [weak self] in self?.pinForConfirmation() }
        model.onPickerClosed = { [weak self] in self?.pickerClosed() }
        model.onBannerTyping = { [weak self] typing in self?.setBannerTyping(typing) }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
        installPointerMonitors()
        reposition()
        panel.orderFrontRegardless()
    }

    isolated deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        for monitor in eventMonitors {
            NSEvent.removeMonitor(monitor)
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
            // pointerMoved skips a hidden panel, so a hover hold would never be released.
            model.setBannerHovered(false)
        }
    }

    func toggleFromHotKey() {
        if expansion == .hotKey {
            collapse()
        } else {
            if !panel.isVisible { panel.orderFrontRegardless() }
            model.hotKeyUses += 1
            expand(.hotKey)
        }
    }

    private func installPointerMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let globalClick = NSEvent.addGlobalMonitorForEvents(matching: clicks) {
            [weak self] event in
            MainActor.assumeIsolated { self?.clicked(event) }
        }
        let localClick = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            MainActor.assumeIsolated { self?.clicked(event) }
            return event
        }
        eventMonitors = [global, local, globalClick, localClick].compactMap { $0 }
    }

    /// A pinned panel ignores the pointer leaving, so a click elsewhere is what dismisses it.
    private func clicked(_ event: NSEvent) {
        guard expansion == .hotKey, !isPickingOrPreviewing else { return }
        // Where the click landed: the pointer may have moved on by the time this runs.
        let location = event.window?.convertPoint(toScreen: event.locationInWindow)
            ?? event.locationInWindow
        if let rect = visibleRect(), Self.contains(rect, location) { return }
        collapse()
    }

    /// The file picker and Quick Look open from the panel and hand back to it, so clicks in
    /// them must not close it.
    private var isPickingOrPreviewing: Bool {
        NSApp.windows.contains {
            $0.isVisible && ($0 is NSOpenPanel || $0 is QLPreviewPanel)
        }
    }

    private var isPointerInside: Bool {
        visibleRect().map { Self.contains($0, NSEvent.mouseLocation) } ?? false
    }

    private func watchHover() {
        var hold = HoverHold(pointerInside: isPointerInside)
        hoverWatchTask = Task { [weak self] in
            while true {
                do {
                    try await Task.sleep(for: Self.hoverWatchInterval)
                } catch {
                    return
                }
                guard let self, self.expansion == .hover else { return }
                if hold.shouldClose(pointerInside: self.isPointerInside) {
                    self.scheduleHover(.collapse)
                }
            }
        }
    }

    /// The rect of the shape the user can currently see, in screen coordinates.
    private func visibleRect() -> NSRect? {
        guard let geometry else { return nil }
        switch layout.mode {
        case .expanded:
            return geometry.visibleRect(width: layout.expandedWidth, height: layout.expandedHeight)
        case .banner:
            return geometry.visibleRect(
                width: geometry.bannerWidth,
                height: geometry.bannerHeight(isQuestion: model.banner?.isQuestion == true)
            )
        case .collapsed:
            return collapsedRect(geometry)
        }
    }

    /// Also the hover trigger under the banner: hovering the banner body (to reach Allow) must
    /// not open the full panel.
    private func collapsedRect(_ geometry: NotchGeometry) -> NSRect {
        let width = geometry.collapsedWidth(showWings: model.wingActivity != nil)
        return geometry.visibleRect(width: width, height: geometry.notchSize.height)
    }

    /// The top screen row reports y == screenTop, which NSRect.contains excludes.
    private static func contains(_ rect: NSRect, _ point: NSPoint) -> Bool {
        NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height + 1)
            .contains(point)
    }

    private func pointerMoved() {
        guard panel.isVisible, let geometry else { return }
        let location = NSEvent.mouseLocation
        updateMouseCapture(at: location)
        switch expansion {
        case .collapsed, .banner:
            if Self.contains(collapsedRect(geometry), location) {
                if !hoverSuppressed { scheduleHover(.expand) }
            } else {
                hoverSuppressed = false
                cancelHover()
            }
        case .hover:
            if let rect = visibleRect(), Self.contains(rect, location) {
                cancelHover()
            } else {
                scheduleHover(.collapse)
            }
        case .hotKey:
            cancelHover()
        }
    }

    private func updateMouseCapture(at location: NSPoint = NSEvent.mouseLocation) {
        let inside = visibleRect().map { Self.contains($0, location) } ?? false
        model.setBannerHovered(layout.mode == .banner && inside)
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
    }

    private func scheduleHover(_ intent: HoverIntent) {
        guard hoverIntent != intent else { return }
        hoverTask?.cancel()
        hoverIntent = intent
        let delay = intent == .expand ? Self.hoverExpandDelay : Self.hoverCollapseDelay
        hoverTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            self?.fireHover(intent)
        }
    }

    private func cancelHover() {
        hoverTask?.cancel()
        hoverTask = nil
        hoverIntent = nil
    }

    private func fireHover(_ intent: HoverIntent) {
        hoverTask = nil
        hoverIntent = nil
        guard let geometry else { return }
        let location = NSEvent.mouseLocation
        switch intent {
        case .expand:
            guard expansion == .collapsed || expansion == .banner,
                  Self.contains(collapsedRect(geometry), location) else { return }
            expand(.hover)
        case .collapse:
            guard expansion == .hover else { return }
            if let rect = visibleRect(), Self.contains(rect, location) { return }
            collapse()
        }
    }

    /// A Cleaner confirmation or a reply being typed must survive the pointer leaving and take
    /// typing, which is what the hot-key expansion already does. A Cleaner request can finish
    /// after the panel closed; its card then waits for the next open instead of taking focus.
    private func pinForConfirmation() {
        guard layout.isExpanded, expansion != .hotKey else { return }
        expand(.hotKey)
    }

    private func pickerClosed() {
        if expansion == .hotKey {
            panel.makeKeyAndOrderFront(nil)
        } else {
            returnActivation(pickerClosing: true)
        }
    }

    /// The file picker activated ShibaNotch, an accessory app; once the notch closes, the app
    /// the user came from takes keystrokes again instead of nothing.
    /// Waits while another of its windows is up (the picker itself, or Settings); the picker's
    /// close calls this again.
    private func returnActivation(pickerClosing: Bool = false) {
        guard let app = model.appBeforeActivation else { return }
        guard NSApp.isActive else {
            model.appBeforeActivation = nil
            return
        }
        let otherWindowUp = NSApp.windows.contains {
            $0 !== panel && $0.isVisible && !(pickerClosing && $0 is NSOpenPanel)
        }
        guard !otherWindowUp else { return }
        model.appBeforeActivation = nil
        app.activate()
    }

    /// A deny note or typed answer in the banner needs the keyboard. Only on request, so a
    /// banner that merely appears never takes key status from the user's app.
    private func setBannerTyping(_ typing: Bool) {
        guard expansion == .banner else { return }
        panel.allowsKey = typing
        if typing {
            panel.makeKeyAndOrderFront(nil)
        } else if panel.isKeyWindow {
            // Reordering hands key status back to the active app; resignKey() must not be called.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    /// An open panel already lists a new approval, so only a collapsed notch changes. A
    /// hover-open already pending on the notch strip stays pending and may still open the panel.
    private func bannerArrived() {
        guard expansion == .collapsed else { return }
        expansion = .banner
        layout.mode = .banner
        updateMouseCapture()
    }

    private func bannerCleared() {
        guard expansion == .banner else { return }
        collapse()
    }

    private func expand(_ reason: Expansion) {
        cancelHover()
        hoverWatchTask?.cancel()
        if !layout.isExpanded { model.panelWillExpand() }
        expansion = reason
        panel.allowsKey = reason == .hotKey
        layout.mode = .expanded
        if reason == .hotKey {
            panel.makeKeyAndOrderFront(nil)
        }
        updateMouseCapture()
        if reason == .hover { watchHover() }
    }

    /// Settles on the banner while approvals wait, so closing the panel never hides them.
    private func collapse() {
        cancelHover()
        hoverWatchTask?.cancel()
        let resting: Expansion = model.banner == nil ? .collapsed : .banner
        expansion = resting
        panel.allowsKey = false
        // Reordering hands key status back to the active app; resignKey() must not be called.
        if panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        layout.mode = resting == .banner ? .banner : .collapsed
        returnActivation()
        // A pointer left on the notch must not re-open it until it leaves and comes back.
        hoverSuppressed = geometry.map {
            Self.contains(collapsedRect($0), NSEvent.mouseLocation)
        } ?? false
        updateMouseCapture()
    }

    private func reposition() {
        geometry = NotchGeometry.current()
        guard let geometry else { return }
        layout.notchSize = geometry.notchSize
        layout.expandedWidth = geometry.expandedWidth
        layout.maxExpandedHeight = geometry.maxExpandedHeight
        layout.detailMaxHeight = geometry.detailMaxHeight
        layout.bannerWidth = geometry.bannerWidth
        layout.bannerHeight = geometry.bannerHeight(isQuestion: false)
        layout.questionBannerHeight = geometry.bannerHeight(isQuestion: true)
        panel.setFrame(geometry.panelFrame(), display: true)
        updateMouseCapture()
    }
}
