import SwiftUI
import AppKit

/// First-run 3-step guided setup wizard following Wipa's Quiet Luminance design language.
struct OnboardingView: View {
    @AppStorage("wipa.hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    @Environment(\.dismiss) private var dismiss

    @ObservedObject private var settingsStore = SettingsStore.shared
    @ObservedObject private var recorder = AudioRecorderService.shared
    @ObservedObject private var hotkeys = HotkeyAndPasteService.shared
    @ObservedObject private var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject private var speech = SpeechService.shared

    enum Step: Int, CaseIterable, Identifiable {
        case permissions = 0
        case preset = 1
        case ready = 2

        var id: Int { rawValue }

        var shortTitle: String {
            switch self {
            case .permissions: return L10n.t("สิทธิ์ระบบ", "Permissions")
            case .preset: return L10n.t("โหมดการทำงาน", "Quick Mode")
            case .ready: return L10n.t("พร้อมใช้งาน", "Ready")
            }
        }

        var icon: String {
            switch self {
            case .permissions: return "lock.shield.fill"
            case .preset: return "wand.and.stars"
            case .ready: return "sparkles"
            }
        }
    }

    @State private var currentStep: Step = .permissions

    init() {}

    private var activePreset: SimpleSettingsPreset? {
        SimpleSettingsPreset.matchingPreset(for: settingsStore.settings)
    }

    private var preferredCloudOrCLIProvider: AIProvider {
        let candidates: [AIProvider] = [.gemini, .agyCLI, .claudeCLI, .codexCLI, .thClawsCLI, .claudeAPI, .openAI]
        return candidates.first { provider in
            var copy = settingsStore.settings
            copy.provider = provider
            return AIService.shared.configurationIssue(settings: copy) == nil
        } ?? .gemini
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()
            stepProgressBar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch currentStep {
                    case .permissions:
                        permissionsStepView
                    case .preset:
                        presetStepView
                    case .ready:
                        readyStepView
                    }
                }
                .padding(22)
            }

            Divider()
            footerBar
        }
        .frame(width: 720, height: 600)
        .background(WipaTheme.windowCanvasTint(for: settingsStore.settings.glassFinish))
        .onAppear {
            refreshAllPermissions()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshAllPermissions()
        }
    }

    // MARK: - Header & Step Progress

    private var headerSection: some View {
        HStack(spacing: 14) {
            WipaLogoView(size: 40)
                .shadow(color: WipaTheme.prismCobalt.opacity(0.20), radius: 4, y: 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("ยินดีต้อนรับสู่ Wipa • วิภา", "Welcome to Wipa"))
                    .font(.system(size: 19, weight: .semibold))
                    .kerning(-0.2)
                    .foregroundStyle(WipaTheme.textPrimary)
                Text(L10n.t("ตั้งค่า 3 ขั้นตอนสั้นๆ เพื่อเริ่มพิมพ์เสียง อัดประชุมไร้บอท และสั่งงานผู้ช่วยได้ทันที", "3 quick steps to set up Quick Dictate, bot-free meetings, and Wipa Assistant"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(WipaTheme.textSecondary)
            }

            Spacer()

            WipaPillBadge(
                text: L10n.t("ขั้นตอน \(currentStep.rawValue + 1)/3", "Step \(currentStep.rawValue + 1)/3"),
                ink: WipaTheme.dictationInk,
                tint: WipaTheme.dictationSoft
            )
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }

    private var stepProgressBar: some View {
        HStack(spacing: 10) {
            ForEach(Step.allCases) { step in
                let isCurrent = step == currentStep
                let isCompleted = step.rawValue < currentStep.rawValue

                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        currentStep = step
                    }
                } label: {
                    HStack(spacing: 7) {
                        ZStack {
                            Circle()
                                .fill(isCurrent ? WipaTheme.prismCobalt : (isCompleted ? WipaTheme.statusReady : WipaTheme.subtle))
                                .frame(width: 22, height: 22)
                            if isCompleted {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                            } else {
                                Text("\(step.rawValue + 1)")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(isCurrent ? .white : WipaTheme.textSecondary)
                            }
                        }

                        Text(step.shortTitle)
                            .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                            .foregroundStyle(isCurrent ? WipaTheme.textPrimary : WipaTheme.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(isCurrent ? WipaTheme.dictationSoft : Color.clear)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                if step != Step.allCases.last {
                    Rectangle()
                        .fill(isCompleted ? WipaTheme.statusReady.opacity(0.45) : WipaTheme.borderHairline)
                        .frame(height: 1.5)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
    }

    // MARK: - Step 1: macOS Permissions

    private var permissionsStepView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Label(L10n.t("สิทธิ์ระบบ macOS", "macOS Permissions"), systemImage: "lock.shield.fill")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    Text(L10n.t("เปิดสิทธิ์ที่จำเป็นเพื่อให้พิมพ์เสียง Auto-Paste และอัดประชุมไร้บอททำงานได้อย่างสมบูรณ์", "Grant permissions so Quick Dictate, Auto-Paste, and bot-free meeting capture work seamlessly."))
                        .font(.system(size: 12.5))
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                Spacer()
                Button {
                    refreshAllPermissions()
                } label: {
                    Label(L10n.t("รีเฟรช", "Refresh"), systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            VStack(spacing: 10) {
                permissionRow(
                    icon: "mic.fill",
                    title: L10n.t("ไมโครโฟน (Microphone)", "Microphone"),
                    subtitle: L10n.t("จำเป็นสำหรับพิมพ์เสียง อัดประชุม และสั่งงานผู้ช่วยด้วยเสียง", "Required for Quick Dictate, meetings, and voice commands"),
                    granted: recorder.microphoneAuthorized,
                    buttonTitle: L10n.t("เปิดการตั้งค่า", "Open Settings")
                ) {
                    Task {
                        let granted = await recorder.requestMicrophonePermission()
                        if !granted {
                            openSystemSettingsPane("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
                        }
                    }
                }

                permissionRow(
                    icon: "hand.raised.fill",
                    title: L10n.t("การช่วยการเข้าถึง (Accessibility)", "Accessibility"),
                    subtitle: L10n.t("สำหรับ Auto-Paste (⌘V), Smart Tone ตามแอป และปุ่มกดค้างพูด", "Required for Auto-Paste (⌘V), App-Aware Smart Tone, and Hold-to-Talk"),
                    granted: hotkeys.isAccessibilityTrusted,
                    buttonTitle: L10n.t("เปิด System Settings", "Open System Settings")
                ) {
                    hotkeys.requestAccessibilityPermission()
                    hotkeys.openAccessibilitySettings()
                }

                permissionRow(
                    icon: "rectangle.inset.filled.and.person.filled",
                    title: L10n.t("บันทึกหน้าจอ & เสียงระบบ (Screen & System Audio)", "Screen & System Audio Recording"),
                    subtitle: L10n.t("สำหรับอัดเสียงประชุมในเครื่องแบบไร้บอท เก็บสไลด์ และ Screen OCR", "Required for bot-free system audio, slide capture, and Screen OCR"),
                    granted: systemCapture.isScreenCaptureAuthorized,
                    buttonTitle: L10n.t("เปิด System Settings", "Open System Settings")
                ) {
                    systemCapture.requestScreenCapturePermission()
                    systemCapture.openScreenCaptureSettings()
                }

                permissionRow(
                    icon: "waveform",
                    title: L10n.t("Apple Speech Recognition", "Apple Speech Recognition"),
                    subtitle: L10n.t("สำหรับถอดเสียงออฟไลน์บนเครื่องในโหมด On-Device", "Optional offline transcription fallback in On-Device mode"),
                    granted: speech.authorizationStatus == .authorized,
                    buttonTitle: L10n.t("เปิดการตั้งค่า", "Open Settings")
                ) {
                    Task {
                        let granted = await speech.requestPermission()
                        if !granted {
                            openSystemSettingsPane("x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
                        }
                    }
                }
            }
        }
        .wipaCard(cornerRadius: 14, padding: 18, role: .reading)
    }

    private func permissionRow(
        icon: String,
        title: String,
        subtitle: String,
        granted: Bool,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(granted ? WipaTheme.statusReady : WipaTheme.dictationInk)
                .frame(width: 34, height: 34)
                .background(granted ? WipaTheme.statusReadySoft : WipaTheme.dictationSoft)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    WipaPillBadge(
                        text: granted ? L10n.t("อนุญาตแล้ว", "Granted") : L10n.t("ยังไม่อนุญาต", "Not Granted"),
                        icon: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                        ink: granted ? WipaTheme.statusReady : WipaTheme.agentInk,
                        tint: granted ? WipaTheme.statusReadySoft : WipaTheme.agentSoft
                    )
                }
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(WipaTheme.textSecondary)
            }

            Spacer(minLength: 8)

            if !granted {
                Button(buttonTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.prismCobalt)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background(WipaTheme.subtle)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - Step 2: Quick Mode Preset

    private var presetStepView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Label(L10n.t("เลือกโหมดการทำงาน (Quick Mode)", "Choose Quick Mode Preset"), systemImage: "wand.and.stars")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    Text(L10n.t("เลือกสไตล์การประมวลผลที่เหมาะกับงานของคุณ สามารถเปลี่ยนหรือปรับละเอียดได้ตลอดในหน้าตั้งค่า", "Pick the processing preset that fits your workflow. You can customize or switch anytime in Settings."))
                        .font(.system(size: 12.5))
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                Spacer()
                if let activePreset {
                    WipaPillBadge(
                        text: activePreset.title,
                        icon: activePreset.icon,
                        ink: activePreset.accentInk,
                        tint: activePreset.accentSoft
                    )
                }
            }

            let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(SimpleSettingsPreset.allCases) { preset in
                    presetOptionCard(preset)
                }
            }
        }
        .wipaCard(cornerRadius: 14, padding: 18, role: .reading)
    }

    private func presetOptionCard(_ preset: SimpleSettingsPreset) -> some View {
        let isSelected = activePreset == preset

        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                var updated = settingsStore.settings
                preset.apply(to: &updated, preferredCloudOrCLIProvider: preferredCloudOrCLIProvider)
                settingsStore.settings = updated
                WipaReadinessService.shared.refreshAllChecks()
            }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: preset.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(preset.accentInk)
                    Text(preset.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(preset.accentInk)
                    }
                }

                Text(preset.badgeText)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(preset.accentInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(preset.accentSoft)
                    .clipShape(Capsule())

                Text(preset.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                Divider().opacity(0.6)

                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(preset.summaryChips, id: \.self) { chip in
                        Text("• \(chip)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(WipaTheme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .background(isSelected ? preset.accentSoft.opacity(0.55) : WipaTheme.subtle)
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected ? preset.accentInk.opacity(0.75) : WipaTheme.borderHairline,
                        lineWidth: isSelected ? 1.4 : 0.8
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 3: Ready & Key Shortcuts

    private var readyStepView: some View {
        let holdKey = settingsStore.settings.holdToTalkKey == .disabled ? "Right ⌥" : settingsStore.settings.holdToTalkKey.symbolLabel
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Label(L10n.t("พร้อมใช้งานแล้ว! คีย์ลัดหลักที่ควรจำ", "You're Ready! Core Shortcuts"), systemImage: "sparkles")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                Text(L10n.t("เรียกใช้ Wipa ได้ทันทีจากทุกแอปบน macOS หรือเปิด Wipa Toolbox จากไอคอนบน Menu Bar", "Trigger Wipa from any macOS app or open Wipa Toolbox anytime from the Menu Bar icon."))
                    .font(.system(size: 12.5))
                    .foregroundStyle(WipaTheme.textSecondary)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                shortcutSummaryCard(
                    keys: holdKey,
                    title: L10n.t("กดค้างพูด (Hold-to-Talk)", "Hold-to-Talk"),
                    subtitle: L10n.t("กดค้างพูด ปล่อยเพื่อเกลาคำและวางทันที (แตะ 2 ทีเพื่อแฮนด์ฟรี)", "Hold to speak, release to polish & paste (double-tap to lock)"),
                    icon: "hand.tap.fill",
                    ink: WipaTheme.aiInk,
                    soft: WipaTheme.aiSoft
                )

                shortcutSummaryCard(
                    keys: settingsStore.settings.dictationHotkey.symbolLabel,
                    title: L10n.t("พิมพ์เสียงทันที (Dictate)", "Quick Dictate"),
                    subtitle: L10n.t("สลับเปิด/ปิด พิมพ์เสียง หรือสั่งแก้ข้อความที่คลุมอยู่", "Toggle Quick Dictate, or Voice Edit highlighted text"),
                    icon: "mic.fill",
                    ink: WipaTheme.dictationInk,
                    soft: WipaTheme.dictationSoft
                )

                shortcutSummaryCard(
                    keys: "⌘⇧R",
                    title: L10n.t("อัดเสียงประชุม (Record Meeting)", "Record Meeting"),
                    subtitle: L10n.t("อัดเสียงไมค์ + เสียงระบบไร้บอท พร้อมเก็บสไลด์ (⌥S)", "Bot-free Mic + System recording with live Slide OCR (⌥S)"),
                    icon: "record.circle",
                    ink: WipaTheme.meetingsInk,
                    soft: WipaTheme.meetingsSoft
                )

                shortcutSummaryCard(
                    keys: settingsStore.settings.agentHotkey.symbolLabel,
                    title: L10n.t("ผู้ช่วยวิภา (Assistant)", "Wipa Assistant"),
                    subtitle: L10n.t("พูดสั่งงานสร้างนัดหมาย, Reminders, อีเมล และ Task Board", "Speak commands for Calendar, Reminders, Mail, and Task Board"),
                    icon: "cpu",
                    ink: WipaTheme.agentInk,
                    soft: WipaTheme.agentSoft
                )
            }

            HStack(spacing: 10) {
                Image(systemName: "questionmark.circle.fill")
                    .foregroundStyle(WipaTheme.dictationInk)
                Text(L10n.t("กด ⌘? ได้ทุกเมื่อเพื่อเปิดคู่มือการใช้งานฉบับเต็มและดูคีย์ลัดทั้งหมด", "Press ⌘? anytime to open the Quick Guide and view all shortcuts."))
                    .font(.system(size: 12))
                    .foregroundStyle(WipaTheme.textSecondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WipaTheme.subtle)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .wipaCard(cornerRadius: 14, padding: 18, role: .reading)
    }

    private func shortcutSummaryCard(
        keys: String,
        title: String,
        subtitle: String,
        icon: String,
        ink: Color,
        soft: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ink)
                    .frame(width: 28, height: 28)
                    .background(soft)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Spacer()
                Text(keys)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(soft)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(WipaTheme.textPrimary)

            Text(subtitle)
                .font(.system(size: 11.5))
                .lineSpacing(3)
                .foregroundStyle(WipaTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(WipaTheme.subtle)
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - Footer Controls

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button(L10n.t("ข้ามไปก่อน", "Skip")) {
                completeOnboarding()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(WipaTheme.textSecondary)

            Spacer()

            if currentStep.rawValue > 0 {
                Button(L10n.t("ย้อนกลับ", "Back")) {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        if let prev = Step(rawValue: currentStep.rawValue - 1) {
                            currentStep = prev
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if currentStep == .ready {
                Button {
                    completeOnboarding()
                } label: {
                    Label(L10n.t("เริ่มใช้งาน Wipa", "Start Using Wipa"), systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.prismCobalt)
                .controlSize(.regular)
                .keyboardShortcut(.defaultAction)
            } else {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        if let next = Step(rawValue: currentStep.rawValue + 1) {
                            currentStep = next
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(L10n.t("ถัดไป", "Next"))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.prismCobalt)
                .controlSize(.regular)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    // MARK: - Helpers

    private func refreshAllPermissions() {
        recorder.refreshMicrophoneStatus()
        hotkeys.refreshAccessibilityStatus()
        systemCapture.refreshPermissionStatus()
        speech.refreshStatus()
        WipaReadinessService.shared.refreshAllChecks()
    }

    private func openSystemSettingsPane(_ urlString: String) {
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    private func completeOnboarding() {
        hasCompletedOnboarding = true
        dismiss()
    }
}
