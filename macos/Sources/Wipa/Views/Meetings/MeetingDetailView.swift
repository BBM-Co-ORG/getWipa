import SwiftUI
import AppKit

extension MeetingsView {
    @ViewBuilder
    var rightDetailColumn: some View {
        if coordinator.isMeetingRecordingActive && store.settings.meetingLiveMode != .postOnly && !showPastMeetingDuringLive {
            liveMeetingFullPane
        } else if let meeting = selectedMeeting {
            VStack(spacing: 0) {
                if coordinator.isMeetingRecordingActive && store.settings.meetingLiveMode != .postOnly {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(WipaTheme.statusRecording)
                            .frame(width: 8, height: 8)
                        Text(L10n.t("กำลังอัดและถอดเสียงสดอยู่ (\(liveASR.segments.count) ท่อน)", "Live recording & transcription active (\(liveASR.segments.count) turns)"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            showPastMeetingDuringLive = false
                        } label: {
                            Label(L10n.t("กลับไปดูหน้า Live เต็มจอ", "Back to Live View"), systemImage: "waveform")
                                .font(.caption.bold())
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WipaTheme.prismCobalt)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(WipaTheme.aiSoft)
                    Divider()
                }
                meetingHeader(meeting)
                Divider()

                if isPlayingMeeting(meeting) && !meeting.slides.isEmpty && detailTab != .slides {
                    syncedSlideMiniStrip(meeting)
                    Divider()
                }

                Picker("", selection: $detailTab) {
                    ForEach(MeetingDetailTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                Divider()

                if meeting.isProcessing {
                    let isActivelyRunning = coordinator.activeProcessingMeetingIDs.contains(meeting.id)
                    let liveStatus = coordinator.processingStatusByMeeting[meeting.id]
                        ?? L10n.t("กำลังถอดเสียง แยกผู้พูด สร้างสรุปและ Mind Map...", "Transcribing, diarizing speakers & summarizing...")
                    let engineName = AIService.shared.effectiveProvider(settings: store.settings).displayName

                    HStack(spacing: 12) {
                        if isActivelyRunning {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(WipaTheme.agentInk)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(liveStatus)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            Text(
                                isActivelyRunning
                                    ? L10n.t(
                                        "กำลังประมวลผลในพื้นหลัง (\(engineName)) — เปิดอ่านเทป สไลด์ และสรุปเดิมได้ระหว่างรอ",
                                        "Running in background (\(engineName)) — you can keep browsing transcript, slides & previous summary"
                                    )
                                    : L10n.t(
                                        "รายการนี้ค้างจากรอบก่อนหน้า — กดหยุดหรือลองสรุปใหม่ได้เลย",
                                        "This task was interrupted in a previous session — stop or retry"
                                    )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 8) {
                            Button(role: .destructive) {
                                coordinator.cancelMeetingProcessing(meetingID: meeting.id)
                            } label: {
                                Label(L10n.t("หยุด", "Stop"), systemImage: "xmark.circle")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if !isActivelyRunning {
                                Button {
                                    Task { await coordinator.processMeeting(meetingID: meeting.id, template: meeting.summary?.templateUsed ?? coordinator.draftMeetingTemplate) }
                                } label: {
                                    Label(L10n.t("ลองสรุปใหม่", "Retry"), systemImage: "arrow.clockwise")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(WipaTheme.prismCobalt)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        (isActivelyRunning ? WipaTheme.prismCobalt : WipaTheme.agentInk).opacity(0.08)
                    )
                    .overlay(alignment: .bottom) {
                        Divider()
                    }
                }

                switch detailTab {
                case .summary:
                    summaryTabView(meeting)
                case .transcript:
                    transcriptTabView(meeting)
                case .slides:
                    slidesTabView(meeting)
                case .mindMap:
                    mindMapTabView(meeting)
                case .ask:
                    askWipaTabView(meeting)
                }
            }
        } else {
            ContentUnavailableView(
                L10n.t("เลือกบันทึกการประชุม", "Select a Meeting Note"),
                systemImage: "doc.text.magnifyingglass",
                description: Text(L10n.t(
                    "อัดเสียงการประชุมใหม่หรือนำเข้าไฟล์เสียงด้านซ้าย เพื่อถอดเทป สรุป Action Items สร้าง Mind Map และถาม-ตอบด้วย Ask Wipa",
                    "Record a new meeting or import an audio file on the left to transcribe, summarize action items, build a Mind Map, and chat via Ask Wipa."
                ))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    func activePlaybackURL(for meeting: MeetingRecording) -> URL? {
        let candidateFileName: String? = {
            switch selectedTrack {
            case .mix:
                return meeting.audioFileName.isEmpty ? nil : meeting.audioFileName
            case .mic:
                if let mic = meeting.micAudioFileName, !mic.isEmpty { return mic }
                return meeting.audioFileName.isEmpty ? nil : meeting.audioFileName
            case .system:
                if let sys = meeting.systemAudioFileName, !sys.isEmpty { return sys }
                return meeting.audioFileName.isEmpty ? nil : meeting.audioFileName
            }
        }()
        guard let fileName = candidateFileName else { return nil }
        let url = store.audioURL(for: fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func isPlayingMeeting(_ meeting: MeetingRecording) -> Bool {
        guard (recorder.isPlaying || recorder.isPlaybackPaused), let playingURL = recorder.playingURL else { return false }
        let candidates = [meeting.audioFileName, meeting.micAudioFileName, meeting.systemAudioFileName]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .map { store.audioURL(for: $0) }
        return candidates.contains(playingURL)
    }

    func isActivelyPlayingMeeting(_ meeting: MeetingRecording) -> Bool {
        recorder.isPlaying && isPlayingMeeting(meeting)
    }

    func meetingHasMultipleTracks(_ meeting: MeetingRecording) -> Bool {
        (meeting.micAudioFileName != nil || meeting.systemAudioFileName != nil) && !meeting.audioFileName.isEmpty
    }

    func meetingHeader(_ meeting: MeetingRecording) -> some View {
        let audioURL = activePlaybackURL(for: meeting)
        let isThisLoaded = isPlayingMeeting(meeting)
        let isActivelyPlaying = isActivelyPlayingMeeting(meeting)
        let hasMultiTrack = meetingHasMultipleTracks(meeting)

        return HStack(spacing: 14) {
            HStack(spacing: 6) {
                if isThisLoaded {
                    Button {
                        recorder.skipPlayback(by: -10, url: audioURL)
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("ย้อนกลับ 10 วินาที", "Rewind 10 seconds"))
                }

                Button {
                    if let audioURL {
                        recorder.togglePlayback(url: audioURL)
                    }
                } label: {
                    Image(systemName: isActivelyPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(audioURL != nil ? Color.pink : Color.secondary.opacity(0.45))
                }
                .buttonStyle(.plain)
                .disabled(audioURL == nil)
                .help(
                    audioURL == nil
                        ? L10n.t("ไม่ได้เก็บไฟล์เสียงสำหรับบันทึกนี้", "No audio file saved for this note")
                        : (isActivelyPlaying ? L10n.t("พักการเล่นเสียง", "Pause audio") : L10n.t("เล่นเสียงต่อ", "Play audio"))
                )

                if isThisLoaded {
                    Button {
                        recorder.skipPlayback(by: 10, url: audioURL)
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("กรอไปข้างหน้า 10 วินาที", "Fast-forward 10 seconds"))

                    Button {
                        recorder.stopPlayback()
                    } label: {
                        Image(systemName: "stop.circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(WipaTheme.textTertiary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("หยุดและรีเซ็ตไปจุดเริ่มต้น", "Stop and reset to start"))
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(meeting.title)
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Button {
                        meetingToRename = meeting
                        meetingRenameDraft = meeting.title
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                            .foregroundStyle(WipaTheme.textTertiary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("เปลี่ยนชื่อบันทึกการประชุม", "Rename meeting"))
                }
                HStack(spacing: 6) {
                    Text(meeting.createdAt, format: .dateTime.day().month().year().hour().minute())
                    Text("• \(meeting.audioSource.shortName)")
                    if isThisLoaded && recorder.playbackDuration > 0 {
                        let pausedSuffix = isActivelyPlaying ? "" : L10n.t(" (พัก)", " (Paused)")
                        Text("• \(formatDuration(recorder.playbackCurrentTime)) / \(formatDuration(recorder.playbackDuration))\(pausedSuffix)")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(WipaTheme.meetingsInk)
                    } else if let tpl = meeting.summary?.templateUsed {
                        Text("• \(tpl.displayName)")
                    }
                    let meetingUsage = AIUsageTracker.shared.summary(forMeetingID: meeting.id)
                    if meetingUsage.totalCalls > 0 {
                        let costLabel = meetingUsage.totalCostUSD > 0
                            ? AIUsageTracker.shared.formatCurrency(meetingUsage.totalCostUSD)
                            : L10n.t("Local ฟรี", "Local Free")
                        let tokSuffix = meetingUsage.totalTokens > 0
                            ? " · \(AIUsageTracker.formatTokenCount(meetingUsage.totalTokens)) tok"
                            : ""
                        Text("• \(costLabel)\(tokSuffix)")
                            .foregroundStyle(meetingUsage.totalCostUSD > 0 ? WipaTheme.aiInk : WipaTheme.statusReady)
                    }
                }
                .font(.system(size: 11.5))
                .foregroundStyle(WipaTheme.textSecondary)
                .lineLimit(1)

                HStack(spacing: 10) {
                    if isThisLoaded && recorder.playbackDuration > 0 {
                        Slider(
                            value: Binding(
                                get: { recorder.playbackProgress },
                                set: { recorder.seekPlayback(toFraction: $0) }
                            ),
                            in: 0...1
                        )
                        .controlSize(.mini)
                        .tint(WipaTheme.meetingsInk)
                        .frame(maxWidth: 220)
                    }

                    if hasMultiTrack {
                        Picker("", selection: $selectedTrack) {
                            Text(PlaybackTrackChoice.mix.title).tag(PlaybackTrackChoice.mix)
                            if meeting.micAudioFileName != nil {
                                Text(PlaybackTrackChoice.mic.title).tag(PlaybackTrackChoice.mic)
                            }
                            if meeting.systemAudioFileName != nil {
                                Text(PlaybackTrackChoice.system.title).tag(PlaybackTrackChoice.system)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.mini)
                        .frame(maxWidth: 165)
                        .onChange(of: selectedTrack) { _, _ in
                            guard isThisLoaded, let nextURL = activePlaybackURL(for: meeting) else { return }
                            let currentPos = recorder.playbackCurrentTime
                            let wasPaused = !isActivelyPlaying
                            recorder.playAndSeek(url: nextURL, to: currentPos)
                            if wasPaused {
                                recorder.pausePlayback()
                            }
                        }
                        .help(L10n.t("สลับฟัง Track เสียง (รวม / ไมค์ / เสียงในเครื่อง)", "Switch playback track (Mix / Mic / System)"))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                Menu {
                    Button {
                        let chatText = MeetingExportService.shared.formatForChat(meeting)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(chatText, forType: .string)
                        store.lastStatusBanner = L10n.t("คัดลอกสรุปสำหรับ LINE / Slack แล้ว", "Copied summary for LINE / Slack")
                    } label: {
                        Label(L10n.t("คัดลอกสรุปสำหรับ LINE / Slack", "Copy Summary for LINE / Slack"), systemImage: "bubble.left.and.bubble.right")
                    }

                    Button {
                        let md = MeetingExportService.shared.formatMarkdown(meeting)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(md, forType: .string)
                        store.lastStatusBanner = L10n.t("คัดลอก Markdown ฉบับเต็มแล้ว", "Copied full Markdown")
                    } label: {
                        Label(L10n.t("คัดลอก Markdown ฉบับเต็ม", "Copy Full Markdown"), systemImage: "doc.on.doc")
                    }

                    Divider()

                    Button {
                        do {
                            let url = try MeetingExportService.shared.exportMarkdownToNotesFolder(meeting, store: store)
                            store.lastStatusBanner = L10n.t("บันทึกไฟล์ \(url.lastPathComponent) แล้ว", "Exported \(url.lastPathComponent)")
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } catch {
                            coordinator.errorMessage = L10n.t("ส่งออกไฟล์ Markdown ไม่สำเร็จ: \(error.localizedDescription)", "Failed to export Markdown: \(error.localizedDescription)")
                        }
                    } label: {
                        Label(L10n.t("บันทึกเป็นไฟล์ Markdown (.md + สไลด์)", "Export Markdown File (.md + Slides)"), systemImage: "square.and.arrow.up")
                    }

                    Button {
                        MeetingExportService.shared.draftFollowUpEmail(meeting, store: store)
                    } label: {
                        Label(L10n.t("สร้างร่างอีเมลติดตามผล (Mail)", "Draft Follow-Up Email (Mail)"), systemImage: "envelope")
                    }

                    Divider()

                    Button {
                        if let audioURL {
                            NSWorkspace.shared.activateFileViewerSelecting([audioURL])
                        }
                    } label: {
                        Label(L10n.t("เปิดไฟล์เสียงใน Finder", "Reveal Audio in Finder"), systemImage: "folder")
                    }
                    .disabled(audioURL == nil)
                } label: {
                    Label(L10n.t("ส่งออก", "Export"), systemImage: "square.and.arrow.up")
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()
                .help(L10n.t("คัดลอกสรุป / ส่งออก Markdown / สร้างร่างอีเมลติดตามผล", "Copy summary / Export Markdown / Draft follow-up email"))

                let summarizeChars = meeting.transcript.reduce(0) { $0 + $1.text.count + $1.speaker.count + 10 }
                    + meeting.slides.reduce(0) { $0 + $1.ocrText.count }
                let summarizeEst = AIUsageTracker.shared.estimateMeetingActionCostLabel(
                    inputChars: summarizeChars,
                    estimatedOutputTokens: 1500,
                    settings: store.settings
                )
                Menu {
                    Text(L10n.t("ประมาณการค่า API: \(summarizeEst)", "Est. API cost: \(summarizeEst)"))
                    Divider()
                    ForEach(SummaryTemplate.allCases) { tpl in
                        Button(tpl.displayName) {
                            Task { await coordinator.processMeeting(meetingID: meeting.id, template: tpl) }
                        }
                    }
                } label: {
                    Label(L10n.t("สรุปใหม่", "Summarize"), systemImage: "sparkles")
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()
                .help(L10n.t("สรุปการประชุมใหม่ด้วยเทมเพลตอื่น (ประมาณการ: \(summarizeEst))", "Re-summarize this meeting with another template (est.: \(summarizeEst))"))

                Button(role: .destructive) {
                    meetingToDelete = meeting
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .help(L10n.t("ลบบันทึกการประชุมนี้", "Delete this meeting note"))
            }
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

}
