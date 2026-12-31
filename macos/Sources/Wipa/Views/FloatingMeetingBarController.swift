import SwiftUI
import AppKit
import Combine
import ImageIO

enum FloatingBarOrientation: String, CaseIterable {
    case horizontal
    case vertical
}

enum FloatingBarAnchor: String, CaseIterable {
    case left
    case center
    case right
}

@MainActor
final class FloatingMeetingBarController: ObservableObject {
    static let shared = FloatingMeetingBarController()

    @Published var isMainWindowVisible: Bool = true
    @Published var isCaptionExpanded: Bool = false {
        didSet {
            if isCaptionExpanded && isSlideGalleryVisible {
                isSlideGalleryVisible = false
            }
        }
    }
    @Published var isSlideGalleryVisible: Bool = false {
        didSet {
            if isSlideGalleryVisible && isCaptionExpanded {
                isCaptionExpanded = false
            }
        }
    }
    @Published var orientation: FloatingBarOrientation = {
        let raw = UserDefaults.standard.string(forKey: "wipa.floatingBar.orientation") ?? "horizontal"
        return FloatingBarOrientation(rawValue: raw) ?? .horizontal
    }()
    @Published var anchor: FloatingBarAnchor = {
        let raw = UserDefaults.standard.string(forKey: "wipa.floatingBar.anchor") ?? "center"
        return FloatingBarAnchor(rawValue: raw) ?? .center
    }()
    @Published var verticalTranscriptOnRight: Bool = true
    @Published var isConfirmingCancel: Bool = false
    @Published var isShowingSilenceGuard: Bool = false
    @Published var silenceGuardCountdownSeconds: Int? = nil
    @Published var isMeetingPaused: Bool = false
    @Published var highlightCount: Int = 0

    private var panel: NSPanel?
    private var secondaryPanel: NSPanel?
    var currentPanel: NSPanel? { panel }
    private weak var hiddenMainWindow: NSWindow?
    private var panelStateCancellable: AnyCancellable?
    private var coordinatorStateCancellable: AnyCancellable?
    private var silenceGuardCountdownCancellable: AnyCancellable?
    private var windowObservers: [NSObjectProtocol] = []
    private var moveObserver: NSObjectProtocol?
    private var hasPositionedOnce = false
    private var isProgrammaticFrameUpdate = false

    private let barWidth: CGFloat = 484
    private let compactHeight: CGFloat = 56

    private let verticalBarWidth: CGFloat = 74
    private let verticalBarHeight: CGFloat = 420
    private let verticalSideWidth: CGFloat = 310
    private let verticalSideGap: CGFloat = 8
    private let horizontalSecondaryGap: CGFloat = 8

    private init() {}

    func startObserving() {
        let liveCaptionStream = Publishers.CombineLatest(
            LiveMeetingTranscriptionService.shared.$latestCaption,
            LiveTranslationService.shared.$latestOriginal
        )
        .map { caption, streamingOriginal -> String in
            if LiveTranslationService.shared.isLiveMeetingAttached
                && LiveTranslationService.shared.isUsingAppleStreaming
                && !streamingOriginal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return streamingOriginal
            }
            return caption
        }

        panelStateCancellable = Publishers.CombineLatest4(
            SystemMeetingCaptureService.shared.$latestSlidePreview,
            MeetingCaptureRunner.shared.$isConfirmingCancelMeeting,
            liveCaptionStream,
            $isCaptionExpanded
        )
        .combineLatest(
            MeetingCaptureRunner.shared.$isShowingSilenceGuardPrompt,
            $isSlideGalleryVisible,
            SettingsStore.shared.$settings.map(\.showLiveCaptionOnMiniBar).removeDuplicates()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] combined, showingSilenceGuard, showingGallery, showCaptionSetting in
            let (preview, confirmingCancel, caption, expanded) = combined
            self?.isConfirmingCancel = confirmingCancel
            self?.isShowingSilenceGuard = showingSilenceGuard
            let showCaption = showCaptionSetting
                && SettingsStore.shared.settings.meetingLiveMode != .postOnly
                && !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            self?.updatePanelSize(
                showingPreview: preview != nil,
                confirmingCancel: confirmingCancel,
                showingSilenceGuard: showingSilenceGuard,
                showingGallery: showingGallery,
                showingCaption: showCaption,
                captionExpanded: expanded
            )
        }

        silenceGuardCountdownCancellable = MeetingCaptureRunner.shared.$silenceGuardCountdownSeconds
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] countdown in
                self?.silenceGuardCountdownSeconds = countdown
            }

        coordinatorStateCancellable = Publishers.CombineLatest4(
            SystemMeetingCaptureService.shared.$isPaused,
            AudioRecorderService.shared.$isPaused,
            SystemMeetingCaptureService.shared.$highlightTimestamps,
            AudioRecorderService.shared.$highlightTimestamps
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            guard let self else { return }
            let paused = WipaCoordinator.shared.isMeetingPaused
            let highlights = WipaCoordinator.shared.activeMeetingHighlightCount
            if self.isMeetingPaused != paused {
                self.isMeetingPaused = paused
            }
            if self.highlightCount != highlights {
                self.highlightCount = highlights
            }
        }

        let center = NotificationCenter.default
        let names: [NSNotification.Name] = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.willCloseNotification
        ]
        windowObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.syncMainWindowVisibility()
                }
            }
        }
    }

    func setOrientation(_ newOrientation: FloatingBarOrientation) {
        guard orientation != newOrientation else { return }
        orientation = newOrientation
        UserDefaults.standard.set(newOrientation.rawValue, forKey: "wipa.floatingBar.orientation")
        snapToAnchor(anchor)
    }

    func snapToAnchor(_ newAnchor: FloatingBarAnchor) {
        anchor = newAnchor
        UserDefaults.standard.set(newAnchor.rawValue, forKey: "wipa.floatingBar.anchor")
        UserDefaults.standard.set(false, forKey: "wipa.floatingBar.hasCustomOrigin")
        guard let panel, let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = currentTargetSize()
        let x: CGFloat
        let y: CGFloat
        switch orientation {
        case .horizontal:
            y = visible.maxY - size.height - 16
            switch newAnchor {
            case .left: x = visible.minX + 16
            case .center: x = visible.midX - (size.width / 2)
            case .right: x = visible.maxX - size.width - 16
            }
        case .vertical:
            y = visible.midY - (size.height / 2)
            switch newAnchor {
            case .left:
                verticalTranscriptOnRight = true
                x = visible.minX + 16
            case .center:
                verticalTranscriptOnRight = true
                x = visible.midX - (verticalBarWidth / 2)
            case .right:
                verticalTranscriptOnRight = false
                x = visible.maxX - size.width - 16
            }
        }
        applyPanelFrame(NSRect(x: x, y: y, width: size.width, height: size.height))
        refreshPanelSize()
    }

    func show(minimizeMainWindow: Bool) {
        if minimizeMainWindow {
            hideMainWindowForMeeting()
        } else {
            syncMainWindowVisibility()
        }

        if panel == nil {
            let initialSize = currentMainBarSize()
            let hosting = NSHostingView(rootView: FloatingMeetingBarView(panelRole: .mainBar))
            hosting.frame = NSRect(origin: .zero, size: initialSize)

            let p = NSPanel(
                contentRect: NSRect(origin: .zero, size: initialSize),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            p.contentView = hosting
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .floating
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.ignoresMouseEvents = false
            p.isMovableByWindowBackground = true
            self.panel = p

            moveObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didMoveNotification,
                object: p,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handlePanelMoved()
                }
            }
        }

        guard let panel else { return }

        if !hasPositionedOnce {
            if UserDefaults.standard.bool(forKey: "wipa.floatingBar.hasCustomOrigin"),
               let screen = NSScreen.main ?? NSScreen.screens.first {
                let savedX = UserDefaults.standard.double(forKey: "wipa.floatingBar.customX")
                let savedY = UserDefaults.standard.double(forKey: "wipa.floatingBar.customY")
                let size = currentMainBarSize()
                let visible = screen.visibleFrame
                let clampedX = min(max(savedX, visible.minX + 8), visible.maxX - size.width - 8)
                let clampedY = min(max(savedY, visible.minY + 8), visible.maxY - size.height - 8)
                applyPanelFrame(NSRect(x: clampedX, y: clampedY, width: size.width, height: size.height))
                updateVerticalSideDirection()
            } else {
                snapToAnchor(anchor)
            }
            hasPositionedOnce = true
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
        refreshPanelSize()

        Task {
            await SystemMeetingCaptureService.shared.refreshAvailableWindows()
        }
    }

    private func handlePanelMoved() {
        guard !isProgrammaticFrameUpdate, let panel else { return }
        UserDefaults.standard.set(true, forKey: "wipa.floatingBar.hasCustomOrigin")
        UserDefaults.standard.set(Double(panel.frame.origin.x), forKey: "wipa.floatingBar.customX")
        UserDefaults.standard.set(Double(panel.frame.origin.y), forKey: "wipa.floatingBar.customY")
        let previousSide = verticalTranscriptOnRight
        updateVerticalSideDirection()
        if previousSide != verticalTranscriptOnRight {
            refreshPanelSize()
        }
    }

    private func updateVerticalSideDirection() {
        guard let panel, let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let shouldBeOnRight = panel.frame.midX <= screen.visibleFrame.midX
        if verticalTranscriptOnRight != shouldBeOnRight {
            verticalTranscriptOnRight = shouldBeOnRight
        }
    }

    private func applyPanelFrame(_ rect: NSRect) {
        guard let panel else { return }
        isProgrammaticFrameUpdate = true
        panel.setFrame(rect, display: true, animate: false)
        isProgrammaticFrameUpdate = false
    }

    func toggleSlideGallery() {
        isSlideGalleryVisible.toggle()
    }

    func setSlideGalleryVisible(_ visible: Bool) {
        if isSlideGalleryVisible != visible {
            isSlideGalleryVisible = visible
        }
    }

    func toggleLiveCaption() {
        guard SettingsStore.shared.settings.meetingLiveMode != .postOnly else { return }
        let newValue = !SettingsStore.shared.settings.showLiveCaptionOnMiniBar
        SettingsStore.shared.settings.showLiveCaptionOnMiniBar = newValue
        if newValue {
            if isSlideGalleryVisible {
                isSlideGalleryVisible = false
            }
        } else if isCaptionExpanded {
            isCaptionExpanded = false
        }
        refreshPanelSize()
    }

    private func currentMainBarSize() -> NSSize {
        switch orientation {
        case .horizontal:
            return NSSize(width: barWidth, height: compactHeight)
        case .vertical:
            return NSSize(width: verticalBarWidth, height: verticalBarHeight)
        }
    }

    private func currentTargetSize() -> NSSize {
        currentMainBarSize()
    }

    private func secondaryTargetSize(
        showingPreview: Bool,
        confirmingCancel: Bool,
        showingSilenceGuard: Bool,
        showingGallery: Bool,
        showingCaption: Bool,
        captionExpanded: Bool
    ) -> NSSize? {
        if confirmingCancel {
            return orientation == .vertical ? NSSize(width: verticalSideWidth, height: 118) : NSSize(width: 460, height: 94)
        }
        if showingSilenceGuard {
            return orientation == .vertical ? NSSize(width: verticalSideWidth, height: 124) : NSSize(width: 560, height: 78)
        }
        if showingGallery {
            return orientation == .vertical ? NSSize(width: verticalSideWidth, height: 424) : NSSize(width: 656, height: 194)
        }
        if showingPreview {
            return NSSize(width: 472, height: 108)
        }
        if showingCaption {
            if orientation == .vertical {
                return NSSize(width: verticalSideWidth, height: captionExpanded ? 204 : 102)
            } else {
                return NSSize(width: 656, height: captionExpanded ? 204 : 76)
            }
        }
        return nil
    }

    private func ensureSecondaryPanel() -> NSPanel {
        if let secondaryPanel { return secondaryPanel }
        let hosting = NSHostingView(rootView: FloatingMeetingBarView(panelRole: .secondaryDrawer))
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: verticalSideWidth, height: 102),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.contentView = hosting
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.ignoresMouseEvents = false
        p.isMovableByWindowBackground = false
        self.secondaryPanel = p
        return p
    }

    private func hideSecondaryPanel() {
        guard let sec = secondaryPanel else { return }
        if let panel, sec.parent === panel {
            panel.removeChildWindow(sec)
        }
        sec.orderOut(nil)
    }

    private func refreshPanelSize() {
        updatePanelSize(
            showingPreview: SystemMeetingCaptureService.shared.latestSlidePreview != nil,
            confirmingCancel: isConfirmingCancel,
            showingSilenceGuard: isShowingSilenceGuard,
            showingGallery: isSlideGalleryVisible,
            showingCaption: SettingsStore.shared.settings.showLiveCaptionOnMiniBar
                && SettingsStore.shared.settings.meetingLiveMode != .postOnly
                && (!LiveMeetingTranscriptionService.shared.latestCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || (LiveTranslationService.shared.isLiveMeetingAttached
                        && LiveTranslationService.shared.isUsingAppleStreaming
                        && !LiveTranslationService.shared.latestOriginal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)),
            captionExpanded: isCaptionExpanded
        )
    }

    private func updatePanelSize(showingPreview: Bool, confirmingCancel: Bool, showingSilenceGuard: Bool = false, showingGallery: Bool = false, showingCaption: Bool = false, captionExpanded: Bool = false) {
        guard let panel else { return }
        let barSize = currentMainBarSize()
        if abs(panel.frame.width - barSize.width) > 1 || abs(panel.frame.height - barSize.height) > 1 {
            let oldFrame = panel.frame
            let newOriginY = oldFrame.maxY - barSize.height
            applyPanelFrame(NSRect(x: oldFrame.origin.x, y: newOriginY, width: barSize.width, height: barSize.height))
        }

        guard panel.isVisible,
              let secSize = secondaryTargetSize(
                  showingPreview: showingPreview,
                  confirmingCancel: confirmingCancel,
                  showingSilenceGuard: showingSilenceGuard,
                  showingGallery: showingGallery,
                  showingCaption: showingCaption,
                  captionExpanded: captionExpanded
              ) else {
            hideSecondaryPanel()
            return
        }

        let sec = ensureSecondaryPanel()
        let barFrame = panel.frame
        let screenVisible = (panel.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var secX: CGFloat
        var secY: CGFloat
        switch orientation {
        case .horizontal:
            secX = barFrame.midX - (secSize.width / 2)
            secY = barFrame.minY - horizontalSecondaryGap - secSize.height
            if secY < screenVisible.minY + 8 {
                secY = barFrame.maxY + horizontalSecondaryGap
            }
        case .vertical:
            secY = barFrame.maxY - secSize.height
            if verticalTranscriptOnRight {
                secX = barFrame.maxX + verticalSideGap
            } else {
                secX = barFrame.minX - verticalSideGap - secSize.width
            }
        }
        secX = min(max(secX, screenVisible.minX + 8), screenVisible.maxX - secSize.width - 8)
        secY = min(max(secY, screenVisible.minY + 8), screenVisible.maxY - secSize.height - 8)

        let targetRect = NSRect(x: secX, y: secY, width: secSize.width, height: secSize.height)
        if abs(sec.frame.origin.x - targetRect.origin.x) > 1
            || abs(sec.frame.origin.y - targetRect.origin.y) > 1
            || abs(sec.frame.width - targetRect.width) > 1
            || abs(sec.frame.height - targetRect.height) > 1 {
            sec.setFrame(targetRect, display: true, animate: false)
        }
        sec.alphaValue = panel.alphaValue
        sec.ignoresMouseEvents = panel.ignoresMouseEvents
        if sec.parent !== panel {
            panel.addChildWindow(sec, ordered: .above)
        }
        if !sec.isVisible {
            sec.orderFrontRegardless()
        }
    }

    func hide(restoreMainWindow shouldRestore: Bool) {
        SlidePickerPanelController.shared.hide()
        hideSecondaryPanel()
        panel?.orderOut(nil)
        if shouldRestore {
            restoreMainWindow()
        }
    }

    func setTemporarilyHidden(_ hidden: Bool) {
        if hidden {
            SlidePickerPanelController.shared.hide()
        }
        guard let panel, panel.isVisible else { return }
        panel.alphaValue = hidden ? 0.0 : 1.0
        panel.ignoresMouseEvents = hidden
        if let sec = secondaryPanel, sec.isVisible {
            sec.alphaValue = hidden ? 0.0 : 1.0
            sec.ignoresMouseEvents = hidden
        }
    }

    func toggleMainWindow() {
        if let win = findMainAppWindow(), win.isVisible && !win.isMiniaturized {
            hideMainWindowForMeeting()
        } else {
            restoreMainWindow()
        }
    }

    func syncMainWindowVisibility() {
        if let win = findMainAppWindow() {
            isMainWindowVisible = win.isVisible && !win.isMiniaturized
        } else {
            isMainWindowVisible = false
        }
    }

    func hideMainWindowForMeeting() {
        if let mainWin = findMainAppWindow() {
            hiddenMainWindow = mainWin
            mainWin.orderOut(nil)
        }
        isMainWindowVisible = false
    }

    @discardableResult
    func focusExistingMainWindowIfPresent() -> Bool {
        if restoreHiddenMainWindowIfNeeded() {
            return true
        }
        if let win = findMainAppWindow() {
            NSApp.activate(ignoringOtherApps: true)
            if win.isMiniaturized {
                win.deminiaturize(nil)
            }
            win.makeKeyAndOrderFront(nil)
            isMainWindowVisible = true
            return true
        }
        return false
    }

    func restoreMainWindow() {
        if !focusExistingMainWindowIfPresent() {
            NSApp.activate(ignoringOtherApps: true)
            syncMainWindowVisibility()
        }
    }

    @discardableResult
    func restoreHiddenMainWindowIfNeeded() -> Bool {
        if let win = hiddenMainWindow {
            hiddenMainWindow = nil
            if win.isMiniaturized {
                win.deminiaturize(nil)
            }
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            isMainWindowVisible = true
            return true
        }
        return false
    }

    private func findMainAppWindow() -> NSWindow? {
        NSApp.windows.first { win in
            !(win is NSPanel)
                && win.canBecomeMain
                && win.title.contains("Wipa")
        } ?? NSApp.windows.first { win in
            !(win is NSPanel) && win.canBecomeMain
        }
    }

}

struct FloatingBarDragGrip: NSViewRepresentable {
    var isVertical: Bool = false

    func makeNSView(context: Context) -> DragGripNSView {
        let view = DragGripNSView()
        view.isVertical = isVertical
        return view
    }

    func updateNSView(_ nsView: DragGripNSView, context: Context) {
        nsView.isVertical = isVertical
        nsView.needsDisplay = true
    }

    final class DragGripNSView: NSView {
        var isVertical: Bool = false

        override var mouseDownCanMoveWindow: Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            NSColor.white.withAlphaComponent(0.38).setFill()
            let dotSize: CGFloat = 2.5
            let spacing: CGFloat = 5.0
            let cols = isVertical ? 3 : 2
            let rows = isVertical ? 2 : 3
            let totalW = CGFloat(cols - 1) * spacing + dotSize
            let totalH = CGFloat(rows - 1) * spacing + dotSize
            let startX = (bounds.width - totalW) / 2
            let startY = (bounds.height - totalH) / 2
            for r in 0..<rows {
                for c in 0..<cols {
                    let rect = NSRect(
                        x: startX + CGFloat(c) * spacing,
                        y: startY + CGFloat(r) * spacing,
                        width: dotSize,
                        height: dotSize
                    )
                    NSBezierPath(ovalIn: rect).fill()
                }
            }
        }
    }
}

/// Isolated subview so 10–30Hz waveform & timer updates do NOT re-render the rest of FloatingMeetingBarView.
struct FloatingBarStatusPill: View {
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    var vertical: Bool = false

    var body: some View {
        if vertical {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(coordinator.isMeetingPaused ? Color(nsColor: NSColor(hex: 0xFBBF24)) : Color(nsColor: NSColor(hex: 0xFB7185)))
                        .frame(width: 7, height: 7)
                        .shadow(color: (coordinator.isMeetingPaused ? Color.orange : Color.red).opacity(0.7), radius: 3)
                    Text(formatDurationShort(coordinator.activeMeetingElapsedTime))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                }
                MiniWaveformView(
                    level: coordinator.activeMeetingWaveform.last ?? 0.08,
                    tint: coordinator.isMeetingPaused ? Color(nsColor: NSColor(hex: 0xFBBF24)) : WipaTheme.prismCyan
                )
                .frame(width: 36, height: 14)
            }
        } else {
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(coordinator.isMeetingPaused ? Color(nsColor: NSColor(hex: 0xFBBF24)) : Color(nsColor: NSColor(hex: 0xFB7185)))
                        .frame(width: 7, height: 7)
                        .shadow(color: (coordinator.isMeetingPaused ? Color.orange : Color.red).opacity(0.7), radius: 3.5)

                    Text(formatDurationShort(coordinator.activeMeetingElapsedTime))
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                        .frame(minWidth: 40, alignment: .leading)
                }

                MiniWaveformView(
                    level: coordinator.activeMeetingWaveform.last ?? 0.08,
                    tint: coordinator.isMeetingPaused ? Color(nsColor: NSColor(hex: 0xFBBF24)) : WipaTheme.prismCyan
                )
                .frame(width: 22, height: 16)
            }
        }
    }

    private func formatDurationShort(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
