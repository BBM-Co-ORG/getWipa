import SwiftUI
import AppKit

private enum TranscriptSlideThumbCache {
    static let shared: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 40
        return cache
    }()

    static func image(for url: URL) -> NSImage? {
        let key = url.path as NSString
        if let cached = shared.object(forKey: key) {
            return cached
        }
        guard let loaded = NSImage(contentsOf: url) else { return nil }
        shared.setObject(loaded, forKey: key)
        return loaded
    }
}

extension MeetingsView {
    func transcriptTabView(_ meeting: MeetingRecording) -> some View {
        let audioURL = activePlaybackURL(for: meeting)
        let isThisPlaying = isPlayingMeeting(meeting)
        let isTranslating = coordinator.translatingMeetingIDs.contains(meeting.id)
        let hasTranslation = meeting.transcript.contains { ($0.translatedText ?? "").isEmpty == false }

        let activeSegment: TranscriptSegment? = {
            guard isThisPlaying, !meeting.transcript.isEmpty else { return nil }
            let currentTime = recorder.playbackCurrentTime + 0.05
            var matched: TranscriptSegment?
            var matchedStart: TimeInterval = -1
            for seg in meeting.transcript {
                let start = TranscriptRangeHelper.segmentStartTime(seg)
                if start <= currentTime && start >= matchedStart {
                    matchedStart = start
                    matched = seg
                }
            }
            return matched ?? meeting.transcript.first
        }()
        let activeSegmentID = activeSegment?.id

        let activeSlide: MeetingSlideSnapshot? = {
            guard isThisPlaying, !meeting.slides.isEmpty else { return nil }
            let t = recorder.playbackCurrentTime + 0.25
            return meeting.slides.last(where: { $0.timestamp <= t }) ?? meeting.slides.first
        }()

        var uniqueSpeakers: [String] = []
        var seenSpeakers = Set<String>()
        var voiceprintMatchedSpeakers = Set<String>()
        for seg in meeting.transcript {
            if !seg.speaker.isEmpty {
                if seenSpeakers.insert(seg.speaker).inserted {
                    uniqueSpeakers.append(seg.speaker)
                }
                if seg.isVoiceprintMatched == true {
                    voiceprintMatchedSpeakers.insert(seg.speaker)
                }
            }
        }

        return VStack(spacing: 0) {
            if let slide = activeSlide {
                let slideImgURL = store.slideURL(for: slide.imageFileName)
                HStack(spacing: 12) {
                    if let nsImg = TranscriptSlideThumbCache.image(for: slideImgURL) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 112, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
                            )
                            .onTapGesture { NSWorkspace.shared.open(slideImgURL) }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            WipaPillBadge(
                                text: L10n.t("ภาพประกอบ • \(formatDuration(slide.timestamp))", "Slide • \(formatDuration(slide.timestamp))"),
                                icon: "photo.fill",
                                ink: WipaTheme.aiInk,
                                tint: WipaTheme.aiSoft
                            )
                            if !slide.caption.isEmpty {
                                Text(slide.caption)
                                    .font(.caption)
                                    .foregroundStyle(WipaTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        if !slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines))
                                .font(.caption2)
                                .foregroundStyle(WipaTheme.textTertiary)
                                .lineLimit(2)
                        }
                    }
                    Spacer()
                    Button(L10n.t("ดูสไลด์ทั้งหมด", "All Slides")) {
                        detailTab = .slides
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(WipaTheme.elevated)
                Divider()
            }

            ScrollViewReader { scrollProxy in
                if let playingSeg = activeSegment {
                    HStack(spacing: 10) {
                        HStack(spacing: 5) {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text(playingSeg.timestamp)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(WipaTheme.meetingsInk)
                        .clipShape(Capsule())

                        Text(playingSeg.speaker)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.meetingsInk)
                            .lineLimit(1)

                        Text(playingSeg.text)
                            .font(.system(size: 12))
                            .foregroundStyle(WipaTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 6)

                        Button {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                scrollProxy.scrollTo(playingSeg.id, anchor: .center)
                            }
                        } label: {
                            Label(L10n.t("ไปที่ท่อนนี้", "Jump to Playing"), systemImage: "scope")
                                .font(.caption2.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(WipaTheme.meetingsSoft.opacity(0.65))
                    Divider()
                }

                HStack(spacing: 8) {
                    Text(L10n.t("คำถอดเสียง (\(meeting.transcript.count) ช่วง)", "Transcript (\(meeting.transcript.count) segments)"))
                        .font(.headline)

                    Spacer()

                    if !meeting.transcript.isEmpty {
                        Button {
                            isSelectingTranscriptSegments.toggle()
                            if !isSelectingTranscriptSegments {
                                selectedTranscriptSegmentIDs.removeAll()
                                lastClickedTranscriptSegmentID = nil
                                selectionBaseTranscriptSegmentIDs.removeAll()
                            }
                        } label: {
                            Label(
                                isSelectingTranscriptSegments
                                    ? L10n.t("เสร็จสิ้น", "Done")
                                    : L10n.t("เลือกหลายท่อน", "Select"),
                                systemImage: isSelectingTranscriptSegments ? "checkmark.circle.fill" : "checklist"
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .help(L10n.t("เลือกหลายท่อนเพื่อลบหรือถอดเสียงใหม่พร้อมกัน (กด Shift+คลิก เพื่อเลือกเป็นช่วง)", "Select multiple segments to delete or re-transcribe (Shift+Click to select a range)"))
                    }

                    // Translate menu
                    let translateReadiness = WipaReadinessService.shared.meetingLLMReadiness
                    let translateChars = meeting.transcript.reduce(0) { $0 + $1.text.count }
                    let translateEst = AIUsageTracker.shared.estimateMeetingActionCostLabel(
                        inputChars: translateChars,
                        estimatedOutputTokens: max(200, Int(ceil(Double(translateChars) / 3.0))),
                        settings: store.settings
                    )
                    Menu {
                        Text(L10n.t("ประมาณการค่า API: \(translateEst)", "Est. API cost: \(translateEst)"))
                        Divider()
                        Button {
                            Task { await coordinator.translateMeetingTranscript(meetingID: meeting.id, targetLanguageCode: "th") }
                        } label: {
                            Label(L10n.t("แปลเป็นภาษาไทย", "Translate to Thai"), systemImage: "character.bubble")
                        }
                        Button {
                            Task { await coordinator.translateMeetingTranscript(meetingID: meeting.id, targetLanguageCode: "en") }
                        } label: {
                            Label("Translate to English", systemImage: "character.bubble")
                        }
                        if hasTranslation {
                            Divider()
                            ForEach(TranscriptDisplayMode.allCases) { mode in
                                Button {
                                    transcriptDisplayMode = mode
                                } label: {
                                    if transcriptDisplayMode == mode {
                                        Label(mode.title, systemImage: "checkmark")
                                    } else {
                                        Text(mode.title)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if isTranslating {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "translate")
                            }
                            Text(isTranslating ? L10n.t("กำลังแปล...", "Translating...") : L10n.t("แปลภาษา", "Translate"))
                        }
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(meeting.transcript.isEmpty || isTranslating || !translateReadiness.isReady)
                    .opacity(translateReadiness.isReady ? 1.0 : 0.5)
                    .help(translateReadiness.reason ?? L10n.t("แปลคำถอดเสียงเป็นภาษาไทยหรืออังกฤษ (ประมาณการ: \(translateEst))", "Translate transcript to Thai or English (est.: \(translateEst))"))

                    // Re-transcribe & Pre-process popover button
                    let isRetranscribingRange = coordinator.retranscribingRangeMeetingIDs.contains(meeting.id)
                    Button {
                        retranscribeVoiceIsolation = store.settings.voiceIsolationForMeetings
                        retranscribeLanguage = store.settings.language
                        let playhead = isThisPlaying ? recorder.playbackCurrentTime : 0
                        let totalDur = max(meeting.durationSeconds, 1)
                        let defaultStart = max(0, min(playhead, max(0, totalDur - 1)))
                        let defaultEnd = min(totalDur, defaultStart + 60)
                        retranscribeRangeStartText = TranscriptRangeHelper.formatTimestamp(defaultStart)
                        retranscribeRangeEndText = TranscriptRangeHelper.formatTimestamp(defaultEnd)
                        showRetranscribePopover.toggle()
                    } label: {
                        if isRetranscribingRange {
                            HStack(spacing: 5) {
                                ProgressView().controlSize(.mini)
                                Text(L10n.t("กำลังถอดช่วง...", "Re-transcribing..."))
                            }
                        } else {
                            Label(L10n.t("ถอดเสียงใหม่", "Re-transcribe"), systemImage: "waveform.badge.magnifyingglass")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                    .disabled(audioURL == nil || meeting.isProcessing || isRetranscribingRange)
                    .popover(isPresented: $showRetranscribePopover, arrowEdge: .bottom) {
                        retranscribePopoverContent(meeting: meeting)
                    }
                    .help(L10n.t("ถอดเสียงใหม่ทั้งไฟล์หรือเฉพาะช่วงเวลา เลือกภาษา / โมเดล หรือเปิด Voice Isolation ได้", "Re-transcribe full audio or a specific time range with engine, language, or Voice Isolation"))

                    Button {
                        NSPasteboard.general.clearContents()
                        let copied: String = {
                            if hasTranslation && transcriptDisplayMode == .translated {
                                return meeting.transcript.map { "[\($0.timestamp)] \($0.speaker): \($0.translatedText ?? $0.text)" }.joined(separator: "\n")
                            }
                            return meeting.fullTranscriptText
                        }()
                        NSPasteboard.general.setString(copied, forType: .string)
                    } label: {
                        Label(L10n.t("คัดลอกทั้งหมด", "Copy All"), systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(WipaTheme.canvas)
                Divider()

                if isSelectingTranscriptSegments {
                    transcriptSelectionActionBar(meeting: meeting)
                    Divider()
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {

                        // Quick speaker diarization status & toggle bar
                        HStack(spacing: 8) {
                            Toggle(isOn: $store.settings.enableSpeakerDiarization) {
                                HStack(spacing: 4) {
                                    Image(systemName: "person.2.wave.2")
                                        .font(.system(size: 11))
                                        .foregroundStyle(store.settings.enableSpeakerDiarization ? WipaTheme.meetingsInk : WipaTheme.textTertiary)
                                    Text(L10n.t("แยกผู้พูดอัตโนมัติ (Diarization)", "Speaker Separation (Diarization)"))
                                        .font(.caption)
                                }
                            }
                            .toggleStyle(.checkbox)
                            .help(L10n.t("เปิด/ปิดการแยกผู้พูดอัตโนมัติด้วยโทนเสียง (Pyannote + TitaNet)", "Toggle offline voiceprint speaker separation"))

                            if store.settings.enableSpeakerDiarization {
                                Text(openThai.diarizationReady
                                     ? L10n.t("พร้อมใช้งาน", "Ready")
                                     : L10n.t("ยังไม่พบโมเดล", "Models missing"))
                                    .font(.caption2)
                                    .foregroundStyle(openThai.diarizationReady ? WipaTheme.statusReady : WipaTheme.agentIcon)

                                if openThai.voiceprintsReady {
                                    Button {
                                        store.openSettings(tab: .library, librarySubTab: .voiceprints)
                                    } label: {
                                        WipaPillBadge(
                                            text: openThai.voiceprints.isEmpty
                                                ? L10n.t("จัดการ Voiceprints", "Manage Voiceprints")
                                                : L10n.t("จำเสียงแล้ว \(openThai.voiceprints.count) คน", "\(openThai.voiceprints.count) Voiceprints"),
                                            icon: "waveform.badge.checkmark",
                                            ink: WipaTheme.aiInk,
                                            tint: WipaTheme.aiSoft
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .help(L10n.t("เปิดคลังข้อมูล Voiceprint Profiles ใน Settings", "Open Voiceprint Profiles in Settings → Library"))
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(WipaTheme.subtle.opacity(0.6))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        if let banner = voiceprintEnrollBanner {
                            HStack(spacing: 6) {
                                Image(systemName: "waveform.badge.checkmark")
                                    .foregroundStyle(WipaTheme.statusReady)
                                Text(banner)
                                    .font(.caption)
                                    .foregroundStyle(WipaTheme.textPrimary)
                                Spacer()
                                Button {
                                    voiceprintEnrollBanner = nil
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption2)
                                        .foregroundStyle(WipaTheme.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(WipaTheme.statusReady.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }

                        if !uniqueSpeakers.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    Text(L10n.t("ผู้พูด (คลิกเพื่อเปลี่ยนชื่อ & จำเสียง):", "Speakers (click to rename & save voiceprint):"))
                                        .font(.caption2)
                                        .foregroundStyle(WipaTheme.textTertiary)
                                    ForEach(uniqueSpeakers, id: \.self) { speaker in
                                        let isKnownVP = voiceprintMatchedSpeakers.contains(speaker)
                                            || openThai.voiceprints.contains(where: { $0.name.caseInsensitiveCompare(speaker) == .orderedSame })
                                        Button {
                                            speakerToRename = speaker
                                            speakerRenameDraft = speaker
                                            saveVoiceprintOnRename = audioURL != nil && openThai.voiceprintsReady
                                            Task { _ = await openThai.fetchVoiceprints(baseURL: store.settings.openThaiASRBaseURL) }
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: isKnownVP ? "person.wave.2.fill" : "person.fill")
                                                    .font(.system(size: 10))
                                                Text(speaker)
                                                    .font(.system(size: 11, weight: .semibold))
                                                Image(systemName: "pencil")
                                                    .font(.system(size: 9))
                                                    .opacity(0.75)
                                            }
                                            .foregroundStyle(isKnownVP ? WipaTheme.aiInk : WipaTheme.meetingsInk)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(isKnownVP ? WipaTheme.aiSoft : WipaTheme.meetingsSoft)
                                            .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                        .help(L10n.t("คลิกเพื่อตั้งชื่อจริงและจำเสียง (Voiceprint) ให้ \"\(speaker)\"", "Click to rename and save Voiceprint Profile for \"\(speaker)\""))
                                    }
                                }
                            }
                        }

                        if meeting.transcript.isEmpty {
                            Text(meeting.fullTranscriptText.isEmpty ? L10n.t("ไม่มีข้อความถอดเสียง", "No transcript available") : meeting.fullTranscriptText)
                                .textSelection(.enabled)
                        } else {
                            ForEach(meeting.transcript) { seg in
                                let seekSeconds = TranscriptRangeHelper.segmentStartTime(seg)
                                let isActive = seg.id == activeSegmentID
                                let isSelected = isSelectingTranscriptSegments && selectedTranscriptSegmentIDs.contains(seg.id)
                                HStack(alignment: .top, spacing: 14) {
                                    if isSelectingTranscriptSegments {
                                        Button {
                                            toggleTranscriptSegmentSelection(seg.id, in: meeting.transcript)
                                        } label: {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 16))
                                                .foregroundStyle(isSelected ? WipaTheme.meetingsInk : WipaTheme.textTertiary)
                                                .frame(width: 22, height: 22)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.top, 1)
                                    }

                                    Button {
                                        if let audioURL {
                                            recorder.playAndSeek(url: audioURL, to: seekSeconds)
                                        }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: isActive ? "speaker.wave.2.fill" : "play.fill")
                                                .font(.system(size: 8))
                                            Text(seg.timestamp)
                                                .font(.system(size: 11.5, design: .monospaced))
                                                .monospacedDigit()
                                                .lineLimit(1)
                                        }
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(isActive ? Color.white : WipaTheme.dictationInk)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(isActive ? WipaTheme.meetingsInk : WipaTheme.dictationSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(audioURL == nil)
                                    .frame(minWidth: 70, alignment: .leading)
                                    .padding(.top, 1)
                                    .help(L10n.t("คลิกเพื่อฟังเสียงตั้งแต่นาทีที่ \(seg.timestamp)", "Click to play audio from \(seg.timestamp)"))

                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack(spacing: 8) {
                                            Button {
                                                speakerToRename = seg.speaker
                                                speakerRenameDraft = seg.speaker
                                                saveVoiceprintOnRename = audioURL != nil && openThai.voiceprintsReady
                                                Task { _ = await openThai.fetchVoiceprints(baseURL: store.settings.openThaiASRBaseURL) }
                                            } label: {
                                                HStack(spacing: 4) {
                                                    if seg.isVoiceprintMatched == true {
                                                        Image(systemName: "waveform.badge.checkmark")
                                                            .font(.system(size: 10))
                                                            .foregroundStyle(WipaTheme.aiInk)
                                                    }
                                                    Text(seg.speaker)
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .foregroundStyle(seg.isVoiceprintMatched == true ? WipaTheme.aiInk : WipaTheme.meetingsInk)
                                                    Image(systemName: "pencil")
                                                        .font(.system(size: 9))
                                                        .foregroundStyle(WipaTheme.textTertiary)
                                                }
                                            }
                                            .buttonStyle(.plain)
                                            .help(L10n.t("คลิกเพื่อเปลี่ยนชื่อผู้พูดนี้ทั้งการประชุม", "Click to rename this speaker across the meeting"))

                                            if seg.isHighlighted {
                                                WipaPillBadge(
                                                    text: L10n.t("ไฮไลต์", "Highlight"),
                                                    icon: "star.fill",
                                                    ink: WipaTheme.agentInk,
                                                    tint: WipaTheme.agentSoft
                                                )
                                            }

                                            Spacer(minLength: 4)

                                            if coordinator.retranscribingSegmentIDs.contains(seg.id) {
                                                HStack(spacing: 4) {
                                                    ProgressView().controlSize(.mini)
                                                    Text(L10n.t("กำลังถอดใหม่...", "Re-transcribing..."))
                                                        .font(.caption2)
                                                        .foregroundStyle(WipaTheme.textTertiary)
                                                }
                                            } else if audioURL != nil {
                                                Button {
                                                    let range = TranscriptRangeHelper.segmentTimeRange(
                                                        for: seg,
                                                        in: meeting.transcript,
                                                        totalDuration: meeting.durationSeconds
                                                    )
                                                    retranscribeVoiceIsolation = store.settings.voiceIsolationForMeetings
                                                    retranscribeLanguage = store.settings.language
                                                    segmentRetranscribeStartText = TranscriptRangeHelper.formatTimestamp(range.start)
                                                    segmentRetranscribeEndText = TranscriptRangeHelper.formatTimestamp(range.end)
                                                    segmentToRetranscribeID = seg.id
                                                } label: {
                                                    Image(systemName: "arrow.clockwise")
                                                        .font(.system(size: 11, weight: .medium))
                                                        .foregroundStyle(WipaTheme.textTertiary)
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 3)
                                                        .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(meeting.isProcessing)
                                                .help(L10n.t("ถอดเสียงท่อนนี้ใหม่", "Re-transcribe this segment"))
                                                .popover(
                                                    isPresented: Binding(
                                                        get: { segmentToRetranscribeID == seg.id },
                                                        set: { if !$0 && segmentToRetranscribeID == seg.id { segmentToRetranscribeID = nil } }
                                                    ),
                                                    arrowEdge: .trailing
                                                ) {
                                                    segmentRetranscribePopoverContent(meeting: meeting, segment: seg)
                                                }
                                            }
                                        }

                                        Group {
                                            if let translated = seg.translatedText, !translated.isEmpty {
                                                if transcriptDisplayMode == .translated {
                                                    Text(translated)
                                                        .wipaReadingBody()
                                                        .textSelection(.enabled)
                                                } else if transcriptDisplayMode == .bilingual {
                                                    Text(seg.text)
                                                        .wipaReadingBody()
                                                        .textSelection(.enabled)
                                                    Text(translated)
                                                        .font(.system(size: 13))
                                                        .foregroundStyle(WipaTheme.dictationInk)
                                                        .padding(.top, 2)
                                                        .textSelection(.enabled)
                                                } else {
                                                    Text(seg.text)
                                                        .wipaReadingBody()
                                                        .textSelection(.enabled)
                                                }
                                            } else {
                                                Text(seg.text)
                                                    .wipaReadingBody()
                                                    .textSelection(.enabled)
                                            }
                                        }
                                        .allowsHitTesting(!isSelectingTranscriptSegments)
                                    }
                                }
                                .id(seg.id)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    isSelected
                                        ? WipaTheme.aiSoft.opacity(0.75)
                                        : (isActive ? WipaTheme.meetingsSoft : (seg.isHighlighted ? WipaTheme.agentSoft : WipaTheme.surface))
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            isSelected
                                                ? WipaTheme.aiInk.opacity(0.75)
                                                : (isActive ? WipaTheme.meetingsInk.opacity(0.65) : WipaTheme.borderHairline),
                                            lineWidth: (isSelected || isActive) ? 1.5 : 1
                                        )
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .onTapGesture {
                                    if isSelectingTranscriptSegments {
                                        toggleTranscriptSegmentSelection(seg.id, in: meeting.transcript)
                                    }
                                }
                                .animation(.easeInOut(duration: 0.18), value: isActive)
                            }
                        }
                    }
                    .padding(20)
                }
                .onAppear {
                    guard let targetID = activeSegmentID else { return }
                    DispatchQueue.main.async {
                        scrollProxy.scrollTo(targetID, anchor: .center)
                    }
                }
                .onChange(of: meeting.id) { _, _ in
                    selectedTranscriptSegmentIDs.removeAll()
                    lastClickedTranscriptSegmentID = nil
                    selectionBaseTranscriptSegmentIDs.removeAll()
                    isSelectingTranscriptSegments = false
                    guard let targetID = activeSegmentID else { return }
                    DispatchQueue.main.async {
                        scrollProxy.scrollTo(targetID, anchor: .center)
                    }
                }
                .onChange(of: activeSegmentID) { _, newID in
                    guard let newID else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        scrollProxy.scrollTo(newID, anchor: .center)
                    }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { speakerToRename != nil },
            set: { if !$0 { speakerToRename = nil } }
        )) {
            speakerRenameSheet(meeting: meeting, fallbackAudioURL: audioURL)
        }
    }

    @ViewBuilder
    private func speakerRenameSheet(meeting: MeetingRecording, fallbackAudioURL: URL?) -> some View {
        let oldName = speakerToRename ?? ""
        let canEnroll = fallbackAudioURL != nil && openThai.voiceprintsReady

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "person.wave.2.fill")
                    .foregroundStyle(WipaTheme.meetingsInk)
                Text(L10n.t("เปลี่ยนชื่อผู้พูด & จำลายนิ้วมือเสียง", "Rename Speaker & Save Voiceprint"))
                    .font(.headline)
                Spacer()
            }

            Text(L10n.t(
                "เปลี่ยนชื่อ \"\(oldName)\" ในคำถอดเสียงและสรุปทั้งหมดของการประชุมนี้",
                "Replace \"\(oldName)\" throughout the transcript and summary of this meeting."
            ))
            .font(.caption)
            .foregroundStyle(WipaTheme.textSecondary)

            TextField(L10n.t("ชื่อจริง เช่น พี่ต้น / คุณมิน", "Real name e.g. Alex / Min"), text: $speakerRenameDraft)
                .textFieldStyle(.roundedBorder)

            if !openThai.voiceprints.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("หรือเลือกจาก Voiceprint Profiles ที่บันทึกไว้:", "Or pick from saved Voiceprint Profiles:"))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textTertiary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(openThai.voiceprints) { vp in
                                Button {
                                    speakerRenameDraft = vp.name
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "waveform")
                                            .font(.system(size: 9))
                                        Text(vp.name)
                                            .font(.caption)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(speakerRenameDraft == vp.name ? WipaTheme.aiSoft : WipaTheme.subtle)
                                    .foregroundStyle(speakerRenameDraft == vp.name ? WipaTheme.aiInk : WipaTheme.textPrimary)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            Toggle(isOn: $saveVoiceprintOnRename) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("จำเสียงนี้เป็น Voiceprint Profile", "Save Voiceprint Profile for this speaker"))
                        .font(.caption.bold())
                    Text(
                        canEnroll
                            ? L10n.t("ครั้งหน้าจะได้ชื่อนี้อัตโนมัติเมื่อถอดเสียงประชุมใหม่ (เก็บเฉพาะ vector ในเครื่อง)", "Auto-label this voice in future meetings (stored locally as voice vector only)")
                            : L10n.t("ต้องเปิด Local OpenThai ASR Server และมีไฟล์เสียงจึงจะจำเสียงได้", "Requires Local OpenThai ASR Server and saved meeting audio")
                    )
                    .font(.caption2)
                    .foregroundStyle(WipaTheme.textTertiary)
                }
            }
            .toggleStyle(.checkbox)
            .disabled(!canEnroll)

            HStack {
                Spacer()
                Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {
                    speakerToRename = nil
                }
                Button {
                    let targetOld = oldName
                    let targetNew = speakerRenameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    let shouldEnroll = saveVoiceprintOnRename && canEnroll
                    guard !targetNew.isEmpty else { return }

                    // Collect speaker's audio spans BEFORE renaming
                    let spans = extractTimeSpans(for: targetOld, in: meeting)
                    let enrollAudioURL = preferredAudioURL(for: targetOld, in: meeting, fallback: fallbackAudioURL)

                    store.renameSpeaker(in: meeting.id, from: targetOld, to: targetNew)
                    speakerToRename = nil

                    if shouldEnroll, let enrollAudioURL, !spans.isEmpty {
                        isEnrollingVoiceprint = true
                        Task {
                            defer { isEnrollingVoiceprint = false }
                            do {
                                let vp = try await openThai.enrollVoiceprint(
                                    audioURL: enrollAudioURL,
                                    name: targetNew,
                                    segments: spans,
                                    baseURL: store.settings.openThaiASRBaseURL
                                )
                                voiceprintEnrollBanner = L10n.t(
                                    "บันทึก Voiceprint ของ \"\(vp.name)\" แล้ว (\(vp.sampleCount) ตัวอย่าง)",
                                    "Saved Voiceprint for \"\(vp.name)\" (\(vp.sampleCount) samples)"
                                )
                            } catch {
                                voiceprintEnrollBanner = L10n.t(
                                    "เปลี่ยนชื่อแล้ว แต่บันทึก Voiceprint ไม่สำเร็จ: \(error.localizedDescription)",
                                    "Renamed, but voiceprint enrollment failed: \(error.localizedDescription)"
                                )
                            }
                        }
                    }
                } label: {
                    Text(L10n.t("บันทึก", "Save"))
                }
                .buttonStyle(.borderedProminent)
                .disabled(speakerRenameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func preferredAudioURL(for speaker: String, in meeting: MeetingRecording, fallback: URL?) -> URL? {
        if speaker == "คุณ (ไมค์)", let micFile = meeting.micAudioFileName {
            let url = store.audioURL(for: micFile)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        if speaker != "คุณ (ไมค์)", let sysFile = meeting.systemAudioFileName {
            let url = store.audioURL(for: sysFile)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return fallback
    }

    private func extractTimeSpans(for speaker: String, in meeting: MeetingRecording) -> [OpenThaiStreamingService.VoiceprintTimeSpan] {
        var spans: [OpenThaiStreamingService.VoiceprintTimeSpan] = []
        let segs = meeting.transcript
        for (idx, seg) in segs.enumerated() where seg.speaker == speaker {
            if let s = seg.startTime, let e = seg.endTime, e > s + 0.5 {
                spans.append(.init(start: s, end: e))
            } else {
                let s = parseTimestampSeconds(seg.timestamp)
                let nextStart: Double = {
                    if idx + 1 < segs.count {
                        let ns = parseTimestampSeconds(segs[idx + 1].timestamp)
                        if ns > s + 0.5 { return min(ns, s + 10.0) }
                    }
                    return min(meeting.durationSeconds > 0 ? meeting.durationSeconds : s + 6.0, s + 6.0)
                }()
                if nextStart > s + 0.5 {
                    spans.append(.init(start: s, end: nextStart))
                }
            }
        }
        return spans
    }

    private func retranscribePopoverContent(meeting: MeetingRecording) -> some View {
        let parsedStart = TranscriptRangeHelper.parseTimestamp(retranscribeRangeStartText)
        let parsedEnd = TranscriptRangeHelper.parseTimestamp(retranscribeRangeEndText)
        let isRangeValid: Bool = {
            guard retranscribeScope == .range else { return true }
            guard let s = parsedStart, let e = parsedEnd else { return false }
            return e - s >= 0.2
        }()

        return VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("ถอดเสียง & ประมวลผลใหม่", "Re-transcribe & Re-process"))
                .font(.headline)

            Picker(L10n.t("ขอบเขต", "Scope"), selection: $retranscribeScope) {
                ForEach(RetranscribeScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .pickerStyle(.segmented)

            if retranscribeScope == .range {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.t("เริ่ม (MM:SS)", "Start (MM:SS)"))
                                .font(.caption2)
                                .foregroundStyle(WipaTheme.textSecondary)
                            TextField("00:00", text: $retranscribeRangeStartText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 96)
                        }
                        Text("–")
                            .foregroundStyle(WipaTheme.textTertiary)
                            .padding(.top, 14)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.t("สิ้นสุด (MM:SS)", "End (MM:SS)"))
                                .font(.caption2)
                                .foregroundStyle(WipaTheme.textSecondary)
                            TextField("01:00", text: $retranscribeRangeEndText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 96)
                        }
                        Spacer()
                        Button(L10n.t("จุดที่เล่นอยู่", "At Playhead")) {
                            let cur = max(0, recorder.playbackCurrentTime)
                            let end = min(max(meeting.durationSeconds, cur + 1), cur + 60)
                            retranscribeRangeStartText = TranscriptRangeHelper.formatTimestamp(cur)
                            retranscribeRangeEndText = TranscriptRangeHelper.formatTimestamp(end)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .padding(.top, 14)
                    }

                    Text(
                        isRangeValid
                            ? L10n.t(
                                "ความยาวไฟล์รวม \(formatDuration(meeting.durationSeconds)) • แทนที่ข้อความเฉพาะช่วงนี้โดยไม่ลบสรุปเดิม",
                                "Total duration \(formatDuration(meeting.durationSeconds)) • Replaces only this range without overwriting summary"
                            )
                            : L10n.t(
                                "กรุณาระบุเวลาเริ่ม–สิ้นสุดให้ถูกต้อง (เช่น 03:00 ถึง 04:30)",
                                "Enter a valid start and end time (e.g. 03:00 to 04:30)"
                            )
                    )
                    .font(.caption2)
                    .foregroundStyle(isRangeValid ? WipaTheme.textTertiary : Color.orange)
                }
            }

            Picker(L10n.t("โมเดลถอดเสียง", "Engine"), selection: $retranscribeMode) {
                ForEach(MeetingTranscriptionMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            Picker(L10n.t("ภาษาของเสียง", "Audio Language"), selection: $retranscribeLanguage) {
                ForEach(SpeechLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }

            Toggle(isOn: $retranscribeVoiceIsolation) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("แยกเฉพาะเสียงพูด (Voice Isolation)", "Isolate Speech (Voice Isolation)"))
                        .font(.callout.weight(.medium))
                    Text(L10n.t("ตัดเสียงเพลงประกอบ / เสียงรบกวนด้วย macOS ก่อนถอดเสียง (ไฟล์ต้นฉบับไม่เปลี่ยน)", "Strip background music & noise via macOS before transcribing (original preserved)"))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textSecondary)
                }
            }
            .toggleStyle(.checkbox)

            HStack {
                Spacer()
                Button(L10n.t("ยกเลิก", "Cancel")) {
                    showRetranscribePopover = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(
                    retranscribeScope == .range
                        ? L10n.t("ถอดเสียงช่วงนี้ใหม่", "Re-transcribe Range")
                        : L10n.t("เริ่มถอดเสียงใหม่", "Start Re-transcribe")
                ) {
                    let tpl = meeting.summary?.templateUsed ?? coordinator.draftMeetingTemplate
                    showRetranscribePopover = false
                    if retranscribeScope == .range, let s = parsedStart, let e = parsedEnd {
                        Task {
                            await coordinator.retranscribeMeetingRange(
                                meetingID: meeting.id,
                                targetSegmentID: nil,
                                startTime: s,
                                endTime: e,
                                transcriptionMode: retranscribeMode,
                                languageOverride: retranscribeLanguage,
                                useVoiceIsolation: retranscribeVoiceIsolation
                            )
                        }
                    } else {
                        Task {
                            await coordinator.processMeeting(
                                meetingID: meeting.id,
                                template: tpl,
                                transcriptionMode: retranscribeMode,
                                languageOverride: retranscribeLanguage,
                                useVoiceIsolation: retranscribeVoiceIsolation
                            )
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.meetingsInk)
                .controlSize(.small)
                .disabled(!isRangeValid)
            }
        }
        .padding(16)
        .frame(width: 390)
    }

    private func segmentRetranscribePopoverContent(meeting: MeetingRecording, segment: TranscriptSegment) -> some View {
        let parsedStart = TranscriptRangeHelper.parseTimestamp(segmentRetranscribeStartText)
        let parsedEnd = TranscriptRangeHelper.parseTimestamp(segmentRetranscribeEndText)
        let isRangeValid: Bool = {
            guard let s = parsedStart, let e = parsedEnd else { return false }
            return e - s >= 0.2
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(WipaTheme.meetingsInk)
                Text(L10n.t("ถอดเสียงท่อนนี้ใหม่", "Re-transcribe Segment"))
                    .font(.headline)
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("เริ่ม", "Start"))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textSecondary)
                    TextField("00:00", text: $segmentRetranscribeStartText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 90)
                }
                Text("–")
                    .foregroundStyle(WipaTheme.textTertiary)
                    .padding(.top, 14)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t("สิ้นสุด", "End"))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textSecondary)
                    TextField("00:15", text: $segmentRetranscribeEndText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 90)
                }
                Spacer()
            }

            if !isRangeValid {
                Text(L10n.t("กรุณาระบุเวลาเริ่ม–สิ้นสุดให้ถูกต้อง", "Enter a valid start and end time"))
                    .font(.caption2)
                    .foregroundStyle(Color.orange)
            }

            Picker(L10n.t("โมเดลถอดเสียง", "Engine"), selection: $retranscribeMode) {
                ForEach(MeetingTranscriptionMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            Picker(L10n.t("ภาษาของเสียง", "Audio Language"), selection: $retranscribeLanguage) {
                ForEach(SpeechLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }

            Toggle(isOn: $retranscribeVoiceIsolation) {
                Text(L10n.t("แยกเฉพาะเสียงพูด (Voice Isolation)", "Isolate Speech (Voice Isolation)"))
                    .font(.caption)
            }
            .toggleStyle(.checkbox)

            HStack {
                Spacer()
                Button(L10n.t("ยกเลิก", "Cancel")) {
                    segmentToRetranscribeID = nil
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(L10n.t("ถอดท่อนนี้ใหม่", "Re-transcribe")) {
                    guard let s = parsedStart, let e = parsedEnd else { return }
                    segmentToRetranscribeID = nil
                    Task {
                        await coordinator.retranscribeMeetingRange(
                            meetingID: meeting.id,
                            targetSegmentID: segment.id,
                            startTime: s,
                            endTime: e,
                            transcriptionMode: retranscribeMode,
                            languageOverride: retranscribeLanguage,
                            useVoiceIsolation: retranscribeVoiceIsolation
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.meetingsInk)
                .controlSize(.small)
                .disabled(!isRangeValid)
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private func toggleTranscriptSegmentSelection(_ segmentID: UUID, in segments: [TranscriptSegment]) {
        let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        let isShiftPressed = flags.contains(.shift) || NSEvent.modifierFlags.contains(.shift)
        TranscriptRangeHelper.applySelection(
            clickedID: segmentID,
            isShiftPressed: isShiftPressed,
            in: segments,
            selectedIDs: &selectedTranscriptSegmentIDs,
            anchorID: &lastClickedTranscriptSegmentID,
            baseSelection: &selectionBaseTranscriptSegmentIDs
        )
    }

    private func selectFromFirstSelectedToEnd(in segments: [TranscriptSegment]) {
        guard let firstIdx = segments.firstIndex(where: { selectedTranscriptSegmentIDs.contains($0.id) }) else { return }
        if lastClickedTranscriptSegmentID == nil {
            lastClickedTranscriptSegmentID = segments[firstIdx].id
        }
        for idx in firstIdx..<segments.count {
            selectedTranscriptSegmentIDs.insert(segments[idx].id)
        }
        selectionBaseTranscriptSegmentIDs = selectedTranscriptSegmentIDs
    }

    private func clearTranscriptSelection() {
        selectedTranscriptSegmentIDs.removeAll()
        lastClickedTranscriptSegmentID = nil
        selectionBaseTranscriptSegmentIDs.removeAll()
    }

    private func transcriptSelectionActionBar(meeting: MeetingRecording) -> some View {
        let selectedCount = selectedTranscriptSegmentIDs.count
        let totalCount = meeting.transcript.count
        let allSelected = totalCount > 0 && selectedCount >= totalCount
        let isBusy = meeting.isProcessing || coordinator.retranscribingRangeMeetingIDs.contains(meeting.id)

        return HStack(spacing: 8) {
            WipaPillBadge(
                text: L10n.t("เลือกแล้ว \(selectedCount) ท่อน", "\(selectedCount) selected"),
                icon: "checkmark.circle.fill",
                ink: WipaTheme.aiInk,
                tint: WipaTheme.aiSoft
            )

            Button(L10n.t("เลือกทั้งหมด", "Select All")) {
                selectedTranscriptSegmentIDs = Set(meeting.transcript.map(\.id))
                lastClickedTranscriptSegmentID = meeting.transcript.first?.id
                selectionBaseTranscriptSegmentIDs = selectedTranscriptSegmentIDs
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(allSelected || totalCount == 0)

            Button(L10n.t("ยกเลิกที่เลือก", "Unselect")) {
                clearTranscriptSelection()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(selectedCount == 0)
            .help(L10n.t("ยกเลิกการเลือกทั้งหมด", "Clear all selected segments"))

            Button(L10n.t("เลือกถึงท้าย", "Select to End")) {
                selectFromFirstSelectedToEnd(in: meeting.transcript)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(selectedCount == 0)
            .help(L10n.t("เลือกตั้งแต่ท่อนแรกที่เลือกไว้ไปจนจบไฟล์ (เหมาะสำหรับลบช่วงเงียบท้ายคลิป)", "Select from the first selected segment through the end of the transcript"))

            Text(L10n.t("Shift+คลิก เพิ่ม/ลดช่วง", "Shift+Click to adjust range"))
                .font(.caption2)
                .foregroundStyle(WipaTheme.textTertiary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                retranscribeVoiceIsolation = store.settings.voiceIsolationForMeetings
                retranscribeLanguage = store.settings.language
                showBatchRetranscribePopover = true
            } label: {
                Label(L10n.t("ถอดเสียงใหม่", "Re-transcribe"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(selectedCount == 0 || activePlaybackURL(for: meeting) == nil || isBusy)
            .popover(isPresented: $showBatchRetranscribePopover, arrowEdge: .bottom) {
                batchRetranscribePopoverContent(meeting: meeting)
            }

            Button(role: .destructive) {
                showConfirmDeleteSegments = true
            } label: {
                Label(L10n.t("ลบ (\(selectedCount))", "Delete (\(selectedCount))"), systemImage: "trash")
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.small)
            .disabled(selectedCount == 0 || isBusy)
            .alert(
                L10n.t(
                    "ลบข้อความถอดเสียง \(selectedCount) ท่อน?",
                    "Delete \(selectedCount) Transcript Segment\(selectedCount == 1 ? "" : "s")?"
                ),
                isPresented: $showConfirmDeleteSegments
            ) {
                Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {}
                Button(L10n.t("ลบเลย", "Delete"), role: .destructive) {
                    let ids = selectedTranscriptSegmentIDs
                    clearTranscriptSelection()
                    coordinator.deleteTranscriptSegments(meetingID: meeting.id, segmentIDs: ids)
                }
            } message: {
                Text(L10n.t(
                    "ข้อความที่เลือก \(selectedCount) ท่อนจะถูกลบออกจากบันทึกนี้ (ไฟล์เสียงต้นฉบับไม่ถูกลบ สามารถถอดเสียงใหม่ช่วงนี้ทีหลังได้)",
                    "\(selectedCount) selected segment\(selectedCount == 1 ? "" : "s") will be removed from this transcript. The original audio file is preserved so you can re-transcribe this range later."
                ))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(WipaTheme.elevated)
    }

    private func batchRetranscribePopoverContent(meeting: MeetingRecording) -> some View {
        let selectedIDs = selectedTranscriptSegmentIDs
        let runs = TranscriptRangeHelper.contiguousRuns(for: selectedIDs, in: meeting.transcript)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(WipaTheme.meetingsInk)
                Text(L10n.t("ถอดเสียงใหม่ \(selectedIDs.count) ท่อนที่เลือก", "Re-transcribe \(selectedIDs.count) Selected"))
                    .font(.headline)
            }

            Text(
                runs.count == 1
                    ? L10n.t("จะรวมเป็น 1 ช่วงต่อเนื่องแล้วถอดเสียงใหม่แทนที่โดยไม่ลบสรุปเดิม", "Will re-transcribe as 1 contiguous clip without overwriting your summary.")
                    : L10n.t("จะประมวลผลทีละช่วง (\(runs.count) ช่วง) ตามลำดับเพื่อป้องกันเซิร์ฟเวอร์ค้าง", "Will process \(runs.count) ranges sequentially to avoid saturating the ASR server.")
            )
            .font(.caption2)
            .foregroundStyle(WipaTheme.textSecondary)

            Picker(L10n.t("โมเดลถอดเสียง", "Engine"), selection: $retranscribeMode) {
                ForEach(MeetingTranscriptionMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }

            Picker(L10n.t("ภาษาของเสียง", "Audio Language"), selection: $retranscribeLanguage) {
                ForEach(SpeechLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            }

            Toggle(isOn: $retranscribeVoiceIsolation) {
                Text(L10n.t("แยกเฉพาะเสียงพูด (Voice Isolation)", "Isolate Speech (Voice Isolation)"))
                    .font(.caption)
            }
            .toggleStyle(.checkbox)

            HStack {
                Spacer()
                Button(L10n.t("ยกเลิก", "Cancel")) {
                    showBatchRetranscribePopover = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(L10n.t("เริ่มถอดเสียงใหม่", "Start Re-transcribe")) {
                    let ids = selectedTranscriptSegmentIDs
                    showBatchRetranscribePopover = false
                    selectedTranscriptSegmentIDs.removeAll()
                    lastClickedTranscriptSegmentID = nil
                    isSelectingTranscriptSegments = false
                    Task {
                        await coordinator.retranscribeSelectedSegments(
                            meetingID: meeting.id,
                            segmentIDs: ids,
                            transcriptionMode: retranscribeMode,
                            languageOverride: retranscribeLanguage,
                            useVoiceIsolation: retranscribeVoiceIsolation
                        )
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.meetingsInk)
                .controlSize(.small)
                .disabled(selectedIDs.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 350)
    }

    @ViewBuilder
    func syncedSlideMiniStrip(_ meeting: MeetingRecording) -> some View {
        if let activeSlide = meeting.activeSlide(at: recorder.playbackCurrentTime) {
            let imgURL = store.slideURL(for: activeSlide.imageFileName)
            let slideNum = (meeting.slides.firstIndex(where: { $0.id == activeSlide.id }) ?? 0) + 1
            HStack(spacing: 12) {
                if let nsImage = TranscriptSlideThumbCache.image(for: imgURL) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 96, height: 54)
                        .background(Color.black.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(WipaTheme.aiInk.opacity(0.45), lineWidth: 1)
                        )
                        .onTapGesture {
                            NSWorkspace.shared.open(imgURL)
                        }
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        WipaPillBadge(
                            text: L10n.t("สไลด์ \(slideNum)/\(meeting.slides.count) • ซิงก์กับเสียง", "Slide \(slideNum)/\(meeting.slides.count) • Synced"),
                            icon: "rectangle.on.rectangle.angled",
                            ink: WipaTheme.aiInk,
                            tint: WipaTheme.aiSoft
                        )
                        Text(formatDuration(activeSlide.timestamp))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(WipaTheme.textSecondary)
                    }
                    let previewText = activeSlide.ocrText
                        .split(separator: "\n")
                        .first
                        .map(String.init) ?? activeSlide.caption
                    if !previewText.isEmpty {
                        Text(previewText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(WipaTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer()
                Button(L10n.t("ดูสไลด์ใหญ่", "View Slides")) {
                    detailTab = .slides
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(WipaTheme.aiSoft.opacity(0.35))
        }
    }

}
