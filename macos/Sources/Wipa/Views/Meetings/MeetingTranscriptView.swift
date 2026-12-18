import SwiftUI
import AppKit

extension MeetingsView {
    func transcriptTabView(_ meeting: MeetingRecording) -> some View {
        let audioURL = activePlaybackURL(for: meeting)
        let isThisPlaying = isPlayingMeeting(meeting)
        let isTranslating = coordinator.translatingMeetingIDs.contains(meeting.id)
        let hasTranslation = meeting.transcript.contains { ($0.translatedText ?? "").isEmpty == false }

        let activeSegmentID: UUID? = {
            guard isThisPlaying, !meeting.transcript.isEmpty else { return nil }
            let currentTime = recorder.playbackCurrentTime + 0.05
            var matchedID: UUID?
            var matchedStart: TimeInterval = -1
            for seg in meeting.transcript {
                let start = parseTimestampSeconds(seg.timestamp)
                if start <= currentTime && start >= matchedStart {
                    matchedStart = start
                    matchedID = seg.id
                }
            }
            return matchedID
        }()

        let activeSlide: MeetingSlideSnapshot? = {
            guard isThisPlaying, !meeting.slides.isEmpty else { return nil }
            let t = recorder.playbackCurrentTime + 0.25
            return meeting.slides.last(where: { $0.timestamp <= t }) ?? meeting.slides.first
        }()

        let uniqueSpeakers: [String] = {
            var seen = Set<String>()
            return meeting.transcript.map(\.speaker).filter { !$0.isEmpty && seen.insert($0).inserted }
        }()

        return VStack(spacing: 0) {
            if let slide = activeSlide {
                let slideImgURL = store.slideURL(for: slide.imageFileName)
                HStack(spacing: 12) {
                    if let nsImg = NSImage(contentsOf: slideImgURL) {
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
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Text(L10n.t("คำถอดเสียง (\(meeting.transcript.count) ช่วง)", "Transcript (\(meeting.transcript.count) segments)"))
                                .font(.headline)

                            Spacer()

                            // Translate menu
                            let translateReadiness = WipaReadinessService.shared.meetingLLMReadiness
                            Menu {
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
                            .help(translateReadiness.reason ?? L10n.t("แปลคำถอดเสียงเป็นภาษาไทยหรืออังกฤษ (เลือกดูเทียบ 2 ภาษาได้)", "Translate transcript to Thai or English"))

                            // Re-transcribe & Pre-process popover button
                            Button {
                                retranscribeVoiceIsolation = store.settings.voiceIsolationForMeetings
                                retranscribeLanguage = store.settings.language
                                showRetranscribePopover.toggle()
                            } label: {
                                Label(L10n.t("ถอดเสียงใหม่", "Re-transcribe"), systemImage: "waveform.badge.magnifyingglass")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fixedSize()
                            .disabled(audioURL == nil)
                            .popover(isPresented: $showRetranscribePopover, arrowEdge: .bottom) {
                                retranscribePopoverContent(meeting: meeting)
                            }
                            .help(L10n.t("เลือกภาษา / โมเดล หรือเปิด Voice Isolation ตัดเสียงเพลงแล้วถอดเสียงใหม่", "Pick language, engine, or Voice Isolation to re-transcribe"))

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
                        }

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
                                        let isKnownVP = meeting.transcript.contains(where: { $0.speaker == speaker && $0.isVoiceprintMatched == true })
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
                                let seekSeconds = parseTimestampSeconds(seg.timestamp)
                                let isActive = seg.id == activeSegmentID
                                HStack(alignment: .top, spacing: 14) {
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
                                        }
                                        .foregroundStyle(isActive ? Color.white : WipaTheme.dictationInk)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(isActive ? WipaTheme.meetingsInk : WipaTheme.dictationSoft)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(audioURL == nil)
                                    .frame(width: 62, alignment: .leading)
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
                                        }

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
                                }
                                .id(seg.id)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(isActive ? WipaTheme.meetingsSoft : (seg.isHighlighted ? WipaTheme.agentSoft : WipaTheme.surface))
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(isActive ? WipaTheme.meetingsInk.opacity(0.65) : WipaTheme.borderHairline, lineWidth: isActive ? 1.5 : 1)
                                )
                                .animation(.easeInOut(duration: 0.18), value: isActive)
                            }
                        }
                    }
                    .padding(20)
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
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("ถอดเสียง & ประมวลผลใหม่", "Re-transcribe & Re-process"))
                .font(.headline)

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

                Button(L10n.t("เริ่มถอดเสียงใหม่", "Start Re-transcribe")) {
                    let tpl = meeting.summary?.templateUsed ?? coordinator.draftMeetingTemplate
                    showRetranscribePopover = false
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
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.meetingsInk)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    @ViewBuilder
    func syncedSlideMiniStrip(_ meeting: MeetingRecording) -> some View {
        if let activeSlide = meeting.activeSlide(at: recorder.playbackCurrentTime) {
            let imgURL = store.slideURL(for: activeSlide.imageFileName)
            let slideNum = (meeting.slides.firstIndex(where: { $0.id == activeSlide.id }) ?? 0) + 1
            HStack(spacing: 12) {
                if let nsImage = NSImage(contentsOf: imgURL) {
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
