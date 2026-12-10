import SwiftUI

struct MainWindowView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared

    var body: some View {
        ZStack {
            LiquidGlassStageBackdrop(finish: store.settings.glassFinish)
            LiquidGlassWindowAccessor()

            HStack(spacing: 0) {
                glassSidebar
                    .frame(width: 236)

                Rectangle()
                    .fill(WipaTheme.borderHairline)
                    .frame(width: 1)

                Group {
                    switch store.selectedSection {
                    case .dictation:
                        DictationView()
                    case .meetings:
                        MeetingsView()
                    case .agent:
                        AgentWorkspaceView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 8)
            }
        }
        .frame(minWidth: 980, minHeight: 660)
        .sheet(isPresented: $store.showQuickGuideSheet) {
            QuickGuideView()
        }
        .alert(L10n.t("แจ้งเตือนจาก Wipa • วิภา", "Notice from Wipa"), isPresented: Binding(
            get: { coordinator.errorMessage != nil },
            set: { if !$0 { coordinator.errorMessage = nil } }
        )) {
            Button(L10n.t("ตกลง", "OK"), role: .cancel) {
                coordinator.errorMessage = nil
            }
        } message: {
            Text(coordinator.errorMessage ?? "")
        }
    }

    private var glassSidebar: some View {
        VStack(spacing: 0) {
            // Space below macOS traffic lights + quick theme toggle
            HStack {
                Spacer()
                Button {
                    store.settings.appearance = store.settings.appearance.next
                } label: {
                    Image(systemName: store.settings.appearance.icon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(WipaTheme.subtle)
                        .overlay(
                            Circle()
                                .strokeBorder(WipaTheme.borderGlassTop.opacity(0.6), lineWidth: 0.8)
                        )
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("สลับธีม: \(store.settings.appearance.displayName)", "Switch Appearance: \(store.settings.appearance.displayName)"))
            }
            .padding(.top, 10)
            .padding(.horizontal, 14)

            // Brand Header
            HStack(spacing: 11) {
                WipaLogoView(size: 38)
                    .shadow(color: WipaTheme.prismCobalt.opacity(0.32), radius: 8, y: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Wipa • วิภา", "Wipa"))
                        .font(.system(size: 15.5, weight: .semibold))
                        .kerning(-0.25)
                        .lineLimit(1)
                        .foregroundStyle(WipaTheme.textPrimary)
                    Text(L10n.t("ผู้ช่วยเสียงอัจฉริยะ", "Voice Intelligence"))
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                .layoutPriority(1)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 18)

            // Custom Glossy Glass Navigation Pills
            VStack(spacing: 6) {
                ForEach(SidebarSection.allCases) { section in
                    sidebarNavButton(section)
                }
            }
            .padding(.horizontal, 12)

            Spacer()

            // Frosted Glass Status Footer Card
            let active = recorder.isRecording || openThai.isStreaming || systemCapture.isCapturingSystemAudio
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(active ? WipaTheme.statusRecording : WipaTheme.statusReady)
                        .frame(width: 8, height: 8)
                        .shadow(color: (active ? WipaTheme.statusRecording : WipaTheme.statusReady).opacity(0.75), radius: 4)
                    Text(active ? L10n.t("กำลังฟัง...", "Listening...") : L10n.t("พร้อมใช้งาน", "Ready"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    Spacer()
                    WipaPillBadge(
                        text: AIService.shared.effectiveProvider(settings: store.settings).shortName,
                        ink: WipaTheme.dictationInk,
                        tint: WipaTheme.dictationSoft
                    )
                }
                Text(L10n.t(
                    "\(store.settings.dictationHotkey.symbolLabel) พิมพ์ • \(store.settings.agentHotkey.symbolLabel) ผู้ช่วย • \(store.settings.slideCaptureHotkey.symbolLabel) สไลด์",
                    "\(store.settings.dictationHotkey.symbolLabel) Dictate • \(store.settings.agentHotkey.symbolLabel) Assist • \(store.settings.slideCaptureHotkey.symbolLabel) Slide"
                ))
                    .font(.system(size: 10.5, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .foregroundStyle(WipaTheme.textTertiary)
            }
            .wipaCard(cornerRadius: 14, padding: 12, role: .reading)
            .padding(12)
        }
        .background(WipaTheme.sidebarTint)
    }

    private func sidebarNavButton(_ section: SidebarSection) -> some View {
        let isSelected = store.selectedSection == section
        let tintColor = iconColor(for: section)
        let softBg = iconSoftTint(for: section)

        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                store.selectedSection = section
            }
        } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(softBg)
                        .frame(width: 28, height: 28)
                    Image(systemName: section.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tintColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(section.title)
                        .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .foregroundStyle(WipaTheme.textPrimary)
                    Text(section.subtitle)
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                        .foregroundStyle(WipaTheme.textSecondary)
                }

                Spacer(minLength: 4)

                if section == .dictation {
                    Text(store.settings.dictationHotkey.symbolLabel)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(WipaTheme.textTertiary)
                } else if section == .agent {
                    let pending = store.tasks.filter { !$0.isCompleted }.count
                    if pending > 0 {
                        WipaPillBadge(
                            text: "\(pending)",
                            ink: WipaTheme.agentInk,
                            tint: WipaTheme.agentSoft
                        )
                    }
                } else if section == .settings && WipaReadinessService.shared.settingsHasAttentionItems {
                    Circle()
                        .fill(WipaTheme.agentIcon)
                        .frame(width: 7, height: 7)
                        .help(L10n.t("มีการตั้งค่าหรือสิทธิ์ระบบที่ยังไม่เรียบร้อย", "Some settings or macOS permissions need attention"))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        WipaTheme.prismCyan.opacity(0.18),
                                        WipaTheme.prismCobalt.opacity(0.16)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(WipaTheme.dictationInk.opacity(0.32), lineWidth: 1)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(colors: [WipaTheme.borderGlassTop.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom),
                                        lineWidth: 0.8
                                    )
                            )
                    } else {
                        Color.clear
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func iconColor(for section: SidebarSection) -> Color {
        switch section {
        case .dictation: return WipaTheme.dictationInk
        case .meetings: return WipaTheme.meetingsInk
        case .agent: return WipaTheme.agentIcon
        case .settings: return WipaTheme.textSecondary
        }
    }

    private func iconSoftTint(for section: SidebarSection) -> Color {
        switch section {
        case .dictation: return WipaTheme.dictationSoft
        case .meetings: return WipaTheme.meetingsSoft
        case .agent: return WipaTheme.agentSoft
        case .settings: return WipaTheme.subtle
        }
    }
}
