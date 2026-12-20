import SwiftUI
import AppKit
import Combine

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
    @Published var isCaptionExpanded: Bool = false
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
    var currentPanel: NSPanel? { panel }
    private weak var hiddenMainWindow: NSWindow?
    private var panelStateCancellable: AnyCancellable?
    private var coordinatorStateCancellable: AnyCancellable?
    private var silenceGuardCountdownCancellable: AnyCancellable?
    private var windowObservers: [NSObjectProtocol] = []
    private var moveObserver: NSObjectProtocol?
    private var hasPositionedOnce = false
    private var isProgrammaticFrameUpdate = false

    private let barWidth: CGFloat = 636
    private let compactHeight: CGFloat = 56
    private let captionHeight: CGFloat = 126
    private let expandedCaptionHeight: CGFloat = 246
    private let confirmHeight: CGFloat = 152
    private let silenceGuardHeight: CGFloat = 132
    private let previewHeight: CGFloat = 176

    private let verticalBarWidth: CGFloat = 74
    private let verticalBarHeight: CGFloat = 392
    private let verticalSideWidth: CGFloat = 310
    private let verticalSideGap: CGFloat = 8

    private init() {}

    func startObserving() {
        panelStateCancellable = Publishers.CombineLatest4(
            SystemMeetingCaptureService.shared.$latestSlidePreview,
            WipaCoordinator.shared.$isConfirmingCancelMeeting,
            LiveMeetingTranscriptionService.shared.$latestCaption,
            $isCaptionExpanded
        )
        .combineLatest(WipaCoordinator.shared.$isShowingSilenceGuardPrompt)
        .receive(on: RunLoop.main)
        .sink { [weak self] combined, showingSilenceGuard in
            let (preview, confirmingCancel, caption, expanded) = combined
            self?.isConfirmingCancel = confirmingCancel
            self?.isShowingSilenceGuard = showingSilenceGuard
            let showCaption = WipaStore.shared.settings.showLiveCaptionOnMiniBar
                && WipaStore.shared.settings.meetingLiveMode != .postOnly
                && !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            self?.updatePanelSize(
                showingPreview: preview != nil,
                confirmingCancel: confirmingCancel,
                showingSilenceGuard: showingSilenceGuard,
                showingCaption: showCaption,
                captionExpanded: expanded
            )
        }

        silenceGuardCountdownCancellable = WipaCoordinator.shared.$silenceGuardCountdownSeconds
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
    }

    func show(minimizeMainWindow: Bool) {
        if minimizeMainWindow {
            hideMainWindowForMeeting()
        } else {
            syncMainWindowVisibility()
        }

        if panel == nil {
            let initialSize = currentTargetSize()
            let hosting = NSHostingView(rootView: FloatingMeetingBarView())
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
                let size = currentTargetSize()
                let visible = screen.visibleFrame
                let clampedX = min(max(savedX, visible.minX + 8), visible.maxX - size.width - 8)
                let clampedY = min(max(savedY, visible.minY + 8), visible.maxY - size.height - 8)
                applyPanelFrame(NSRect(x: clampedX, y: clampedY, width: size.width, height: size.height))
                updateVerticalSideDirection()
            } else {
                snapToAnchor(anchor)
            }
            hasPositionedOnce = true
        } else {
            refreshPanelSize()
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        Task {
            await SystemMeetingCaptureService.shared.refreshAvailableWindows()
        }
    }

    private func handlePanelMoved() {
        guard !isProgrammaticFrameUpdate, let panel else { return }
        UserDefaults.standard.set(true, forKey: "wipa.floatingBar.hasCustomOrigin")
        UserDefaults.standard.set(Double(panel.frame.origin.x), forKey: "wipa.floatingBar.customX")
        UserDefaults.standard.set(Double(panel.frame.origin.y), forKey: "wipa.floatingBar.customY")
        updateVerticalSideDirection()
    }

    private func updateVerticalSideDirection() {
        guard let panel, let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let barMidX = verticalTranscriptOnRight
            ? (panel.frame.minX + verticalBarWidth / 2)
            : (panel.frame.maxX - verticalBarWidth / 2)
        let shouldBeOnRight = barMidX <= screen.visibleFrame.midX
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

    private func currentTargetSize(
        showingPreview: Bool? = nil,
        confirmingCancel: Bool? = nil,
        showingSilenceGuard: Bool? = nil,
        showingCaption: Bool? = nil,
        captionExpanded: Bool? = nil
    ) -> NSSize {
        let preview = showingPreview ?? (SystemMeetingCaptureService.shared.latestSlidePreview != nil)
        let confirm = confirmingCancel ?? WipaCoordinator.shared.isConfirmingCancelMeeting
        let silenceGuard = showingSilenceGuard ?? WipaCoordinator.shared.isShowingSilenceGuardPrompt
        let hasCaption = showingCaption ?? (
            WipaStore.shared.settings.showLiveCaptionOnMiniBar
                && WipaStore.shared.settings.meetingLiveMode != .postOnly
                && !LiveMeetingTranscriptionService.shared.latestCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        let expanded = captionExpanded ?? isCaptionExpanded
        let hasSecondary = confirm || silenceGuard || preview || hasCaption

        switch orientation {
        case .horizontal:
            let h: CGFloat = confirm
                ? confirmHeight
                : (silenceGuard
                    ? silenceGuardHeight
                    : (preview ? previewHeight : (hasCaption ? (expanded ? expandedCaptionHeight : captionHeight) : compactHeight)))
            return NSSize(width: barWidth, height: h)
        case .vertical:
            let w: CGFloat = hasSecondary ? (verticalBarWidth + verticalSideGap + verticalSideWidth) : verticalBarWidth
            return NSSize(width: w, height: verticalBarHeight)
        }
    }

    private func refreshPanelSize() {
        updatePanelSize(
            showingPreview: SystemMeetingCaptureService.shared.latestSlidePreview != nil,
            confirmingCancel: isConfirmingCancel,
            showingSilenceGuard: isShowingSilenceGuard,
            showingCaption: WipaStore.shared.settings.showLiveCaptionOnMiniBar
                && WipaStore.shared.settings.meetingLiveMode != .postOnly
                && !LiveMeetingTranscriptionService.shared.latestCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            captionExpanded: isCaptionExpanded
        )
    }

    private func updatePanelSize(showingPreview: Bool, confirmingCancel: Bool, showingSilenceGuard: Bool = false, showingCaption: Bool = false, captionExpanded: Bool = false) {
        guard let panel else { return }
        let targetSize = currentTargetSize(
            showingPreview: showingPreview,
            confirmingCancel: confirmingCancel,
            showingSilenceGuard: showingSilenceGuard,
            showingCaption: showingCaption,
            captionExpanded: captionExpanded
        )
        guard abs(panel.frame.width - targetSize.width) > 1 || abs(panel.frame.height - targetSize.height) > 1 else { return }
        let oldFrame = panel.frame
        let newOriginY = oldFrame.maxY - targetSize.height
        let newOriginX: CGFloat
        if orientation == .vertical && !verticalTranscriptOnRight {
            // Keep right edge of the vertical bar anchored when side panel opens/closes on the left
            newOriginX = oldFrame.maxX - targetSize.width
        } else {
            newOriginX = oldFrame.origin.x
        }
        applyPanelFrame(NSRect(x: newOriginX, y: newOriginY, width: targetSize.width, height: targetSize.height))
    }

    func hide(restoreMainWindow shouldRestore: Bool) {
        SlidePickerPanelController.shared.hide()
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

private struct FloatingBarDragGrip: NSViewRepresentable {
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
private struct FloatingBarStatusPill: View {
    @ObservedObject var coordinator = WipaCoordinator.shared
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
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(coordinator.isMeetingPaused ? Color(nsColor: NSColor(hex: 0xFBBF24)) : Color(nsColor: NSColor(hex: 0xFB7185)))
                        .frame(width: 8, height: 8)
                        .shadow(color: (coordinator.isMeetingPaused ? Color.orange : Color.red).opacity(0.7), radius: 4)

                    Text(formatDurationShort(coordinator.activeMeetingElapsedTime))
                        .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                        .frame(minWidth: 44, alignment: .leading)
                }

                MiniWaveformView(
                    level: coordinator.activeMeetingWaveform.last ?? 0.08,
                    tint: coordinator.isMeetingPaused ? Color(nsColor: NSColor(hex: 0xFBBF24)) : WipaTheme.prismCyan
                )
                .frame(width: 30, height: 18)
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

struct FloatingMeetingBarView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var autoSlide = AutoSlideCaptureService.shared
    @ObservedObject var liveASR = LiveMeetingTranscriptionService.shared
    @ObservedObject var barController = FloatingMeetingBarController.shared
    @ObservedObject var slidePicker = SlidePickerPanelController.shared
    @AppStorage("wipa.liveTranscriptNewestFirst") private var liveTranscriptNewestFirst: Bool = false

    @ViewBuilder
    private var secondaryPanel: some View {
        if barController.isConfirmingCancel {
            cancelConfirmationCard
                .transition(.opacity)
        } else if barController.isShowingSilenceGuard {
            silenceGuardBanner
                .transition(.opacity)
        } else if let preview = systemCapture.latestSlidePreview {
            slidePreviewToast(preview)
                .transition(.opacity)
        } else if store.settings.showLiveCaptionOnMiniBar,
                  store.settings.meetingLiveMode != .postOnly,
                  !liveASR.latestCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            liveCaptionBanner(liveASR.latestCaption)
                .transition(.opacity)
        }
    }

    private var hasSecondaryPanel: Bool {
        barController.isConfirmingCancel
            || barController.isShowingSilenceGuard
            || systemCapture.latestSlidePreview != nil
            || (store.settings.showLiveCaptionOnMiniBar
                && store.settings.meetingLiveMode != .postOnly
                && !liveASR.latestCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        Group {
            if barController.orientation == .vertical {
                HStack(alignment: .top, spacing: 8) {
                    if barController.verticalTranscriptOnRight {
                        compactVerticalBar
                            .zIndex(1)
                        if hasSecondaryPanel {
                            secondaryPanel
                                .frame(width: 310)
                                .clipped()
                        }
                    } else {
                        if hasSecondaryPanel {
                            secondaryPanel
                                .frame(width: 310)
                                .clipped()
                        }
                        compactVerticalBar
                            .zIndex(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: barController.verticalTranscriptOnRight ? .topLeading : .topTrailing)
            } else {
                VStack(spacing: 8) {
                    compactBar
                    secondaryPanel
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 4)
                .padding(.top, 2)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var silenceGuardBanner: some View {
        let mins = max(1, WipaCoordinator.shared.continuousSilenceSeconds / 60)
        let countdown = barController.silenceGuardCountdownSeconds
        let isCountingDown = (countdown ?? 0) > 0
        let countdownDisplay = max(0, countdown ?? 0)

        let subtitleText: String = isCountingDown
            ? L10n.t(
                "จะหยุดบันทึกอัตโนมัติใน \(countdownDisplay) วินาที หากไม่กดอะไร",
                "Auto-stopping recording in \(countdownDisplay)s if no response"
            )
            : L10n.t("ประชุมจบแล้วหรือยัง? หยุดอัดและสรุปเลยไหม", "Meeting ended? Stop and summarize now?")

        let stopLabel: String = isCountingDown
            ? L10n.t("หยุด & สรุป (\(countdownDisplay)s)", "Stop & Summarize (\(countdownDisplay)s)")
            : L10n.t("หยุด & สรุปเลย", "Stop & Summarize")

        let resumeButton = Button {
            WipaCoordinator.shared.snoozeSilenceGuard()
        } label: {
            Text(L10n.t("อัดต่อ", "Keep Recording"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(Color.white.opacity(0.1))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)

        let stopButton = Button {
            Task {
                await WipaCoordinator.shared.finishMeetingRecording(
                    title: WipaCoordinator.shared.draftMeetingTitle,
                    template: WipaCoordinator.shared.draftMeetingTemplate
                )
            }
        } label: {
            Text(stopLabel)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(Color(nsColor: NSColor(hex: isCountingDown ? 0xEA580C : 0xF59E0B)))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)

        return VStack(spacing: 8) {
            if barController.orientation == .vertical {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: isCountingDown ? "timer" : "waveform.slash")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                            .frame(width: 26, height: 26)
                            .background(Color(nsColor: NSColor(hex: 0xFBBF24, alpha: 0.16)))
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("เงียบต่อเนื่องมา \(mins) นาทีแล้ว", "Silent for \(mins) min"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0xFEF3C7)))
                            Text(subtitleText)
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(Color(nsColor: NSColor(hex: isCountingDown ? 0xFDE68A : 0xCBD5E1)))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        resumeButton
                        stopButton
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: isCountingDown ? "timer" : "waveform.slash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                        .frame(width: 26, height: 26)
                        .background(Color(nsColor: NSColor(hex: 0xFBBF24, alpha: 0.16)))
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("เงียบต่อเนื่องมา \(mins) นาทีแล้ว", "Silent for \(mins) min"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFEF3C7)))
                        Text(subtitleText)
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(Color(nsColor: NSColor(hex: isCountingDown ? 0xFDE68A : 0xCBD5E1)))
                    }

                    Spacer(minLength: 4)
                    resumeButton
                    stopButton
                }
            }

            if isCountingDown {
                GeometryReader { geo in
                    let fraction = max(0, min(1, CGFloat(countdownDisplay) / CGFloat(SilenceGuardState.autoStopCountdownDuration)))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(Color(nsColor: NSColor(hex: 0xF59E0B)))
                            .frame(width: geo.size.width * fraction)
                            .animation(.linear(duration: 0.95), value: countdownDisplay)
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: NSColor(hex: 0x0F172A, alpha: 0.94)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(nsColor: NSColor(hex: isCountingDown ? 0xEA580C : 0xF59E0B, alpha: 0.5)), lineWidth: 1.0)
        )
    }

    private func liveCaptionBanner(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "captions.bubble.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x38BDF8)))
                Text(L10n.t("ถอดเสียงสด (\(liveASR.segments.count) ท่อน)", "Live Transcript (\(liveASR.segments.count))"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                Spacer()
                if barController.isCaptionExpanded {
                    Button {
                        liveTranscriptNewestFirst.toggle()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: liveTranscriptNewestFirst ? "arrow.down" : "arrow.up")
                                .font(.system(size: 9, weight: .bold))
                            Text(liveTranscriptNewestFirst ? L10n.t("ใหม่ก่อน", "Newest") : L10n.t("เก่าก่อน", "Oldest"))
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("สลับเรียง เก่า→ใหม่ / ใหม่→เก่า", "Toggle Oldest / Newest first"))
                }
                Button {
                    barController.toggleMainWindow()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                        .padding(4)
                }
                .buttonStyle(.plain)
                .help(L10n.t("เปิดหน้าต่างใหญ่เพื่ออ่านเต็มจอ", "Open main window for full live view"))

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        barController.isCaptionExpanded.toggle()
                    }
                } label: {
                    Image(systemName: barController.isCaptionExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(barController.isCaptionExpanded ? L10n.t("ย่อแถบคำบรรยาย", "Collapse caption drawer") : L10n.t("กางดูหลายบรรทัดล่าสุด", "Expand recent turns"))
            }

            if barController.isCaptionExpanded {
                ScrollViewReader { proxy in
                    ScrollView {
                        let drawerSegments = liveTranscriptNewestFirst
                            ? Array(liveASR.segments.suffix(10).reversed())
                            : Array(liveASR.segments.suffix(10))
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(drawerSegments) { seg in
                                HStack(alignment: .top, spacing: 6) {
                                    Text(seg.timestamp)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                                    Text(seg.speaker)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(seg.sourceTrack == "mic"
                                                         ? Color(nsColor: NSColor(hex: 0x38BDF8))
                                                         : Color(nsColor: NSColor(hex: 0xF472B6)))
                                    Text(seg.text)
                                        .font(.system(size: 12, weight: .regular))
                                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                                        .lineSpacing(3)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .id(seg.id)
                            }
                        }
                    }
                    .frame(height: 146)
                    .onChange(of: liveASR.segments.count) { _, _ in
                        if let lastID = liveASR.segments.last?.id {
                            proxy.scrollTo(lastID, anchor: liveTranscriptNewestFirst ? .top : .bottom)
                        }
                    }
                }
            } else {
                Text(text)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                    .lineSpacing(3)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: NSColor(hex: 0x0F172A, alpha: 0.92)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
        )
    }

    private var compactBar: some View {
        HStack(spacing: 7) {
            FloatingBarDragGrip(isVertical: false)
                .frame(width: 12, height: 24)
                .help(L10n.t("ลากเพื่อย้ายตำแหน่งแถบลอย", "Drag to move floating bar"))

            // Isolated timer + waveform so 10-30Hz updates don't re-render the whole bar
            FloatingBarStatusPill(vertical: false)

            dividerLine

            // Pause / Resume
            Button {
                WipaCoordinator.shared.toggleMeetingPause()
            } label: {
                Image(systemName: barController.isMeetingPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(barController.isMeetingPaused ? L10n.t("อัดต่อ", "Resume Recording") : L10n.t("พักการอัด", "Pause Recording"))

            // Highlight
            Button {
                WipaCoordinator.shared.addMeetingHighlight()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                    if barController.highlightCount > 0 {
                        Text("\(barController.highlightCount)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFDE68A)))
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Color(nsColor: NSColor(hex: 0xF59E0B, alpha: 0.18)))
                .overlay(
                    Capsule()
                        .strokeBorder(Color(nsColor: NSColor(hex: 0xFBBF24, alpha: 0.42)), lineWidth: 0.8)
                )
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.t("ปักหมุดไฮไลต์ช่วงเวลานี้", "Bookmark highlight at current timestamp"))

            // Slide Capture Split Control (Capture + Mode/Window Picker)
            HStack(spacing: 0) {
                Button {
                    Task { await WipaCoordinator.shared.captureMeetingSlide() }
                } label: {
                    HStack(spacing: 5) {
                        if systemCapture.isCapturingSlide {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                                .frame(width: 12, height: 12)
                        } else if autoSlide.isRunning {
                            Circle()
                                .fill(Color(nsColor: NSColor(hex: 0x34D399)))
                                .frame(width: 7, height: 7)
                                .shadow(color: Color(nsColor: NSColor(hex: 0x34D399, alpha: 0.7)), radius: 3)
                        } else {
                            Image(systemName: store.settings.slideCaptureMode.icon)
                                .font(.system(size: 11, weight: .semibold))
                        }
                        Text(autoSlide.isRunning ? L10n.t("สไลด์ Auto", "Auto Slide") : L10n.t("เก็บสไลด์", "Slide"))
                            .font(.system(size: 11.5, weight: .semibold))
                        if !systemCapture.capturedSlides.isEmpty {
                            Text("(\(systemCapture.capturedSlides.count))")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0xDDD6FE)))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 10)
                    .padding(.trailing, 7)
                    .frame(height: 28)
                }
                .buttonStyle(.plain)
                .disabled(systemCapture.isCapturingSlide)
                .help(L10n.t("เก็บสไลด์ (\(store.settings.slideCaptureMode.displayName)) • คีย์ลัด \(store.settings.slideCaptureHotkey.symbolLabel)", "Capture Slide (\(store.settings.slideCaptureMode.displayName)) • \(store.settings.slideCaptureHotkey.symbolLabel)"))

                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 1, height: 16)

                Button {
                    SlidePickerPanelController.shared.toggle(relativeTo: barController.currentPanel)
                } label: {
                    Image(systemName: slidePicker.isVisible ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                        .frame(width: 24, height: 28)
                        .background(slidePicker.isVisible ? Color.white.opacity(0.16) : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("เลือกโหมดเก็บสไลด์และหน้าต่างเป้าหมาย", "Choose slide capture mode & target window"))
            }
            .background(
                LinearGradient(
                    colors: [Color(nsColor: NSColor(hex: 0x7C3AED, alpha: 0.85)), Color(nsColor: NSColor(hex: 0x4F46E5, alpha: 0.85))],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
            )
            .clipShape(Capsule())

            Spacer(minLength: 2)

            // Cancel / Discard (asks confirmation first)
            Button {
                systemCapture.dismissSlidePreview()
                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                    WipaCoordinator.shared.isConfirmingCancelMeeting.toggle()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(
                        barController.isConfirmingCancel
                            ? Color(nsColor: NSColor(hex: 0xFDA4AF))
                            : Color(nsColor: NSColor(hex: 0xCBD5E1))
                    )
                    .frame(width: 28, height: 28)
                    .background(
                        barController.isConfirmingCancel
                            ? Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.26))
                            : Color.white.opacity(0.10)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                barController.isConfirmingCancel
                                    ? Color(nsColor: NSColor(hex: 0xFDA4AF, alpha: 0.55))
                                    : Color.clear,
                                lineWidth: 0.8
                            )
                    )
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("ยกเลิกการอัด (ไม่บันทึก)", "Cancel recording (discard)"))

            // Stop & Summarize
            Button {
                let title = WipaCoordinator.shared.draftMeetingTitle
                let template = WipaCoordinator.shared.draftMeetingTemplate
                WipaCoordinator.shared.draftMeetingTitle = ""
                Task {
                    await WipaCoordinator.shared.finishMeetingRecording(title: title, template: template)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 9.5, weight: .bold))
                    Text(L10n.t("หยุด", "Stop"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(Color(nsColor: NSColor(hex: 0xE11D48)))
                .overlay(
                    Capsule()
                        .strokeBorder(Color(nsColor: NSColor(hex: 0xFDA4AF, alpha: 0.5)), lineWidth: 0.8)
                )
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.t("หยุดอัดและสรุปการประชุม", "Stop & summarize meeting"))

            // Layout & position menu (Left / Center / Right + Horizontal / Vertical)
            layoutMenuButton

            // Toggle show / hide main Wipa window
            Button {
                barController.toggleMainWindow()
            } label: {
                Image(systemName: barController.isMainWindowVisible
                      ? "arrow.down.right.and.arrow.up.left"
                      : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(
                        barController.isMainWindowVisible
                            ? WipaTheme.prismCyan
                            : Color(nsColor: NSColor(hex: 0xCBD5E1))
                    )
                    .frame(width: 28, height: 28)
                    .background(
                        barController.isMainWindowVisible
                            ? WipaTheme.prismCyan.opacity(0.18)
                            : Color.white.opacity(0.10)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                barController.isMainWindowVisible
                                    ? WipaTheme.prismCyan.opacity(0.45)
                                    : Color.clear,
                                lineWidth: 0.8
                            )
                    )
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(barController.isMainWindowVisible
                  ? L10n.t("ซ่อนหน้าต่าง Wipa เหลือเฉพาะแถบลอย", "Hide Wipa window (mini-bar only)")
                  : L10n.t("เปิดหน้าต่าง Wipa เต็มจอ", "Show main Wipa window"))
        }
        .padding(.horizontal, 12)
        .frame(width: 628, height: 50)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
                LinearGradient(
                    colors: [Color.white.opacity(0.18), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
            .clipShape(Capsule())
        )
        .overlay(
            Capsule()
                .strokeBorder(WipaTheme.prismGradient, lineWidth: 1.25)
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.36), Color.clear, Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
        )
    }

    private var layoutMenuButton: some View {
        Menu {
            Section(L10n.t("รูปทรงแถบลอย", "Bar Shape")) {
                Button {
                    barController.setOrientation(.horizontal)
                } label: {
                    Label(
                        L10n.t("แนวนอน (Horizontal)", "Horizontal Bar"),
                        systemImage: barController.orientation == .horizontal ? "checkmark" : "rectangle.split.1x2"
                    )
                }
                Button {
                    barController.setOrientation(.vertical)
                } label: {
                    Label(
                        L10n.t("แนวตั้ง (Vertical)", "Vertical Dock"),
                        systemImage: barController.orientation == .vertical ? "checkmark" : "rectangle.split.2x1"
                    )
                }
            }
            Section(L10n.t("จัดตำแหน่งบนจอ", "Snap Position")) {
                Button {
                    barController.snapToAnchor(.left)
                } label: {
                    Label(L10n.t("ชิดซ้าย", "Left"), systemImage: "arrow.left.to.line")
                }
                Button {
                    barController.snapToAnchor(.center)
                } label: {
                    Label(L10n.t("ตรงกลาง", "Center"), systemImage: "align.horizontal.center")
                }
                Button {
                    barController.snapToAnchor(.right)
                } label: {
                    Label(L10n.t("ชิดขวา", "Right"), systemImage: "arrow.right.to.line")
                }
            }
        } label: {
            Image(systemName: barController.orientation == .vertical ? "rectangle.split.2x1" : "slider.horizontal.3")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(0.10))
                .clipShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 28, height: 28)
        .help(L10n.t("เปลี่ยนตำแหน่ง (ซ้าย/กลาง/ขวา) หรือทรงแนวตั้ง/แนวนอน", "Change position (Left/Center/Right) or Vertical/Horizontal shape"))
    }

    private var compactVerticalBar: some View {
        VStack(spacing: 8) {
            FloatingBarDragGrip(isVertical: true)
                .frame(width: 28, height: 12)
                .help(L10n.t("ลากเพื่อย้ายตำแหน่งแถบลอย", "Drag to move floating bar"))

            FloatingBarStatusPill(vertical: true)

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 34, height: 1)

            // Pause / Resume
            Button {
                WipaCoordinator.shared.toggleMeetingPause()
            } label: {
                Image(systemName: barController.isMeetingPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(barController.isMeetingPaused ? L10n.t("อัดต่อ", "Resume Recording") : L10n.t("พักการอัด", "Pause Recording"))

            // Highlight
            Button {
                WipaCoordinator.shared.addMeetingHighlight()
            } label: {
                VStack(spacing: 1) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                    if barController.highlightCount > 0 {
                        Text("\(barController.highlightCount)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFDE68A)))
                    }
                }
                .frame(width: 36, height: 34)
                .background(Color(nsColor: NSColor(hex: 0xF59E0B, alpha: 0.18)))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color(nsColor: NSColor(hex: 0xFBBF24, alpha: 0.42)), lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(L10n.t("ปักหมุดไฮไลต์ช่วงเวลานี้", "Bookmark highlight at current timestamp"))

            // Slide Capture + Picker
            VStack(spacing: 2) {
                Button {
                    Task { await WipaCoordinator.shared.captureMeetingSlide() }
                } label: {
                    VStack(spacing: 1) {
                        if systemCapture.isCapturingSlide {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                                .frame(width: 12, height: 12)
                        } else if autoSlide.isRunning {
                            Circle()
                                .fill(Color(nsColor: NSColor(hex: 0x34D399)))
                                .frame(width: 7, height: 7)
                        } else {
                            Image(systemName: store.settings.slideCaptureMode.icon)
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        if !systemCapture.capturedSlides.isEmpty {
                            Text("\(systemCapture.capturedSlides.count)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0xDDD6FE)))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 30)
                }
                .buttonStyle(.plain)
                .disabled(systemCapture.isCapturingSlide)

                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 24, height: 1)

                Button {
                    SlidePickerPanelController.shared.toggle(relativeTo: barController.currentPanel)
                } label: {
                    Image(systemName: slidePicker.isVisible ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                        .frame(width: 38, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .background(
                LinearGradient(
                    colors: [Color(nsColor: NSColor(hex: 0x7C3AED, alpha: 0.85)), Color(nsColor: NSColor(hex: 0x4F46E5, alpha: 0.85))],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Layout & Position menu
            layoutMenuButton

            // Toggle main window
            Button {
                barController.toggleMainWindow()
            } label: {
                Image(systemName: barController.isMainWindowVisible
                      ? "arrow.down.right.and.arrow.up.left"
                      : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(barController.isMainWindowVisible ? WipaTheme.prismCyan : Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .frame(width: 32, height: 32)
                    .background(barController.isMainWindowVisible ? WipaTheme.prismCyan.opacity(0.18) : Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 2)

            // Cancel
            Button {
                systemCapture.dismissSlidePreview()
                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                    WipaCoordinator.shared.isConfirmingCancelMeeting.toggle()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(barController.isConfirmingCancel ? Color(nsColor: NSColor(hex: 0xFDA4AF)) : Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .frame(width: 30, height: 30)
                    .background(barController.isConfirmingCancel ? Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.26)) : Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("ยกเลิกการอัด (ไม่บันทึก)", "Cancel recording (discard)"))

            // Stop
            Button {
                let title = WipaCoordinator.shared.draftMeetingTitle
                let template = WipaCoordinator.shared.draftMeetingTemplate
                WipaCoordinator.shared.draftMeetingTitle = ""
                Task {
                    await WipaCoordinator.shared.finishMeetingRecording(title: title, template: template)
                }
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 34)
                    .background(Color(nsColor: NSColor(hex: 0xE11D48)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color(nsColor: NSColor(hex: 0xFDA4AF, alpha: 0.5)), lineWidth: 0.8)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(L10n.t("หยุดอัดและสรุปการประชุม", "Stop & summarize meeting"))
        }
        .padding(.vertical, 12)
        .frame(width: 68, height: 388)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
                LinearGradient(
                    colors: [Color.white.opacity(0.18), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(WipaTheme.prismGradient, lineWidth: 1.25)
        )
    }

    private var cancelConfirmationCard: some View {
        let slidesCount = systemCapture.capturedSlides.count
        let elapsed = formatDuration(WipaCoordinator.shared.activeMeetingElapsedTime)
        let detailText = slidesCount > 0
            ? L10n.t(
                "เสียงที่อัดไป \(elapsed) และสไลด์ \(slidesCount) ภาพจะถูกลบทิ้งโดยไม่สรุปผล",
                "The \(elapsed) recording and \(slidesCount) slides will be discarded without saving."
            )
            : L10n.t(
                "เสียงที่อัดไป \(elapsed) จะถูกลบทิ้งโดยไม่บันทึกหรือสรุปผล",
                "The \(elapsed) recording will be discarded without saving."
            )

        let header = HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.22)))
                    .frame(width: 32, height: 32)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xFB7185)))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("ยกเลิกการอัดเสียงนี้?", "Discard this recording?"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                Text(L10n.t(
                    detailText,
                    slidesCount > 0
                        ? "Audio (\(elapsed)) and \(slidesCount) slides will be discarded without summarizing."
                        : "Audio (\(elapsed)) will be discarded without saving."
                ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        let actions = HStack(spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    WipaCoordinator.shared.isConfirmingCancelMeeting = false
                }
            } label: {
                Text(L10n.t("อัดต่อ", "Resume"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button {
                Task {
                    await WipaCoordinator.shared.cancelMeetingRecording()
                }
            } label: {
                Text(L10n.t("ยืนยันยกเลิก", "Discard"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Color(nsColor: NSColor(hex: 0xE11D48)))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color(nsColor: NSColor(hex: 0xFDA4AF, alpha: 0.5)), lineWidth: 0.8)
                    )
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }

        return Group {
            if barController.orientation == .vertical {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    HStack {
                        Spacer(minLength: 0)
                        actions
                    }
                }
            } else {
                HStack(spacing: 12) {
                    header
                    Spacer(minLength: 8)
                    actions
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 530, height: 78)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(nsColor: NSColor(hex: 0xFB7185, alpha: 0.55)), lineWidth: 1.1)
        )
    }

    private func slidePreviewToast(_ slide: MeetingSlideSnapshot) -> some View {
        let imgURL = store.slideURL(for: slide.imageFileName)
        let slideIndex = (systemCapture.capturedSlides.firstIndex(where: { $0.id == slide.id }) ?? 0) + 1

        return HStack(spacing: 12) {
            if let nsImage = NSImage(contentsOf: imgURL) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 146, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                    )
                    .onTapGesture {
                        NSWorkspace.shared.open(imgURL)
                    }
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 146, height: 84)
                    .overlay(Image(systemName: "photo").foregroundStyle(.white.opacity(0.6)))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x34D399)))
                        .font(.system(size: 13))
                    Text(L10n.t("เก็บสไลด์ที่ \(slideIndex) แล้ว", "Captured Slide #\(slideIndex)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                }

                Text(slide.caption.isEmpty ? L10n.t("เวลา \(formatDuration(slide.timestamp))", "Time \(formatDuration(slide.timestamp))") : slide.caption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .lineLimit(1)

                Text(L10n.t(
                    "กด \(store.settings.slideCaptureHotkey.symbolLabel) เพื่อเก็บสไลด์ถัดไปได้จากทุกแอป",
                    "Press \(store.settings.slideCaptureHotkey.symbolLabel) from any app to capture the next slide"
                ))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Button {
                        NSWorkspace.shared.open(imgURL)
                    } label: {
                        Label(L10n.t("ดูรูปใหญ่", "Open Full"), systemImage: "eye")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        systemCapture.removeCapturedSlide(slide, store: store)
                    } label: {
                        Label(L10n.t("ลบทิ้ง", "Delete"), systemImage: "trash")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFDA4AF)))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.22)))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 4)

            Button {
                systemCapture.dismissSlidePreview()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                    .frame(width: 22, height: 22)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(11)
        .frame(width: 472, height: 106)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
        )
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.white.opacity(0.18))
            .frame(width: 1, height: 22)
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        let total = Int(t)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
