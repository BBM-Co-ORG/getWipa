import SwiftUI
import AppKit

/// Manages the draggable, always-on-top floating dual-language subtitle bar for playing videos.
@MainActor
final class LiveSubtitleOverlayController: ObservableObject {
    static let shared = LiveSubtitleOverlayController()

    @Published var isVisible: Bool = false
    @Published var isHistoryExpanded: Bool = false {
        didSet {
            resizePanel(animated: true)
        }
    }

    private var panel: NSPanel?
    private var hasUserMovedPanel: Bool = false
    private var moveObserver: NSObjectProtocol?
    private let defaultWidth: CGFloat = 780
    private let collapsedHeight: CGFloat = 166
    private let expandedHeight: CGFloat = 370

    private init() {}

    func show() {
        ensurePanel()
        guard let panel else { return }
        if !isVisible && !hasUserMovedPanel {
            positionAtBottomCenter(panel)
        }
        isVisible = true
        panel.orderFrontRegardless()
    }

    func hide() {
        isVisible = false
        isHistoryExpanded = false
        panel?.orderOut(nil)
    }

    private func ensurePanel() {
        guard panel == nil else { return }

        let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: defaultWidth, height: collapsedHeight),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let rootView = LiveSubtitleOverlayView()
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(x: 0, y: 0, width: defaultWidth, height: collapsedHeight)
        p.contentView = hosting
        p.ignoresMouseEvents = false
        self.panel = p

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: p,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isVisible else { return }
                self.hasUserMovedPanel = true
            }
        }
    }

    private func positionAtBottomCenter(_ panel: NSPanel) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let height = isHistoryExpanded ? expandedHeight : collapsedHeight
        let width = min(defaultWidth, max(540, visible.width - 80))
        let x = visible.midX - (width / 2.0)
        let y = visible.minY + 46
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func resizePanel(animated: Bool) {
        guard let panel else { return }
        let targetHeight = isHistoryExpanded ? expandedHeight : collapsedHeight
        var frame = panel.frame
        let deltaH = targetHeight - frame.height
        frame.size.height = targetHeight
        // Grow upward when expanding history so the bottom edge stays anchored above the video controls
        frame.origin.y = max(20, frame.origin.y)
        if abs(deltaH) > 0.5 {
            panel.setFrame(frame, display: true, animate: animated)
        }
    }
}
