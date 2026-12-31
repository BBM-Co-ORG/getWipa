import SwiftUI
import AppKit

extension MeetingsView {
    // MARK: - Right Column (Detail Workspace)

    var liveMeetingFullPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle()
                    .fill(coordinator.isMeetingPaused ? WipaTheme.agentIcon : WipaTheme.statusRecording)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(coordinator.draftMeetingTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? L10n.t("กำลังบันทึก & ถอดเสียงสด", "Live Recording & Transcription")
                         : coordinator.draftMeetingTitle)
                        .font(.title3.bold())
                    HStack(spacing: 8) {
                        Text(formatDuration(coordinator.activeMeetingElapsedTime))
                            .font(.system(.caption, design: .monospaced).bold())
                            .foregroundStyle(WipaTheme.statusRecording)
                        Text("•")
                            .foregroundStyle(.secondary)
                        Text(liveASR.statusNote.isEmpty
                             ? L10n.t("กำลังฟังเสียง (~3–6 วิ/ช่วง) • ฟรี Local ASR", "Listening (~3–6s chunks) • Free Local ASR")
                             : liveASR.statusNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()

                if store.settings.meetingLiveMode == .liveCopilot {
                    Button {
                        Task { await liveDigest.generateCatchUp(settings: store.settings) }
                    } label: {
                        Label(L10n.t("ตามให้ทัน", "Catch Up"), systemImage: "bolt.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.prismCobalt)
                    .controlSize(.small)
                    .disabled(liveDigest.isGeneratingCatchUp || liveASR.segments.isEmpty)
                }

                Menu {
                    Toggle(
                        L10n.t("แปลซับสดระหว่างประชุม", "Enable Live Translation"),
                        isOn: Binding(
                            get: { store.settings.enableLiveMeetingTranslation },
                            set: { enabled in
                                store.settings.enableLiveMeetingTranslation = enabled
                                if enabled && !liveTranslate.isLiveMeetingAttached {
                                    liveTranslate.attachToLiveMeeting()
                                }
                            }
                        )
                    )
                    Toggle(
                        L10n.t("แสดงเวลากำกับ 3 ช่วง", "Show 3-Stage Timing"),
                        isOn: Binding(
                            get: { store.settings.showLiveSubtitleTiming },
                            set: { store.settings.showLiveSubtitleTiming = $0 }
                        )
                    )
                    Divider()
                    Menu(L10n.t("ภาษาต้นฉบับ (\(store.settings.liveTranslateSourceLanguage.shortCode))", "Source Language (\(store.settings.liveTranslateSourceLanguage.shortCode))")) {
                        ForEach(LiveSubtitleSourceLanguage.allCases) { src in
                            Button {
                                store.settings.liveTranslateSourceLanguage = src
                                liveTranslate.handleLanguageConfigChanged()
                            } label: {
                                HStack {
                                    Text(src.displayName)
                                    if store.settings.liveTranslateSourceLanguage == src {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                    Menu(L10n.t("ภาษาปลายทาง (\(store.settings.liveTranslateTargetLanguage.shortCode))", "Target Language (\(store.settings.liveTranslateTargetLanguage.shortCode))")) {
                        ForEach(LiveSubtitleTargetLanguage.allCases) { target in
                            Button {
                                store.settings.liveTranslateTargetLanguage = target
                                store.settings.enableLiveMeetingTranslation = true
                                liveTranslate.handleLanguageConfigChanged()
                            } label: {
                                HStack {
                                    Text("→ \(target.displayName)")
                                    if store.settings.liveTranslateTargetLanguage == target {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                    Menu(L10n.t("ตัวถอดเสียงสด (\(liveTranslate.isUsingAppleStreaming ? "Stream ~1s" : "Whisper"))", "Live ASR (\(liveTranslate.isUsingAppleStreaming ? "Stream ~1s" : "Whisper"))")) {
                        ForEach(LiveSubtitleASREngine.allCases) { engine in
                            Button {
                                store.settings.liveSubtitleASREngine = engine
                                liveTranslate.handleLanguageConfigChanged()
                            } label: {
                                HStack {
                                    Text(engine.displayName)
                                    if store.settings.liveSubtitleASREngine == engine {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                    Menu(L10n.t("ตัวแปล (\(store.settings.liveTranslationBackend.shortBadge))", "Translator (\(store.settings.liveTranslationBackend.shortBadge))")) {
                        ForEach(LiveTranslationBackend.allCases) { backend in
                            Button {
                                store.settings.liveTranslationBackend = backend
                                liveTranslate.handleLanguageConfigChanged()
                            } label: {
                                HStack {
                                    Text(backend.displayName)
                                    if store.settings.liveTranslationBackend == backend {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Label(
                        store.settings.enableLiveMeetingTranslation
                            ? L10n.t(
                                "\(store.settings.liveTranslateSourceLanguage.shortCode)→\(store.settings.liveTranslateTargetLanguage.shortCode)\(liveTranslate.isUsingAppleStreaming ? " ⚡" : "")",
                                "\(store.settings.liveTranslateSourceLanguage.shortCode)→\(store.settings.liveTranslateTargetLanguage.shortCode)\(liveTranslate.isUsingAppleStreaming ? " ⚡" : "")"
                            )
                            : L10n.t("แปลสด / สตรีม", "Live Translate"),
                        systemImage: liveTranslate.isUsingAppleStreaming ? "bolt.horizontal.fill" : "character.book.closed"
                    )
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()

                Button {
                    liveTranscriptNewestFirst.toggle()
                } label: {
                    Label(
                        liveTranscriptNewestFirst ? L10n.t("ใหม่ → เก่า", "Newest First") : L10n.t("เก่า → ใหม่", "Oldest First"),
                        systemImage: liveTranscriptNewestFirst ? "arrow.down.circle" : "arrow.up.circle"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.t("สลับลำดับการแสดงข้อความสด (เก่าไปใหม่ / ใหม่ไปเก่า)", "Toggle live transcript order (Oldest / Newest first)"))

                Button {
                    let all = liveASR.segments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
                    NSPasteboard.general.setString(all, forType: .string)
                    store.lastStatusBanner = L10n.t("คัดลอกข้อความถอดสดทั้งหมดแล้ว", "Copied live transcript")
                } label: {
                    Label(L10n.t("คัดลอก", "Copy"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(liveASR.segments.isEmpty)

                if !isPopoutWindow && selectedMeeting != nil {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            surfaceMode = .library
                        }
                    } label: {
                        Text(L10n.t("ดูคลังบันทึก", "Open Library"))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !liveDigest.catchUpText.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Label(L10n.t("สรุปล่าสุด (Catch-up)", "Latest Catch-up"), systemImage: "bolt.fill")
                                        .font(.subheadline.bold())
                                        .foregroundStyle(WipaTheme.aiInk)
                                    Spacer()
                                    Button { liveDigest.catchUpText = "" } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                Text(liveDigest.catchUpText)
                                    .font(.system(size: 13.5))
                                    .lineSpacing(WipaTheme.thaiLineSpacing)
                                    .textSelection(.enabled)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(WipaTheme.aiSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }

                        if store.settings.meetingLiveMode == .liveCopilot, !liveDigest.digests.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(L10n.t("สรุปประเด็นไหลสด (Rolling Digests)", "Live Rolling Digests"))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(WipaTheme.textSecondary)
                                ForEach(liveDigest.digests) { digest in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(formatDuration(digest.startTime))–\(formatDuration(digest.endTime)) • \(digest.topic)")
                                            .font(.subheadline.bold())
                                        ForEach(digest.keyPoints, id: \.self) { kp in
                                            Text("• \(kp)")
                                                .font(.system(size: 13))
                                                .foregroundStyle(WipaTheme.textSecondary)
                                        }
                                        ForEach(digest.actionItems) { act in
                                            Text("✓ \(act.title)\(act.owner.isEmpty ? "" : " (\(act.owner))")")
                                                .font(.system(size: 13, weight: .medium))
                                                .foregroundStyle(WipaTheme.statusReady)
                                        }
                                    }
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(WipaTheme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WipaTheme.borderHairline, lineWidth: 1))
                                }
                            }
                        }

                        if liveTranslate.isUsingAppleStreaming && !liveTranslate.latestOriginal.isEmpty {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(Color(nsColor: NSColor(hex: 0x10B981)))
                                        .frame(width: 7, height: 7)
                                    Text(L10n.t("กำลังสตรีมสด (~1 วิ)", "Live Streaming (~1s)"))
                                        .font(.caption.bold())
                                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x10B981)))
                                    Spacer()
                                    if store.settings.showLiveSubtitleTiming, let entry = liveTranslate.liveDisplayEntry {
                                        let asrLat = LiveSubtitleEntry.formatLatency(entry.asrLatencyMs)
                                        let trLat = LiveSubtitleEntry.formatLatency(entry.translationLatencyMs)
                                        Text("ASR +\(asrLat) • Trans +\(trLat)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(WipaTheme.textTertiary)
                                    }
                                }
                                Text(liveTranslate.latestOriginal)
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(WipaTheme.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if store.settings.enableLiveMeetingTranslation && !liveTranslate.latestTranslated.isEmpty {
                                    Text(liveTranslate.latestTranslated)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(WipaTheme.prismCobalt)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(12)
                            .background(WipaTheme.prismCobalt.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(WipaTheme.prismCobalt.opacity(0.28), lineWidth: 1)
                            )
                        }

                        if liveASR.segments.isEmpty && liveTranslate.latestOriginal.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "waveform.and.mic")
                                    .font(.system(size: 32))
                                    .foregroundStyle(WipaTheme.prismCobalt.opacity(0.6))
                                Text(L10n.t("กำลังฟังเสียงพูด...", "Listening for speech..."))
                                    .font(.headline)
                                Text(L10n.t("ข้อความถอดเสียงสดจะไหลขึ้นมาอัตโนมัติทุก ~3–6 วินาที (แยกฝั่ง ฉัน / คู่สนทนา ทันที และแยกผู้พูดละเอียดด้วย Pyannote/TitaNet ตอนจบโดยไม่จ่ายซ้ำ)", "Live transcript turns appear every ~3–6 seconds, with full Pyannote/TitaNet speaker alignment at finish with zero duplicate ASR billing."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: 420)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                        } else {
                            let orderedSegments = liveTranscriptNewestFirst
                                ? Array(liveASR.segments.reversed())
                                : liveASR.segments
                            LazyVStack(alignment: .leading, spacing: 10) {
                                ForEach(orderedSegments) { seg in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text(seg.timestamp)
                                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                                            .foregroundStyle(WipaTheme.textTertiary)
                                            .frame(width: 46, alignment: .leading)
                                            .padding(.top, 2)

                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(seg.speaker)
                                                .font(.caption.bold())
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 2)
                                                .background(seg.sourceTrack == "mic" ? WipaTheme.dictationSoft : WipaTheme.meetingsSoft)
                                                .foregroundStyle(seg.sourceTrack == "mic" ? WipaTheme.dictationInk : WipaTheme.meetingsInk)
                                                .clipShape(Capsule())

                                            Text(seg.text)
                                                .font(.system(size: 14.5))
                                                .lineSpacing(WipaTheme.thaiLineSpacing)
                                                .foregroundStyle(WipaTheme.textPrimary)
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)

                                            if let translated = seg.translatedText, !translated.isEmpty {
                                                Text(translated)
                                                    .font(.system(size: 14, weight: .medium))
                                                    .lineSpacing(WipaTheme.thaiLineSpacing)
                                                    .foregroundStyle(WipaTheme.prismCobalt)
                                                    .textSelection(.enabled)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    .padding(.top, 2)
                                            }
                                        }
                                    }
                                    .padding(12)
                                    .background(WipaTheme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
                                    )
                                    .id(seg.id)
                                }
                            }
                        }
                    }
                    .padding(20)
                }
                .onChange(of: liveASR.segments.count) { _, _ in
                    if let lastID = liveASR.segments.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastID, anchor: liveTranscriptNewestFirst ? .top : .bottom)
                        }
                    }
                }
            }

            if store.settings.meetingLiveMode == .liveCopilot {
                Divider()
                HStack(spacing: 8) {
                    TextField(L10n.t("ถาม Wipa จากเนื้อหาที่คุยถึงตอนนี้...", "Ask Wipa about the live meeting..."), text: $liveAskInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            let q = liveAskInput
                            liveAskInput = ""
                            Task { await liveDigest.askLive(question: q, settings: store.settings) }
                        }
                    Button {
                        let q = liveAskInput
                        liveAskInput = ""
                        Task { await liveDigest.askLive(question: q, settings: store.settings) }
                    } label: {
                        Label(L10n.t("ถาม", "Ask"), systemImage: "paperplane.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(liveAskInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || liveDigest.isAskingLive)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
    }

}
