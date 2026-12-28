import SwiftUI
import AppKit
import CoreGraphics

// MARK: - Floating Picker Panel Controller (anchored to FloatingMeetingBar)

@MainActor
final class SlidePickerPanelController: ObservableObject {
    static let shared = SlidePickerPanelController()

    @Published private(set) var isVisible: Bool = false

    private var panel: NSPanel?
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var localKeyMonitor: Any?
    private weak var anchorPanel: NSWindow?

    private let panelWidth: CGFloat = 348
    private let panelHeight: CGFloat = 468

    private init() {}

    func toggle(relativeTo anchor: NSWindow?) {
        if isVisible {
            hide()
        } else {
            show(relativeTo: anchor)
        }
    }

    func show(relativeTo anchor: NSWindow?) {
        anchorPanel = anchor

        if panel == nil {
            let root = SlideCapturePopoverContent(
                isDarkFloatingStyle: true,
                onDismiss: { [weak self] in self?.hide() }
            )
            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)

            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            p.contentView = hosting
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .popUpMenu
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.ignoresMouseEvents = false
            p.isMovableByWindowBackground = false
            self.panel = p
        }

        guard let panel else { return }

        position(panel: panel, relativeTo: anchor)
        panel.alphaValue = 1.0
        panel.orderFrontRegardless()
        isVisible = true
        installDismissMonitors()

        Task {
            await SystemMeetingCaptureService.shared.refreshAvailableWindows()
        }
    }

    func hide() {
        removeDismissMonitors()
        panel?.orderOut(nil)
        isVisible = false
    }

    private func position(panel: NSPanel, relativeTo anchor: NSWindow?) {
        let screen = anchor?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x: CGFloat
        var y: CGFloat

        if let anchorFrame = anchor?.frame {
            // Align roughly under the Auto Slide button (right-center of the floating bar)
            x = anchorFrame.midX - (panelWidth * 0.35)
            // Place below the compact top bar (56pt from top of anchor)
            let compactBarBottomY = anchorFrame.maxY - 56
            y = compactBarBottomY - panelHeight - 6
            if y < visible.minY + 12 {
                // Flip above the bar if near the bottom of screen
                y = anchorFrame.maxY + 8
            }
        } else {
            x = visible.midX - (panelWidth / 2)
            y = visible.maxY - panelHeight - 80
        }

        x = max(visible.minX + 12, min(x, visible.maxX - panelWidth - 12))
        y = max(visible.minY + 12, min(y, visible.maxY - panelHeight - 12))

        panel.setFrame(NSRect(x: x, y: y, width: panelWidth, height: panelHeight), display: true)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isVisible else { return }
                let mouseLoc = NSEvent.mouseLocation
                if let pFrame = self.panel?.frame, pFrame.contains(mouseLoc) {
                    return
                }
                self.hide()
            }
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.isVisible else { return event }
            let mouseLoc = NSEvent.mouseLocation
            if let pFrame = self.panel?.frame, pFrame.contains(mouseLoc) {
                return event
            }
            // If clicking on the anchor floating bar itself, let the toggle button handle it
            if let aFrame = self.anchorPanel?.frame, aFrame.contains(mouseLoc) {
                return event
            }
            self.hide()
            return event
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.keyCode == 53 { // Escape
                self.hide()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localClickMonitor {
            NSEvent.removeMonitor(m)
            localClickMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
    }
}

// MARK: - Shared Slide & Window Picker View (Stable — does NOT observe recorder/liveASR)

struct SlideCapturePopoverContent: View {
    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var autoSlide = AutoSlideCaptureService.shared

    let isDarkFloatingStyle: Bool
    let onDismiss: () -> Void

    @State private var isRefreshingWindows = false
    @State private var hoveredWindowID: UInt32? = nil
    @State private var windowThumbnails: [UInt32: NSImage] = [:]
    @State private var showAdvancedAutoSlide = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. Target Window & Quick Pick (primary action first)
            targetWindowSection

            Divider()
                .opacity(isDarkFloatingStyle ? 0.16 : 0.4)

            // 2. Capture Mode + Selective Framing + Multi-Monitor Display Section
            captureModeSection

            Divider()
                .opacity(isDarkFloatingStyle ? 0.16 : 0.4)

            // 3. Auto Slide Section (clean toggle + collapsible Advanced sensitivity/interval)
            autoSlideSection
        }
        .padding(12)
        .frame(width: 348)
        .background {
            if isDarkFloatingStyle {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: NSColor(hex: 0x0F172A, alpha: 0.96)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.42), radius: 18, x: 0, y: 10)
            }
        }
        .preferredColorScheme(isDarkFloatingStyle ? .dark : nil)
        .task {
            await refreshWindowsNow()
        }
    }

    private var primaryText: Color {
        isDarkFloatingStyle ? .white : .primary
    }

    private var secondaryText: Color {
        isDarkFloatingStyle ? Color(nsColor: NSColor(hex: 0x94A3B8)) : .secondary
    }

    private var subtleFill: Color {
        isDarkFloatingStyle ? Color.white.opacity(0.06) : Color.primary.opacity(0.05)
    }

    // MARK: - Auto Slide Controls

    private var autoSlideSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xA78BFA)))
                Text(L10n.t("เก็บสไลด์อัตโนมัติ", "Auto-Capture Slides"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(primaryText)

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        showAdvancedAutoSlide.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("\(settingsStore.settings.autoSlideSensitivity.shortName) · \(String(format: "%.1f", settingsStore.settings.autoSlideIntervalSeconds))s")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        Image(systemName: showAdvancedAutoSlide ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(subtleFill))
                }
                .buttonStyle(.plain)
                .help(L10n.t("ปรับความไวและรอบตรวจจับ", "Adjust sensitivity & interval"))

                Button {
                    WipaCoordinator.shared.toggleAutoSlideCaptureDuringMeeting()
                } label: {
                    Text(settingsStore.settings.autoCaptureSlidesEnabled ? L10n.t("เปิด", "ON") : L10n.t("ปิด", "OFF"))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(settingsStore.settings.autoCaptureSlidesEnabled ? .white : secondaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(
                                    settingsStore.settings.autoCaptureSlidesEnabled
                                        ? Color(nsColor: NSColor(hex: 0x10B981))
                                        : subtleFill
                                )
                        )
                }
                .buttonStyle(.plain)
            }

            if showAdvancedAutoSlide {
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        ForEach(AutoSlideSensitivity.allCases) { sens in
                            let selected = settingsStore.settings.autoSlideSensitivity == sens
                            Button {
                                settingsStore.settings.autoSlideSensitivity = sens
                            } label: {
                                Text(sens.shortName)
                                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? .white : secondaryText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(selected ? Color(nsColor: NSColor(hex: 0x7C3AED)) : subtleFill)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 3) {
                        ForEach([1.5, 2.0, 3.0], id: \.self) { sec in
                            let selected = abs(settingsStore.settings.autoSlideIntervalSeconds - sec) < 0.05
                            Button {
                                settingsStore.settings.autoSlideIntervalSeconds = sec
                            } label: {
                                Text("\(String(format: "%.1f", sec))s")
                                    .font(.system(size: 10, weight: selected ? .semibold : .medium, design: .monospaced))
                                    .foregroundStyle(selected ? .white : secondaryText)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(selected ? Color(nsColor: NSColor(hex: 0x4F46E5)) : subtleFill)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Capture Mode Controls

    private var captureModeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L10n.t("โหมดเก็บสไลด์ (\(settingsStore.settings.slideCaptureHotkey.symbolLabel))", "Capture Mode (\(settingsStore.settings.slideCaptureHotkey.symbolLabel))"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryText)
                Spacer()
                Button {
                    onDismiss()
                    Task { await WipaCoordinator.shared.captureMeetingSlide(overrideMode: .cropRegion) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "crop")
                            .font(.system(size: 10, weight: .semibold))
                        Text(L10n.t("ลากครอบทันที", "Crop Now"))
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xC4B5FD)))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                modeChip(
                    mode: .fullScreen,
                    title: L10n.t("ทั้งหน้าจอ", "Full Screen"),
                    icon: "macwindow.on.rectangle"
                )
                modeChip(
                    mode: .selectedWindow,
                    title: L10n.t("เลือกหน้าต่าง", "Window"),
                    icon: "macwindow"
                )
                modeChip(
                    mode: .cropRegion,
                    title: L10n.t("ลากครอบ", "Crop"),
                    icon: "crop"
                )
            }

            // Multi-monitor display picker when Full Screen mode is active with >1 display
            if settingsStore.settings.slideCaptureMode == .fullScreen && systemCapture.availableDisplays.count > 1 {
                HStack(spacing: 5) {
                    ForEach(systemCapture.availableDisplays) { disp in
                        let isSel = systemCapture.selectedDisplayID == disp.id
                        Button {
                            systemCapture.selectDisplay(disp.id)
                        } label: {
                            Text(disp.name)
                                .font(.system(size: 10, weight: isSel ? .semibold : .medium))
                                .lineLimit(1)
                                .foregroundStyle(isSel ? .white : secondaryText)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isSel ? Color(nsColor: NSColor(hex: 0x4F46E5)) : subtleFill)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Selective Framing row: Whole / No Browser Bar / Lock Slide Area
            if settingsStore.settings.slideCaptureMode != .cropRegion {
                HStack(spacing: 5) {
                    Text(L10n.t("กรอบภาพ:", "Framing:"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(secondaryText)

                    ForEach(SlideWindowFraming.allCases) { framing in
                        let isSelected = systemCapture.slideWindowFraming == framing
                        Button {
                            if framing == .lockedRegion {
                                startLockSlideAreaPicker()
                            } else {
                                systemCapture.setSlideWindowFraming(framing)
                            }
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: framing.icon)
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text(framing.shortName)
                                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isSelected ? .white : primaryText.opacity(0.8))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? Color(nsColor: NSColor(hex: 0x0EA5E9, alpha: 0.85)) : subtleFill)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func startLockSlideAreaPicker() {
        let mode = settingsStore.settings.slideCaptureMode
        onDismiss()
        Task {
            guard let targetRect = await systemCapture.activeTargetQuartzFrame(mode: mode) else { return }
            WindowRegionSelectorController.shared.beginSelectingRegion(anchorQuartzRect: targetRect) { normalized in
                guard let normalized else { return }
                systemCapture.setSlideWindowFraming(.lockedRegion, lockedRect: normalized)
            }
        }
    }

    private func modeChip(mode: SlideCaptureMode, title: String, icon: String) -> some View {
        let selected = settingsStore.settings.slideCaptureMode == mode
        return Button {
            settingsStore.settings.slideCaptureMode = mode
            if mode == .selectedWindow {
                Task { await refreshWindowsNow() }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? .white : primaryText.opacity(0.82))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        selected
                            ? Color(nsColor: NSColor(hex: 0x7C3AED))
                            : subtleFill
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Color.white.opacity(0.25) : Color.clear, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Target Window Section

    private var targetWindowSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("หน้าต่างเป้าหมาย", "Target Window"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondaryText)

                if !systemCapture.availableWindows.isEmpty {
                    Text("(\(systemCapture.availableWindows.count))")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(secondaryText.opacity(0.75))
                }

                Spacer()

                Button {
                    Task { await refreshWindowsNow() }
                } label: {
                    HStack(spacing: 4) {
                        if isRefreshingWindows {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        Text(L10n.t("รีเฟรช", "Refresh"))
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6).fill(subtleFill))
                }
                .buttonStyle(.plain)
                .disabled(isRefreshingWindows)
            }

            // Click-on-screen window picker button
            Button {
                onDismiss()
                WindowClickPickerController.shared.beginPicking { picked in
                    guard let picked else { return }
                    systemCapture.selectWindow(
                        id: picked.id,
                        appName: picked.appName,
                        title: picked.title,
                        processID: picked.processID,
                        bundleIdentifier: picked.bundleIdentifier,
                        width: picked.width,
                        height: picked.height
                    )
                    settingsStore.settings.slideCaptureMode = .selectedWindow
                    Task {
                        await systemCapture.refreshAvailableWindows()
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "scope")
                        .font(.system(size: 12, weight: .semibold))
                    Text(L10n.t("จิ้มเลือกหน้าต่างบนจอ (ง่ายสุด)", "Click Any Window on Screen"))
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 10.5, weight: .medium))
                        .opacity(0.8)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7.5)
                .background(
                    LinearGradient(
                        colors: [
                            Color(nsColor: NSColor(hex: 0x7C3AED, alpha: 0.92)),
                            Color(nsColor: NSColor(hex: 0x4F46E5, alpha: 0.92))
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)

            // Scrollable window list
            if systemCapture.availableWindows.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "macwindow.badge.plus")
                        .font(.system(size: 18))
                        .foregroundStyle(secondaryText.opacity(0.7))
                    Text(L10n.t("ไม่พบหน้าต่างอื่นที่เปิดอยู่ ลองกดรีเฟรช", "No other on-screen windows found"))
                        .font(.system(size: 11))
                        .foregroundStyle(secondaryText)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 110)
                .background(RoundedRectangle(cornerRadius: 8).fill(subtleFill))
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(systemCapture.availableWindows) { win in
                            windowRow(win)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 226)
            }
        }
    }

    private func windowRow(_ win: CapturableWindowOption) -> some View {
        let isSelected = systemCapture.selectedWindowID == win.id && settingsStore.settings.slideCaptureMode == .selectedWindow
        let isHovered = hoveredWindowID == win.id

        return Button {
            systemCapture.selectWindow(win)
            settingsStore.settings.slideCaptureMode = .selectedWindow
            onDismiss()
        } label: {
            HStack(spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    if let thumb = windowThumbnails[win.id] {
                        Image(nsImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 54, height: 32)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(subtleFill)
                            .frame(width: 54, height: 32)
                            .overlay(
                                appIconView(pid: win.processID)
                                    .frame(width: 18, height: 18)
                            )
                    }

                    if windowThumbnails[win.id] != nil {
                        appIconView(pid: win.processID)
                            .frame(width: 14, height: 14)
                            .padding(1.5)
                            .background(Circle().fill(Color.black.opacity(0.65)))
                            .offset(x: 2, y: 2)
                    }
                }
                .frame(width: 54, height: 32)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(win.appName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(primaryText)
                            .lineLimit(1)
                        if !win.sizeLabel.isEmpty {
                            Text(win.sizeLabel)
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(secondaryText.opacity(0.72))
                        }
                    }
                    if !win.shortTitle.isEmpty {
                        Text(win.shortTitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: 4)

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x34D399)))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? Color(nsColor: NSColor(hex: 0x7C3AED, alpha: 0.28))
                            : (isHovered ? subtleFill.opacity(1.8) : Color.clear)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color(nsColor: NSColor(hex: 0xA78BFA, alpha: 0.65)) : Color.clear,
                        lineWidth: 0.9
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredWindowID = hovering ? win.id : (hoveredWindowID == win.id ? nil : hoveredWindowID)
        }
    }

    @ViewBuilder
    private func appIconView(pid: pid_t) -> some View {
        if pid > 0, let icon = NSRunningApplication(processIdentifier: pid)?.icon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        } else {
            Image(systemName: "macwindow")
                .font(.system(size: 14))
                .foregroundStyle(secondaryText)
        }
    }

    private func refreshWindowsNow() async {
        isRefreshingWindows = true
        await systemCapture.refreshAvailableWindows()
        let ids = systemCapture.availableWindows.map(\.id)
        let thumbs = await systemCapture.captureWindowThumbnails(for: ids, maxCount: 10)
        windowThumbnails = thumbs
        isRefreshingWindows = false
    }
}

// MARK: - Interactive Click-on-Screen Window Picker

@MainActor
final class WindowClickPickerController {
    static let shared = WindowClickPickerController()

    fileprivate struct CandidateWindow {
        let id: UInt32
        let appName: String
        let title: String
        let processID: pid_t
        let bundleIdentifier: String
        let cgBounds: CGRect
        let cocoaBounds: CGRect
    }

    private var overlayWindows: [NSPanel] = []
    private var overlayViews: [WindowPickerOverlayView] = []
    private var candidates: [CandidateWindow] = []
    private var currentCandidate: CandidateWindow?
    private var completion: ((CapturableWindowOption?) -> Void)?
    private var mouseMoveMonitor: Any?
    private var keyDownMonitor: Any?
    private var primaryScreenHeight: CGFloat = 0

    private init() {}

    func beginPicking(completion: @escaping (CapturableWindowOption?) -> Void) {
        cancel(notify: false)
        self.completion = completion

        // Primary display height for Quartz (top-left) <-> Cocoa (bottom-left) conversion
        primaryScreenHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.screens.first?.frame.height
            ?? 900

        candidates = snapshotOnScreenWindows()

        // Create a transparent overlay panel per screen
        for screen in NSScreen.screens {
            let overlayView = WindowPickerOverlayView(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                screenFrame: screen.frame,
                onMouseMoved: { [weak self] in self?.updateHoveredWindow() },
                onClicked: { [weak self] in self?.confirmSelection() },
                onCancel: { [weak self] in self?.cancel(notify: true) }
            )

            let panel = KeyableOverlayPanel(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.onEscape = { [weak self] in self?.cancel(notify: true) }
            panel.contentView = overlayView
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.ignoresMouseEvents = false
            panel.acceptsMouseMovedEvents = true
            panel.orderFrontRegardless()

            overlayWindows.append(panel)
            overlayViews.append(overlayView)
        }

        if let firstPanel = overlayWindows.first {
            NSApp.activate(ignoringOtherApps: true)
            firstPanel.makeKeyAndOrderFront(nil)
        }

        NSCursor.crosshair.push()

        mouseMoveMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.updateHoveredWindow()
            return event
        }

        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.cancel(notify: true)
                return nil
            }
            return event
        }

        updateHoveredWindow()
    }

    private func snapshotOnScreenWindows() -> [CandidateWindow] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ignoredApps: Set<String> = [
            "Window Server", "WindowManager", "Dock", "Control Center", "Notification Center",
            "SystemUIServer", "Wallpaper", "Spotlight", "UniversalControl"
        ]

        guard let infoList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var result: [CandidateWindow] = []
        for dict in infoList {
            guard let windowID = dict[kCGWindowNumber as String] as? UInt32,
                  let ownerPID = dict[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID != ownPID,
                  let ownerName = dict[kCGWindowOwnerName as String] as? String else {
                continue
            }
            let appName = ownerName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !appName.isEmpty, !ignoredApps.contains(appName) else { continue }

            let layer = (dict[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0 else { continue }

            let alpha = (dict[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha >= 0.5 else { continue }

            guard let boundsDict = dict[kCGWindowBounds as String] as? NSDictionary,
                  let cgBounds = CGRect(dictionaryRepresentation: boundsDict),
                  cgBounds.width >= 160, cgBounds.height >= 100 else {
                continue
            }

            let title = ((dict[kCGWindowName as String] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let bundleID = NSRunningApplication(processIdentifier: ownerPID)?.bundleIdentifier ?? ""

            // Convert CG bounds (top-left primary origin) to Cocoa bounds (bottom-left primary origin)
            let cocoaBounds = CGRect(
                x: cgBounds.origin.x,
                y: primaryScreenHeight - (cgBounds.origin.y + cgBounds.height),
                width: cgBounds.width,
                height: cgBounds.height
            )

            result.append(CandidateWindow(
                id: windowID,
                appName: appName,
                title: title,
                processID: ownerPID,
                bundleIdentifier: bundleID,
                cgBounds: cgBounds,
                cocoaBounds: cocoaBounds
            ))
        }
        return result
    }

    private func updateHoveredWindow() {
        let cocoaMouse = NSEvent.mouseLocation
        let cgMouse = CGPoint(x: cocoaMouse.x, y: primaryScreenHeight - cocoaMouse.y)

        let hit = candidates.first { $0.cgBounds.contains(cgMouse) }
        currentCandidate = hit

        for view in overlayViews {
            view.highlightedCandidate = hit
            view.needsDisplay = true
        }
    }

    private func confirmSelection() {
        let picked = currentCandidate
        let handler = completion
        cleanup()

        if let picked {
            let option = CapturableWindowOption(
                id: picked.id,
                appName: picked.appName,
                title: picked.title,
                processID: picked.processID,
                bundleIdentifier: picked.bundleIdentifier,
                width: Int(picked.cgBounds.width.rounded()),
                height: Int(picked.cgBounds.height.rounded())
            )
            handler?(option)
        } else {
            handler?(nil)
        }
    }

    private func cancel(notify: Bool) {
        let handler = completion
        cleanup()
        if notify {
            handler?(nil)
        }
    }

    private func cleanup() {
        completion = nil
        currentCandidate = nil
        candidates = []

        if let m = mouseMoveMonitor {
            NSEvent.removeMonitor(m)
            mouseMoveMonitor = nil
        }
        if let m = keyDownMonitor {
            NSEvent.removeMonitor(m)
            keyDownMonitor = nil
        }
        if !overlayWindows.isEmpty {
            NSCursor.pop()
        }
        for panel in overlayWindows {
            panel.orderOut(nil)
        }
        overlayWindows.removeAll()
        overlayViews.removeAll()
    }
}

private final class WindowPickerOverlayView: NSView {
    let screenFrame: CGRect
    let onMouseMoved: () -> Void
    let onClicked: () -> Void
    let onCancel: () -> Void

    var highlightedCandidate: WindowClickPickerController.CandidateWindow?
    private var trackingArea: NSTrackingArea?

    init(
        frame: NSRect,
        screenFrame: CGRect,
        onMouseMoved: @escaping () -> Void,
        onClicked: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.screenFrame = screenFrame
        self.onMouseMoved = onMouseMoved
        self.onClicked = onClicked
        self.onCancel = onCancel
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved()
    }

    override func mouseDown(with event: NSEvent) {
        onClicked()
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // Subtle dim scrim across the screen so the highlighted window pops clearly
        NSColor.black.withAlphaComponent(0.16).setFill()
        bounds.fill()

        guard let candidate = highlightedCandidate else {
            drawHintBanner(text: L10n.t("เลื่อนเมาส์ไปที่หน้าต่างที่ต้องการแล้วคลิก • กด Esc ยกเลิก", "Hover any window and click to select • Esc to cancel"))
            return
        }

        let localRect = CGRect(
            x: candidate.cocoaBounds.origin.x - screenFrame.origin.x,
            y: candidate.cocoaBounds.origin.y - screenFrame.origin.y,
            width: candidate.cocoaBounds.width,
            height: candidate.cocoaBounds.height
        )

        guard localRect.intersects(bounds) else { return }

        let clippedRect = localRect.intersection(bounds).insetBy(dx: 2, dy: 2)
        let highlightPath = NSBezierPath(roundedRect: clippedRect, xRadius: 10, yRadius: 10)

        // Highlight tint + crisp glowing purple border
        NSColor(hex: 0x7C3AED, alpha: 0.14).setFill()
        highlightPath.fill()

        NSColor(hex: 0xA78BFA, alpha: 0.95).setStroke()
        highlightPath.lineWidth = 3.5
        highlightPath.stroke()

        // Label badge inside top-center of highlighted window
        let displayTitle: String = {
            if candidate.title.isEmpty || candidate.title == candidate.appName {
                return candidate.appName
            }
            let short = candidate.title.count > 42 ? String(candidate.title.prefix(42)) + "…" : candidate.title
            return "\(candidate.appName) — \(short)"
        }()
        let subtitle = L10n.t("คลิกเพื่อเลือกหน้าต่างนี้ • กด Esc ยกเลิก", "Click to select this window • Esc to cancel")

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor(hex: 0xCBD5E1)
        ]

        let titleSize = (displayTitle as NSString).size(withAttributes: titleAttrs)
        let subSize = (subtitle as NSString).size(withAttributes: subAttrs)
        let pillWidth = min(max(titleSize.width, subSize.width) + 32, clippedRect.width - 16)
        let pillHeight: CGFloat = 50
        let pillX = clippedRect.midX - (pillWidth / 2)
        let pillY = min(clippedRect.maxY - pillHeight - 16, bounds.maxY - pillHeight - 24)
        let pillRect = CGRect(x: max(12, pillX), y: max(12, pillY), width: max(160, pillWidth), height: pillHeight)

        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 12, yRadius: 12)
        NSColor(hex: 0x0F172A, alpha: 0.94).setFill()
        pillPath.fill()
        NSColor(hex: 0xA78BFA, alpha: 0.8).setStroke()
        pillPath.lineWidth = 1.2
        pillPath.stroke()

        let titleRect = CGRect(x: pillRect.minX + 14, y: pillRect.minY + 24, width: pillRect.width - 28, height: 18)
        (displayTitle as NSString).draw(in: titleRect, withAttributes: titleAttrs)

        let subRect = CGRect(x: pillRect.minX + 14, y: pillRect.minY + 7, width: pillRect.width - 28, height: 15)
        (subtitle as NSString).draw(in: subRect, withAttributes: subAttrs)
    }

    private func drawHintBanner(text: String) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let pillRect = CGRect(
            x: bounds.midX - (size.width + 32) / 2,
            y: bounds.maxY - 72,
            width: size.width + 32,
            height: 36
        )
        let path = NSBezierPath(roundedRect: pillRect, xRadius: 18, yRadius: 18)
        NSColor(hex: 0x0F172A, alpha: 0.92).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.2).setStroke()
        path.lineWidth = 1
        path.stroke()

        let textRect = CGRect(x: pillRect.minX + 16, y: pillRect.minY + 9, width: size.width, height: 18)
        (text as NSString).draw(in: textRect, withAttributes: attrs)
    }
}

private final class KeyableOverlayPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

// MARK: - Interactive "Lock Slide Area" Drag-on-Target Region Selector

@MainActor
final class WindowRegionSelectorController {
    static let shared = WindowRegionSelectorController()

    private var overlayWindows: [NSPanel] = []
    private var keyDownMonitor: Any?
    private var completion: ((NormalizedCropRect?) -> Void)?
    private var anchorQuartzRect: CGRect = .zero
    private var primaryScreenHeight: CGFloat = 900

    private init() {}

    func beginSelectingRegion(anchorQuartzRect: CGRect, completion: @escaping (NormalizedCropRect?) -> Void) {
        cancel(notify: false)
        self.anchorQuartzRect = anchorQuartzRect
        self.completion = completion
        self.primaryScreenHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.screens.first?.frame.height
            ?? 900

        let anchorCocoaRect = CGRect(
            x: anchorQuartzRect.origin.x,
            y: primaryScreenHeight - (anchorQuartzRect.origin.y + anchorQuartzRect.height),
            width: anchorQuartzRect.width,
            height: anchorQuartzRect.height
        )

        for screen in NSScreen.screens {
            let view = RegionSelectorOverlayView(
                frame: NSRect(origin: .zero, size: screen.frame.size),
                screenFrame: screen.frame,
                anchorCocoaRect: anchorCocoaRect,
                onComplete: { [weak self] selectedCocoaRect in
                    self?.finishSelection(cocoaRect: selectedCocoaRect)
                },
                onCancel: { [weak self] in
                    self?.cancel(notify: true)
                }
            )
            let panel = KeyableOverlayPanel(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            panel.onEscape = { [weak self] in self?.cancel(notify: true) }
            panel.contentView = view
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.ignoresMouseEvents = false
            panel.orderFrontRegardless()
            overlayWindows.append(panel)
        }

        if let first = overlayWindows.first {
            first.makeKey()
        }
        NSCursor.crosshair.push()

        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.cancel(notify: true)
                return nil
            }
            return event
        }
    }

    private func finishSelection(cocoaRect: CGRect) {
        let handler = completion
        let anchor = anchorQuartzRect
        let pHeight = primaryScreenHeight
        cleanup()

        let quartzSelection = CGRect(
            x: cocoaRect.origin.x,
            y: pHeight - (cocoaRect.origin.y + cocoaRect.height),
            width: cocoaRect.width,
            height: cocoaRect.height
        )
        let normalized = NormalizedCropRect.fromScreenRect(quartzSelection, inside: anchor)
        handler?(normalized)
    }

    private func cancel(notify: Bool) {
        let handler = completion
        cleanup()
        if notify {
            handler?(nil)
        }
    }

    private func cleanup() {
        completion = nil
        if let m = keyDownMonitor {
            NSEvent.removeMonitor(m)
            keyDownMonitor = nil
        }
        if !overlayWindows.isEmpty {
            NSCursor.pop()
        }
        for p in overlayWindows {
            p.orderOut(nil)
        }
        overlayWindows.removeAll()
    }
}

private final class RegionSelectorOverlayView: NSView {
    let screenFrame: CGRect
    let anchorCocoaRect: CGRect
    let onComplete: (CGRect) -> Void
    let onCancel: () -> Void

    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?

    init(
        frame: NSRect,
        screenFrame: CGRect,
        anchorCocoaRect: CGRect,
        onComplete: @escaping (CGRect) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.screenFrame = screenFrame
        self.anchorCocoaRect = anchorCocoaRect
        self.onComplete = onComplete
        self.onCancel = onCancel
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        dragStart = pt
        dragCurrent = pt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart else {
            onCancel()
            return
        }
        let end = convert(event.locationInWindow, from: nil)
        let localRect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        dragStart = nil
        dragCurrent = nil
        guard localRect.width >= 20, localRect.height >= 20 else {
            onCancel()
            return
        }
        let globalCocoaRect = CGRect(
            x: screenFrame.origin.x + localRect.origin.x,
            y: screenFrame.origin.y + localRect.origin.y,
            width: localRect.width,
            height: localRect.height
        )
        onComplete(globalCocoaRect)
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        NSColor.black.withAlphaComponent(0.24).setFill()
        bounds.fill()

        // Outline the target window/display boundary so the user sees the allowed anchor area
        let localAnchor = CGRect(
            x: anchorCocoaRect.origin.x - screenFrame.origin.x,
            y: anchorCocoaRect.origin.y - screenFrame.origin.y,
            width: anchorCocoaRect.width,
            height: anchorCocoaRect.height
        )
        if localAnchor.intersects(bounds) {
            let anchorPath = NSBezierPath(roundedRect: localAnchor.intersection(bounds).insetBy(dx: 1.5, dy: 1.5), xRadius: 8, yRadius: 8)
            anchorPath.setLineDash([6, 4], count: 2, phase: 0)
            NSColor(hex: 0xA78BFA, alpha: 0.75).setStroke()
            anchorPath.lineWidth = 2.0
            anchorPath.stroke()
        }

        if let start = dragStart, let cur = dragCurrent {
            let selRect = CGRect(
                x: min(start.x, cur.x),
                y: min(start.y, cur.y),
                width: abs(cur.x - start.x),
                height: abs(cur.y - start.y)
            )
            let selPath = NSBezierPath(roundedRect: selRect, xRadius: 6, yRadius: 6)
            NSColor(hex: 0x0EA5E9, alpha: 0.18).setFill()
            selPath.fill()
            NSColor(hex: 0x38BDF8, alpha: 0.98).setStroke()
            selPath.lineWidth = 2.5
            selPath.stroke()
        }

        // Top instruction pill
        let text = L10n.t("ลากครอบเฉพาะพื้นที่สไลด์ (ไม่เอาแถบเมนู/ผู้เข้าร่วม) • กด Esc ยกเลิก", "Drag around the slide area (excludes toolbars & audience panel) • Esc to cancel")
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let pillRect = CGRect(
            x: bounds.midX - (size.width + 32) / 2,
            y: bounds.maxY - 72,
            width: size.width + 32,
            height: 36
        )
        let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 18, yRadius: 18)
        NSColor(hex: 0x0F172A, alpha: 0.94).setFill()
        pillPath.fill()
        NSColor(hex: 0x38BDF8, alpha: 0.75).setStroke()
        pillPath.lineWidth = 1.2
        pillPath.stroke()
        (text as NSString).draw(in: CGRect(x: pillRect.minX + 16, y: pillRect.minY + 9, width: size.width, height: 18), withAttributes: attrs)
    }
}
