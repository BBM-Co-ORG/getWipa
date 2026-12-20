import SwiftUI
import AppKit

struct DictationView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var hotkeys = HotkeyAndPasteService.shared
    @ObservedObject var usageTracker = AIUsageTracker.shared

    @State private var expandedRawIDs: Set<UUID> = []

    var body: some View {
        let dictationReadiness = WipaReadinessService.shared.dictationReadiness
        VStack(spacing: 0) {
            headerBar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let reason = dictationReadiness.reason, !dictationReadiness.isReady {
                        configWarningBanner(
                            message: reason,
                            targetTab: dictationReadiness.kind == .needsPermission ? .permissionsHotkeys : .aiModels
                        )
                    }

                    if let hkWarning = hotkeys.hotkeyWarningMessage {
                        configWarningBanner(message: hkWarning, targetTab: .permissionsHotkeys)
                    }

                    heroDictationCard(readiness: dictationReadiness)

                    if !hotkeys.isAccessibilityTrusted && store.settings.autoPasteEnabled {
                        accessibilityBanner
                    }

                    historySection
                }
                .padding(24)
            }
        }
        .background(Color.clear)
    }

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("พิมพ์เสียงทันที", "Quick Dictate"))
                        .font(.system(size: 22, weight: .semibold))
                        .kerning(-0.35)
                        .foregroundStyle(WipaTheme.textPrimary)
                    Text(L10n.t(
                        "กด \(store.settings.dictationHotkey.symbolLabel) หรือกดค้าง \(store.settings.holdToTalkKey.symbolLabel) จากแอปใดก็ได้บน macOS พูดอย่างเป็นธรรมชาติแล้วให้วิภาเกลาคำพิมพ์ลงช่องอัตโนมัติ",
                        "Press \(store.settings.dictationHotkey.symbolLabel) or hold \(store.settings.holdToTalkKey.symbolLabel) in any macOS app — speak naturally and Wipa polishes & pastes automatically."
                    ))
                        .font(.system(size: 12.5))
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                .layoutPriority(1)

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    Picker(L10n.t("ความเร็ว", "Speed"), selection: $store.settings.dictationPolishSpeed) {
                        ForEach(DictationPolishSpeed.allCases) { spd in
                            Text(spd.shortName).tag(spd)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 105)
                    .help(L10n.t("เร็วสุด ⚡: วางข้อความสั้นใน <0.1 วิ และใช้โมเดลเร็วสำหรับประโยคยาว", "Fast ⚡: <0.1s paste for short utterances & fast model routing"))

                    Picker(L10n.t("สไตล์", "Style"), selection: $store.settings.dictationStyle) {
                        ForEach(DictationStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 185)

                    Picker(L10n.t("ภาษา", "Language"), selection: $store.settings.language) {
                        ForEach(SpeechLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 145)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(Color.clear)
    }

    private func heroDictationCard(readiness: ToolReadiness) -> some View {
        let isDictating = coordinator.isDictationRecordingActive
        let isStreamingDictation = openThai.isStreaming && coordinator.activeStreamingPurpose == .dictation
        let orbInteractive = readiness.isReady || isDictating

        return VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 18) {
                WipaPrismOrbButton(isRecording: isDictating, size: 68) {
                    Task { await coordinator.toggleDictationRecording() }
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
                        if coordinator.isBusy {
                            ProgressView().controlSize(.small)
                        }
                        Spacer()
                        if store.settings.holdToTalkKey != .disabled {
                            WipaPillBadge(
                                text: L10n.t("กดค้าง \(store.settings.holdToTalkKey.symbolLabel)", "Hold \(store.settings.holdToTalkKey.symbolLabel)"),
                                icon: "hand.tap.fill",
                                ink: WipaTheme.aiInk,
                                tint: WipaTheme.aiSoft
                            )
                        }
                        WipaPillBadge(
                            text: store.settings.dictationHotkey.symbolLabel,
                            icon: "command",
                            ink: WipaTheme.dictationInk,
                            tint: WipaTheme.dictationSoft
                        )
                    }

                    Text(isDictating
                         ? L10n.t("พูดได้ตามธรรมชาติทั้งไทยและอังกฤษ กดปุ่มหยุดหรือ \(store.settings.dictationHotkey.symbolLabel) อีกครั้งเพื่อเกลาคำและพิมพ์ลงแอป", "Speak naturally in Thai or English. Stop or press \(store.settings.dictationHotkey.symbolLabel) again to polish and paste.")
                         : L10n.t("AI จะตัดคำฟุ่มเฟือย แก้ประโยคที่พูดเปลี่ยนใจ และใช้คำศัพท์ของคุณ (\(store.dictionary.filter(\.isEnabled).count) คำ)", "AI removes fillers, fixes self-corrections, and applies your dictionary (\(store.dictionary.filter(\.isEnabled).count) terms)."))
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

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Toggle(L10n.t("Auto-Paste (⌘V)", "Auto-Paste (⌘V)"), isOn: $store.settings.autoPasteEnabled)
                    Toggle(L10n.t("คืน Clipboard เดิม", "Preserve Clipboard"), isOn: $store.settings.preserveClipboardOnAutoPaste)
                        .disabled(!store.settings.autoPasteEnabled)
                    Toggle(L10n.t("Smart Tone ตามแอป", "App-Aware Smart Tone"), isOn: $store.settings.enableContextAwareness)
                    Spacer()
                    Toggle(L10n.t("แถบลอย HUD", "Floating HUD"), isOn: $store.settings.showFloatingHUD)
                }
                HStack(spacing: 14) {
                    Toggle(L10n.t("สั่งแก้ข้อความที่คลุม", "Voice Edit Selection"), isOn: $store.settings.enableVoiceCommandMode)
                        .disabled(store.settings.provider == .onDevice)
                        .help(store.settings.provider == .onDevice
                              ? L10n.t("ต้องเลือก AI Provider (ไม่ใช่ On-Device) ในหน้าตั้งค่า", "Requires an AI Provider (not On-Device) in Settings")
                              : L10n.t("คลุมข้อความแล้วพูดสั่งแก้ แปล หรือย่อแทนที่ทันที", "Highlight text and speak to edit, rewrite, or translate in place"))
                    Toggle(L10n.t("พูด \"ส่งเลย\" ท้ายประโยคเพื่อกด Enter", "Say \"send it\" to Auto-Enter"), isOn: $store.settings.enableVoiceAutoSubmit)
                        .disabled(!store.settings.autoPasteEnabled)
                    Toggle(L10n.t("เสียงสัญญาณ", "Sound Earcons"), isOn: $store.settings.enableSoundFeedback)
                    Spacer()
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(WipaTheme.textSecondary)
            .padding(.top, 4)
        }
        .wipaCard(
            cornerRadius: 18,
            padding: 20,
            role: .hero,
            highlightBorder: isDictating ? WipaTheme.dictationInk.opacity(0.65) : nil
        )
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
            Button(L10n.t("ไปหน้าตั้งค่า", "Open Settings")) {
                store.openSettings(tab: targetTab)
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

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.t("ประวัติการพิมพ์ด้วยเสียง (\(store.dictations.count))", "Dictation History (\(store.dictations.count))"))
                    .font(.headline)
                Spacer()
                if !store.dictations.isEmpty {
                    Button(L10n.t("ล้างประวัติ", "Clear History")) {
                        store.dictations.removeAll()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            if store.dictations.isEmpty {
                ContentUnavailableView(
                    L10n.t("ยังไม่มีประวัติการพิมพ์ด้วยเสียง", "No Dictation History Yet"),
                    systemImage: "waveform.and.mic",
                    description: Text(L10n.t(
                        "ลองกดปุ่มไมค์ด้านบน กด \(store.settings.dictationHotkey.symbolLabel) หรือกดค้าง \(store.settings.holdToTalkKey.symbolLabel) จากแอปใดก็ได้เพื่อเริ่มพูด",
                        "Click the mic button above, press \(store.settings.dictationHotkey.symbolLabel), or hold \(store.settings.holdToTalkKey.symbolLabel) in any app to start speaking."
                    ))
                )
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(store.dictations) { item in
                        dictationCard(item)
                    }
                }
            }
        }
    }

    private func dictationCard(_ item: DictationEntry) -> some View {
        let isExpanded = expandedRawIDs.contains(item.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if item.isVoiceCommandEdit {
                    WipaPillBadge(
                        text: L10n.t("สั่งแก้ข้อความ", "Voice Edit"),
                        icon: "wand.and.stars",
                        ink: WipaTheme.aiInk,
                        tint: WipaTheme.aiSoft
                    )
                }
                if let app = item.targetAppName, !app.isEmpty {
                    WipaPillBadge(
                        text: app,
                        icon: "macwindow",
                        ink: WipaTheme.aiInk,
                        tint: WipaTheme.aiSoft
                    )
                }
                WipaPillBadge(
                    text: item.style.shortName,
                    icon: "sparkles",
                    ink: WipaTheme.dictationInk,
                    tint: WipaTheme.dictationSoft
                )
                Text(item.providerUsed.shortName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WipaTheme.textSecondary)
                if item.pastedAutomatically {
                    WipaPillBadge(
                        text: L10n.t("พิมพ์อัตโนมัติแล้ว", "Auto-Pasted"),
                        ink: WipaTheme.statusReady,
                        tint: WipaTheme.statusReadySoft
                    )
                }
                if let latency = item.polishLatencySeconds {
                    let unit = L10n.t("วิ", "s")
                    Text(latency < 0.2 ? "⚡ \(String(format: "%.2f", latency)) \(unit)" : "\(String(format: "%.1f", latency)) \(unit)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(latency < 0.5 ? WipaTheme.statusReady : WipaTheme.textTertiary)
                }
                if let costUSD = item.estimatedCostUSD {
                    let isPaid = costUSD > 0
                    let isCLI = [.claudeCLI, .codexCLI, .agyCLI, .thClawsCLI].contains(item.providerUsed)
                    let costText: String = {
                        if isPaid {
                            if let tok = item.totalTokens, tok > 0 {
                                return "\(usageTracker.formatCurrency(costUSD)) · \(AIUsageTracker.formatTokenCount(tok))"
                            }
                            return usageTracker.formatCurrency(costUSD)
                        }
                        return isCLI ? L10n.t("แพ็กเกจ CLI", "CLI Plan") : L10n.t("Local ฟรี", "Local Free")
                    }()
                    WipaPillBadge(
                        text: costText,
                        icon: isPaid ? "dollarsign.circle" : "leaf.fill",
                        ink: isPaid ? WipaTheme.aiInk : WipaTheme.statusReady,
                        tint: isPaid ? WipaTheme.aiSoft : WipaTheme.statusReadySoft
                    )
                }
                Spacer()
                Text(item.createdAt, style: .time)
                    .font(.system(size: 11.5, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(WipaTheme.textTertiary)
            }

            Text(item.polishedText)
                .wipaReadingBody()
                .textSelection(.enabled)

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("เสียงดิบก่อนเกลาคำ", "Raw Transcript Before Polish"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WipaTheme.textTertiary)
                    Text(item.rawText)
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .foregroundStyle(WipaTheme.textSecondary)
                        .textSelection(.enabled)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WipaTheme.subtle)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack(spacing: 10) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.polishedText, forType: .string)
                } label: {
                    Label(L10n.t("คัดลอก", "Copy"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    if isExpanded {
                        expandedRawIDs.remove(item.id)
                    } else {
                        expandedRawIDs.insert(item.id)
                    }
                } label: {
                    Label(
                        isExpanded ? L10n.t("ซ่อนเสียงดิบ", "Hide Raw") : L10n.t("ดูเทียบเสียงดิบ", "Compare Raw"),
                        systemImage: "text.magnifyingglass"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.selectedSection = .agent
                    Task { await coordinator.runAgentCommand(item.polishedText) }
                } label: {
                    Label(L10n.t("ส่งให้ผู้ช่วยวิภา", "Send to Assistant"), systemImage: "cpu")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(role: .destructive) {
                    store.dictations.removeAll { $0.id == item.id }
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }
        }
        .wipaCard(cornerRadius: 14, padding: 18)
    }
}

struct WaveformStrip: View {
    let samples: [Float]
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 3) {
                ForEach(Array(samples.enumerated()), id: \.offset) { _, value in
                    Capsule()
                        .fill(tint.gradient)
                        .frame(
                            width: max(3, (geo.size.width / CGFloat(max(samples.count, 1))) - 3),
                            height: max(4, CGFloat(value) * geo.size.height)
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
