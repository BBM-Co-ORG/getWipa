import SwiftUI
import AppKit

/// Command-side surface for Quick Dictate (Phase 2.1).
///
/// Focuses purely on live voice capture, readiness checks, speed/style/language controls,
/// and latest-result quick feedback — completely decoupled from the full History archive.
struct DictationCommandView: View {
    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var libraryStore = LibraryStore.shared
    @ObservedObject var dictationHistory = DictationHistoryStore.shared
    @ObservedObject var dictationRunner = DictationRunner.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localOllama = LocalOllamaService.shared
    @ObservedObject var hotkeys = HotkeyAndPasteService.shared

    var isCompact: Bool = false
    var isUnifiedStrip: Bool = false
    var onOpenHistory: (() -> Void)? = nil
    @State private var showOptionsPopover: Bool = false

    var body: some View {
        let readiness = WipaReadinessService.shared.dictationReadiness

        if isUnifiedStrip {
            unifiedCommandStrip(readiness: readiness)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: isCompact ? 12 : 20) {
                    if let reason = readiness.reason, !readiness.isReady {
                        configWarningBanner(
                            message: reason,
                            targetTab: readiness.kind == .needsPermission ? .permissionsHotkeys : .aiModels
                        )
                    }

                    if let hkWarning = hotkeys.hotkeyWarningMessage {
                        configWarningBanner(message: hkWarning, targetTab: .permissionsHotkeys)
                    }

                    quickControlsBar

                    heroDictationCard(readiness: readiness)

                    if !hotkeys.isAccessibilityTrusted && settingsStore.settings.autoPasteEnabled {
                        accessibilityBanner
                    }

                    if let latest = dictationHistory.entries.first {
                        latestResultPreviewCard(latest)
                    }
                }
                .padding(isCompact ? 14 : 24)
            }
        }
    }

    private func unifiedCommandStrip(readiness: ToolReadiness) -> some View {
        let isDictating = dictationRunner.isRecordingActive
        let isStreamingDictation = openThai.isStreaming && dictationRunner.isStreamingActive
        let orbInteractive = readiness.isReady || isDictating

        return VStack(alignment: .leading, spacing: 10) {
            if let reason = readiness.reason, !readiness.isReady {
                configWarningBanner(
                    message: reason,
                    targetTab: readiness.kind == .needsPermission ? .permissionsHotkeys : .aiModels
                )
            }

            if let hkWarning = hotkeys.hotkeyWarningMessage {
                configWarningBanner(message: hkWarning, targetTab: .permissionsHotkeys)
            }

            if !hotkeys.isAccessibilityTrusted && settingsStore.settings.autoPasteEnabled {
                accessibilityBanner
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    WipaPrismOrbButton(isRecording: isDictating, size: isCompact ? 42 : 46) {
                        Task { await dictationRunner.toggleRecording() }
                    }
                    .saturation(orbInteractive ? 1.0 : 0.15)
                    .opacity(orbInteractive ? 1.0 : 0.45)
                    .disabled(!orbInteractive)
                    .help(readiness.reason ?? L10n.t("กดเพื่อเริ่มหรือหยุดพิมพ์ด้วยเสียง", "Click to start or stop dictation"))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(isDictating ? L10n.t("กำลังฟัง...", "Listening...") : L10n.t("พร้อมพิมพ์เสียง", "Ready to Dictate"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(WipaTheme.textPrimary)
                            if dictationRunner.isBusy {
                                ProgressView().controlSize(.mini)
                            }
                            Spacer(minLength: 4)
                            if !isCompact && settingsStore.settings.holdToTalkKey != .disabled {
                                WipaPillBadge(
                                    text: L10n.t("กดค้าง \(settingsStore.settings.holdToTalkKey.symbolLabel)", "Hold \(settingsStore.settings.holdToTalkKey.symbolLabel)"),
                                    icon: "hand.tap.fill",
                                    ink: WipaTheme.aiInk,
                                    tint: WipaTheme.aiSoft
                                )
                            }
                            WipaPillBadge(
                                text: settingsStore.settings.dictationHotkey.symbolLabel,
                                icon: "command",
                                ink: WipaTheme.dictationInk,
                                tint: WipaTheme.dictationSoft
                            )
                        }

                        Text(
                            (settingsStore.settings.autoPasteEnabled ? L10n.t("Auto-Paste เปิด", "Auto-Paste ON") : L10n.t("คัดลอกลงคลิปบอร์ด", "Copy to Clipboard"))
                            + (settingsStore.settings.enableContextAwareness ? " • Smart Tone" : "")
                            + (settingsStore.settings.showFloatingHUD ? " • HUD" : "")
                            + " • \(L10n.t("คำศัพท์ \(libraryStore.dictionary.filter(\.isEnabled).count) คำ", "\(libraryStore.dictionary.filter(\.isEnabled).count) vocab"))"
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(WipaTheme.textSecondary)
                        .lineLimit(1)
                    }
                }

                if isDictating {
                    WaveformStrip(samples: recorder.waveformSamples, tint: WipaTheme.prismCyan)
                        .frame(height: 24)
                    if isStreamingDictation {
                        Text(openThai.liveTranscript.isEmpty
                             ? L10n.t("กำลังสตรีมเสียงสดไปยัง OpenThai 2.0 ASR...", "Streaming live audio to OpenThai 2.0 ASR...")
                             : L10n.t("สด: \(openThai.liveTranscript)", "Live: \(openThai.liveTranscript)"))
                            .wipaReadingBody()
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(WipaTheme.dictationSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                quickControlsRow
            }
            .wipaCard(cornerRadius: 14, padding: isCompact ? 11 : 14, role: .reading)
        }
        .padding(.horizontal, isCompact ? 12 : 20)
        .padding(.vertical, isCompact ? 10 : 12)
    }

    private var quickControlsBar: some View {
        quickControlsRow
            .wipaCard(cornerRadius: 12, padding: isCompact ? 9 : 12, role: .reading)
    }

    private var quickControlsRow: some View {
        // Quick Command Controls Bar (Speed / Style / Language + Options Popover)
        HStack(spacing: 6) {
                    Picker(L10n.t("ความเร็ว", "Speed"), selection: $settingsStore.settings.dictationPolishSpeed) {
                        ForEach(DictationPolishSpeed.allCases) { spd in
                            Text(spd.shortName).tag(spd)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: isCompact ? 76 : 92)
                    .help(L10n.t("เร็วสุด ⚡: วางข้อความสั้นใน <0.1 วิ และใช้โมเดลเร็วสำหรับประโยคยาว", "Fast ⚡: <0.1s paste for short utterances & fast model routing"))

                    if !isCompact {
                        Picker(L10n.t("สไตล์", "Style"), selection: $settingsStore.settings.dictationStyle) {
                            ForEach(DictationStyle.allCases) { style in
                                Text(style.displayName).tag(style)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 138)
                    } else {
                        Menu {
                            ForEach(DictationStyle.allCases) { style in
                                Button {
                                    settingsStore.settings.dictationStyle = style
                                } label: {
                                    if settingsStore.settings.dictationStyle == style {
                                        Label(style.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(style.displayName)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "text.badge.star")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(settingsStore.settings.dictationStyle.shortName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8.5, weight: .semibold))
                            }
                            .foregroundStyle(WipaTheme.dictationInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(WipaTheme.dictationSoft)
                            .clipShape(Capsule())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help(L10n.t("สไตล์ภาษาปัจจุบัน: \(settingsStore.settings.dictationStyle.displayName)", "Active style: \(settingsStore.settings.dictationStyle.displayName)"))
                    }

                    Picker(L10n.t("ภาษา", "Language"), selection: $settingsStore.settings.language) {
                        ForEach(SpeechLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: isCompact ? 104 : 122)

                    Spacer(minLength: 4)

                    Button {
                        showOptionsPopover.toggle()
                    } label: {
                        Label(L10n.t("ตัวเลือก", "Options"), systemImage: "slider.horizontal.3")
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.t("ตั้งค่า Auto-Paste, Smart Tone, แถบลอย HUD และตัวเลือกเสริม", "Configure Auto-Paste, Smart Tone, Floating HUD, and dictation options"))
                    .popover(isPresented: $showOptionsPopover, arrowEdge: .bottom) {
                        dictationOptionsPopoverContent
                    }
                }
    }

    private func heroDictationCard(readiness: ToolReadiness) -> some View {
        let isDictating = dictationRunner.isRecordingActive
        let isStreamingDictation = openThai.isStreaming && dictationRunner.isStreamingActive
        let orbInteractive = readiness.isReady || isDictating

        return VStack(spacing: isCompact ? 12 : 16) {
            HStack(alignment: .center, spacing: isCompact ? 12 : 18) {
                WipaPrismOrbButton(isRecording: isDictating, size: isCompact ? 54 : 68) {
                    Task { await dictationRunner.toggleRecording() }
                }
                .saturation(orbInteractive ? 1.0 : 0.15)
                .opacity(orbInteractive ? 1.0 : 0.45)
                .disabled(!orbInteractive)
                .help(readiness.reason ?? L10n.t("กดเพื่อเริ่มหรือหยุดพิมพ์ด้วยเสียง", "Click to start or stop dictation"))

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(isDictating ? L10n.t("กำลังฟัง...", "Listening...") : L10n.t("พร้อมพิมพ์เสียง", "Ready to Dictate"))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(WipaTheme.textPrimary)
                        if dictationRunner.isBusy {
                            ProgressView().controlSize(.small)
                        }
                        Spacer()
                        if isCompact {
                            if settingsStore.settings.holdToTalkKey != .disabled {
                                WipaPillBadge(
                                    text: L10n.t("กดค้าง \(settingsStore.settings.holdToTalkKey.symbolLabel)", "Hold \(settingsStore.settings.holdToTalkKey.symbolLabel)"),
                                    icon: "hand.tap.fill",
                                    ink: WipaTheme.aiInk,
                                    tint: WipaTheme.aiSoft
                                )
                            } else {
                                WipaPillBadge(
                                    text: settingsStore.settings.dictationHotkey.symbolLabel,
                                    icon: "command",
                                    ink: WipaTheme.dictationInk,
                                    tint: WipaTheme.dictationSoft
                                )
                            }
                        } else {
                            if settingsStore.settings.holdToTalkKey != .disabled {
                                WipaPillBadge(
                                    text: L10n.t("กดค้าง \(settingsStore.settings.holdToTalkKey.symbolLabel)", "Hold \(settingsStore.settings.holdToTalkKey.symbolLabel)"),
                                    icon: "hand.tap.fill",
                                    ink: WipaTheme.aiInk,
                                    tint: WipaTheme.aiSoft
                                )
                            }
                            WipaPillBadge(
                                text: settingsStore.settings.dictationHotkey.symbolLabel,
                                icon: "command",
                                ink: WipaTheme.dictationInk,
                                tint: WipaTheme.dictationSoft
                            )
                        }
                    }

                    Text(isDictating
                         ? L10n.t("พูดได้ตามธรรมชาติทั้งไทยและอังกฤษ กดปุ่มหยุดหรือ \(settingsStore.settings.dictationHotkey.symbolLabel) อีกครั้งเพื่อเกลาคำและพิมพ์ลงแอป", "Speak naturally in Thai or English. Stop or press \(settingsStore.settings.dictationHotkey.symbolLabel) again to polish and paste.")
                         : L10n.t("AI จะตัดคำฟุ่มเฟือย แก้ประโยคที่พูดเปลี่ยนใจ และใช้คำศัพท์ของคุณ (\(libraryStore.dictionary.filter(\.isEnabled).count) คำ)", "AI removes fillers, fixes self-corrections, and applies your dictionary (\(libraryStore.dictionary.filter(\.isEnabled).count) terms)."))
                        .font(.system(size: 13.5))
                        .lineSpacing(4)
                        .foregroundStyle(WipaTheme.textSecondary)

                    if isDictating {
                        WaveformStrip(samples: recorder.waveformSamples, tint: WipaTheme.prismCyan)
                            .frame(height: 30)
                            .padding(.top, 4)
                        if isStreamingDictation {
                            Text(openThai.liveTranscript.isEmpty
                                 ? L10n.t("กำลังสตรีมเสียงสดไปยัง OpenThai 2.0 ASR...", "Streaming live audio to OpenThai 2.0 ASR...")
                                 : L10n.t("สด: \(openThai.liveTranscript)", "Live: \(openThai.liveTranscript)"))
                                .wipaReadingBody()
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(WipaTheme.dictationSoft)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Text(
                    (settingsStore.settings.autoPasteEnabled ? L10n.t("Auto-Paste เปิด", "Auto-Paste ON") : L10n.t("คัดลอกลงคลิปบอร์ด", "Copy to Clipboard"))
                    + (settingsStore.settings.enableContextAwareness ? " • Smart Tone" : "")
                    + (settingsStore.settings.showFloatingHUD ? " • HUD" : "")
                )
                .font(.system(size: 11))
                .foregroundStyle(WipaTheme.textTertiary)
                .lineLimit(1)
                Spacer()
            }
            .padding(.top, 2)
        }
        .wipaCard(
            cornerRadius: isCompact ? 14 : 18,
            padding: isCompact ? 14 : 20,
            role: .hero,
            highlightBorder: isDictating ? WipaTheme.dictationInk.opacity(0.65) : nil
        )
    }

    private var dictationOptionsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("ตัวเลือกการพิมพ์เสียง", "Dictation Options"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(WipaTheme.textPrimary)

            if isCompact {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("สไตล์ภาษา", "Writing Style"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(WipaTheme.textSecondary)
                    Picker(L10n.t("สไตล์", "Style"), selection: $settingsStore.settings.dictationStyle) {
                        ForEach(DictationStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
                Divider()
            }

            Toggle(L10n.t("Auto-Paste (⌘V)", "Auto-Paste (⌘V)"), isOn: $settingsStore.settings.autoPasteEnabled)
            Toggle(L10n.t("คืน Clipboard เดิม", "Preserve Clipboard"), isOn: $settingsStore.settings.preserveClipboardOnAutoPaste)
                .disabled(!settingsStore.settings.autoPasteEnabled)
            Toggle(L10n.t("Smart Tone ตามแอป", "App-Aware Smart Tone"), isOn: $settingsStore.settings.enableContextAwareness)
            Toggle(L10n.t("แถบลอย HUD", "Floating HUD"), isOn: $settingsStore.settings.showFloatingHUD)
            Divider()
            Toggle(L10n.t("สั่งแก้ข้อความที่คลุม", "Voice Edit Selection"), isOn: $settingsStore.settings.enableVoiceCommandMode)
                .disabled(settingsStore.settings.provider == .onDevice)
                .help(settingsStore.settings.provider == .onDevice
                      ? L10n.t("ต้องเลือก AI Provider (ไม่ใช่ On-Device) ในหน้าตั้งค่า", "Requires an AI Provider (not On-Device) in Settings")
                      : L10n.t("คลุมข้อความแล้วพูดสั่งแก้ แปล หรือย่อแทนที่ทันที", "Highlight text and speak to edit, rewrite, or translate in place"))
            Toggle(L10n.t("พูด \"ส่งเลย\" ท้ายประโยคเพื่อกด Enter", "Say \"send it\" to Auto-Enter"), isOn: $settingsStore.settings.enableVoiceAutoSubmit)
                .disabled(!settingsStore.settings.autoPasteEnabled)
            Toggle(L10n.t("เสียงสัญญาณ", "Sound Earcons"), isOn: $settingsStore.settings.enableSoundFeedback)
        }
        .font(.system(size: 12))
        .toggleStyle(.checkbox)
        .padding(14)
        .frame(width: 270)
    }

    private func latestResultPreviewCard(_ item: DictationEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.t("ผลลัพธ์ล่าสุด", "Latest Result"), systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WipaTheme.textSecondary)
                Spacer()
                Text(item.createdAt, style: .time)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(WipaTheme.textTertiary)
                if let onOpenHistory {
                    Button {
                        onOpenHistory()
                    } label: {
                        Label(
                            L10n.t("จัดการประวัติทั้งหมด (\(dictationHistory.entries.count))", "Open Full History (\(dictationHistory.entries.count))"),
                            systemImage: "arrow.right"
                        )
                        .font(.system(size: 11.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            Text(item.polishedText)
                .wipaReadingBody()
                .lineLimit(4)
                .textSelection(.enabled)

            HStack(spacing: 8) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.polishedText, forType: .string)
                } label: {
                    Label(L10n.t("คัดลอก", "Copy"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    WipaStore.shared.selectedSection = .agent
                    Task { await AssistantRunner.shared.runCommand(item.polishedText) }
                } label: {
                    Label(L10n.t("ส่งให้ผู้ช่วยวิภา", "Send to Assistant"), systemImage: "cpu")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .wipaCard(cornerRadius: 14, padding: 16, role: .reading)
    }

    private func configWarningBanner(message: String, targetTab: SettingsTab = .aiModels) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(WipaTheme.statusRecording)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(WipaTheme.textPrimary)
                .lineSpacing(3)
            Spacer()
            if settingsStore.settings.provider == .openThai
                && !openThai.llmReachable
                && localOllama.isLocalOllamaURL(settingsStore.settings.openThaiLLMBaseURL)
                && localOllama.installedBinaryPath != nil {
                Button {
                    let snapshot = settingsStore.settings
                    Task {
                        _ = await localOllama.startOllama(settings: snapshot)
                    }
                } label: {
                    if localOllama.isStarting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(L10n.t("เปิด Ollama", "Start Ollama"), systemImage: "play.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.prismCobalt)
                .controlSize(.small)
                .disabled(localOllama.isStarting)
            }
            Button(L10n.t("ไปหน้าตั้งค่า", "Open Settings")) {
                WipaStore.shared.openSettings(tab: targetTab)
            }
            .buttonStyle(.borderedProminent)
            .tint(WipaTheme.statusRecording)
            .controlSize(.small)
        }
        .padding(14)
        .background(WipaTheme.statusRecordingSoft)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(WipaTheme.statusRecording.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var accessibilityBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(WipaTheme.agentIcon)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("ยังไม่ได้เปิดสิทธิ์ Accessibility สำหรับ Auto-Paste", "Accessibility permission required for Auto-Paste"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.agentInk)
                Text(L10n.t("ตอนนี้ข้อความจะถูกคัดลอกลงคลิปบอร์ดให้แทน หากต้องการให้กด ⌘V พิมพ์ลงทุกแอปอัตโนมัติ ให้เปิดสิทธิ์ใน System Settings", "Text will be copied to clipboard instead. Enable Wipa in System Settings > Accessibility for automatic ⌘V pasting."))
                    .font(.system(size: 12))
                    .foregroundStyle(WipaTheme.textSecondary)
            }
            Spacer()
            Button(L10n.t("เปิดการตั้งค่าสิทธิ์", "Open Settings")) {
                hotkeys.requestAccessibilityPermission()
                hotkeys.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)
            .tint(WipaTheme.prismCobalt)
            .controlSize(.small)
        }
        .padding(14)
        .background(WipaTheme.agentSoft)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
