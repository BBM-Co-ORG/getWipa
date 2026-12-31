import SwiftUI
import AppKit

struct MenuBarContentView: View {
    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var slideOCR = SlideOCRService.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var toolbox = WipaToolboxService.shared
    @ObservedObject var liveTranslate = LiveTranslationService.shared
    @ObservedObject var usageTracker = AIUsageTracker.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    enum ToolboxTab: String, CaseIterable {
        case dashboard
        case library
    }

    @State private var activeTab: ToolboxTab = .dashboard
    @State private var selectedCategory: WipaToolboxCategory = .all
    @State private var searchQuery: String = ""
    @Namespace private var tabUnderlineNS

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filteredLibraryTools: [WipaToolboxToolID] {
        WipaToolboxToolID.allCases.filter { tool in
            let matchesCat = isSearching || selectedCategory == .all || tool.category == selectedCategory
            return matchesCat && tool.matches(query: searchQuery)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.65)

            liveActivitySection

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    if isSearching {
                        searchResultsView
                    } else if activeTab == .dashboard {
                        dashboardView
                    } else {
                        libraryView
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(height: 420)

            Divider().opacity(0.65)
            footerBar
        }
        .frame(width: 416)
        .background(
            ZStack {
                VisualEffectBlur(material: .popover, blendingMode: .behindWindow)
                WipaTheme.windowCanvasTint(for: settingsStore.settings.glassFinish)
            }
        )
        .onAppear {
            WipaWindowModeController.shared.openMainWindowHandler = { openWindow(id: "main") }
            WipaReadinessService.shared.refreshAllChecks()
            Task { await toolbox.refreshMicrophoneMuteState() }
        }
    }

    // MARK: - Top Header Bar (Dashboard | Library | Search | Gear)

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 14) {
                tabButton(title: L10n.t("แดชบอร์ด", "Dashboard"), tab: .dashboard)
                tabButton(title: L10n.t("คลังเครื่องมือ", "Library"), tab: .library)
            }
            .padding(.leading, 2)

            // Compact recessed Search field
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WipaTheme.textSecondary)
                TextField(
                    "",
                    text: $searchQuery,
                    prompt: Text(L10n.t("ค้นหาเครื่องมือ...", "Search tools...")).foregroundStyle(WipaTheme.textSecondary.opacity(0.75))
                )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(WipaTheme.textPrimary)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(WipaTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(WipaTheme.subtle)
            .overlay(
                Capsule()
                    .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8)
            )
            .clipShape(Capsule())
            .frame(maxWidth: .infinity)

            gearMenu
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private func tabButton(title: String, tab: ToolboxTab) -> some View {
        let isSelected = !isSearching && activeTab == tab
        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                searchQuery = ""
                activeTab = tab
            }
        } label: {
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? WipaTheme.textPrimary : WipaTheme.textSecondary)
                ZStack {
                    Color.clear.frame(height: 2.2)
                    if isSelected {
                        Capsule()
                            .fill(WipaTheme.prismGradient)
                            .frame(height: 2.2)
                            .matchedGeometryEffect(id: "toolboxTabUnderline", in: tabUnderlineNS)
                    }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var gearMenu: some View {
        Menu {
            Button {
                openMainWindow()
            } label: {
                Label(L10n.t("เปิดหน้าต่างหลัก Wipa", "Open Full Workspace"), systemImage: "macwindow")
            }

            Button {
                WipaStore.shared.selectedSection = .settings
                openMainWindow()
            } label: {
                Label(L10n.t("ตั้งค่า…", "Settings…"), systemImage: "gearshape")
            }

            Button {
                HotkeyAndPasteService.shared.refreshAccessibilityStatus()
                AudioRecorderService.shared.refreshMicrophoneStatus()
                SpeechService.shared.refreshStatus()
                SystemMeetingCaptureService.shared.refreshPermissionStatus()
                WipaStore.shared.openSettings(tab: .permissionsHotkeys)
                openMainWindow()
            } label: {
                Label(L10n.t("ตรวจสอบสิทธิ์ระบบ macOS…", "Check macOS Permissions…"), systemImage: "lock.shield")
            }

            Divider()

            Button {
                WipaStore.shared.showQuickGuideSheet = true
                openMainWindow()
            } label: {
                Label(L10n.t("คู่มือและคีย์ลัด (⌘?)", "Quick Guide & Shortcuts (⌘?)"), systemImage: "questionmark.circle")
            }

            Menu {
                ForEach(AppLanguage.allCases) { lang in
                    Button {
                        settingsStore.settings.appLanguage = lang
                    } label: {
                        if settingsStore.settings.appLanguage == lang {
                            Label(lang.displayName, systemImage: "checkmark")
                        } else {
                            Text(lang.displayName)
                        }
                    }
                }
            } label: {
                Label(L10n.t("ภาษา", "Language"), systemImage: "globe")
            }

            Menu {
                ForEach(AppAppearance.allCases) { mode in
                    Button {
                        settingsStore.settings.appearance = mode
                    } label: {
                        if settingsStore.settings.appearance == mode {
                            Label(mode.displayName, systemImage: "checkmark")
                        } else {
                            Text(mode.displayName)
                        }
                    }
                }
            } label: {
                Label(L10n.t("ธีมสี", "Appearance"), systemImage: settingsStore.settings.appearance.icon)
            }

            Menu {
                ForEach(GlassFinish.allCases) { finish in
                    Button {
                        settingsStore.settings.glassFinish = finish
                    } label: {
                        if settingsStore.settings.glassFinish == finish {
                            Label(finish.displayName, systemImage: "checkmark")
                        } else {
                            Text(finish.displayName)
                        }
                    }
                }
            } label: {
                Label(L10n.t("ผิวกระจก", "Glass Finish"), systemImage: "sparkles")
            }

            Divider()

            Button {
                NSApp.terminate(nil)
            } label: {
                Label(L10n.t("ออกจาก Wipa", "Quit Wipa"), systemImage: "power")
            }
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(WipaTheme.textSecondary)
                .frame(width: 26, height: 26)
                .background(WipaTheme.subtle)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.7)
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L10n.t("ตั้งค่าและตัวเลือกเพิ่มเติม", "Preferences & Options"))
    }

    // MARK: - Live Activity & Instant Feedback Strip (Zero Clutter When Idle)

    @ViewBuilder
    private var liveActivitySection: some View {
        let hasLiveBanner = coordinator.isMeetingRecordingActive
            || liveTranslate.isStandaloneActive
            || toolbox.isMicrophoneMuted
            || toolbox.isKeepAwakeActive
            || toolbox.lastFeedback != nil

        if hasLiveBanner {
            VStack(spacing: 8) {
                if coordinator.isMeetingRecordingActive {
                    activeMeetingStrip
                }

                if liveTranslate.isStandaloneActive {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(liveTranslate.isPaused ? Color.orange : Color(nsColor: NSColor(hex: 0x0EA5E9)))
                            .frame(width: 7, height: 7)
                        Text(L10n.t(
                            "ซับแปลวิดีโอสด: \(settingsStore.settings.liveTranslateSourceLanguage.shortCode) → \(settingsStore.settings.liveTranslateTargetLanguage.shortCode)",
                            "Live Video Subtitles: \(settingsStore.settings.liveTranslateSourceLanguage.shortCode) → \(settingsStore.settings.liveTranslateTargetLanguage.shortCode)"
                        ))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                        Spacer()
                        Button {
                            Task { await liveTranslate.stopStandalone() }
                        } label: {
                            Text(L10n.t("หยุด", "Stop"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(WipaTheme.statusRecording)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(WipaTheme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8))
                }

                if toolbox.isMicrophoneMuted || toolbox.isKeepAwakeActive {
                    HStack(spacing: 6) {
                        if toolbox.isMicrophoneMuted {
                            Button {
                                Task { await toolbox.toggleMicrophoneMute() }
                            } label: {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(WipaTheme.statusRecording)
                                        .frame(width: 6, height: 6)
                                    Image(systemName: "mic.slash.fill")
                                        .font(.system(size: 10))
                                    Text(L10n.t("ไมค์ปิดอยู่ • แตะเพื่อเปิด", "Mic Muted • Tap to Unmute"))
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                                .foregroundStyle(WipaTheme.statusRecording)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(WipaTheme.statusRecordingSoft)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        if toolbox.isKeepAwakeActive {
                            Button {
                                toolbox.toggleKeepAwake()
                            } label: {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(WipaTheme.agentIcon)
                                        .frame(width: 6, height: 6)
                                    Image(systemName: "cup.and.saucer.fill")
                                        .font(.system(size: 10))
                                    Text(L10n.t("กันจอหลับเปิดอยู่", "Keep Awake On"))
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                                .foregroundStyle(WipaTheme.agentInk)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(WipaTheme.agentSoft)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer()
                    }
                }

                if let feedback = toolbox.lastFeedback {
                    feedbackPreviewCard(feedback)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(WipaTheme.subtle.opacity(0.55))

            Divider().opacity(0.6)
        }
    }

    private var activeMeetingStrip: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(coordinator.isMeetingPaused ? Color.orange : WipaTheme.statusRecording)
                .frame(width: 8, height: 8)
            Text(formatDuration(coordinator.activeMeetingElapsedTime))
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(WipaTheme.textPrimary)

            if !systemCapture.capturedSlides.isEmpty {
                Text(L10n.t("\(systemCapture.capturedSlides.count) สไลด์", "\(systemCapture.capturedSlides.count) slides"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(WipaTheme.textSecondary)
            }

            Spacer()

            Button {
                dismissPopover()
                Task { await coordinator.captureMeetingSlide() }
            } label: {
                Label(L10n.t("สไลด์", "Slide"), systemImage: "photo.badge.plus")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                coordinator.addMeetingHighlight()
            } label: {
                Image(systemName: "star.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help(L10n.t("ปักหมุดไฮไลต์", "Add Highlight"))

            Button {
                dismissPopover()
                let title = coordinator.draftMeetingTitle
                let tpl = coordinator.draftMeetingTemplate
                coordinator.draftMeetingTitle = ""
                Task { await coordinator.finishMeetingRecording(title: title, template: tpl) }
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 9.5, weight: .bold))
            }
            .buttonStyle(.borderedProminent)
            .tint(WipaTheme.statusRecording)
            .controlSize(.mini)
            .help(L10n.t("หยุดอัด & สรุปการประชุม", "Stop & Summarize Meeting"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(WipaTheme.statusRecordingSoft.opacity(0.65))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(WipaTheme.statusRecording.opacity(0.28), lineWidth: 0.9)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func feedbackPreviewCard(_ feedback: ToolboxActionFeedback) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: feedback.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(feedback.isError ? WipaTheme.statusRecording : WipaTheme.statusReady)
                Text(feedback.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .lineLimit(1)
                if !feedback.badge.isEmpty {
                    Text(feedback.badge)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.dictationInk)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(WipaTheme.dictationSoft)
                        .clipShape(Capsule())
                }
                Spacer()
                if feedback.opensAISettings {
                    Button {
                        WipaStore.shared.openSettings(tab: feedback.targetSettingsTab)
                        openMainWindow()
                    } label: {
                        Text(feedback.targetSettingsTab == .permissionsHotkeys
                             ? L10n.t("เปิดสิทธิ์", "Permissions")
                             : L10n.t("ตั้งค่า AI", "AI Settings"))
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.prismCobalt)
                    .controlSize(.mini)
                }
                if !feedback.text.isEmpty && !feedback.isError {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(feedback.text, forType: .string)
                        WipaSoundService.shared.playSuccess()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10.5))
                            .foregroundStyle(WipaTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("คัดลอกอีกครั้ง", "Copy again"))
                }
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        toolbox.lastFeedback = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(WipaTheme.textTertiary)
                }
                .buttonStyle(.plain)
            }

            if !feedback.text.isEmpty {
                Text(feedback.text)
                    .font(.system(size: 11.5))
                    .lineSpacing(3)
                    .lineLimit(2)
                    .foregroundStyle(WipaTheme.textSecondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(WipaTheme.cardSurfaceTint(for: settingsStore.settings.glassFinish, isHero: false))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.9)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Dashboard Tab (4-Column Pinned Grid + Recent)

    private var dashboardView: some View {
        VStack(alignment: .leading, spacing: 14) {
            let pinned = settingsStore.pinnedToolboxTools

            if pinned.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "star.circle")
                        .font(.system(size: 28))
                        .foregroundStyle(WipaTheme.textTertiary)
                    Text(L10n.t("ยังไม่ได้ปักหมุดเครื่องมือบนแดชบอร์ด", "No tools pinned to Dashboard yet"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    Button(L10n.t("ไปที่คลังเครื่องมือเพื่อปักดาว ⭐", "Browse Library to Pin Tools")) {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            activeTab = .library
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.prismCobalt)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(pinned) { tool in
                        ToolboxGridTile(
                            tool: tool,
                            isActive: toolbox.isToolActive(tool),
                            readiness: WipaReadinessService.shared.readiness(for: tool),
                            isPinned: true,
                            showPinOverlay: false,
                            shortcutHint: shortcutHint(for: tool),
                            onTap: { launchTool(tool) },
                            onTogglePin: { settingsStore.toggleToolPin(tool) }
                        )
                    }
                }
            }

            let recent = Array(settingsStore.recentToolboxTools.prefix(4))
            if !recent.isEmpty {
                Divider().opacity(0.55)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.t("ใช้งานล่าสุด", "Recent"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                        Spacer()
                        Button(L10n.t("ล้าง", "Clear")) {
                            settingsStore.settings.toolboxRecentToolIDs = []
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(WipaTheme.textTertiary)
                    }

                    LazyVGrid(columns: gridColumns, spacing: 8) {
                        ForEach(recent) { tool in
                            ToolboxGridTile(
                                tool: tool,
                                isActive: toolbox.isToolActive(tool),
                                readiness: WipaReadinessService.shared.readiness(for: tool),
                                isPinned: settingsStore.isToolPinned(tool),
                                showPinOverlay: false,
                                shortcutHint: shortcutHint(for: tool),
                                onTap: { launchTool(tool) },
                                onTogglePin: { settingsStore.toggleToolPin(tool) }
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Library Tab (Category Pills + Grid/List Toggle + Star Pin)

    private var libraryView: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Category pills + Grid/List toggle
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(WipaToolboxCategory.allCases) { category in
                            let isSelected = selectedCategory == category
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    selectedCategory = category
                                }
                            } label: {
                                Text(category.displayName)
                                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? .white : WipaTheme.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        Group {
                                            if isSelected {
                                                Capsule().fill(WipaTheme.prismGradient)
                                            } else {
                                                Capsule().fill(WipaTheme.subtle)
                                            }
                                        }
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 1)
                }

                // List vs Grid segmented toggle
                HStack(spacing: 2) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            settingsStore.settings.toolboxLibraryIsGrid = false
                        }
                    } label: {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(!settingsStore.settings.toolboxLibraryIsGrid ? WipaTheme.dictationInk : WipaTheme.textTertiary)
                            .frame(width: 24, height: 22)
                            .background(!settingsStore.settings.toolboxLibraryIsGrid ? WipaTheme.dictationSoft : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("มุมมองรายการ", "List View"))

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            settingsStore.settings.toolboxLibraryIsGrid = true
                        }
                    } label: {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(settingsStore.settings.toolboxLibraryIsGrid ? WipaTheme.dictationInk : WipaTheme.textTertiary)
                            .frame(width: 24, height: 22)
                            .background(settingsStore.settings.toolboxLibraryIsGrid ? WipaTheme.dictationSoft : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("มุมมองกริด", "Grid View"))
                }
                .padding(2)
                .background(WipaTheme.subtle)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }

            if settingsStore.settings.toolboxLibraryIsGrid {
                LazyVGrid(columns: gridColumns, spacing: 12) {
                    ForEach(filteredLibraryTools) { tool in
                        ToolboxGridTile(
                            tool: tool,
                            isActive: toolbox.isToolActive(tool),
                            readiness: WipaReadinessService.shared.readiness(for: tool),
                            isPinned: settingsStore.isToolPinned(tool),
                            showPinOverlay: true,
                            shortcutHint: shortcutHint(for: tool),
                            onTap: { launchTool(tool) },
                            onTogglePin: { settingsStore.toggleToolPin(tool) }
                        )
                    }
                }
            } else {
                LazyVStack(spacing: 4) {
                    ForEach(filteredLibraryTools) { tool in
                        ToolboxListRow(
                            tool: tool,
                            isActive: toolbox.isToolActive(tool),
                            readiness: WipaReadinessService.shared.readiness(for: tool),
                            isPinned: settingsStore.isToolPinned(tool),
                            shortcutHint: shortcutHint(for: tool),
                            onTap: { launchTool(tool) },
                            onTogglePin: { settingsStore.toggleToolPin(tool) }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Live Search Results

    private var searchResultsView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("ผลการค้นหา (\(filteredLibraryTools.count))", "Search Results (\(filteredLibraryTools.count))"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WipaTheme.textSecondary)
                Spacer()
            }

            if filteredLibraryTools.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22))
                        .foregroundStyle(WipaTheme.textTertiary)
                    Text(L10n.t("ไม่พบเครื่องมือที่ตรงกับ \"\(searchQuery)\"", "No tools matching \"\(searchQuery)\""))
                        .font(.system(size: 12))
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
            } else {
                LazyVStack(spacing: 4) {
                    ForEach(filteredLibraryTools) { tool in
                        ToolboxListRow(
                            tool: tool,
                            isActive: toolbox.isToolActive(tool),
                            readiness: WipaReadinessService.shared.readiness(for: tool),
                            isPinned: settingsStore.isToolPinned(tool),
                            shortcutHint: shortcutHint(for: tool),
                            onTap: { launchTool(tool) },
                            onTogglePin: { settingsStore.toggleToolPin(tool) }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Footer Strip

    private var footerBar: some View {
        HStack(spacing: 8) {
            WipaLogoView(size: 20)
                .shadow(color: WipaTheme.prismCobalt.opacity(0.18), radius: 2, y: 1)

            Text(L10n.t("Wipa • วิภา", "Wipa"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(WipaTheme.textPrimary)

            footerPresetMenu

            footerSpendPill

            Spacer()

            Button {
                openMainWindow()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 10.5))
                    Text(L10n.t("หน้าต่างหลัก", "Workspace"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(WipaTheme.prismGradient)
                .clipShape(Capsule())
                .shadow(color: WipaTheme.prismCobalt.opacity(0.22), radius: 3, y: 1)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var footerSpendPill: some View {
        let monthSummary = usageTracker.summary(for: .thisMonth)
        let spent = monthSummary.totalCostUSD
        let budget = settingsStore.settings.monthlyBudgetUSD
        let isOver = budget > 0 && spent >= budget
        let isWarning = budget > 0 && spent >= budget * 0.8
        let tint: Color = isOver
            ? WipaTheme.statusRecording
            : (isWarning ? WipaTheme.agentIcon : (spent > 0 ? WipaTheme.aiInk : WipaTheme.statusReady))
        let labelText: String = {
            if spent > 0 {
                if budget > 0 {
                    return "\(usageTracker.formatCurrency(spent))/\(usageTracker.formatCurrency(budget))"
                }
                return usageTracker.formatCurrency(spent)
            }
            if monthSummary.localCalls > 0 {
                return L10n.t("Local ฟรี", "Local Free")
            }
            return usageTracker.formatCurrency(0)
        }()

        return Button {
            WipaStore.shared.openSettings(tab: .aiModels, aiSubTab: .usage)
            openMainWindow()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOver ? "exclamationmark.triangle.fill" : "chart.bar.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(labelText)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(tint.opacity(0.11))
            .overlay(
                Capsule()
                    .strokeBorder(tint.opacity(0.25), lineWidth: 0.7)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L10n.t(
            "ค่าใช้จ่าย AI เดือนนี้: \(usageTracker.formatCurrency(spent)) (\(monthSummary.totalCalls) ครั้ง) — คลิกเพื่อดูรายละเอียด",
            "This month's AI spend: \(usageTracker.formatCurrency(spent)) (\(monthSummary.totalCalls) calls) — click for details"
        ))
    }

    private var menuBarShortASRLabel: String {
        switch settingsStore.settings.asrEngine {
        case .auto:
            if settingsStore.settings.language != .thai && openThai.whisperReady {
                return "Whisper"
            }
            return openThai.serverReachable ? "OpenThai" : "Apple Speech"
        case .openThaiStreaming: return "OpenThai"
        case .localWhisper: return "Whisper"
        case .appleSpeech: return "Apple Speech"
        case .geminiAudio: return "Gemini Audio"
        case .openAIWhisper: return "Whisper API"
        }
    }

    private var isMenuBarPipelineReady: Bool {
        let llmOK = WipaReadinessService.shared.aiConfigIssue == nil
        let asrOK: Bool
        switch settingsStore.settings.asrEngine {
        case .openThaiStreaming: asrOK = openThai.serverReachable
        case .localWhisper: asrOK = openThai.whisperReady
        case .geminiAudio: asrOK = !settingsStore.settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .openAIWhisper: asrOK = !settingsStore.settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .appleSpeech: asrOK = speech.authorizationStatus == .authorized
        case .auto: asrOK = openThai.serverReachable || openThai.whisperReady || speech.authorizationStatus == .authorized
        }
        return llmOK && asrOK
    }

    private var preferredCloudProviderForMenuPreset: AIProvider {
        let candidates: [AIProvider] = [.gemini, .agyCLI, .claudeCLI, .codexCLI, .thClawsCLI, .claudeAPI, .openAI]
        return candidates.first { p in
            var s = settingsStore.settings
            s.provider = p
            return AIService.shared.configurationIssue(settings: s) == nil
        } ?? .gemini
    }

    private var footerPresetMenu: some View {
        let activePreset = SimpleSettingsPreset.matchingPreset(for: settingsStore.settings)
        let llmLabel = AIService.shared.effectiveProvider(settings: settingsStore.settings).shortName
        let pillLabel = "\(menuBarShortASRLabel) · \(llmLabel)"
        let ready = isMenuBarPipelineReady

        return Menu {
            Text(L10n.t(
                "ตอนนี้: \(menuBarShortASRLabel) → \(llmLabel)\(ready ? "" : " (ต้องตรวจสอบ)")",
                "Active: \(menuBarShortASRLabel) → \(llmLabel)\(ready ? "" : " (Needs attention)")"
            ))

            Divider()

            Section(L10n.t("สลับโหมดด่วน (Quick Presets)", "Switch Quick Preset")) {
                ForEach(SimpleSettingsPreset.allCases) { preset in
                    Button {
                        var updated = settingsStore.settings
                        preset.apply(to: &updated, preferredCloudOrCLIProvider: preferredCloudProviderForMenuPreset)
                        settingsStore.settings = updated
                        WipaSoundService.shared.playSuccess()
                        WipaReadinessService.shared.refreshAllChecks()
                        toolbox.lastFeedback = ToolboxActionFeedback(
                            title: L10n.t("สลับโหมดด่วนแล้ว", "Switched Quick Preset"),
                            badge: preset.badgeText,
                            text: preset.title,
                            isError: false
                        )
                    } label: {
                        if activePreset == preset {
                            Label(preset.title, systemImage: "checkmark")
                        } else {
                            Text(preset.title)
                        }
                    }
                }
            }

            Divider()

            Button {
                WipaStore.shared.openSettings(tab: .aiModels, aiSubTab: .asr)
                openMainWindow()
            } label: {
                Label(L10n.t("ตั้งค่า AI & โมเดล...", "Configure AI & Models..."), systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(ready ? WipaTheme.statusReady : Color.orange)
                    .frame(width: 6, height: 6)
                Text(pillLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ready ? WipaTheme.dictationInk : Color.orange)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle((ready ? WipaTheme.dictationInk : Color.orange).opacity(0.75))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(ready ? WipaTheme.dictationSoft : Color.orange.opacity(0.12))
            .clipShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: false, vertical: true)
        .help(L10n.t("คลิกเพื่อสลับโหมดด่วน (ASR + LLM)", "Click to switch Quick Preset (ASR + LLM)"))
    }

    // MARK: - Helpers

    private func shortcutHint(for tool: WipaToolboxToolID) -> String? {
        switch tool {
        case .quickDictate: return settingsStore.settings.dictationHotkey.symbolLabel
        case .voiceAssistant: return settingsStore.settings.agentHotkey.symbolLabel
        case .recordMeeting: return "⌘⇧R"
        case .captureSlideArea, .captureSlideFull, .captureSlideWindow:
            return settingsStore.settings.slideCaptureHotkey.symbolLabel
        default: return nil
        }
    }

    private func launchTool(_ tool: WipaToolboxToolID) {
        toolbox.launch(
            tool,
            dismissPopover: { dismissPopover() },
            openMainWindow: { openMainWindow() }
        )
    }

    private func dismissPopover() {
        dismiss()
        if let keyWin = NSApp.keyWindow, keyWin.level.rawValue >= NSWindow.Level.popUpMenu.rawValue || String(describing: type(of: keyWin)).contains("MenuBarExtra") {
            keyWin.orderOut(nil)
        }
    }

    private func openMainWindow() {
        dismissPopover()
        NSApp.activate(ignoringOtherApps: true)
        if !FloatingMeetingBarController.shared.focusExistingMainWindowIfPresent() {
            openWindow(id: "main")
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - Squircle Icon Tile (Dashboard & Library Grid)

private struct ToolboxGridTile: View {
    let tool: WipaToolboxToolID
    let isActive: Bool
    let readiness: ToolReadiness
    let isPinned: Bool
    let showPinOverlay: Bool
    let shortcutHint: String?
    let onTap: () -> Void
    let onTogglePin: () -> Void

    @State private var isHovered = false

    private var isAvailable: Bool {
        readiness.isReady || isActive
    }

    private var iconGradient: [Color] {
        if tool == .muteMicrophone && isActive {
            return [Color(nsColor: NSColor(hex: 0xF43F5E)), Color(nsColor: NSColor(hex: 0xBE123C))]
        }
        if tool == .keepAwake && isActive {
            return [Color(nsColor: NSColor(hex: 0xF59E0B)), Color(nsColor: NSColor(hex: 0xEA580C))]
        }
        return tool.gradientColors
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onTap) {
                VStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: iconGradient,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 48, height: 48)
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.36), Color.white.opacity(0.04), Color.clear],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(
                                        isActive ? Color.white.opacity(0.85) : Color.white.opacity(0.26),
                                        lineWidth: isActive ? 1.5 : 0.8
                                    )
                            )
                            .shadow(
                                color: isAvailable ? (iconGradient.first?.opacity(isHovered || isActive ? 0.42 : 0.24) ?? .clear) : .clear,
                                radius: isHovered ? 7 : 4,
                                y: 2
                            )
                            .overlay {
                                if isActive && (tool == .recognizeTextOCR || tool == .quickTranslate) {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: tool.icon)
                                        .font(.system(size: 19, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .saturation(isAvailable ? 1.0 : 0.10)
                            .opacity(isAvailable ? 1.0 : 0.42)

                        if isActive {
                            Circle()
                                .fill(tool == .keepAwake ? Color.yellow : Color(nsColor: NSColor(hex: 0xFB7185)))
                                .frame(width: 10, height: 10)
                                .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                                .offset(x: 21, y: -21)
                        } else if readiness.needsSettings {
                            Image(systemName: readiness.kind == .needsPermission ? "lock.fill" : "gearshape.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 16, height: 16)
                                .background(WipaTheme.agentIcon)
                                .clipShape(Circle())
                                .overlay(Circle().stroke(WipaTheme.surface, lineWidth: 1.2))
                                .offset(x: 19, y: 19)
                        }
                    }

                    VStack(spacing: 2) {
                        Text(tool.title)
                            .font(.system(size: 10.5, weight: isActive ? .semibold : .medium))
                            .foregroundStyle(isAvailable ? WipaTheme.textPrimary : WipaTheme.textTertiary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(height: 27, alignment: .top)

                        if let hint = shortcutHint {
                            Text(hint)
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(WipaTheme.textTertiary)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(WipaTheme.subtle.opacity(0.9))
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .lineLimit(1)
                        } else {
                            Color.clear.frame(height: 13)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .padding(.horizontal, 3)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isHovered ? WipaTheme.subtle.opacity(isAvailable ? 1.0 : 0.55) : Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isHovered ? WipaTheme.borderHairline : Color.clear, lineWidth: 0.8)
                        )
                )
                .scaleEffect(isHovered && isAvailable ? 1.03 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(readiness.reason ?? (shortcutHint != nil ? "\(tool.subtitle) (\(shortcutHint!))" : tool.subtitle))

            if showPinOverlay && (isPinned || isHovered) {
                Button(action: onTogglePin) {
                    Image(systemName: isPinned ? "star.fill" : "star")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isPinned ? Color(nsColor: NSColor(hex: 0xF59E0B)) : WipaTheme.textTertiary)
                        .frame(width: 20, height: 20)
                        .background(WipaTheme.surface.opacity(0.92))
                        .clipShape(Circle())
                        .shadow(color: Color.black.opacity(0.10), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .offset(x: -2, y: 2)
                .help(isPinned ? L10n.t("นำออกจากแดชบอร์ด", "Remove from Dashboard") : L10n.t("ปักหมุดขึ้นแดชบอร์ด", "Pin to Dashboard"))
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button {
                onTogglePin()
            } label: {
                Label(
                    isPinned ? L10n.t("นำออกจากแดชบอร์ด", "Unpin from Dashboard") : L10n.t("ปักหมุดขึ้นแดชบอร์ด", "Pin to Dashboard"),
                    systemImage: isPinned ? "star.slash" : "star.fill"
                )
            }
        }
    }
}

// MARK: - Library List Row (Icon + Title + Description + Pin Star)

private struct ToolboxListRow: View {
    let tool: WipaToolboxToolID
    let isActive: Bool
    let readiness: ToolReadiness
    let isPinned: Bool
    let shortcutHint: String?
    let onTap: () -> Void
    let onTogglePin: () -> Void

    @State private var isHovered = false

    private var isAvailable: Bool {
        readiness.isReady || isActive
    }

    private var iconGradient: [Color] {
        if tool == .muteMicrophone && isActive {
            return [Color(nsColor: NSColor(hex: 0xF43F5E)), Color(nsColor: NSColor(hex: 0xBE123C))]
        }
        if tool == .keepAwake && isActive {
            return [Color(nsColor: NSColor(hex: 0xF59E0B)), Color(nsColor: NSColor(hex: 0xEA580C))]
        }
        return tool.gradientColors
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: iconGradient,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 34, height: 34)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.7)
                        )
                        .shadow(color: isAvailable ? (iconGradient.first?.opacity(0.22) ?? .clear) : .clear, radius: 3, y: 1)
                        .overlay {
                            Image(systemName: tool.icon)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .saturation(isAvailable ? 1.0 : 0.10)
                        .opacity(isAvailable ? 1.0 : 0.42)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(tool.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(isAvailable ? WipaTheme.textPrimary : WipaTheme.textTertiary)
                                .lineLimit(1)
                            if isActive {
                                Text(L10n.t("ทำงานอยู่", "Active"))
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(WipaTheme.statusRecording)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(WipaTheme.statusRecordingSoft)
                                    .clipShape(Capsule())
                            } else if !readiness.isReady {
                                Text(readiness.needsSettings
                                     ? L10n.t("ต้องตั้งค่า", "Setup Needed")
                                     : L10n.t("ยังไม่มีข้อมูล", "No Data"))
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(readiness.needsSettings ? WipaTheme.agentInk : WipaTheme.textTertiary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(readiness.needsSettings ? WipaTheme.agentSoft : WipaTheme.subtle)
                                    .clipShape(Capsule())
                            }
                            if let hint = shortcutHint, isAvailable {
                                Text(hint)
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(WipaTheme.textTertiary)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(WipaTheme.subtle)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }
                        Text(isAvailable ? tool.subtitle : (readiness.reason ?? tool.subtitle))
                            .font(.system(size: 10.5))
                            .foregroundStyle(isAvailable ? WipaTheme.textSecondary : WipaTheme.textTertiary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(readiness.reason ?? tool.subtitle)

            Button(action: onTogglePin) {
                Image(systemName: isPinned ? "star.fill" : "star")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isPinned ? Color(nsColor: NSColor(hex: 0xF59E0B)) : WipaTheme.textTertiary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isPinned ? L10n.t("นำออกจากแดชบอร์ด", "Remove from Dashboard") : L10n.t("ปักหมุดขึ้นแดชบอร์ด", "Pin to Dashboard"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovered ? WipaTheme.subtle : Color.clear)
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
