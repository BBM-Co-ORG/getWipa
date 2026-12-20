import SwiftUI

struct MainWindowView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var usageTracker = AIUsageTracker.shared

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

                VStack(spacing: 0) {
                    if let alert = usageTracker.activeBudgetAlert {
                        budgetAlertBanner(alert)
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                    }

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

    private func budgetAlertBanner(_ alert: BudgetAlertNotice) -> some View {
        let isOver = alert.level == .exceeded100
        let accent = isOver ? WipaTheme.statusRecording : WipaTheme.agentIcon
        let spentLabel = usageTracker.formatCurrency(alert.spentUSD)
        let budgetLabel = usageTracker.formatCurrency(alert.budgetUSD)

        return HStack(spacing: 10) {
            Image(systemName: isOver ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(accent)
            Text(isOver
                ? L10n.t(
                    "งบประมาณ API เดือนนี้ถึง \(alert.percent)% แล้ว (\(spentLabel) / \(budgetLabel))",
                    "Monthly API budget reached \(alert.percent)% (\(spentLabel) / \(budgetLabel))"
                )
                : L10n.t(
                    "งบประมาณ API เดือนนี้ใช้ไปแล้ว \(alert.percent)% (\(spentLabel) / \(budgetLabel))",
                    "Monthly API budget at \(alert.percent)% (\(spentLabel) / \(budgetLabel))"
                )
            )
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(WipaTheme.textPrimary)
            .lineLimit(1)
            Spacer()
            Button(L10n.t("ดูงบประมาณ", "View Budget")) {
                store.openSettings(tab: .aiModels, aiSubTab: .usage)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            Button {
                usageTracker.dismissBudgetAlert()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(WipaTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .help(L10n.t("ปิดการแจ้งเตือน", "Dismiss alert"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accent.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(accent.opacity(0.35), lineWidth: 1)
                )
        )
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

                sidebarMonthlySpendRow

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

    private var sidebarMonthlySpendRow: some View {
        let monthSummary = usageTracker.summary(for: .thisMonth)
        let spent = monthSummary.totalCostUSD
        let budget = store.settings.monthlyBudgetUSD
        let ratio = budget > 0 ? min(1.0, spent / budget) : 0
        let isOver = budget > 0 && spent >= budget
        let isWarning = budget > 0 && spent >= budget * 0.8
        let tint: Color = isOver
            ? WipaTheme.statusRecording
            : (isWarning ? WipaTheme.agentIcon : (spent > 0 ? WipaTheme.aiInk : WipaTheme.statusReady))

        return Button {
            store.openSettings(tab: .aiModels, aiSubTab: .usage)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: isOver ? "exclamationmark.triangle.fill" : "chart.bar.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(L10n.t("เดือนนี้", "Month"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(WipaTheme.textSecondary)
                    Spacer()
                    if budget > 0 {
                        Text("\(usageTracker.formatCurrency(spent)) / \(usageTracker.formatCurrency(budget))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(tint)
                            .lineLimit(1)
                    } else if spent > 0 {
                        Text(usageTracker.formatCurrency(spent))
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(tint)
                    } else {
                        Text(monthSummary.localCalls > 0 ? L10n.t("Local ฟรี", "Local Free") : usageTracker.formatCurrency(0))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                }
                if budget > 0 {
                    ProgressView(value: ratio)
                        .tint(tint)
                        .scaleEffect(x: 1, y: 0.6, anchor: .center)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(WipaTheme.subtle)
            )
        }
        .buttonStyle(.plain)
        .help(L10n.t("คลิกเพื่อดูรายละเอียดค่าใช้จ่ายและงบประมาณ", "Click to open Usage & Cost details"))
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
