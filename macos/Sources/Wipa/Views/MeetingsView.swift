import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MeetingsView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var autoSlide = AutoSlideCaptureService.shared
    @ObservedObject var slideOCR = SlideOCRService.shared
    @ObservedObject var liveASR = LiveMeetingTranscriptionService.shared
    @ObservedObject var liveDigest = LiveMeetingDigestService.shared
    @ObservedObject var coordinator = WipaCoordinator.shared

    @State private var selectedAudioSource: MeetingAudioSource = .micAndSystem
    @State private var searchQuery: String = ""
    @State private var detailTab: MeetingDetailTab = .summary
    @State private var askInput: String = ""
    @State private var liveAskInput: String = ""
    @State private var showPastMeetingDuringLive: Bool = false
    @AppStorage("wipa.liveTranscriptNewestFirst") private var liveTranscriptNewestFirst: Bool = false
    @State private var showCancelRecordingConfirm: Bool = false
    @State private var speakerToRename: String? = nil
    @State private var speakerRenameDraft: String = ""
    @State private var saveVoiceprintOnRename: Bool = true
    @State private var isEnrollingVoiceprint: Bool = false
    @State private var voiceprintEnrollBanner: String? = nil
    @State private var meetingToRename: MeetingRecording? = nil
    @State private var meetingRenameDraft: String = ""
    @State private var meetingToDelete: MeetingRecording? = nil
    @State private var selectedTrack: PlaybackTrackChoice = .mix
    @State private var transcriptDisplayMode: TranscriptDisplayMode = .bilingual
    @State private var showRetranscribePopover: Bool = false
    @State private var retranscribeMode: MeetingTranscriptionMode = .auto
    @State private var retranscribeLanguage: SpeechLanguage = .auto
    @State private var retranscribeVoiceIsolation: Bool = false
    @State private var manuallySelectedSlideID: UUID? = nil
    @State private var showSlidePickerPopover: Bool = false
    @AppStorage("wipa.askIncludeSlideOCR") private var askIncludeSlideOCR: Bool = true

    enum PlaybackTrackChoice: String, CaseIterable, Identifiable {
        case mix = "mix"
        case mic = "mic"
        case system = "system"
        var id: String { rawValue }
        var title: String {
            switch self {
            case .mix: return L10n.t("รวม", "Mix")
            case .mic: return L10n.t("ไมค์", "Mic")
            case .system: return L10n.t("ในเครื่อง", "System")
            }
        }
    }

    enum TranscriptDisplayMode: String, CaseIterable, Identifiable {
        case original = "original"
        case translated = "translated"
        case bilingual = "bilingual"
        var id: String { rawValue }
        var title: String {
            switch self {
            case .original: return L10n.t("ต้นฉบับ", "Original")
            case .translated: return L10n.t("คำแปล", "Translated")
            case .bilingual: return L10n.t("2 ภาษา (คู่กัน)", "Bilingual")
            }
        }
    }

    enum MeetingDetailTab: String, CaseIterable, Identifiable {
        case summary = "summary"
        case transcript = "transcript"
        case slides = "slides"
        case mindMap = "mind_map"
        case ask = "ask"
        var id: String { rawValue }

        var title: String {
            switch self {
            case .summary: return L10n.t("สรุป & Action", "Summary & Actions")
            case .transcript: return L10n.t("ถอดเทป", "Transcript")
            case .slides: return L10n.t("สไลด์", "Slides")
            case .mindMap: return "Mind Map"
            case .ask: return "Ask Wipa"
            }
        }
    }

    private var filteredMeetings: [MeetingRecording] {
        if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return store.meetings
        }
        return store.meetings.filter { m in
            m.title.localizedCaseInsensitiveContains(searchQuery) ||
            m.fullTranscriptText.localizedCaseInsensitiveContains(searchQuery) ||
            (m.summary?.overview.localizedCaseInsensitiveContains(searchQuery) ?? false) ||
            m.slides.contains { $0.ocrText.localizedCaseInsensitiveContains(searchQuery) || $0.caption.localizedCaseInsensitiveContains(searchQuery) }
        }
    }

    private var selectedMeeting: MeetingRecording? {
        store.meetings.first { $0.id == store.selectedMeetingID }
    }

    var body: some View {
        HSplitView {
            leftListColumn
                .frame(minWidth: 300, idealWidth: 330, maxWidth: 390)

            rightDetailColumn
                .frame(minWidth: 440, maxWidth: .infinity)
        }
        .alert(L10n.t("เปลี่ยนชื่อบันทึกการประชุม", "Rename Meeting Note"), isPresented: Binding(
            get: { meetingToRename != nil },
            set: { if !$0 { meetingToRename = nil } }
        )) {
            TextField(L10n.t("ชื่อบันทึกการประชุม", "Meeting Title"), text: $meetingRenameDraft)
            Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {
                meetingToRename = nil
            }
            Button(L10n.t("บันทึก", "Save")) {
                if let target = meetingToRename {
                    store.renameMeeting(id: target.id, to: meetingRenameDraft)
                }
                meetingToRename = nil
            }
        } message: {
            Text(L10n.t("ตั้งชื่อใหม่ให้บันทึกการประชุมนี้", "Enter a new title for this recording."))
        }
        .alert(L10n.t("ลบบันทึกการประชุมนี้?", "Delete This Meeting Note?"), isPresented: Binding(
            get: { meetingToDelete != nil },
            set: { if !$0 { meetingToDelete = nil } }
        )) {
            Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {
                meetingToDelete = nil
            }
            Button(L10n.t("ลบทิ้งถาวร", "Delete"), role: .destructive) {
                if let target = meetingToDelete {
                    if coordinator.activeProcessingMeetingIDs.contains(target.id) || target.isProcessing {
                        coordinator.cancelMeetingProcessing(meetingID: target.id)
                    }
                    store.deleteMeeting(target)
                }
                meetingToDelete = nil
            }
        } message: {
            Text(L10n.t(
                "ไฟล์เสียง คำถอดเทป สรุป และภาพสไลด์ของ \"\(meetingToDelete?.title ?? "")\" จะถูกลบออกถาวร",
                "The audio file, transcript, summary, and slides for \"\(meetingToDelete?.title ?? "")\" will be permanently deleted."
            ))
        }
    }

    // MARK: - Left Column (Recorder + List)

    private var leftListColumn: some View {
        VStack(spacing: 0) {
            recorderPanel
            Divider()

            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(WipaTheme.textTertiary)
                TextField(L10n.t("ค้นหาในบันทึกและคำถอดเทป...", "Search meetings, transcripts & slides..."), text: $searchQuery)
                    .textFieldStyle(.plain)
            }
            .padding(10)
            .background(WipaTheme.subtle)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            if filteredMeetings.isEmpty {
                ContentUnavailableView(
                    L10n.t("ยังไม่มีบันทึกการประชุม", "No Meeting Notes Yet"),
                    systemImage: "mic.badge.plus",
                    description: Text(L10n.t("เริ่มอัดเสียงหรือนำเข้าไฟล์ .m4a / .mp3 / .wav", "Start recording or import an .m4a / .mp3 / .wav file"))
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredMeetings) { meeting in
                            meetingRowCard(meeting)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    private func meetingRowCard(_ meeting: MeetingRecording) -> some View {
        let isSelected = store.selectedMeetingID == meeting.id
        let audioURL = store.audioURL(for: meeting.audioFileName)
        let isPlayingThis = recorder.isPlaying && recorder.playingURL == audioURL

        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if isPlayingThis {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(WipaTheme.meetingsInk)
                    }
                    Text(meeting.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if meeting.isProcessing {
                        ProgressView().controlSize(.mini)
                    }
                }
                HStack(spacing: 6) {
                    Text(meeting.createdAt, style: .date)
                    if meeting.durationSeconds > 0 {
                        Text("• \(formatDuration(meeting.durationSeconds))")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(WipaTheme.textSecondary)

                HStack(spacing: 5) {
                    if meeting.audioSource == .micAndSystem {
                        WipaPillBadge(text: L10n.t("ไมค์+ในเครื่อง", "Mic+System"), ink: WipaTheme.dictationInk, tint: WipaTheme.dictationSoft)
                    } else if meeting.audioSource == .systemOnly {
                        WipaPillBadge(text: L10n.t("เสียงในเครื่อง", "System Audio"), ink: WipaTheme.aiInk, tint: WipaTheme.aiSoft)
                    }
                    if !meeting.slides.isEmpty {
                        WipaPillBadge(text: L10n.t("\(meeting.slides.count) สไลด์", "\(meeting.slides.count) slides"), ink: WipaTheme.meetingsInk, tint: WipaTheme.meetingsSoft)
                    }
                    if let count = meeting.summary?.actionItems.count, count > 0 {
                        WipaPillBadge(text: L10n.t("\(count) งาน", "\(count) actions"), ink: WipaTheme.agentInk, tint: WipaTheme.agentSoft)
                    } else if !meeting.isProcessing && meeting.summary == nil {
                        WipaPillBadge(text: L10n.t("ยังไม่ได้สรุป", "Not Summarized"), ink: WipaTheme.agentInk, tint: WipaTheme.agentSoft)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                    store.selectedMeetingID = meeting.id
                }
            }

            // Per-row quick management menu (•••)
            Menu {
                meetingManagementMenuItems(for: meeting)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? WipaTheme.textPrimary : WipaTheme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(WipaTheme.subtle.opacity(isSelected ? 0.9 : 0.55))
                    .clipShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.t("จัดการบันทึกนี้ (เล่นเสียง / เปลี่ยนชื่อ / สรุปใหม่ / ส่งออก / ลบ)", "Manage recording (Play / Rename / Summarize / Export / Delete)"))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Group {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [WipaTheme.prismCyan.opacity(0.18), WipaTheme.prismCobalt.opacity(0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(WipaTheme.dictationInk.opacity(0.36), lineWidth: 1.1)
                        )
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(WipaTheme.cardSurfaceTint(for: store.settings.glassFinish, isHero: false))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
                        )
                }
            }
        )
        .contextMenu {
            meetingManagementMenuItems(for: meeting)
        }
    }

    @ViewBuilder
    private func meetingManagementMenuItems(for meeting: MeetingRecording) -> some View {
        let audioURL = store.audioURL(for: meeting.audioFileName)
        let isPlayingThis = recorder.isPlaying && recorder.playingURL == audioURL

        Button {
            store.selectedMeetingID = meeting.id
            recorder.togglePlayback(url: audioURL)
        } label: {
            Label(
                isPlayingThis ? L10n.t("หยุดเล่นเสียง", "Stop Audio") : L10n.t("ฟังเสียงบันทึก", "Play Audio"),
                systemImage: isPlayingThis ? "stop.circle" : "play.circle"
            )
        }

        Button {
            meetingToRename = meeting
            meetingRenameDraft = meeting.title
        } label: {
            Label(L10n.t("เปลี่ยนชื่อบันทึก…", "Rename…"), systemImage: "pencil")
        }

        Divider()

        if meeting.isProcessing {
            Button(role: .destructive) {
                coordinator.cancelMeetingProcessing(meetingID: meeting.id)
            } label: {
                Label(L10n.t("หยุดการประมวลผล", "Stop Processing"), systemImage: "xmark.circle")
            }
        } else {
            Menu {
                ForEach(SummaryTemplate.allCases) { tpl in
                    Button(tpl.displayName) {
                        store.selectedMeetingID = meeting.id
                        Task { await coordinator.processMeeting(meetingID: meeting.id, template: tpl) }
                    }
                }
            } label: {
                Label(
                    meeting.summary == nil ? L10n.t("สรุปบันทึกนี้", "Summarize") : L10n.t("สรุปใหม่ด้วยเทมเพลต", "Re-Summarize"),
                    systemImage: "sparkles"
                )
            }
        }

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
                do {
                    let url = try MeetingExportService.shared.exportMarkdownToNotesFolder(meeting, store: store)
                    store.lastStatusBanner = L10n.t("บันทึกไฟล์ \(url.lastPathComponent) แล้ว", "Exported \(url.lastPathComponent)")
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } catch {
                    coordinator.errorMessage = L10n.t("ส่งออกไฟล์ Markdown ไม่สำเร็จ: \(error.localizedDescription)", "Failed to export Markdown: \(error.localizedDescription)")
                }
            } label: {
                Label(L10n.t("ส่งออก Markdown (.md + สไลด์)", "Export Markdown (.md + Slides)"), systemImage: "square.and.arrow.up")
            }

            Button {
                MeetingExportService.shared.draftFollowUpEmail(meeting, store: store)
            } label: {
                Label(L10n.t("สร้างร่างอีเมลติดตามผล (Mail)", "Draft Follow-Up Email (Mail)"), systemImage: "envelope")
            }

            Divider()

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([audioURL])
            } label: {
                Label(L10n.t("เปิดไฟล์เสียงใน Finder", "Reveal Audio in Finder"), systemImage: "folder")
            }
        } label: {
            Label(L10n.t("ส่งออก & ไฟล์", "Export & File"), systemImage: "square.and.arrow.up")
        }

        Divider()

        Button(role: .destructive) {
            meetingToDelete = meeting
        } label: {
            Label(L10n.t("ลบรายการ…", "Delete…"), systemImage: "trash")
        }
    }

    private var recorderPanel: some View {
        let isMeetingRecording = coordinator.isMeetingRecordingActive

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t("บันทึกเสียง & สรุป", "Record & Summarize"))
                    .font(.headline)
                Spacer()
                if isMeetingRecording {
                    Button {
                        FloatingMeetingBarController.shared.show(minimizeMainWindow: true)
                    } label: {
                        Label(L10n.t("ย่อเป็นแถบลอย", "Mini-Bar"), systemImage: "pip.enter")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .tint(WipaTheme.dictationInk)
                    .controlSize(.small)
                    .help(L10n.t("ซ่อนหน้าต่าง Wipa ใหญ่ เหลือแถบลอยเล็กๆ เพื่อมองเห็นสไลด์เต็มจอ", "Collapse Wipa into floating mini-bar"))
                } else {
                    Button {
                        importAudioFile()
                    } label: {
                        Label(L10n.t("นำเข้าไฟล์", "Import"), systemImage: "square.and.arrow.down")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!WipaReadinessService.shared.readiness(for: .importAudio).isReady)
                    .help(WipaReadinessService.shared.readiness(for: .importAudio).reason ?? L10n.t("นำเข้าไฟล์เสียงประชุม .m4a / .mp3 / .wav", "Import meeting audio .m4a / .mp3 / .wav"))
                }
            }

            TextField(L10n.t("ชื่อการประชุม / บันทึกเสียง (ไม่ใส่ก็ได้)", "Meeting / Note Title (optional)"), text: $coordinator.draftMeetingTitle)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.t("แหล่งเสียง", "Audio Source"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WipaTheme.textSecondary)
                Picker(L10n.t("แหล่งเสียง", "Audio Source"), selection: $selectedAudioSource) {
                    Text(L10n.t("ไมค์+ในเครื่อง", "Mic+System")).tag(MeetingAudioSource.micAndSystem)
                    Text(L10n.t("ในเครื่อง", "System")).tag(MeetingAudioSource.systemOnly)
                    Text(L10n.t("ไมค์", "Mic")).tag(MeetingAudioSource.micOnly)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .disabled(isMeetingRecording)
            }

            Picker(L10n.t("เทมเพลตสรุป", "Summary Template"), selection: $coordinator.draftMeetingTemplate) {
                ForEach(SummaryTemplate.allCases) { tpl in
                    Text(tpl.displayName).tag(tpl)
                }
            }
            .labelsHidden()

            if selectedAudioSource != .micOnly && !systemCapture.isScreenCaptureAuthorized && !isMeetingRecording {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.dashed.badge.record")
                        .foregroundStyle(WipaTheme.agentIcon)
                    Text(L10n.t("ต้องเปิดสิทธิ์ Screen & System Audio เพื่ออัดเสียงในเครื่องและเก็บสไลด์", "Screen & System Audio permission is required for system audio and slide capture."))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textSecondary)
                    Spacer()
                    Button(L10n.t("เปิดสิทธิ์", "Grant")) {
                        systemCapture.requestScreenCapturePermission()
                        systemCapture.openScreenCaptureSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(8)
                .background(WipaTheme.agentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if isMeetingRecording {
                WaveformStrip(samples: coordinator.activeMeetingWaveform, tint: WipaTheme.meetingsInk)
                    .frame(height: 28)

                HStack {
                    Text(formatDuration(coordinator.activeMeetingElapsedTime))
                        .font(.system(size: 20, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(WipaTheme.statusRecording)
                    if selectedAudioSource == .systemOnly {
                        WipaPillBadge(
                            text: L10n.t("เสียงในเครื่อง", "System Audio"),
                            icon: "speaker.wave.2.fill",
                            ink: WipaTheme.aiInk,
                            tint: WipaTheme.aiSoft
                        )
                    } else if systemCapture.isCapturingSystemAudio {
                        WipaPillBadge(
                            text: L10n.t("ไมค์+ในเครื่อง", "Mic+System"),
                            icon: "waveform.badge.mic",
                            ink: WipaTheme.dictationInk,
                            tint: WipaTheme.dictationSoft
                        )
                    }
                    Spacer()
                    Text(L10n.t(
                        "ไฮไลต์: \(coordinator.activeMeetingHighlightCount) • สไลด์: \(systemCapture.capturedSlides.count)",
                        "Highlights: \(coordinator.activeMeetingHighlightCount) • Slides: \(systemCapture.capturedSlides.count)"
                    ))
                        .font(.system(size: 11))
                        .foregroundStyle(WipaTheme.textSecondary)
                }

                HStack(spacing: 6) {
                    Button {
                        coordinator.toggleMeetingPause()
                    } label: {
                        Label(
                            coordinator.isMeetingPaused ? L10n.t("ต่อ", "Resume") : L10n.t("พัก", "Pause"),
                            systemImage: coordinator.isMeetingPaused ? "play.fill" : "pause.fill"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        coordinator.addMeetingHighlight()
                    } label: {
                        Label(L10n.t("ไฮไลต์", "Highlight"), systemImage: "star.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(.yellow)
                    .controlSize(.small)

                    Button {
                        Task { await coordinator.captureMeetingSlide() }
                    } label: {
                        Label(L10n.t("เก็บสไลด์", "Slide"), systemImage: store.settings.slideCaptureMode.icon)
                    }
                    .buttonStyle(.bordered)
                    .tint(.purple)
                    .controlSize(.small)
                    .disabled(systemCapture.isCapturingSlide)
                    .help(L10n.t(
                        "เก็บสไลด์ (\(store.settings.slideCaptureMode.displayName)) • กด \(store.settings.slideCaptureHotkey.symbolLabel) ได้จากทุกแอป",
                        "Capture slide (\(store.settings.slideCaptureMode.displayName)) • Press \(store.settings.slideCaptureHotkey.symbolLabel) from any app"
                    ))

                    Button {
                        showSlidePickerPopover.toggle()
                    } label: {
                        Image(systemName: showSlidePickerPopover ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(width: 26)
                    .help(L10n.t("เลือกวิธีเก็บสไลด์และหน้าต่างเป้าหมาย", "Choose slide capture mode & target window"))
                    .popover(isPresented: $showSlidePickerPopover, arrowEdge: .bottom) {
                        SlideCapturePopoverContent(
                            isDarkFloatingStyle: false,
                            onDismiss: { showSlidePickerPopover = false }
                        )
                    }
                }

                // Active slide mode hint + Live Auto Slide status + Live captured slides thumbnail strip
                HStack(spacing: 4) {
                    if autoSlide.isRunning {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text(L10n.t("Auto สไลด์ทำงาน", "Auto Slide ON") + (autoSlide.maskedTileCount > 0 ? " • " + L10n.t("เมินโซนขยับ \(autoSlide.maskedTileCount)", "Masked \(autoSlide.maskedTileCount)") : ""))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.dictationInk)
                            .lineLimit(1)
                    } else {
                        Image(systemName: store.settings.slideCaptureMode.icon)
                            .font(.system(size: 10))
                            .foregroundStyle(WipaTheme.aiInk)
                        Text(activeSlideModeSummary)
                            .font(.system(size: 10.5))
                            .foregroundStyle(WipaTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        coordinator.toggleAutoSlideCaptureDuringMeeting()
                    } label: {
                        Text(store.settings.autoCaptureSlidesEnabled ? L10n.t("Auto: เปิด", "Auto: ON") : L10n.t("Auto: ปิด", "Auto: OFF"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(store.settings.autoCaptureSlidesEnabled ? WipaTheme.dictationInk : WipaTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(store.settings.autoCaptureSlidesEnabled ? WipaTheme.dictationSoft : WipaTheme.subtle)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("เปิด/ปิดการตรวจจับและเก็บสไลด์อัตโนมัติ (เมิน PiP/Timer อัตโนมัติ)", "Toggle automatic unique slide capture (ignores PiP/timers)"))

                    Text(store.settings.slideCaptureHotkey.symbolLabel)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(WipaTheme.textTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(WipaTheme.subtle)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }

                if !systemCapture.capturedSlides.isEmpty {
                    liveCapturedSlidesStrip
                }

                if store.settings.meetingLiveMode != .postOnly {
                    liveMeetingFeedCard
                }

                HStack(spacing: 8) {
                    Button(role: .destructive) {
                        showCancelRecordingConfirm = true
                    } label: {
                        Label(L10n.t("ยกเลิก", "Cancel"), systemImage: "xmark")
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.t("ยกเลิกการอัดเสียงนี้โดยไม่บันทึก", "Discard this recording without saving"))

                    Button {
                        let title = coordinator.draftMeetingTitle
                        let template = coordinator.draftMeetingTemplate
                        coordinator.draftMeetingTitle = ""
                        Task { await coordinator.finishMeetingRecording(title: title, template: template) }
                    } label: {
                        HStack {
                            Image(systemName: "stop.circle.fill")
                            Text(L10n.t("หยุดอัด & สรุป", "Stop & Summarize"))
                                .bold()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.statusRecording)
                    .controlSize(.small)
                }
                .alert(L10n.t("ยกเลิกการอัดเสียงนี้?", "Discard This Recording?"), isPresented: $showCancelRecordingConfirm) {
                    Button(L10n.t("อัดต่อ", "Keep Recording"), role: .cancel) {}
                    Button(L10n.t("ยืนยันยกเลิก (ไม่บันทึก)", "Discard Recording"), role: .destructive) {
                        Task { await coordinator.cancelMeetingRecording() }
                    }
                } message: {
                    let elapsed = formatDuration(coordinator.activeMeetingElapsedTime)
                    let slides = systemCapture.capturedSlides.count
                    Text(slides > 0
                         ? L10n.t(
                            "เสียงที่อัดไป \(elapsed) และสไลด์ \(slides) ภาพจะถูกลบทิ้งทันทีโดยไม่สรุปผล",
                            "The \(elapsed) audio recording and \(slides) captured slides will be permanently discarded."
                         )
                         : L10n.t(
                            "เสียงที่อัดไป \(elapsed) จะถูกลบทิ้งทันทีโดยไม่บันทึกหรือสรุปผล",
                            "The \(elapsed) audio recording will be permanently discarded without saving."
                         ))
                }
            } else {
                let recordReadiness = WipaReadinessService.shared.meetingRecordReadiness(for: selectedAudioSource)
                if !recordReadiness.isReady, let reason = recordReadiness.reason, (selectedAudioSource == .micOnly || systemCapture.isScreenCaptureAuthorized) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(WipaTheme.agentIcon)
                        Text(reason)
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                        Spacer()
                        Button(L10n.t("ตั้งค่า", "Settings")) {
                            store.openSettings(tab: recordReadiness.kind == .needsPermission ? .permissionsHotkeys : .aiModels)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(8)
                    .background(WipaTheme.agentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                HStack(spacing: 8) {
                    Text(L10n.t("โหมดระหว่างอัด:", "Live Mode:"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(WipaTheme.textSecondary)
                    Picker("", selection: $store.settings.meetingLiveMode) {
                        ForEach(MeetingLiveMode.allCases) { mode in
                            Text(mode.shortName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                }

                Toggle(isOn: $store.settings.autoCaptureSlidesEnabled) {
                    Text(L10n.t(
                        "เก็บสไลด์อัตโนมัติ (จับเฉพาะหน้าไม่ซ้ำ + ซิงก์ตามเวลาตอนเล่นซ้ำ)",
                        "Auto-capture unique slides (time-synced replay)"
                    ))
                        .font(.system(size: 11))
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: $store.settings.autoMinimizeOnMeetingRecord) {
                    Text(L10n.t(
                        "ย่อเป็นแถบลอยอัตโนมัติตอนเริ่มอัด (เก็บสไลด์กด \(store.settings.slideCaptureHotkey.symbolLabel))",
                        "Auto-collapse to Floating Mini-Bar when recording (press \(store.settings.slideCaptureHotkey.symbolLabel) for slides)"
                    ))
                        .font(.system(size: 11))
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                .toggleStyle(.checkbox)

                Button {
                    Task { await coordinator.startMeetingRecording(source: selectedAudioSource) }
                } label: {
                    HStack {
                        Image(systemName: recordButtonIcon)
                        Text(recordButtonTitle)
                            .bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.statusRecording)
                .disabled(recorder.isRecording || systemCapture.isCapturingSystemAudio || !recordReadiness.isReady)
                .help(recordReadiness.reason ?? recordButtonTitle)
            }
        }
        .wipaCard(cornerRadius: 16, padding: 14, role: .hero)
        .padding(12)
    }

    private var activeSlideModeSummary: String {
        switch store.settings.slideCaptureMode {
        case .fullScreen:
            return L10n.t("เก็บสไลด์: ทั้งหน้าจอ (ซ่อน Wipa)", "Slide Mode: Full Screen (Hide Wipa)")
        case .selectedWindow:
            return systemCapture.selectedWindowLabel.isEmpty
                ? L10n.t("เก็บสไลด์: เฉพาะหน้าต่าง (อัตโนมัติ)", "Slide Mode: Window (Auto)")
                : L10n.t("หน้าต่าง: \(systemCapture.selectedWindowLabel)", "Window: \(systemCapture.selectedWindowLabel)")
        case .cropRegion:
            return L10n.t("เก็บสไลด์: ลากครอบกรอบเอง", "Slide Mode: Drag to Crop")
        }
    }

    private var liveMeetingFeedCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(liveASR.isTranscribingChunk ? WipaTheme.prismCobalt : WipaTheme.statusReady)
                    .frame(width: 7, height: 7)
                Text(store.settings.meetingLiveMode == .liveCopilot
                     ? L10n.t("ผู้ช่วยสด (Live Transcript + สรุปไหล)", "Live Copilot (Transcript + Rolling Digest)")
                     : L10n.t("ถอดเสียงสด (Live Transcript)", "Live Transcript"))
                    .font(.caption.bold())
                if !liveASR.statusNote.isEmpty {
                    Text("• \(liveASR.statusNote)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if store.settings.meetingLiveMode == .liveCopilot {
                    Button {
                        Task { await liveDigest.generateCatchUp(settings: store.settings) }
                    } label: {
                        HStack(spacing: 4) {
                            if liveDigest.isGeneratingCatchUp {
                                ProgressView().controlSize(.mini).scaleEffect(0.65)
                            } else {
                                Image(systemName: "bolt.fill").font(.system(size: 9))
                            }
                            Text(L10n.t("ตามให้ทัน", "Catch Up"))
                                .font(.caption2.bold())
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(WipaTheme.aiSoft)
                        .foregroundStyle(WipaTheme.aiInk)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(liveDigest.isGeneratingCatchUp || liveASR.segments.isEmpty)
                }
            }

            if !liveDigest.catchUpText.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(L10n.t("สรุปล่าสุด (Catch-up)", "Latest Catch-up"))
                            .font(.caption2.bold())
                            .foregroundStyle(WipaTheme.aiInk)
                        Spacer()
                        Button {
                            liveDigest.catchUpText = ""
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(liveDigest.catchUpText)
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textPrimary)
                        .textSelection(.enabled)
                }
                .padding(8)
                .background(WipaTheme.aiSoft.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if store.settings.meetingLiveMode == .liveCopilot, !liveDigest.digests.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(liveDigest.digests.suffix(2)) { digest in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("• \(digest.topic)")
                                .font(.caption2.bold())
                                .foregroundStyle(WipaTheme.textPrimary)
                            ForEach(digest.keyPoints.prefix(2), id: \.self) { kp in
                                Text("  - \(kp)")
                                    .font(.caption2)
                                    .foregroundStyle(WipaTheme.textSecondary)
                            }
                            if !digest.actionItems.isEmpty {
                                ForEach(digest.actionItems.prefix(2)) { act in
                                    Text("  ✓ \(act.title)\(act.owner.isEmpty ? "" : " (\(act.owner))")")
                                        .font(.caption2)
                                        .foregroundStyle(WipaTheme.statusReady)
                                }
                            }
                        }
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WipaTheme.subtle)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    if liveASR.segments.isEmpty {
                        Text(liveASR.statusNote.isEmpty
                             ? L10n.t("กำลังฟังเสียง... ข้อความจะแสดงเมื่อจบแต่ละช่วง (~8–14 วิ)", "Listening... settled turns appear every ~8–14s")
                             : liveASR.statusNote)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .italic()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        let displayedSegments = liveTranscriptNewestFirst
                            ? Array(liveASR.segments.suffix(12).reversed())
                            : Array(liveASR.segments.suffix(12))
                        ForEach(displayedSegments) { seg in
                            HStack(alignment: .top, spacing: 5) {
                                Text(seg.timestamp)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(seg.speaker)
                                    .font(.caption2.bold())
                                    .foregroundStyle(seg.sourceTrack == "mic" ? WipaTheme.dictationInk : WipaTheme.meetingsInk)
                                Text(seg.text)
                                    .font(.caption2)
                                    .foregroundStyle(seg.refinementState == .draft ? .secondary : WipaTheme.textPrimary)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 72, maxHeight: 140)

            if store.settings.meetingLiveMode == .liveCopilot {
                HStack(spacing: 6) {
                    TextField(L10n.t("ถาม Wipa กลางประชุม...", "Ask Wipa live..."), text: $liveAskInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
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
                        if liveDigest.isAskingLive {
                            ProgressView().controlSize(.mini).scaleEffect(0.7)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(liveAskInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || liveDigest.isAskingLive)
                }

                if let lastReply = liveDigest.liveAskHistory.last(where: { $0.role == "assistant" }) {
                    Text(lastReply.content)
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textSecondary)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WipaTheme.subtle)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .textSelection(.enabled)
                }
            }
        }
        .padding(9)
        .background(WipaTheme.elevated)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
        )
    }

    private var liveCapturedSlidesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(systemCapture.capturedSlides) { slide in
                    liveCapturedSlideTile(slide)
                }
            }
        }
    }

    private func liveCapturedSlideTile(_ slide: MeetingSlideSnapshot) -> some View {
        let imgURL = store.slideURL(for: slide.imageFileName)
        let trimmedOCR = slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPendingOCR = systemCapture.liveOCRActiveSlideID == slide.id
            || systemCapture.liveOCRPendingSlideIDs.contains(slide.id)
        let helpText: String = {
            if !trimmedOCR.isEmpty {
                let short = String(trimmedOCR.replacingOccurrences(of: "\n", with: " ").prefix(120))
                return L10n.t("\(slide.caption)\nOCR (\(slide.ocrEngineUsed)): \(short)\n(คลิกขวาเพื่อคัดลอกข้อความ)", "\(slide.caption)\nOCR (\(slide.ocrEngineUsed)): \(short)\n(Right-click to copy)")
            }
            return L10n.t("\(slide.caption) — คลิกเพื่อดูภาพเต็ม", "\(slide.caption) — Click to open full size")
        }()

        return ZStack(alignment: .topTrailing) {
            ZStack(alignment: .bottomLeading) {
                if let nsImg = NSImage(contentsOf: imgURL) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 92, height: 56)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(WipaTheme.subtle)
                        .frame(width: 92, height: 56)
                        .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                }

                HStack(spacing: 3) {
                    Text(formatDuration(slide.timestamp))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(Color.black.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    if isPendingOCR {
                        Text("OCR…")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(WipaTheme.prismCobalt.opacity(0.88))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    } else if !trimmedOCR.isEmpty {
                        Text("OCR ✓")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(WipaTheme.statusReady.opacity(0.88))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(3)
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
            )
            .onTapGesture {
                NSWorkspace.shared.open(imgURL)
            }
            .contextMenu {
                Button(L10n.t("เปิดดูภาพเต็ม", "Open Full Image")) {
                    NSWorkspace.shared.open(imgURL)
                }
                if !trimmedOCR.isEmpty {
                    Button(L10n.t("คัดลอกข้อความ OCR ของสไลด์นี้", "Copy Slide OCR Text")) {
                        NSPasteboard.general.setString(slide.ocrText, forType: .string)
                        store.lastStatusBanner = L10n.t("คัดลอกข้อความ OCR ของสไลด์แล้ว", "Copied slide OCR text")
                    }
                }
                Divider()
                Button(L10n.t("ลบสไลด์นี้", "Delete Slide"), role: .destructive) {
                    systemCapture.removeCapturedSlide(slide, store: store)
                }
            }
            .help(helpText)

            Button {
                systemCapture.removeCapturedSlide(slide, store: store)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.white, Color.black.opacity(0.7))
            }
            .buttonStyle(.plain)
            .offset(x: 4, y: -4)
            .help(L10n.t("ลบสไลด์นี้", "Delete this slide"))
        }
        .padding(.top, 4)
        .padding(.trailing, 4)
    }

    private var recordButtonIcon: String {
        switch selectedAudioSource {
        case .micAndSystem: return "waveform.badge.plus"
        case .systemOnly: return "speaker.wave.2.circle.fill"
        case .micOnly: return "record.circle.fill"
        }
    }

    private var recordButtonTitle: String {
        switch selectedAudioSource {
        case .micAndSystem: return L10n.t("เริ่มอัดเสียง (ไมค์ + ในเครื่อง)", "Start Recording (Mic + System)")
        case .systemOnly: return L10n.t("เริ่มอัดเสียง (ในเครื่องเท่านั้น)", "Start Recording (System Only)")
        case .micOnly: return L10n.t("เริ่มอัดเสียง (ไมค์เท่านั้น)", "Start Recording (Mic Only)")
        }
    }

    // MARK: - Right Column (Detail Workspace)

    private var liveMeetingFullPane: some View {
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
                             ? L10n.t("กำลังฟังเสียง (~6–11 วิ/ช่วง) • ฟรี Local ASR", "Listening (~6–11s chunks) • Free Local ASR")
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

                if selectedMeeting != nil {
                    Button {
                        showPastMeetingDuringLive = true
                    } label: {
                        Text(L10n.t("ดูประชุมเก่า", "Past Meeting"))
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

                        if liveASR.segments.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "waveform.and.mic")
                                    .font(.system(size: 32))
                                    .foregroundStyle(WipaTheme.prismCobalt.opacity(0.6))
                                Text(L10n.t("กำลังฟังเสียงพูด...", "Listening for speech..."))
                                    .font(.headline)
                                Text(L10n.t("ข้อความถอดเสียงสดจะไหลขึ้นมาอัตโนมัติทุก ~6–11 วินาที (แยกฝั่ง ฉัน / คู่สนทนา ทันที และแยกผู้พูดละเอียดด้วย Pyannote/TitaNet ตอนจบโดยไม่จ่ายซ้ำ)", "Live transcript turns appear every ~6–11 seconds, with full Pyannote/TitaNet speaker alignment at finish with zero duplicate ASR billing."))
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

    @ViewBuilder
    private var rightDetailColumn: some View {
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

    private func activePlaybackURL(for meeting: MeetingRecording) -> URL? {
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

    private func isPlayingMeeting(_ meeting: MeetingRecording) -> Bool {
        guard recorder.isPlaying, let playingURL = recorder.playingURL else { return false }
        let candidates = [meeting.audioFileName, meeting.micAudioFileName, meeting.systemAudioFileName]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .map { store.audioURL(for: $0) }
        return candidates.contains(playingURL)
    }

    private func meetingHasMultipleTracks(_ meeting: MeetingRecording) -> Bool {
        (meeting.micAudioFileName != nil || meeting.systemAudioFileName != nil) && !meeting.audioFileName.isEmpty
    }

    private func meetingHeader(_ meeting: MeetingRecording) -> some View {
        let audioURL = activePlaybackURL(for: meeting)
        let isThisPlaying = isPlayingMeeting(meeting)
        let hasMultiTrack = meetingHasMultipleTracks(meeting)

        return HStack(spacing: 14) {
            Button {
                if let audioURL {
                    recorder.togglePlayback(url: audioURL)
                }
            } label: {
                Image(systemName: isThisPlaying ? "stop.circle.fill" : "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(audioURL != nil ? Color.pink : Color.secondary.opacity(0.45))
            }
            .buttonStyle(.plain)
            .disabled(audioURL == nil)
            .help(audioURL == nil ? L10n.t("ไม่ได้เก็บไฟล์เสียงสำหรับบันทึกนี้", "No audio file saved for this note") : L10n.t("เล่น / หยุดเสียง", "Play / Stop audio"))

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
                    if isThisPlaying && recorder.playbackDuration > 0 {
                        Text("• \(formatDuration(recorder.playbackCurrentTime)) / \(formatDuration(recorder.playbackDuration))")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(WipaTheme.meetingsInk)
                    } else if let tpl = meeting.summary?.templateUsed {
                        Text("• \(tpl.displayName)")
                    }
                }
                .font(.system(size: 11.5))
                .foregroundStyle(WipaTheme.textSecondary)
                .lineLimit(1)

                HStack(spacing: 10) {
                    if isThisPlaying && recorder.playbackDuration > 0 {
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
                            guard isThisPlaying, let nextURL = activePlaybackURL(for: meeting) else { return }
                            let currentPos = recorder.playbackCurrentTime
                            recorder.playAndSeek(url: nextURL, to: currentPos)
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

                Menu {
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
                .help(L10n.t("สรุปการประชุมใหม่ด้วยเทมเพลตอื่น", "Re-summarize this meeting with another template"))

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

    private func summaryTabView(_ meeting: MeetingRecording) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let summary = meeting.summary {
                    sectionCard(title: L10n.t("สรุปภาพรวม", "Overview"), icon: "text.alignleft", tint: WipaTheme.dictationInk) {
                        Text(summary.overview)
                            .wipaReadingBody()
                            .textSelection(.enabled)
                    }

                    if !summary.keyPoints.isEmpty {
                        sectionCard(title: L10n.t("ประเด็นสำคัญ", "Key Takeaways"), icon: "star.fill", tint: WipaTheme.agentInk) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(summary.keyPoints, id: \.self) { point in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("•").bold().foregroundStyle(WipaTheme.agentIcon)
                                        Text(point)
                                            .wipaReadingBody()
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }

                    if !summary.decisions.isEmpty {
                        sectionCard(title: L10n.t("ข้อสรุป / การตัดสินใจ", "Decisions"), icon: "checkmark.seal.fill", tint: WipaTheme.statusReady) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(summary.decisions, id: \.self) { decision in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "checkmark.circle")
                                            .foregroundStyle(WipaTheme.statusReady)
                                            .padding(.top, 3)
                                        Text(decision)
                                            .wipaReadingBody()
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }

                    sectionCard(title: L10n.t("รายการที่ต้องทำ (\(summary.actionItems.count))", "Action Items (\(summary.actionItems.count))"), icon: "checklist", tint: WipaTheme.agentInk) {
                        if summary.actionItems.isEmpty {
                            Text(L10n.t("ไม่พบรายการที่ต้องทำในบันทึกนี้", "No action items found in this meeting"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                if summary.actionItems.count > 1 {
                                    HStack {
                                        Spacer()
                                        Button {
                                            for item in summary.actionItems {
                                                store.addTaskFromActionItem(item, meetingTitle: meeting.title)
                                            }
                                            store.lastStatusBanner = L10n.t(
                                                "ส่งงานทั้งหมด \(summary.actionItems.count) รายการไปที่ผู้ช่วยวิภาแล้ว",
                                                "Sent all \(summary.actionItems.count) action items to Wipa Assistant"
                                            )
                                        } label: {
                                            Label(
                                                L10n.t("ส่งทั้งหมด (\(summary.actionItems.count) งาน) ไปผู้ช่วยวิภา", "Send All (\(summary.actionItems.count)) to Assistant"),
                                                systemImage: "tray.and.arrow.down.fill"
                                            )
                                                .font(.caption)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                }
                                ForEach(summary.actionItems) { item in
                                    HStack(alignment: .center, spacing: 10) {
                                        Image(systemName: item.isCompleted ? "checkmark.square.fill" : "square")
                                            .foregroundStyle(item.isCompleted ? .green : .secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.body)
                                            if !item.owner.isEmpty || !item.dueDate.isEmpty {
                                                Text([item.owner, item.dueDate].filter { !$0.isEmpty }.joined(separator: " • "))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Button {
                                            store.addTaskFromActionItem(item, meetingTitle: meeting.title)
                                        } label: {
                                            Label(L10n.t("ส่งไปผู้ช่วยวิภา", "Send to Assistant"), systemImage: "arrow.right.circle.fill")
                                                .font(.caption)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                    .padding(10)
                                    .background(Color.secondary.opacity(0.07))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 32))
                            .foregroundStyle(WipaTheme.textTertiary)
                        Text(L10n.t("ยังไม่มีข้อมูลสรุปสำหรับบันทึกเสียงนี้", "No Summary Generated Yet"))
                            .font(.headline)
                        Text(L10n.t(
                            "กดปุ่มด้านล่างเพื่อถอดเสียง แยกผู้พูด และสรุปประเด็นสำคัญทันที (โหมดปัจจุบัน: \(AIService.shared.effectiveProvider(settings: store.settings).shortName))",
                            "Click below to transcribe, diarize speakers, and generate a summary (Current AI: \(AIService.shared.effectiveProvider(settings: store.settings).shortName))."
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                        Button {
                            Task { await coordinator.processMeeting(meetingID: meeting.id, template: coordinator.draftMeetingTemplate) }
                        } label: {
                            Label(L10n.t("ถอดเสียง & สรุปบันทึกนี้เลย", "Transcribe & Summarize Now"), systemImage: "sparkles")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WipaTheme.prismCobalt)
                        .controlSize(.regular)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                }
            }
            .padding(20)
        }
    }

    private func transcriptTabView(_ meeting: MeetingRecording) -> some View {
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
    private func syncedSlideMiniStrip(_ meeting: MeetingRecording) -> some View {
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

    private func slidesTabView(_ meeting: MeetingRecording) -> some View {
        let isThisPlaying = isPlayingMeeting(meeting)
        let syncedSlide: MeetingSlideSnapshot? = {
            if isThisPlaying {
                return meeting.activeSlide(at: recorder.playbackCurrentTime)
            }
            if let manualID = manuallySelectedSlideID,
               let match = meeting.slides.first(where: { $0.id == manualID }) {
                return match
            }
            return meeting.slides.first
        }()

        return ScrollView {
            if meeting.slides.isEmpty {
                ContentUnavailableView(
                    L10n.t("ยังไม่มีภาพสไลด์ในบันทึกนี้", "No Slides Captured Yet"),
                    systemImage: "photo.on.rectangle.angled",
                    description: Text(L10n.t(
                        "ระหว่างอัดเสียงประชุม เปิด \"เก็บสไลด์อัตโนมัติ\" หรือกด \(store.settings.slideCaptureHotkey.symbolLabel) เพื่อบันทึกภาพสไลด์คู่กับเวลา",
                        "While recording a meeting, enable \"Auto Slide\" or press \(store.settings.slideCaptureHotkey.symbolLabel) to capture slides with timestamps."
                    ))
                )
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    // Time-Synced Slide Replay Stage
                    if let stageSlide = syncedSlide {
                        let stageURL = store.slideURL(for: stageSlide.imageFileName)
                        let currentIdx = meeting.slides.firstIndex(where: { $0.id == stageSlide.id }) ?? 0
                        let appearances = meeting.appearanceTimestamps(for: stageSlide.id)

                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: isThisPlaying ? "play.rectangle.fill" : "rectangle.on.rectangle")
                                    .foregroundStyle(WipaTheme.aiInk)
                                Text(L10n.t("สไลด์ที่ \(currentIdx + 1) จาก \(meeting.slides.count)", "Slide \(currentIdx + 1) of \(meeting.slides.count)"))
                                    .font(.system(size: 13.5, weight: .semibold))
                                if isThisPlaying {
                                    WipaPillBadge(
                                        text: L10n.t("กำลังซิงก์ตามเสียง", "Synced to Audio"),
                                        icon: "waveform",
                                        ink: WipaTheme.meetingsInk,
                                        tint: WipaTheme.meetingsSoft
                                    )
                                }
                                if stageSlide.isAutoCaptured {
                                    WipaPillBadge(
                                        text: "Auto",
                                        icon: "sparkles",
                                        ink: WipaTheme.dictationInk,
                                        tint: WipaTheme.dictationSoft
                                    )
                                }
                                Spacer()
                                HStack(spacing: 4) {
                                    Button {
                                        let prevIdx = max(0, currentIdx - 1)
                                        let target = meeting.slides[prevIdx]
                                        manuallySelectedSlideID = target.id
                                        if isThisPlaying, let audioURL = activePlaybackURL(for: meeting) {
                                            recorder.playAndSeek(url: audioURL, to: target.timestamp)
                                        }
                                    } label: {
                                        Image(systemName: "chevron.left")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(currentIdx == 0)

                                    Button {
                                        let nextIdx = min(meeting.slides.count - 1, currentIdx + 1)
                                        let target = meeting.slides[nextIdx]
                                        manuallySelectedSlideID = target.id
                                        if isThisPlaying, let audioURL = activePlaybackURL(for: meeting) {
                                            recorder.playAndSeek(url: audioURL, to: target.timestamp)
                                        }
                                    } label: {
                                        Image(systemName: "chevron.right")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(currentIdx >= meeting.slides.count - 1)

                                    Button(L10n.t("เปิดเต็มจอ", "Open Full")) {
                                        NSWorkspace.shared.open(stageURL)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }

                            if let nsImage = NSImage(contentsOf: stageURL) {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxWidth: .infinity, maxHeight: 340)
                                    .background(Color.black.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .onTapGesture {
                                        NSWorkspace.shared.open(stageURL)
                                    }
                            }

                            HStack(spacing: 6) {
                                Text(appearances.count > 1 ? L10n.t("ปรากฏในช่วงเวลา:", "Appeared at:") : L10n.t("ช่วงเวลา:", "Timestamp:"))
                                    .font(.caption)
                                    .foregroundStyle(WipaTheme.textSecondary)
                                ForEach(Array(appearances.enumerated()), id: \.offset) { _, ts in
                                    Button {
                                        manuallySelectedSlideID = stageSlide.id
                                        if let audioURL = activePlaybackURL(for: meeting) {
                                            recorder.playAndSeek(url: audioURL, to: ts)
                                        }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 8))
                                            Text(formatDuration(ts))
                                                .font(.caption.monospaced().bold())
                                        }
                                        .foregroundStyle(WipaTheme.aiInk)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(WipaTheme.aiSoft)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }
                        }
                        .padding(14)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(isThisPlaying ? WipaTheme.aiInk.opacity(0.45) : Color.secondary.opacity(0.16), lineWidth: 1.2)
                        )
                    }

                    HStack(spacing: 10) {
                        Text(L10n.t("ภาพสไลด์ไม่ซ้ำทั้งหมด (\(meeting.slides.count) หน้า)", "Unique Slides (\(meeting.slides.count))"))
                            .font(.headline)
                        if meeting.effectiveSlideTimeline.count > meeting.slides.count {
                            WipaPillBadge(
                                text: L10n.t("เปลี่ยนหน้า \(meeting.effectiveSlideTimeline.count) ครั้ง", "\(meeting.effectiveSlideTimeline.count) transitions"),
                                icon: "arrow.triangle.2.circlepath",
                                ink: WipaTheme.textSecondary,
                                tint: WipaTheme.subtle
                            )
                        }
                        Spacer()
                        let isThisMeetingRunningOCR = slideOCR.isRunningOCR(for: meeting.id)
                        let ocrProgress = slideOCR.ocrProgressByMeeting[meeting.id]
                        Button {
                            Task { await coordinator.runSlideOCR(meetingID: meeting.id, forceReprocess: true) }
                        } label: {
                            HStack(spacing: 5) {
                                if isThisMeetingRunningOCR {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "text.viewfinder")
                                }
                                if isThisMeetingRunningOCR {
                                    if let p = ocrProgress, p.total > 0 {
                                        Text(L10n.t("กำลังอ่าน OCR (\(p.completed)/\(p.total))...", "Running OCR (\(p.completed)/\(p.total))..."))
                                    } else {
                                        Text(L10n.t("กำลังอ่าน OCR...", "Running OCR..."))
                                    }
                                } else {
                                    Text(L10n.t("อ่านข้อความสไลด์ (OCR)", "Run Slide OCR"))
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isThisMeetingRunningOCR)
                    }

                    let columns = [GridItem(.adaptive(minimum: 290), spacing: 16)]
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(meeting.slides) { slide in
                            let imgURL = store.slideURL(for: slide.imageFileName)
                            let isActive = syncedSlide?.id == slide.id
                            let appearances = meeting.appearanceTimestamps(for: slide.id)

                            VStack(alignment: .leading, spacing: 8) {
                                if let nsImage = NSImage(contentsOf: imgURL) {
                                    Image(nsImage: nsImage)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(maxHeight: 190)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .onTapGesture {
                                            manuallySelectedSlideID = slide.id
                                            if isThisPlaying, let audioURL = activePlaybackURL(for: meeting) {
                                                recorder.playAndSeek(url: audioURL, to: slide.timestamp)
                                            }
                                        }
                                }
                                HStack(spacing: 5) {
                                    ForEach(Array(appearances.prefix(3).enumerated()), id: \.offset) { _, ts in
                                        Button {
                                            manuallySelectedSlideID = slide.id
                                            if let audioURL = activePlaybackURL(for: meeting) {
                                                recorder.playAndSeek(url: audioURL, to: ts)
                                            }
                                        } label: {
                                            HStack(spacing: 3) {
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 8))
                                                Text(formatDuration(ts))
                                                    .font(.caption.monospaced().bold())
                                            }
                                            .foregroundStyle(WipaTheme.aiInk)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(WipaTheme.aiSoft)
                                            .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                        .help(L10n.t("คลิกเพื่อฟังเสียงช่วงที่เปิดสไลด์นี้", "Click to play audio when this slide appeared"))
                                    }
                                    if isActive && isThisPlaying {
                                        WipaPillBadge(
                                            text: L10n.t("กำลังแสดง", "Now"),
                                            icon: "waveform",
                                            ink: WipaTheme.meetingsInk,
                                            tint: WipaTheme.meetingsSoft
                                        )
                                    } else if slide.isAutoCaptured {
                                        WipaPillBadge(
                                            text: "Auto",
                                            icon: "sparkles",
                                            ink: WipaTheme.dictationInk,
                                            tint: WipaTheme.dictationSoft
                                        )
                                    }
                                    if !slide.ocrEngineUsed.isEmpty {
                                        WipaPillBadge(
                                            text: slide.ocrEngineUsed,
                                            icon: "text.viewfinder",
                                            ink: WipaTheme.dictationInk,
                                            tint: WipaTheme.dictationSoft
                                        )
                                    }
                                    Spacer()
                                    Button(L10n.t("เปิดดูเต็มจอ", "Open Full")) {
                                        NSWorkspace.shared.open(imgURL)
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption)
                                }

                                if !slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(L10n.t("ข้อความที่อ่านจากสไลด์ (OCR)", "Extracted Slide Text (OCR)"))
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(WipaTheme.textSecondary)
                                            Spacer()
                                            Button {
                                                NSPasteboard.general.clearContents()
                                                NSPasteboard.general.setString(slide.ocrText, forType: .string)
                                            } label: {
                                                Image(systemName: "doc.on.doc")
                                                    .font(.system(size: 10.5))
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundStyle(WipaTheme.textSecondary)
                                            .help(L10n.t("คัดลอกข้อความ OCR ของสไลด์นี้", "Copy OCR text from this slide"))
                                        }
                                        ScrollView {
                                            Text(slide.ocrText)
                                                .font(.system(size: 11.5))
                                                .lineSpacing(3)
                                                .foregroundStyle(WipaTheme.textPrimary)
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .frame(maxHeight: 92)
                                    }
                                    .padding(8)
                                    .background(WipaTheme.subtle)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                            .padding(10)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(
                                        isActive ? WipaTheme.aiInk.opacity(0.75) : Color.secondary.opacity(0.15),
                                        lineWidth: isActive ? 2 : 1
                                    )
                            )
                        }
                    }
                }
                .padding(20)
            }
        }
    }

    private func mindMapTabView(_ meeting: MeetingRecording) -> some View {
        ScrollView([.horizontal, .vertical]) {
            if let root = meeting.summary?.mindMap {
                MindMapNodeView(node: root, depth: 0)
                    .padding(28)
            } else {
                Text(L10n.t("ยังไม่มีข้อมูล Mind Map", "No Mind Map data yet"))
                    .foregroundStyle(.secondary)
                    .padding(32)
            }
        }
    }

    private func askWipaTabView(_ meeting: MeetingRecording) -> some View {
        let askReadiness = WipaReadinessService.shared.meetingLLMReadiness
        let quickPrompts: [String] = L10n.isEnglish
            ? ["Summarize action items", "What decisions were made?", "Draft follow-up email"]
            : ["สรุปสิ่งที่ต้องทำต่อ", "มีการตัดสินใจอะไรบ้าง", "ร่างอีเมลสรุปประชุม"]

        return VStack(spacing: 0) {
            if !askReadiness.isReady, let reason = askReadiness.reason {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.t("ไปหน้าตั้งค่า", "Open Settings")) {
                        store.openSettings(tab: .aiModels)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(10)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding([.horizontal, .top], 16)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if meeting.askHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L10n.t("Ask Wipa — ถาม-ตอบจากเนื้อหาการประชุมนี้", "Ask Wipa — Q&A About This Meeting"))
                                .font(.headline)
                            Text(L10n.t("ลองเลือกคำถามด่วนหรือพิมพ์ถามเองได้เลย:", "Pick a quick prompt or ask anything below:"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack {
                                ForEach(quickPrompts, id: \.self) { prompt in
                                    Button(prompt) {
                                        Task { await coordinator.askWipa(question: prompt, meetingID: meeting.id, includeSlideOCR: askIncludeSlideOCR) }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(!askReadiness.isReady)
                                    .opacity(askReadiness.isReady ? 1.0 : 0.5)
                                }
                            }
                        }
                        .padding(16)
                    } else {
                        ForEach(meeting.askHistory) { msg in
                            HStack {
                                if msg.role == "user" { Spacer() }
                                Text(msg.content)
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .background(msg.role == "user" ? Color.accentColor.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                if msg.role != "user" { Spacer() }
                            }
                        }
                    }
                }
                .padding(20)
            }

            Divider()

            VStack(spacing: 8) {
                let slidesWithOCR = meeting.slides.filter { !$0.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
                HStack(spacing: 8) {
                    Text(L10n.t("ข้อมูลที่ส่งให้ AI:", "Context:"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Label(L10n.t("คำถอดเสียง", "Transcript"), systemImage: "waveform")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())

                    Button {
                        askIncludeSlideOCR.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: askIncludeSlideOCR ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10.5))
                            Text(
                                slidesWithOCR > 0
                                    ? L10n.t("รวม OCR สไลด์ (\(slidesWithOCR))", "Include Slide OCR (\(slidesWithOCR))")
                                    : L10n.t("รวม OCR สไลด์", "Include Slide OCR")
                            )
                            .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(
                            askIncludeSlideOCR && slidesWithOCR > 0
                                ? Color.purple.opacity(0.16)
                                : Color.primary.opacity(0.06)
                        )
                        .foregroundStyle(
                            askIncludeSlideOCR && slidesWithOCR > 0
                                ? Color.purple
                                : Color.secondary
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    askIncludeSlideOCR && slidesWithOCR > 0 ? Color.purple.opacity(0.45) : Color.clear,
                                    lineWidth: 0.8
                                )
                        )
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(slidesWithOCR == 0)
                    .opacity(slidesWithOCR == 0 ? 0.5 : 1.0)
                    .help(L10n.t("เลือกว่าจะส่งข้อความ OCR จากสไลด์เข้าไปช่วยตอบด้วยหรือไม่ (ปิดเพื่อถามเฉพาะจากเสียงและสรุป)", "Toggle whether to include Slide OCR text in Ask Wipa context (turn off to ask from transcript & summary only)"))

                    Spacer()

                    if !meeting.askHistory.isEmpty {
                        Button {
                            coordinator.clearAskHistory(meetingID: meeting.id)
                        } label: {
                            Label(L10n.t("ล้างแชต", "Clear Chat"), systemImage: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 10) {
                    TextField(L10n.t("ถามอะไรก็ได้เกี่ยวกับการประชุมนี้...", "Ask anything about this meeting..."), text: $askInput)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!askReadiness.isReady)
                        .onSubmit {
                            if askReadiness.isReady { sendAsk(meetingID: meeting.id) }
                        }

                    Button(L10n.t("ถาม", "Ask")) {
                        sendAsk(meetingID: meeting.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!askReadiness.isReady || askInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(askReadiness.isReady ? 1.0 : 0.5)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func sendAsk(meetingID: UUID) {
        let q = askInput
        askInput = ""
        Task { await coordinator.askWipa(question: q, meetingID: meetingID, includeSlideOCR: askIncludeSlideOCR) }
    }

    private func sectionCard<Content: View>(title: String, icon: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wipaCard(cornerRadius: 14, padding: 18)
    }

    private func importAudioFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await coordinator.importMeetingAudio(from: url, template: coordinator.draftMeetingTemplate) }
        }
    }

    private func parseTimestampSeconds(_ timestamp: String) -> TimeInterval {
        let cleaned = timestamp.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        let parts = cleaned.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        } else if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
        return 0
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

struct MindMapNodeView: View {
    let node: MindMapNode
    let depth: Int

    private var nodeColor: Color {
        switch depth {
        case 0: return .pink
        case 1: return .cyan
        case 2: return .orange
        default: return .purple
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            Text(node.title)
                .font(depth == 0 ? .headline : .subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(nodeColor.opacity(depth == 0 ? 0.22 : 0.13))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(nodeColor.opacity(0.7), lineWidth: 1.2)
                        )
                )
                .frame(maxWidth: 240, alignment: .leading)

            if !node.children.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(node.children) { child in
                        HStack(spacing: 10) {
                            Rectangle()
                                .fill(nodeColor.opacity(0.45))
                                .frame(width: 22, height: 1.5)
                            MindMapNodeView(node: child, depth: depth + 1)
                        }
                    }
                }
            }
        }
    }
}
