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
    @ObservedObject var liveTranslate = LiveTranslationService.shared
    @ObservedObject var liveDigest = LiveMeetingDigestService.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var captureRunner = MeetingCaptureRunner.shared
    @ObservedObject var postProcessRunner = MeetingPostProcessRunner.shared
    @ObservedObject var meetingHistory = MeetingHistoryStore.shared
    @ObservedObject var usageTracker = AIUsageTracker.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.wipaIsCompactWindow) private var isCompactWindow
    @Environment(\.wipaIsNarrowContent) private var isNarrowContent

    enum MeetingSurfaceMode: String, CaseIterable, Identifiable {
        case liveStudio
        case library
        var id: String { rawValue }
    }

    let isPopoutWindow: Bool
    @State var surfaceMode: MeetingSurfaceMode
    @State var showRecorderOptionsPopover: Bool = false

    init(initialSurface: MeetingSurfaceMode? = nil, isPopoutWindow: Bool = false) {
        self.isPopoutWindow = isPopoutWindow
        // Always default to Record-First (.liveStudio) so Voice Notes matches Dictate & Assistant
        // and users never accidentally misclick inside Library thinking they are recording.
        let resolved: MeetingSurfaceMode = initialSurface ?? .liveStudio
        _surfaceMode = State(initialValue: resolved)
    }

    @State var selectedAudioSource: MeetingAudioSource = .micAndSystem
    @State var searchQuery: String = ""
    @State var detailTab: MeetingDetailTab = .summary
    @State var askInput: String = ""
    @State var liveAskInput: String = ""
    @AppStorage("wipa.liveTranscriptNewestFirst") var liveTranscriptNewestFirst: Bool = false
    @State var showCancelRecordingConfirm: Bool = false
    @State var speakerToRename: String? = nil
    @State var speakerRenameDraft: String = ""
    @State var saveVoiceprintOnRename: Bool = true
    @State var isEnrollingVoiceprint: Bool = false
    @State var voiceprintEnrollBanner: String? = nil
    @State var meetingToRename: MeetingRecording? = nil
    @State var meetingRenameDraft: String = ""
    @State var meetingToDelete: MeetingRecording? = nil
    @State var selectedTrack: PlaybackTrackChoice = .mix
    @State var transcriptDisplayMode: TranscriptDisplayMode = .bilingual
    @State var showRetranscribePopover: Bool = false
    @State var retranscribeScope: RetranscribeScope = .full
    @State var retranscribeRangeStartText: String = "00:00"
    @State var retranscribeRangeEndText: String = "01:00"
    @State var segmentToRetranscribeID: UUID? = nil
    @State var segmentRetranscribeStartText: String = "00:00"
    @State var segmentRetranscribeEndText: String = "00:15"
    @State var isSelectingTranscriptSegments: Bool = false
    @State var selectedTranscriptSegmentIDs: Set<UUID> = []
    @State var lastClickedTranscriptSegmentID: UUID? = nil
    @State var selectionBaseTranscriptSegmentIDs: Set<UUID> = []
    @State var showBatchRetranscribePopover: Bool = false
    @State var showConfirmDeleteSegments: Bool = false
    @State var retranscribeMode: MeetingTranscriptionMode = .auto
    @State var retranscribeLanguage: SpeechLanguage = .auto
    @State var retranscribeVoiceIsolation: Bool = false
    @State var manuallySelectedSlideID: UUID? = nil
    @State var showSlidePickerPopover: Bool = false
    @AppStorage("wipa.askIncludeSlideOCR") var askIncludeSlideOCR: Bool = true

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

    enum RetranscribeScope: String, CaseIterable, Identifiable {
        case full = "full"
        case range = "range"
        var id: String { rawValue }
        var title: String {
            switch self {
            case .full: return L10n.t("ทั้งไฟล์", "Full Audio")
            case .range: return L10n.t("เฉพาะช่วงเวลา", "Time Range")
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

    var filteredMeetings: [MeetingRecording] {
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

    var selectedMeeting: MeetingRecording? {
        store.meetings.first { $0.id == store.selectedMeetingID }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !isCompactWindow || isPopoutWindow || captureRunner.isMeetingRecordingActive {
                meetingsHeaderBar
                Divider()
            }

            Group {
                if isPopoutWindow {
                    if surfaceMode == .liveStudio {
                        liveStudioSurface
                    } else {
                        librarySurface
                    }
                } else if captureRunner.isMeetingRecordingActive {
                    liveStudioSurface
                } else {
                    librarySurface
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .alert(L10n.t("กดเริ่มอัดโดยไม่ได้ตั้งใจใช่ไหม?", "Started by mistake?"), isPresented: Binding(
            get: { coordinator.pendingAccidentalMeetingStop != nil },
            set: { if !$0 && coordinator.pendingAccidentalMeetingStop != nil { coordinator.discardPendingMeeting() } }
        )) {
            Button(L10n.t("ลบทิ้ง", "Discard"), role: .destructive) {
                coordinator.discardPendingMeeting()
            }
            Button(L10n.t("เก็บไว้", "Keep"), role: .cancel) {
                Task { await coordinator.confirmKeepPendingMeeting() }
            }
        } message: {
            Text(L10n.t(
                "จับเสียงได้เพียงไม่กี่คำ ต้องการเก็บการประชุมนี้ไว้หรือลบทิ้ง?",
                "Only a few words were captured. Keep this meeting or discard it."
            ))
        }
    }

    // MARK: - Surface Header & Split Surfaces (Phase 2.2)

    private var meetingsHeaderBar: some View {
        let compactHeader = isPopoutWindow || isCompactWindow
        return HStack(alignment: .center, spacing: compactHeader ? 8 : 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(isPopoutWindow
                         ? (surfaceMode == .liveStudio
                            ? L10n.t("สตูดิโออัดประชุมสด", "Live Meeting Studio")
                            : L10n.t("คลังบันทึกการประชุม", "Meeting Library"))
                         : (isCompactWindow
                            ? L10n.t("บันทึก & สรุป", "Voice Notes")
                            : L10n.t("บันทึกประชุม", "Voice Notes")))
                        .font(.system(size: compactHeader ? 15.5 : 20, weight: .semibold))
                        .kerning(-0.25)
                        .lineLimit(1)
                        .foregroundStyle(WipaTheme.textPrimary)

                    if captureRunner.isMeetingRecordingActive {
                        WipaPillBadge(
                            text: captureRunner.isMeetingPaused
                                ? L10n.t("พักอัด", "Paused")
                                : L10n.t("สด • \(formatDuration(captureRunner.activeMeetingElapsedTime))", "Live • \(formatDuration(captureRunner.activeMeetingElapsedTime))"),
                            icon: "record.circle.fill",
                            ink: WipaTheme.statusRecording,
                            tint: WipaTheme.statusRecordingSoft
                        )
                    }

                    if !postProcessRunner.activeProcessingMeetingIDs.isEmpty {
                        WipaPillBadge(
                            text: L10n.t("สรุป \(postProcessRunner.activeProcessingMeetingIDs.count)", "Processing \(postProcessRunner.activeProcessingMeetingIDs.count)"),
                            icon: "sparkles",
                            ink: WipaTheme.aiInk,
                            tint: WipaTheme.aiSoft
                        )
                    }
                }
                if !compactHeader {
                    Text(L10n.t("พร้อมเริ่มบันทึกเสียงได้ทันที หรือเลือกดูสรุปและสไลด์ย้อนหลัง", "Ready to record immediately, or browse past summaries and slides."))
                        .font(.system(size: 12))
                        .foregroundStyle(WipaTheme.textSecondary)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            if !isPopoutWindow {
                if captureRunner.isMeetingRecordingActive {
                    Button {
                        Task { await coordinator.finishMeetingRecording(title: coordinator.draftMeetingTitle, template: coordinator.draftMeetingTemplate) }
                    } label: {
                        Label(L10n.t("หยุด & สรุป", "Stop & Summarize"), systemImage: "stop.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.statusRecording)
                    .controlSize(.small)
                    .fixedSize()
                } else if !isCompactWindow {
                    Button {
                        openWindow(id: "meeting-studio")
                    } label: {
                        Image(systemName: "arrow.up.forward.square")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.t("เปิดสตูดิโออัดสดแยกหน้าต่าง (Pop-out)", "Pop out Live Meeting Studio in a separate window"))
                }
            }
        }
        .padding(.horizontal, compactHeader ? 14 : 20)
        .padding(.vertical, compactHeader ? 9 : 12)
        .background(Color.clear)
    }

    @ViewBuilder
    private var liveStudioSurface: some View {
        if isPopoutWindow || isCompactWindow {
            if captureRunner.isMeetingRecordingActive {
                VStack(spacing: 0) {
                    recorderPanel
                    Divider()
                    liveMeetingFullPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        recorderPanel
                        if !isPopoutWindow && !meetingHistory.meetings.isEmpty {
                            recentMeetingsQuickList(isCompact: true)
                                .padding(.horizontal, 12)
                        }
                    }
                    .padding(.bottom, 12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            HSplitView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        recorderPanel
                        if !captureRunner.isMeetingRecordingActive && !meetingHistory.meetings.isEmpty {
                            recentMeetingsQuickList(isCompact: false)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 12)
                        }
                    }
                }
                .frame(minWidth: 260, idealWidth: 295, maxWidth: 380)

                Group {
                    if captureRunner.isMeetingRecordingActive {
                        liveMeetingFullPane
                    } else if !meetingHistory.meetings.isEmpty {
                        rightDetailColumn
                    } else {
                        liveStudioIdleGuide
                    }
                }
                .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func recentMeetingsQuickList(isCompact: Bool) -> some View {
        let recent = Array(meetingHistory.meetings.prefix(5))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("บันทึกล่าสุด (\(meetingHistory.meetings.count))", "Recent Notes (\(meetingHistory.meetings.count))"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WipaTheme.textSecondary)
                Spacer()
                Button {
                    if isCompact {
                        WipaWindowModeController.shared.setCompactMode(false)
                    }
                    withAnimation(.easeInOut(duration: 0.16)) {
                        surfaceMode = .library
                    }
                } label: {
                    Text(isCompact ? L10n.t("เปิดคลังเต็ม ⤢", "Open Library ⤢") : L10n.t("ดูทั้งหมด →", "View All →"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(WipaTheme.dictationInk)
            }
            .padding(.horizontal, 2)

            ForEach(recent) { meeting in
                let isSelected = store.selectedMeetingID == meeting.id
                Button {
                    store.selectedMeetingID = meeting.id
                    if isCompact {
                        WipaWindowModeController.shared.setCompactMode(false)
                        withAnimation(.easeInOut(duration: 0.16)) {
                            surfaceMode = .library
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(meeting.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(WipaTheme.textPrimary)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                Text(meeting.createdAt, style: .date)
                                if meeting.durationSeconds > 0 {
                                    Text("• \(formatDuration(meeting.durationSeconds))")
                                        .monospacedDigit()
                                }
                            }
                            .font(.system(size: 10.5))
                            .foregroundStyle(WipaTheme.textSecondary)
                        }
                        Spacer(minLength: 4)
                        if meeting.isProcessing {
                            ProgressView().controlSize(.mini)
                        } else if !meeting.slides.isEmpty {
                            WipaPillBadge(
                                text: L10n.t("\(meeting.slides.count) สไลด์", "\(meeting.slides.count) slides"),
                                ink: WipaTheme.meetingsInk,
                                tint: WipaTheme.meetingsSoft
                            )
                        } else if let actions = meeting.summary?.actionItems.count, actions > 0 {
                            WipaPillBadge(
                                text: L10n.t("\(actions) งาน", "\(actions) tasks"),
                                ink: WipaTheme.agentInk,
                                tint: WipaTheme.agentSoft
                            )
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(!isCompact && isSelected ? WipaTheme.meetingsSoft : WipaTheme.cardSurfaceTint(for: store.settings.glassFinish, isHero: false))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(!isCompact && isSelected ? WipaTheme.meetingsInk.opacity(0.45) : WipaTheme.borderHairline, lineWidth: 1)
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var liveStudioIdleGuide: some View {
        VStack(spacing: 18) {
            Image(systemName: "waveform.badge.mic")
                .font(.system(size: 44))
                .foregroundStyle(WipaTheme.meetingsInk.gradient)

            Text(L10n.t("พร้อมเริ่มบันทึกการประชุม", "Ready to Capture Meeting"))
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(WipaTheme.textPrimary)

            Text(L10n.t(
                "ตั้งชื่อประชุม เลือกแหล่งเสียง (ไมค์ + เสียงในเครื่อง) แล้วกดเริ่มอัดทางด้านซ้าย — หรือนำเข้าไฟล์เสียง .m4a / .mp3 / .wav ได้ทันที",
                "Set a title, choose an audio source (Mic + System Audio), and start recording on the left — or import an .m4a / .mp3 / .wav file."
            ))
            .font(.system(size: 13.5))
            .foregroundStyle(WipaTheme.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 440)

            HStack(spacing: 10) {
                Button {
                    importAudioFile()
                } label: {
                    Label(L10n.t("นำเข้าไฟล์เสียง", "Import Audio File"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)

                if !isPopoutWindow && !meetingHistory.meetings.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            surfaceMode = .library
                        }
                    } label: {
                        Label(L10n.t("เปิดคลังบันทึก (\(meetingHistory.meetings.count))", "Open Library (\(meetingHistory.meetings.count))"), systemImage: "books.vertical")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.prismCobalt)
                }
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var librarySurface: some View {
        VStack(spacing: 0) {
            if !isPopoutWindow {
                recordHeroCard
                Divider()
            }

            if isCompactWindow && !isPopoutWindow {
                leftListColumn
            } else {
                HSplitView {
                    leftListColumn
                        .frame(minWidth: 220, idealWidth: 245, maxWidth: 320)

                    rightDetailColumn
                        .frame(minWidth: 300, maxWidth: .infinity)
                }
            }
        }
    }

    private var recordHeroCard: some View {
        let compactHero = isCompactWindow || isNarrowContent
        let orbSize: CGFloat = compactHero ? 42 : 46

        let recordOrb = Button {
            Task { await coordinator.startMeetingRecording(source: selectedAudioSource) }
        } label: {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [WipaTheme.statusRecording, WipaTheme.meetingsInk],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: orbSize, height: orbSize)
                    .shadow(color: WipaTheme.statusRecording.opacity(0.35), radius: 6, y: 2)

                Image(systemName: "record.circle.fill")
                    .font(.system(size: compactHero ? 20 : 22, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .help(L10n.t("เริ่มอัดเสียงประชุมทันที (⌘⇧R)", "Start meeting recording immediately (⌘⇧R)"))

        let controlsRow = HStack(spacing: 6) {
            Menu {
                ForEach(MeetingAudioSource.allCases) { src in
                    Button {
                        selectedAudioSource = src
                    } label: {
                        if selectedAudioSource == src {
                            Label(src.displayName, systemImage: "checkmark")
                        } else {
                            Text(src.displayName)
                        }
                    }
                }
            } label: {
                Text(selectedAudioSource.shortName)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()
            .help(L10n.t("เลือกแหล่งเสียงสำหรับอัดประชุม", "Choose audio source for recording"))

            Button {
                importAudioFile()
            } label: {
                Label(L10n.t("นำเข้าเสียง", "Import"), systemImage: "square.and.arrow.down")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            .help(L10n.t("นำเข้าไฟล์เสียง .m4a / .mp3 / .wav (⌘I)", "Import .m4a / .mp3 / .wav audio file (⌘I)"))

            Spacer(minLength: 4)

            Button {
                showRecorderOptionsPopover.toggle()
            } label: {
                Label(L10n.t("ตัวเลือก", "Options"), systemImage: "slider.horizontal.3")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            .help(L10n.t("ตัวเลือกการอัด (ชื่อเรื่อง, เทมเพลต, สไลด์อัตโนมัติ)", "Recording options (title, template, auto-slides)"))
            .popover(isPresented: $showRecorderOptionsPopover, arrowEdge: .bottom) {
                recorderOptionsPopoverContent
            }
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                recordOrb

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(L10n.t("พร้อมอัดประชุม", "Ready to Record"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(WipaTheme.textPrimary)
                        if !postProcessRunner.activeProcessingMeetingIDs.isEmpty {
                            WipaPillBadge(
                                text: L10n.t("สรุป \(postProcessRunner.activeProcessingMeetingIDs.count)", "Processing \(postProcessRunner.activeProcessingMeetingIDs.count)"),
                                icon: "sparkles",
                                ink: WipaTheme.aiInk,
                                tint: WipaTheme.aiSoft
                            )
                        }
                        Spacer(minLength: 4)
                        WipaPillBadge(
                            text: "⌘⇧R",
                            ink: WipaTheme.statusRecording,
                            tint: WipaTheme.statusRecordingSoft
                        )
                    }

                    Text(
                        selectedAudioSource.shortName
                        + (store.settings.autoCaptureSlidesEnabled ? L10n.t(" • เก็บสไลด์อัตโนมัติ", " • Auto-Slide") : "")
                        + (store.settings.meetingLiveMode != .postOnly ? " • Live" : "")
                        + " • \(L10n.t("\(meetingHistory.meetings.count) บันทึก", "\(meetingHistory.meetings.count) notes"))"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .lineLimit(1)
                }
            }

            controlsRow
        }
        .wipaCard(cornerRadius: 14, padding: compactHero ? 11 : 14, role: .reading)
        .padding(.horizontal, compactHero ? 12 : 20)
        .padding(.vertical, compactHero ? 10 : 12)
    }


    // MARK: - Shared Helpers

    func sectionCard<Content: View>(title: String, icon: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wipaCard(cornerRadius: 14, padding: 18)
    }

    func importAudioFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { await coordinator.importMeetingAudio(from: url, template: coordinator.draftMeetingTemplate) }
        }
    }

    func parseTimestampSeconds(_ timestamp: String) -> TimeInterval {
        let cleaned = timestamp.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        let parts = cleaned.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        } else if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
        return 0
    }

    func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
