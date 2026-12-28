import Foundation

enum SummaryTemplate: String, Codable, CaseIterable, Identifiable {
    case meetingNotes = "meeting_notes"
    case executive = "executive"
    case brainstorm = "brainstorm"
    case interview = "interview"
    case standup = "standup"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .meetingNotes: return L10n.t("สรุปการประชุม (Meeting Notes)", "Meeting Notes")
        case .executive: return L10n.t("สรุปผู้บริหาร (Executive Brief)", "Executive Brief")
        case .brainstorm: return L10n.t("ระดมสมอง (Brainstorm)", "Brainstorm")
        case .interview: return L10n.t("บทสัมภาษณ์ (Interview)", "Interview")
        case .standup: return "Daily Standup"
        }
    }

    var icon: String {
        switch self {
        case .meetingNotes: return "doc.text.fill"
        case .executive: return "briefcase.fill"
        case .brainstorm: return "lightbulb.fill"
        case .interview: return "person.2.fill"
        case .standup: return "clock.arrow.circlepath"
        }
    }
}

enum SlideCaptureMode: String, Codable, CaseIterable, Identifiable {
    case fullScreen = "full_screen"
    case selectedWindow = "selected_window"
    case cropRegion = "crop_region"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fullScreen: return L10n.t("ทั้งหน้าจอ (ซ่อน Wipa)", "Full Screen (Hide Wipa)")
        case .selectedWindow: return L10n.t("เฉพาะหน้าต่างที่เลือก", "Selected Window")
        case .cropRegion: return L10n.t("ลากครอบกรอบสไลด์", "Drag to Crop Region")
        }
    }

    var shortName: String {
        switch self {
        case .fullScreen: return L10n.t("ทั้งหน้าจอ", "Full Screen")
        case .selectedWindow: return L10n.t("เฉพาะหน้าต่าง", "Window")
        case .cropRegion: return L10n.t("ลากครอบ", "Crop")
        }
    }

    var icon: String {
        switch self {
        case .fullScreen: return "display"
        case .selectedWindow: return "macwindow"
        case .cropRegion: return "crop"
        }
    }
}

enum AutoSlideSensitivity: String, Codable, CaseIterable, Identifiable {
    case conservative = "conservative"
    case balanced = "balanced"
    case sensitive = "sensitive"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .conservative: return L10n.t("แม่นยำ (เปลี่ยนชัดค่อยเก็บ)", "Conservative (Major changes)")
        case .balanced: return L10n.t("สมดุล (แนะนำ)", "Balanced (Recommended)")
        case .sensitive: return L10n.t("ไว (เก็บแม้เปลี่ยนน้อย)", "Sensitive (Subtle changes)")
        }
    }

    var shortName: String {
        switch self {
        case .conservative: return L10n.t("แม่นยำ", "Conservative")
        case .balanced: return L10n.t("สมดุล", "Balanced")
        case .sensitive: return L10n.t("ไว", "Sensitive")
        }
    }

    /// Fraction of unmasked grid tiles that must change to trigger a candidate slide change.
    var changedTileRatioThreshold: Double {
        switch self {
        case .conservative: return 0.20
        case .balanced: return 0.12
        case .sensitive: return 0.07
        }
    }

    /// Mean absolute grayscale difference (0...255) per tile to mark a tile as changed.
    var tileMADThreshold: Double {
        switch self {
        case .conservative: return 15.0
        case .balanced: return 12.0
        case .sensitive: return 9.0
        }
    }

    /// Fraction of pixels within a tile with strong ink/text contrast delta (>=24 gray levels)
    /// that marks the tile as changed even when tile-wide mean brightness barely shifts (e.g. thin whiteboard strokes).
    var tileStrokePixelRatioThreshold: Double {
        switch self {
        case .conservative: return 0.075
        case .balanced: return 0.045
        case .sensitive: return 0.025
        }
    }

    /// Number of consecutive stable sample ticks before committing a candidate slide.
    var stableTicksRequired: Int {
        switch self {
        case .conservative: return 3
        case .balanced: return 2
        case .sensitive: return 1
        }
    }
}

struct CapturableDisplayOption: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let width: Int
    let height: Int
    let isMain: Bool

    var displayLabel: String {
        "\(name) (\(width)×\(height))"
    }
}

enum SlideWindowFraming: String, Codable, CaseIterable, Identifiable {
    case fullWindow = "full_window"
    case hideBrowserChrome = "hide_browser_chrome"
    case lockedRegion = "locked_region"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .fullWindow: return L10n.t("ทั้งหน้าต่าง", "Whole")
        case .hideBrowserChrome: return L10n.t("ตัดแถบเบราว์เซอร์", "No Chrome")
        case .lockedRegion: return L10n.t("พื้นที่สไลด์", "Slide Area")
        }
    }

    var icon: String {
        switch self {
        case .fullWindow: return "macwindow"
        case .hideBrowserChrome: return "rectangle.topthird.inset.filled"
        case .lockedRegion: return "viewfinder"
        }
    }
}

/// Window- or display-relative normalized crop rectangle in top-left origin `[0, 1]` coordinates.
/// Automatically tracks window moves and resizes when anchored to a target window.
struct NormalizedCropRect: Codable, Equatable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    func clamped() -> NormalizedCropRect {
        let cx = max(0.0, min(0.95, x))
        let cy = max(0.0, min(0.95, y))
        let cw = max(0.05, min(1.0 - cx, width))
        let ch = max(0.05, min(1.0 - cy, height))
        return NormalizedCropRect(x: cx, y: cy, width: cw, height: ch)
    }

    func pixelRect(in imageWidth: Int, imageHeight: Int) -> CGRect {
        let c = clamped()
        let w = Double(max(1, imageWidth))
        let h = Double(max(1, imageHeight))
        let px = (c.x * w).rounded(.down)
        let py = (c.y * h).rounded(.down)
        let pw = max(16.0, min(w - px, (c.width * w).rounded()))
        let ph = max(16.0, min(h - py, (c.height * h).rounded()))
        return CGRect(x: px, y: py, width: pw, height: ph)
    }

    /// Converts a screen-space selection rect (Quartz top-left coordinates) inside `containerRect`
    /// into normalized `[0, 1]` coordinates. Returns nil if the intersection is too small (<5%).
    static func fromScreenRect(_ selectionRect: CGRect, inside containerRect: CGRect) -> NormalizedCropRect? {
        guard containerRect.width >= 20, containerRect.height >= 20 else { return nil }
        let clipped = selectionRect.intersection(containerRect)
        guard !clipped.isNull, clipped.width >= 20, clipped.height >= 20 else { return nil }
        let nx = Double((clipped.minX - containerRect.minX) / containerRect.width)
        let ny = Double((clipped.minY - containerRect.minY) / containerRect.height)
        let nw = Double(clipped.width / containerRect.width)
        let nh = Double(clipped.height / containerRect.height)
        guard nw >= 0.05, nh >= 0.05 else { return nil }
        return NormalizedCropRect(x: nx, y: ny, width: nw, height: nh).clamped()
    }
}

struct CapturableWindowOption: Identifiable, Equatable {
    let id: UInt32
    let appName: String
    let title: String
    let processID: pid_t
    let bundleIdentifier: String
    let width: Int
    let height: Int

    init(
        id: UInt32,
        appName: String,
        title: String,
        processID: pid_t = 0,
        bundleIdentifier: String = "",
        width: Int = 0,
        height: Int = 0
    ) {
        self.id = id
        self.appName = appName
        self.title = title
        self.processID = processID
        self.bundleIdentifier = bundleIdentifier
        self.width = width
        self.height = height
    }

    var shortTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == appName {
            return ""
        }
        return trimmed.count > 44 ? String(trimmed.prefix(44)) + "…" : trimmed
    }

    var displayLabel: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == appName {
            return appName
        }
        let short = trimmed.count > 40 ? String(trimmed.prefix(40)) + "…" : trimmed
        return "\(appName) — \(short)"
    }

    var sizeLabel: String {
        guard width > 0, height > 0 else { return "" }
        return "\(width)×\(height)"
    }
}

enum MeetingLiveMode: String, Codable, CaseIterable, Identifiable {
    case postOnly = "post_only"
    case liveTranscript = "live_transcript"
    case liveCopilot = "live_copilot"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .postOnly: return L10n.t("หลังจบเท่านั้น (ประหยัดสุด)", "Post-Meeting Only (Lowest Cost)")
        case .liveTranscript: return L10n.t("ถอดเสียงสด (Live Transcript)", "Live Transcript (Near-Realtime)")
        case .liveCopilot: return L10n.t("ผู้ช่วยสดเต็มรูปแบบ (Live + สรุปไหล)", "Live Copilot (Transcript + Rolling Summary)")
        }
    }

    var shortName: String {
        switch self {
        case .postOnly: return L10n.t("หลังจบ", "Post-Only")
        case .liveTranscript: return L10n.t("ถอดสด", "Live")
        case .liveCopilot: return L10n.t("ผู้ช่วยสด", "Copilot")
        }
    }
}

enum SlideOCRTiming: String, Codable, CaseIterable, Identifiable {
    case whileRecording = "while_recording"
    case afterMeeting = "after_meeting"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .whileRecording: return L10n.t("อ่านทันทีระหว่างประชุม (แนะนำ — จบไว)", "While Recording (Recommended — Faster Finish)")
        case .afterMeeting: return L10n.t("อ่านหลังจบประชุม (ประหยัดแบต/GPU)", "After Meeting (Save Battery/GPU)")
        }
    }
}

enum PostMeetingASRReuseMode: String, Codable, CaseIterable, Identifiable {
    case reuseLiveTranscript = "reuse_live_transcript"
    case fullReTranscribe = "full_retranscribe"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .reuseLiveTranscript: return L10n.t("ใช้ข้อความที่ถอดสดต่อ + แยกผู้พูดออฟไลน์ (ไม่จ่ายซ้ำ)", "Reuse Live Transcript + Local Diarization (Zero Double-Billing)")
        case .fullReTranscribe: return L10n.t("ถอดเสียงใหม่เต็มไฟล์หลังจบประชุม", "Full Re-Transcribe After Meeting")
        }
    }
}

enum TranscriptRefinementState: String, Codable, Equatable {
    case draft = "draft"
    case settled = "settled"
    case final = "final"
}

struct LiveMeetingBlockDigest: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var startTime: TimeInterval
    var endTime: TimeInterval
    var topic: String
    var keyPoints: [String] = []
    var decisions: [String] = []
    var actionItems: [ActionItem] = []
    var sourceSegmentIDs: [UUID] = []
}

// MARK: - Voice Notes & Meetings Models

enum MeetingAudioSource: String, Codable, CaseIterable, Identifiable {
    case micAndSystem = "mic_and_system"
    case systemOnly = "system_only"
    case micOnly = "mic_only"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .micAndSystem: return L10n.t("ไมค์ + เสียงในเครื่อง", "Mic + System Audio")
        case .systemOnly: return L10n.t("เสียงในเครื่อง", "System Audio")
        case .micOnly: return L10n.t("ไมค์อย่างเดียว", "Mic Only")
        }
    }

    var shortName: String {
        switch self {
        case .micAndSystem: return L10n.t("ไมค์+ในเครื่อง", "Mic+System")
        case .systemOnly: return L10n.t("เสียงในเครื่อง", "System")
        case .micOnly: return L10n.t("ไมค์", "Mic")
        }
    }
}

struct MeetingSlideSnapshot: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: TimeInterval
    var imageFileName: String
    var caption: String = ""
    var ocrText: String = ""
    var ocrEngineUsed: String = ""
    var isAutoCaptured: Bool = false
    var isStarred: Bool = false
    var perceptualHash: UInt64? = nil

    enum CodingKeys: String, CodingKey {
        case id, timestamp, imageFileName, caption, ocrText, ocrEngineUsed, isAutoCaptured, isStarred, perceptualHash
    }

    init(
        id: UUID = UUID(),
        timestamp: TimeInterval,
        imageFileName: String,
        caption: String = "",
        ocrText: String = "",
        ocrEngineUsed: String = "",
        isAutoCaptured: Bool = false,
        isStarred: Bool = false,
        perceptualHash: UInt64? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.imageFileName = imageFileName
        self.caption = caption
        self.ocrText = ocrText
        self.ocrEngineUsed = ocrEngineUsed
        self.isAutoCaptured = isAutoCaptured
        self.isStarred = isStarred
        self.perceptualHash = perceptualHash
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        timestamp = try c.decode(TimeInterval.self, forKey: .timestamp)
        imageFileName = try c.decode(String.self, forKey: .imageFileName)
        caption = try c.decodeIfPresent(String.self, forKey: .caption) ?? ""
        ocrText = try c.decodeIfPresent(String.self, forKey: .ocrText) ?? ""
        ocrEngineUsed = try c.decodeIfPresent(String.self, forKey: .ocrEngineUsed) ?? ""
        isAutoCaptured = try c.decodeIfPresent(Bool.self, forKey: .isAutoCaptured) ?? false
        isStarred = try c.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
        perceptualHash = try c.decodeIfPresent(UInt64.self, forKey: .perceptualHash)
    }
}

struct SlideTimelineEvent: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: TimeInterval
    var slideID: UUID
}

struct VoiceprintProfile: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var sampleCount: Int
    var createdAt: Double
    var updatedAt: Double

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case sampleCount = "sample_count"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct TranscriptSegment: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var speaker: String
    var timestamp: String
    var text: String
    var isHighlighted: Bool = false
    var translatedText: String? = nil
    var startTime: Double? = nil
    var endTime: Double? = nil
    var isVoiceprintMatched: Bool? = nil
    var sourceTrack: String? = nil // "mic" or "system"
    var refinementState: TranscriptRefinementState = .final

    enum CodingKeys: String, CodingKey {
        case id, speaker, timestamp, text, isHighlighted, translatedText, startTime, endTime, isVoiceprintMatched, sourceTrack, refinementState
    }

    init(
        id: UUID = UUID(),
        speaker: String,
        timestamp: String,
        text: String,
        isHighlighted: Bool = false,
        translatedText: String? = nil,
        startTime: Double? = nil,
        endTime: Double? = nil,
        isVoiceprintMatched: Bool? = nil,
        sourceTrack: String? = nil,
        refinementState: TranscriptRefinementState = .final
    ) {
        self.id = id
        self.speaker = speaker
        self.timestamp = timestamp
        self.text = text
        self.isHighlighted = isHighlighted
        self.translatedText = translatedText
        self.startTime = startTime
        self.endTime = endTime
        self.isVoiceprintMatched = isVoiceprintMatched
        self.sourceTrack = sourceTrack
        self.refinementState = refinementState
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        speaker = try c.decode(String.self, forKey: .speaker)
        timestamp = try c.decode(String.self, forKey: .timestamp)
        text = try c.decode(String.self, forKey: .text)
        isHighlighted = try c.decodeIfPresent(Bool.self, forKey: .isHighlighted) ?? false
        translatedText = try c.decodeIfPresent(String.self, forKey: .translatedText)
        startTime = try c.decodeIfPresent(Double.self, forKey: .startTime)
        endTime = try c.decodeIfPresent(Double.self, forKey: .endTime)
        isVoiceprintMatched = try c.decodeIfPresent(Bool.self, forKey: .isVoiceprintMatched)
        sourceTrack = try c.decodeIfPresent(String.self, forKey: .sourceTrack)
        refinementState = try c.decodeIfPresent(TranscriptRefinementState.self, forKey: .refinementState) ?? .final
    }
}

struct ActionItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var owner: String = ""
    var dueDate: String = ""
    var isCompleted: Bool = false
    var sentToAgent: Bool = false
}

struct MindMapNode: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var children: [MindMapNode] = []
}

struct MeetingSummary: Codable, Equatable {
    var overview: String
    var keyPoints: [String]
    var decisions: [String]
    var actionItems: [ActionItem]
    var mindMap: MindMapNode
    var templateUsed: SummaryTemplate
    var generatedAt: Date = Date()
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var role: String // "user" or "assistant"
    var content: String
    var timestamp: Date = Date()
}

struct MeetingRecording: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var createdAt: Date = Date()
    var durationSeconds: TimeInterval
    var audioFileName: String
    var micAudioFileName: String? = nil
    var systemAudioFileName: String? = nil
    var audioSource: MeetingAudioSource = .micOnly
    var highlightTimestamps: [TimeInterval] = []
    var slides: [MeetingSlideSnapshot] = []
    var slideTimeline: [SlideTimelineEvent] = []
    var transcript: [TranscriptSegment] = []
    var fullTranscriptText: String = ""
    var liveDigests: [LiveMeetingBlockDigest] = []
    var translationLanguage: String? = nil
    var summary: MeetingSummary?
    var askHistory: [ChatMessage] = []
    var tags: [String] = []
    var isProcessing: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, title, createdAt, durationSeconds, audioFileName
        case micAudioFileName, systemAudioFileName, audioSource, highlightTimestamps, slides, slideTimeline
        case transcript, fullTranscriptText, liveDigests, translationLanguage, summary, askHistory, tags, isProcessing
    }

    init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        durationSeconds: TimeInterval,
        audioFileName: String,
        micAudioFileName: String? = nil,
        systemAudioFileName: String? = nil,
        audioSource: MeetingAudioSource = .micOnly,
        highlightTimestamps: [TimeInterval] = [],
        slides: [MeetingSlideSnapshot] = [],
        slideTimeline: [SlideTimelineEvent] = [],
        transcript: [TranscriptSegment] = [],
        fullTranscriptText: String = "",
        liveDigests: [LiveMeetingBlockDigest] = [],
        translationLanguage: String? = nil,
        summary: MeetingSummary? = nil,
        askHistory: [ChatMessage] = [],
        tags: [String] = [],
        isProcessing: Bool = false
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.durationSeconds = durationSeconds
        self.audioFileName = audioFileName
        self.micAudioFileName = micAudioFileName
        self.systemAudioFileName = systemAudioFileName
        self.audioSource = audioSource
        self.highlightTimestamps = highlightTimestamps
        self.slides = slides
        self.slideTimeline = slideTimeline
        self.transcript = transcript
        self.fullTranscriptText = fullTranscriptText
        self.liveDigests = liveDigests
        self.translationLanguage = translationLanguage
        self.summary = summary
        self.askHistory = askHistory
        self.tags = tags
        self.isProcessing = isProcessing
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        durationSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .durationSeconds) ?? 0
        audioFileName = try c.decode(String.self, forKey: .audioFileName)
        micAudioFileName = try c.decodeIfPresent(String.self, forKey: .micAudioFileName)
        systemAudioFileName = try c.decodeIfPresent(String.self, forKey: .systemAudioFileName)
        audioSource = try c.decodeIfPresent(MeetingAudioSource.self, forKey: .audioSource) ?? .micOnly
        highlightTimestamps = try c.decodeIfPresent([TimeInterval].self, forKey: .highlightTimestamps) ?? []
        slides = try c.decodeIfPresent([MeetingSlideSnapshot].self, forKey: .slides) ?? []
        slideTimeline = try c.decodeIfPresent([SlideTimelineEvent].self, forKey: .slideTimeline) ?? []
        transcript = try c.decodeIfPresent([TranscriptSegment].self, forKey: .transcript) ?? []
        fullTranscriptText = try c.decodeIfPresent(String.self, forKey: .fullTranscriptText) ?? ""
        liveDigests = try c.decodeIfPresent([LiveMeetingBlockDigest].self, forKey: .liveDigests) ?? []
        translationLanguage = try c.decodeIfPresent(String.self, forKey: .translationLanguage)
        summary = try c.decodeIfPresent(MeetingSummary.self, forKey: .summary)
        askHistory = try c.decodeIfPresent([ChatMessage].self, forKey: .askHistory) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        isProcessing = try c.decodeIfPresent(Bool.self, forKey: .isProcessing) ?? false
    }

    /// Chronological slide appearance timeline (falls back to `slides` for older recordings).
    var effectiveSlideTimeline: [SlideTimelineEvent] {
        let validIDs = Set(slides.map(\.id))
        let filtered = slideTimeline.filter { validIDs.contains($0.slideID) }
        if !filtered.isEmpty {
            return filtered.sorted { $0.timestamp < $1.timestamp }
        }
        return slides
            .sorted { $0.timestamp < $1.timestamp }
            .map { SlideTimelineEvent(id: $0.id, timestamp: $0.timestamp, slideID: $0.id) }
    }

    /// Returns the slide that was active on screen at the given playback timestamp.
    func activeSlide(at time: TimeInterval) -> MeetingSlideSnapshot? {
        let timeline = effectiveSlideTimeline
        guard !timeline.isEmpty else { return nil }
        // Find the latest event at or before `time` (+ small tolerance)
        var matchedID: UUID? = nil
        for event in timeline {
            if event.timestamp <= time + 0.15 {
                matchedID = event.slideID
            } else {
                break
            }
        }
        if let matchedID, let slide = slides.first(where: { $0.id == matchedID }) {
            return slide
        }
        return slides.first(where: { $0.id == timeline[0].slideID }) ?? slides.first
    }

    /// All timestamps when a specific unique slide was shown (including revisits).
    func appearanceTimestamps(for slideID: UUID) -> [TimeInterval] {
        let times = effectiveSlideTimeline
            .filter { $0.slideID == slideID }
            .map(\.timestamp)
        if !times.isEmpty { return times }
        if let slide = slides.first(where: { $0.id == slideID }) {
            return [slide.timestamp]
        }
        return []
    }
}
