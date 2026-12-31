import SwiftUI
import AppKit
#if canImport(Translation)
import Translation
#endif

struct LiveSubtitleOverlayView: View {
    @ObservedObject var liveTranslate = LiveTranslationService.shared
    @ObservedObject var liveASR = LiveMeetingTranscriptionService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var overlayController = LiveSubtitleOverlayController.shared

    @State private var isHovering: Bool = false

    private var settings: AppSettings {
        settingsStore.settings
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                controlBar
                    .padding(.horizontal, 14)
                    .padding(.top, 9)
                    .padding(.bottom, 6)

                Divider()
                    .background(Color.white.opacity(0.12))

                if overlayController.isHistoryExpanded {
                    historySection
                    Divider()
                        .background(Color.white.opacity(0.12))
                }

                subtitleBody
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(nsColor: NSColor(hex: 0x0B1220)).opacity(settings.liveSubtitleOpacity))
                    SubtitleWindowDragSurface()
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(isHovering ? 0.24 : 0.14), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isHovering = hovering
                }
            }
            .environment(\.colorScheme, .dark)
        }
        // Keep system colorScheme on the host view so macOS's native Apple Translation download sheet renders readable text
        .modifier(AppleTranslationPackDownloadModifier())
    }

    // MARK: - Top Control Bar

    private var controlBar: some View {
        HStack(spacing: 8) {
            // Visible drag handle grip so users can grab & move the subtitle bar anywhere
            SubtitleDragGripView()
                .frame(width: 14, height: 18)
                .help(L10n.t("ลากเพื่อย้ายตำแหน่งแถบซับ", "Drag to move subtitle bar"))

            // Live indicator dot + subtle audio level pulse so user can see immediately if video audio is being captured
            HStack(spacing: 3) {
                Circle()
                    .fill(liveTranslate.isPaused ? Color.orange : Color(nsColor: NSColor(hex: 0x38BDF8)))
                    .frame(width: 8, height: 8)
                if !liveTranslate.isPaused {
                    let level = max(0.15, min(1.0, Double(systemCapture.audioLevel)))
                    Capsule()
                        .fill(Color(nsColor: NSColor(hex: 0x38BDF8)).opacity(0.85))
                        .frame(width: 3, height: CGFloat(4 + level * 10))
                        .animation(.easeOut(duration: 0.12), value: systemCapture.audioLevel)
                }
            }

            // Source Language Menu
            Menu {
                ForEach(LiveSubtitleSourceLanguage.allCases) { lang in
                    Button {
                        settingsStore.settings.liveTranslateSourceLanguage = lang
                        liveTranslate.handleLanguageConfigChanged()
                    } label: {
                        HStack {
                            Text(lang.displayName)
                            if settings.liveTranslateSourceLanguage == lang {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(settings.liveTranslateSourceLanguage.shortCode)
                        .font(.system(size: 11, weight: .bold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.white.opacity(0.12))
                .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.t("ภาษาต้นฉบับของวิดีโอ (ระบุภาษาจะเร็วและแม่นกว่า Auto)", "Source video language (explicit pair is faster & more accurate than Auto)"))

            Image(systemName: "arrow.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.55))

            // Target Language Menu
            Menu {
                ForEach(LiveSubtitleTargetLanguage.allCases) { lang in
                    Button {
                        settingsStore.settings.liveTranslateTargetLanguage = lang
                        liveTranslate.handleLanguageConfigChanged()
                    } label: {
                        HStack {
                            Text(lang.displayName)
                            if settings.liveTranslateTargetLanguage == lang {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(settings.liveTranslateTargetLanguage.shortCode)
                        .font(.system(size: 11, weight: .bold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(Color(nsColor: NSColor(hex: 0x7DD3FC)))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color(nsColor: NSColor(hex: 0x0EA5E9)).opacity(0.22))
                .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.t("ภาษาปลายทางที่ต้องการแปล", "Target translation language"))

            // ASR Engine Switcher (Apple Stream ~1s vs Local Whisper)
            Menu {
                ForEach(LiveSubtitleASREngine.allCases) { engine in
                    Button {
                        settingsStore.settings.liveSubtitleASREngine = engine
                        liveTranslate.handleLanguageConfigChanged()
                    } label: {
                        HStack {
                            Text(engine.displayName)
                            if settings.liveSubtitleASREngine == engine {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: liveTranslate.isUsingAppleStreaming ? "bolt.horizontal.fill" : "waveform")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(liveTranslate.isUsingAppleStreaming
                         ? LiveSubtitleASREngine.appleStreaming.shortBadge
                         : LiveSubtitleASREngine.localWhisper.shortBadge)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(liveTranslate.isUsingAppleStreaming
                                 ? Color(nsColor: NSColor(hex: 0x34D399))
                                 : Color.white.opacity(0.85))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(liveTranslate.isUsingAppleStreaming
                            ? Color(nsColor: NSColor(hex: 0x10B981)).opacity(0.20)
                            : Color.white.opacity(0.09))
                .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.t("สลับตัวถอดเสียง: Apple สตรีมสด (~1 วิ, สลับภาษาทันที) หรือ Local Whisper", "Switch ASR engine: Apple Live Stream (~1s, instant switch) or Local Whisper"))

            // Backend Switcher (Apple Offline vs Wipa AI)
            Menu {
                ForEach(LiveTranslationBackend.allCases) { backend in
                    Button {
                        settingsStore.settings.liveTranslationBackend = backend
                        liveTranslate.handleLanguageConfigChanged()
                    } label: {
                        HStack {
                            Text(backend.displayName)
                            if settings.liveTranslationBackend == backend {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: settings.liveTranslationBackend == .appleOnDevice ? "cpu" : "sparkles")
                        .font(.system(size: 10, weight: .semibold))
                    Text(settings.liveTranslationBackend.shortBadge)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(Color.white.opacity(0.88))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.white.opacity(0.09))
                .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.t("สลับเครื่องมือแปล: Apple ออฟไลน์ (ฟรี) หรือ Wipa AI", "Switch translation engine: Apple On-Device (free) or Wipa AI"))

            // Native Apple Language Pack Download Button when needed
            if settings.liveTranslationBackend == .appleOnDevice && liveTranslate.appleAvailability == .downloadRequired {
                Button {
                    liveTranslate.requestApplePackDownload()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 10.5))
                        Text(L10n.t("โหลดแพ็กภาษา", "Download Pack"))
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color(nsColor: NSColor(hex: 0x0284C7)))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(L10n.t("ดาวน์โหลดแพ็กภาษาออฟไลน์จาก macOS (~50-150 MB)", "Download macOS offline language pack (~50-150 MB)"))
            }

            // Quick switch to fast Apple Offline if Wipa AI is slow (e.g. CLI > 3s)
            if liveTranslate.isSlowAIWarningVisible && settings.liveTranslationBackend == .aiProvider {
                Button {
                    settingsStore.settings.liveTranslationBackend = .appleOnDevice
                    liveTranslate.handleLanguageConfigChanged()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9.5))
                        Text(L10n.t("ใช้ Apple เร็วกว่า", "Switch to Fast Offline"))
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(nsColor: NSColor(hex: 0x10B981)).opacity(0.85))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(L10n.t("Wipa AI ใช้เวลานาน (>3 วิ) สลับไปใช้ Apple ออฟไลน์เพื่อแปลใน ~0.1 วิ", "Wipa AI is slow (>3s). Switch to Apple On-Device for ~0.1s translation."))
            }

            Spacer(minLength: 4)

            if !liveTranslate.statusNote.isEmpty {
                Text(liveTranslate.statusNote)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
            }

            // Font size controls
            HStack(spacing: 2) {
                Button {
                    settingsStore.settings.liveSubtitleFontSize = max(12, settings.liveSubtitleFontSize - 2)
                } label: {
                    Text("A-")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.plain)

                Button {
                    settingsStore.settings.liveSubtitleFontSize = min(28, settings.liveSubtitleFontSize + 2)
                } label: {
                    Text("A+")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }
            .background(Color.white.opacity(0.08))
            .clipShape(Capsule())

            // Timing telemetry toggle (show 3-stage timestamps: Audio -> ASR -> Translate)
            Button {
                settingsStore.settings.showLiveSubtitleTiming.toggle()
            } label: {
                Image(systemName: settings.showLiveSubtitleTiming ? "clock.fill" : "clock")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(settings.showLiveSubtitleTiming ? Color(nsColor: NSColor(hex: 0x38BDF8)) : Color.white.opacity(0.75))
                    .padding(5)
                    .background(settings.showLiveSubtitleTiming ? Color(nsColor: NSColor(hex: 0x0EA5E9)).opacity(0.22) : Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("แสดง/ซ่อนเวลากำกับ 3 ช่วง (รับเสียง → ถอดคำ → แปล)", "Toggle 3-stage timing display (Audio → ASR → Translate)"))

            // History toggle
            Button {
                overlayController.isHistoryExpanded.toggle()
            } label: {
                Image(systemName: overlayController.isHistoryExpanded ? "list.bullet.rectangle.fill" : "list.bullet.rectangle")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(overlayController.isHistoryExpanded ? Color(nsColor: NSColor(hex: 0x38BDF8)) : Color.white.opacity(0.8))
                    .padding(5)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("แสดง/ซ่อนประวัติซับ 2 ภาษา", "Toggle bilingual subtitle history"))

            // Save to Library
            if !liveTranslate.entries.isEmpty {
                Button {
                    _ = liveTranslate.saveStandaloneSessionToLibrary()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.8))
                        .padding(5)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("บันทึกบทถอดเสียงและคำแปลลงคลัง Wipa", "Save bilingual transcript to Wipa Library"))
            }

            // Pause / Resume
            Button {
                liveTranslate.togglePause()
            } label: {
                Image(systemName: liveTranslate.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(liveTranslate.isPaused ? Color.orange : Color.white.opacity(0.85))
                    .padding(5)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(liveTranslate.isPaused ? L10n.t("ฟังต่อ", "Resume") : L10n.t("พักชั่วคราว", "Pause"))

            // Stop & Close
            Button {
                Task { await liveTranslate.stopStandalone() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(5)
                    .background(Color.red.opacity(0.32))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("ปิดซับแปลวิดีโอสด", "Stop & close live subtitles"))
        }
    }

    // MARK: - Live Dual-Language Subtitle Display

    private var subtitleBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            if liveTranslate.latestOriginal.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.8)
                    Text(liveTranslate.isPaused
                         ? L10n.t("พักการฟังเสียงวิดีโอชั่วคราว", "Video audio listening paused")
                         : (liveASR.isTranscribingChunk
                            ? L10n.t("ได้รับเสียงแล้ว กำลังถอดเสียงช่วงแรก... (เปิด Whisper ครั้งแรกอาจใช้ ~10–20 วิ)", "Audio captured — transcribing first chunk... (initial Whisper load may take ~10–20s)")
                            : L10n.t("กำลังรอเสียงจากวิดีโอที่เล่นอยู่... (เปิด YouTube / หนัง / คอร์สได้เลย)", "Listening for playing video audio... (Play YouTube / video / course)")))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                // Original Language Line
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(settings.liveTranslateSourceLanguage.shortCode)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    Text(liveTranslate.latestOriginal)
                        .font(.system(size: max(12, settings.liveSubtitleFontSize - 2), weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.82))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Target Language Line
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(settings.liveTranslateTargetLanguage.shortCode)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x38BDF8)))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color(nsColor: NSColor(hex: 0x0EA5E9)).opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    if !liveTranslate.latestTranslated.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(liveTranslate.latestTranslated)
                                .font(.system(size: settings.liveSubtitleFontSize + 1, weight: .semibold))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)).opacity(liveTranslate.isTranslatingLatest ? 0.65 : 1.0))
                                .lineSpacing(2)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if liveTranslate.isTranslatingLatest {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.65)
                            }
                        }
                    } else if liveTranslate.isTranslatingLatest {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.72)
                            Text(L10n.t("กำลังแปล...", "Translating..."))
                                .font(.system(size: settings.liveSubtitleFontSize - 1, weight: .medium))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0x7DD3FC)).opacity(0.85))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } else if let err = liveTranslate.lastError {
                        Text(err)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.orange)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                // 3-Stage Timing Telemetry Strip for the latest turn (supports both live streaming partials and settled turns)
                if settings.showLiveSubtitleTiming,
                   let latest = liveTranslate.liveDisplayEntry ?? liveTranslate.entries.last {
                    timingBadgeRow(for: latest)
                        .padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func timingBadgeRow(for entry: LiveSubtitleEntry) -> some View {
        let capStr = LiveSubtitleEntry.formatClockTime(entry.audioCapturedAt)
        let asrStr = LiveSubtitleEntry.formatClockTime(entry.asrCompletedAt)
        let trStr = LiveSubtitleEntry.formatClockTime(entry.translationCompletedAt)
        let asrLat = LiveSubtitleEntry.formatLatency(entry.asrLatencyMs)
        let trLat = LiveSubtitleEntry.formatLatency(entry.translationLatencyMs)
        let totalLat = LiveSubtitleEntry.formatLatency(entry.totalLatencyMs)
        let chunkStr: String = {
            guard let dur = entry.audioDurationMs else { return "" }
            return String(format: " (%.1fs)", Double(dur) / 1000.0)
        }()

        return HStack(spacing: 6) {
            Text(L10n.t("รับเสียง \(capStr)\(chunkStr)", "Audio \(capStr)\(chunkStr)"))
                .foregroundStyle(Color.white.opacity(0.58))
            Text("→")
                .foregroundStyle(Color.white.opacity(0.35))
            Text(L10n.t("ถอดคำ \(asrStr) (+\(asrLat))", "ASR \(asrStr) (+\(asrLat))"))
                .foregroundStyle(Color(nsColor: NSColor(hex: 0xFCD34D)).opacity(0.85))
            Text("→")
                .foregroundStyle(Color.white.opacity(0.35))
            Text(entry.translationCompletedAt != nil
                 ? L10n.t("แปล \(trStr) (+\(trLat))", "Trans \(trStr) (+\(trLat))")
                 : L10n.t("กำลังแปล...", "Translating..."))
                .foregroundStyle(Color(nsColor: NSColor(hex: 0x7DD3FC)).opacity(0.9))
            if entry.totalLatencyMs != nil {
                Text("• \(L10n.t("รวม", "Total")) \(totalLat)")
                    .foregroundStyle(Color.white.opacity(0.68))
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
        .lineLimit(1)
    }

    // MARK: - Expandable Bilingual History

    private var historySection: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.t("ประวัติซับ 2 ภาษา (\(liveTranslate.entries.count) ท่อน)", "Bilingual Subtitle History (\(liveTranslate.entries.count))"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.7))
                Spacer()
                Button {
                    let text = liveTranslate.entries.map { entry in
                        let trans = entry.translatedText ?? ""
                        if settings.showLiveSubtitleTiming {
                            let cap = LiveSubtitleEntry.formatClockTime(entry.audioCapturedAt)
                            let asr = LiveSubtitleEntry.formatClockTime(entry.asrCompletedAt)
                            let tr = LiveSubtitleEntry.formatClockTime(entry.translationCompletedAt)
                            let asrLat = LiveSubtitleEntry.formatLatency(entry.asrLatencyMs)
                            let trLat = LiveSubtitleEntry.formatLatency(entry.translationLatencyMs)
                            return "[\(entry.timestamp) | Audio \(cap) → ASR \(asr) (+\(asrLat)) → Trans \(tr) (+\(trLat))]\n\(entry.originalText)\n→ \(trans)"
                        }
                        return "[\(entry.timestamp)] \(entry.originalText)\n→ \(trans)"
                    }.joined(separator: "\n\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: {
                    Label(L10n.t("คัดลอกทั้งหมด", "Copy All"), systemImage: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.82))
                }
                .buttonStyle(.plain)
                .disabled(liveTranslate.entries.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(liveTranslate.entries) { entry in
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(entry.timestamp)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Color.white.opacity(0.42))
                                    Text(entry.originalText)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color.white.opacity(0.72))
                                        .textSelection(.enabled)
                                }
                                if let translated = entry.translatedText, !translated.isEmpty {
                                    Text(translated)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xE0F2FE)))
                                        .padding(.leading, 38)
                                        .textSelection(.enabled)
                                }
                                if settings.showLiveSubtitleTiming {
                                    timingBadgeRow(for: entry)
                                        .padding(.leading, 38)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(entry.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
                .frame(height: 168)
                .onChange(of: liveTranslate.entries.count) { _, _ in
                    if let lastID = liveTranslate.entries.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
        }
        .background(Color.black.opacity(0.18))
    }
}

// MARK: - Native Window Dragging Surface & Grip Handle

private struct SubtitleWindowDragSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragSurfaceNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragSurfaceNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

private struct SubtitleDragGripView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        GripNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class GripNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            NSCursor.closedHand.push()
            window?.performDrag(with: event)
            NSCursor.pop()
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            NSColor.white.withAlphaComponent(0.45).setFill()
            let dotSize: CGFloat = 2.5
            let spacing: CGFloat = 4.8
            let cols = 2
            let rows = 3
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

// MARK: - macOS 15+ Native Apple Translation Pack Download Bridge

private struct AppleTranslationPackDownloadModifier: ViewModifier {
    @ObservedObject var liveTranslate = LiveTranslationService.shared
    @ObservedObject var settingsStore = SettingsStore.shared

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(macOS 15.0, *) {
            content.modifier(AppleTranslationPackDownloadModifierMacOS15())
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if canImport(Translation)
@available(macOS 15.0, *)
private struct AppleTranslationPackDownloadModifierMacOS15: ViewModifier {
    @ObservedObject var liveTranslate = LiveTranslationService.shared
    @ObservedObject var settingsStore = SettingsStore.shared
    @State private var configuration: TranslationSession.Configuration? = nil

    func body(content: Content) -> some View {
        content
            .onChange(of: liveTranslate.applePackDownloadTrigger) { _, newValue in
                guard newValue != nil else { return }
                let src = settingsStore.settings.liveTranslateSourceLanguage
                let tgt = settingsStore.settings.liveTranslateTargetLanguage
                let srcLang: Locale.Language = {
                    if let id = src.appleLocaleIdentifier {
                        return Locale.Language(identifier: id)
                    }
                    return Locale.Language(identifier: tgt == .english ? "th-TH" : "en-US")
                }()
                let tgtLang = Locale.Language(identifier: tgt.appleLocaleIdentifier)
                if configuration == nil {
                    configuration = TranslationSession.Configuration(source: srcLang, target: tgtLang)
                } else {
                    configuration?.source = srcLang
                    configuration?.target = tgtLang
                    configuration?.invalidate()
                }
            }
            .translationTask(configuration) { session in
                do {
                    try await session.prepareTranslation()
                    await liveTranslate.refreshAppleAvailability()
                    liveTranslate.appleSessionTranslateBridge = { text in
                        let response = try await session.translate(text)
                        return response.targetText
                    }
                    // Keep the session alive while the overlay is open for macOS 15 bridge calls
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                    }
                    liveTranslate.appleSessionTranslateBridge = nil
                } catch {
                    liveTranslate.appleSessionTranslateBridge = nil
                    WipaLogger.shared.warning("LiveTranslate", "Apple pack preparation cancelled/failed: \(error.localizedDescription)")
                }
            }
    }
}
#endif
