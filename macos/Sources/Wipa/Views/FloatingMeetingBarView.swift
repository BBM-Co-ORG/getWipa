import SwiftUI
import AppKit
import Combine

@MainActor
final class FloatingMeetingBarController: ObservableObject {
    static let shared = FloatingMeetingBarController()

    @Published var isMainWindowVisible: Bool = true
    @Published var isCaptionExpanded: Bool = false

    private var panel: NSPanel?
    private weak var hiddenMainWindow: NSWindow?
    private var panelStateCancellable: AnyCancellable?
    private var windowObservers: [NSObjectProtocol] = []
    private var hasPositionedOnce = false

    private let barWidth: CGFloat = 604
    private let compactHeight: CGFloat = 56
    private let captionHeight: CGFloat = 126
    private let expandedCaptionHeight: CGFloat = 246
    private let confirmHeight: CGFloat = 152
    private let previewHeight: CGFloat = 176

    private init() {}

    func startObserving() {
        panelStateCancellable = Publishers.CombineLatest4(
            SystemMeetingCaptureService.shared.$latestSlidePreview,
            WipaCoordinator.shared.$isConfirmingCancelMeeting,
            LiveMeetingTranscriptionService.shared.$latestCaption,
            $isCaptionExpanded
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] preview, confirmingCancel, caption, expanded in
            let showCaption = WipaStore.shared.settings.showLiveCaptionOnMiniBar
                && WipaStore.shared.settings.meetingLiveMode != .postOnly
                && !caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            self?.updatePanelHeight(
                showingPreview: preview != nil,
                confirmingCancel: confirmingCancel,
                showingCaption: showCaption,
                captionExpanded: expanded
            )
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

    func show(minimizeMainWindow: Bool) {
        if minimizeMainWindow {
            hideMainWindowForMeeting()
        } else {
            syncMainWindowVisibility()
        }

        if panel == nil {
            let hosting = NSHostingView(rootView: FloatingMeetingBarView())
            hosting.frame = NSRect(x: 0, y: 0, width: barWidth, height: compactHeight)

            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: barWidth, height: compactHeight),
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
        }

        guard let panel else { return }

        if !hasPositionedOnce, let screen = NSScreen.main ?? NSScreen.screens.first {
            let visible = screen.visibleFrame
            let x = visible.midX - (barWidth / 2)
            let y = visible.maxY - compactHeight - 16
            panel.setFrame(NSRect(x: x, y: y, width: barWidth, height: compactHeight), display: true)
            hasPositionedOnce = true
        } else {
            updatePanelHeight(
                showingPreview: SystemMeetingCaptureService.shared.latestSlidePreview != nil,
                confirmingCancel: WipaCoordinator.shared.isConfirmingCancelMeeting
            )
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        Task {
            await SystemMeetingCaptureService.shared.refreshAvailableWindows()
        }
    }

    func hide(restoreMainWindow shouldRestore: Bool) {
        panel?.orderOut(nil)
        if shouldRestore {
            restoreMainWindow()
        }
    }

    func setTemporarilyHidden(_ hidden: Bool) {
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

    private func updatePanelHeight(showingPreview: Bool, confirmingCancel: Bool, showingCaption: Bool = false, captionExpanded: Bool = false) {
        guard let panel else { return }
        let targetHeight: CGFloat = confirmingCancel
            ? confirmHeight
            : (showingPreview ? previewHeight : (showingCaption ? (captionExpanded ? expandedCaptionHeight : captionHeight) : compactHeight))
        guard abs(panel.frame.height - targetHeight) > 1 else { return }
        let oldFrame = panel.frame
        let newOriginY = oldFrame.maxY - targetHeight
        panel.setFrame(
            NSRect(x: oldFrame.origin.x, y: newOriginY, width: barWidth, height: targetHeight),
            display: true,
            animate: false
        )
    }
}

struct FloatingMeetingBarView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var autoSlide = AutoSlideCaptureService.shared
    @ObservedObject var liveASR = LiveMeetingTranscriptionService.shared
    @ObservedObject var barController = FloatingMeetingBarController.shared
    @AppStorage("wipa.liveTranscriptNewestFirst") private var liveTranscriptNewestFirst: Bool = false

    var body: some View {
        VStack(spacing: 8) {
            compactBar
            if coordinator.isConfirmingCancelMeeting {
                cancelConfirmationCard
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else if let preview = systemCapture.latestSlidePreview {
                slidePreviewToast(preview)
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else if store.settings.showLiveCaptionOnMiniBar,
                      store.settings.meetingLiveMode != .postOnly,
                      !liveASR.latestCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                liveCaptionBanner(liveASR.latestCaption)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 4)
        .padding(.top, 2)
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
        HStack(spacing: 8) {
            // Live indicator + timer
            HStack(spacing: 6) {
                Circle()
                    .fill(coordinator.isMeetingPaused ? Color(nsColor: NSColor(hex: 0xFBBF24)) : Color(nsColor: NSColor(hex: 0xFB7185)))
                    .frame(width: 8, height: 8)
                    .shadow(color: (coordinator.isMeetingPaused ? Color.orange : Color.red).opacity(0.7), radius: 4)

                Text(formatDuration(coordinator.activeMeetingElapsedTime))
                    .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                    .frame(minWidth: 44, alignment: .leading)
            }

            // Tiny live level indicator
            MiniWaveformView(
                level: coordinator.activeMeetingWaveform.last ?? 0.08,
                tint: coordinator.isMeetingPaused ? Color(nsColor: NSColor(hex: 0xFBBF24)) : WipaTheme.prismCyan
            )
            .frame(width: 30, height: 18)

            dividerLine

            // Pause / Resume
            Button {
                coordinator.toggleMeetingPause()
            } label: {
                Image(systemName: coordinator.isMeetingPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(coordinator.isMeetingPaused ? L10n.t("อัดต่อ", "Resume Recording") : L10n.t("พักการอัด", "Pause Recording"))

            // Highlight
            Button {
                coordinator.addMeetingHighlight()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                    if coordinator.activeMeetingHighlightCount > 0 {
                        Text("\(coordinator.activeMeetingHighlightCount)")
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
                    Task { await coordinator.captureMeetingSlide() }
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

                Menu {
                    Section(L10n.t("เก็บสไลด์อัตโนมัติ (เฉพาะหน้าไม่ซ้ำ)", "Auto-Capture Unique Slides")) {
                        Button {
                            coordinator.toggleAutoSlideCaptureDuringMeeting()
                        } label: {
                            if store.settings.autoCaptureSlidesEnabled {
                                Label(L10n.t("เปิดเก็บสไลด์อัตโนมัติ", "Auto Slide Enabled"), systemImage: "checkmark.circle.fill")
                            } else {
                                Label(L10n.t("เปิดเก็บสไลด์อัตโนมัติ", "Enable Auto Slide"), systemImage: "sparkles")
                            }
                        }

                        Menu(L10n.t("ความไวตรวจจับ: \(store.settings.autoSlideSensitivity.shortName)", "Sensitivity: \(store.settings.autoSlideSensitivity.shortName)")) {
                            ForEach(AutoSlideSensitivity.allCases) { sens in
                                Button {
                                    store.settings.autoSlideSensitivity = sens
                                } label: {
                                    if store.settings.autoSlideSensitivity == sens {
                                        Label(sens.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(sens.displayName)
                                    }
                                }
                            }
                        }

                        Menu(L10n.t("เช็คทุก: \(String(format: "%.1f", store.settings.autoSlideIntervalSeconds)) วิ", "Sample Every: \(String(format: "%.1f", store.settings.autoSlideIntervalSeconds))s")) {
                            ForEach([1.5, 2.0, 3.0], id: \.self) { sec in
                                Button {
                                    store.settings.autoSlideIntervalSeconds = sec
                                } label: {
                                    let label = L10n.t("ทุก \(String(format: "%.1f", sec)) วินาที", "Every \(String(format: "%.1f", sec))s")
                                    if abs(store.settings.autoSlideIntervalSeconds - sec) < 0.05 {
                                        Label(label, systemImage: "checkmark")
                                    } else {
                                        Text(label)
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    Section(L10n.t("วิธีเก็บสไลด์ (คีย์ลัด \(store.settings.slideCaptureHotkey.symbolLabel))", "Slide Capture Mode (\(store.settings.slideCaptureHotkey.symbolLabel))")) {
                        ForEach(SlideCaptureMode.allCases) { mode in
                            Button {
                                store.settings.slideCaptureMode = mode
                                if mode == .selectedWindow {
                                    Task { await systemCapture.refreshAvailableWindows() }
                                }
                            } label: {
                                if store.settings.slideCaptureMode == mode {
                                    Label(mode.displayName, systemImage: "checkmark")
                                } else {
                                    Label(mode.displayName, systemImage: mode.icon)
                                }
                            }
                        }
                    }

                    Divider()

                    Menu(L10n.t("เลือกหน้าต่างเป้าหมาย", "Target Window") + (systemCapture.selectedWindowLabel.isEmpty ? "" : ": \(systemCapture.selectedWindowLabel)")) {
                        Button(L10n.t("รีเฟรชรายการหน้าต่าง", "Refresh Windows")) {
                            Task { await systemCapture.refreshAvailableWindows() }
                        }
                        Divider()
                        if systemCapture.availableWindows.isEmpty {
                            Text(L10n.t("ไม่พบหน้าต่างอื่น (กดรีเฟรช)", "No windows found (click Refresh)"))
                        } else {
                            ForEach(systemCapture.availableWindows) { win in
                                Button {
                                    systemCapture.selectWindow(win)
                                    store.settings.slideCaptureMode = .selectedWindow
                                } label: {
                                    if systemCapture.selectedWindowID == win.id {
                                        Label(win.displayLabel, systemImage: "checkmark")
                                    } else {
                                        Text(win.displayLabel)
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        Task { await coordinator.captureMeetingSlide(overrideMode: .cropRegion) }
                    } label: {
                        Label(L10n.t("ลากครอบสไลด์ทันที", "Crop Region Now"), systemImage: "crop")
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 22, height: 28)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L10n.t("เลือกโหมดเก็บสไลด์ (ทั้งจอ / หน้าต่าง / ลากครอบ)", "Choose slide capture mode"))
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
                    coordinator.isConfirmingCancelMeeting.toggle()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(
                        coordinator.isConfirmingCancelMeeting
                            ? Color(nsColor: NSColor(hex: 0xFDA4AF))
                            : Color(nsColor: NSColor(hex: 0xCBD5E1))
                    )
                    .frame(width: 28, height: 28)
                    .background(
                        coordinator.isConfirmingCancelMeeting
                            ? Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.26))
                            : Color.white.opacity(0.10)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                coordinator.isConfirmingCancelMeeting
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
                let title = coordinator.draftMeetingTitle
                let template = coordinator.draftMeetingTemplate
                coordinator.draftMeetingTitle = ""
                Task {
                    await coordinator.finishMeetingRecording(title: title, template: template)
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
        .frame(width: 596, height: 50)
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

    private var cancelConfirmationCard: some View {
        let slidesCount = systemCapture.capturedSlides.count
        let elapsed = formatDuration(coordinator.activeMeetingElapsedTime)
        let detailText = slidesCount > 0
            ? L10n.t(
                "เสียงที่อัดไป \(elapsed) และสไลด์ \(slidesCount) ภาพจะถูกลบทิ้งโดยไม่สรุปผล",
                "The \(elapsed) recording and \(slidesCount) slides will be discarded without saving."
            )
            : L10n.t(
                "เสียงที่อัดไป \(elapsed) จะถูกลบทิ้งโดยไม่บันทึกหรือสรุปผล",
                "The \(elapsed) recording will be discarded without saving."
            )

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.22)))
                    .frame(width: 34, height: 34)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 15))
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
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        coordinator.isConfirmingCancelMeeting = false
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
                        await coordinator.cancelMeetingRecording()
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
