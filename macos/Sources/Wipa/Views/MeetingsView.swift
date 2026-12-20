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
    @ObservedObject var usageTracker = AIUsageTracker.shared

    @State var selectedAudioSource: MeetingAudioSource = .micAndSystem
    @State var searchQuery: String = ""
    @State var detailTab: MeetingDetailTab = .summary
    @State var askInput: String = ""
    @State var liveAskInput: String = ""
    @State var showPastMeetingDuringLive: Bool = false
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
