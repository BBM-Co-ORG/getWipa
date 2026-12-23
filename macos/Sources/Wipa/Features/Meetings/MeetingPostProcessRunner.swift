import Foundation
import Combine

/// Independent History-side post-processing runner for Meeting recordings (Phase 1.3).
///
/// Handles per-meeting background jobs (Slide OCR, full transcription/summarization,
/// transcript translation, range/segment re-transcription, and Ask Wipa Q&A) without
/// holding any hardware capture lease or blocking Live Meeting Studio, Dictation, or Assistant.
@MainActor
final class MeetingPostProcessRunner: ObservableObject {
    static let shared = MeetingPostProcessRunner()

    @Published var activeProcessingMeetingIDs: Set<UUID> = []
    @Published var processingStatusByMeeting: [UUID: String] = [:]
    @Published var translatingMeetingIDs: Set<UUID> = []
    @Published var retranscribingSegmentIDs: Set<UUID> = []
    @Published var retranscribingRangeMeetingIDs: Set<UUID> = []
    @Published var errorMessage: String?

    private var meetingProcessingTasks: [UUID: Task<Void, Never>] = [:]

    private let settingsStore: SettingsStore
    private let libraryStore: LibraryStore
    private let meetingHistory: MeetingHistoryStore
    private let ai: AIService

    convenience init() {
        self.init(
            settingsStore: .shared,
            libraryStore: .shared,
            meetingHistory: .shared,
            ai: .shared
        )
    }

    init(
        settingsStore: SettingsStore,
        libraryStore: LibraryStore,
        meetingHistory: MeetingHistoryStore,
        ai: AIService
    ) {
        self.settingsStore = settingsStore
        self.libraryStore = libraryStore
        self.meetingHistory = meetingHistory
        self.ai = ai
    }

    // MARK: - Slide OCR

    func runSlideOCR(meetingID: UUID, forceReprocess: Bool = false) async {
        guard !SlideOCRService.shared.activeOCRMeetingIDs.contains(meetingID) else { return }
        guard let idx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        var slides = meetingHistory.meetings[idx].slides
        guard !slides.isEmpty else { return }

        let targetIndices = slides.indices.filter { i in
            forceReprocess || slides[i].ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !targetIndices.isEmpty else { return }

        SlideOCRService.shared.activeOCRMeetingIDs.insert(meetingID)
        SlideOCRService.shared.isRunningOCR = true
        SlideOCRService.shared.ocrProgressByMeeting[meetingID] = (completed: 0, total: targetIndices.count)
        let hadExternalProcessing = activeProcessingMeetingIDs.contains(meetingID)
        processingStatusByMeeting[meetingID] = L10n.t(
            "กำลังอ่านข้อความสไลด์ (0/\(targetIndices.count))...",
            "Running Slide OCR (0/\(targetIndices.count))..."
        )
        defer {
            SlideOCRService.shared.activeOCRMeetingIDs.remove(meetingID)
            SlideOCRService.shared.ocrProgressByMeeting.removeValue(forKey: meetingID)
            SlideOCRService.shared.isRunningOCR = !SlideOCRService.shared.activeOCRMeetingIDs.isEmpty
            if !hadExternalProcessing {
                processingStatusByMeeting.removeValue(forKey: meetingID)
            }
        }

        var changed = false
        for (step, i) in targetIndices.enumerated() {
            if Task.isCancelled { break }
            let imgURL = meetingHistory.slideURL(for: slides[i].imageFileName)
            let result = await AIUsageContext.$current.withValue(AIUsageContext(feature: .slideOCR, meetingID: meetingID)) {
                await SlideOCRService.shared.extractText(from: imgURL, settings: settingsStore.settings)
            }
            if Task.isCancelled { break }
            if !result.text.isEmpty || forceReprocess {
                slides[i].ocrText = result.text
                slides[i].ocrEngineUsed = result.engineUsed
                changed = true
                WipaLogger.shared.info("SlideOCR", "Extracted \(result.text.count) chars from \(slides[i].imageFileName) via \(result.engineUsed)")
            }
            let doneCount = step + 1
            SlideOCRService.shared.ocrProgressByMeeting[meetingID] = (completed: doneCount, total: targetIndices.count)
            processingStatusByMeeting[meetingID] = L10n.t(
                "กำลังอ่านข้อความสไลด์ (\(doneCount)/\(targetIndices.count))...",
                "Running Slide OCR (\(doneCount)/\(targetIndices.count))..."
            )
            if changed && (doneCount % 5 == 0 || doneCount == targetIndices.count),
               let updatedIdx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
                meetingHistory.meetings[updatedIdx].slides = slides
            }
        }

        if changed, let updatedIdx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
            meetingHistory.meetings[updatedIdx].slides = slides
        }
    }

    // MARK: - Processing Cancellation & Transcript Editing

    func cancelMeetingProcessing(meetingID: UUID) {
        meetingProcessingTasks[meetingID]?.cancel()
        meetingProcessingTasks.removeValue(forKey: meetingID)
        activeProcessingMeetingIDs.remove(meetingID)
        processingStatusByMeeting.removeValue(forKey: meetingID)
        if let idx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
            meetingHistory.meetings[idx].isProcessing = false
        }
        WipaLogger.shared.info("Meeting", "Cancelled processing for meeting \(meetingID)")
    }

    func deleteTranscriptSegments(meetingID: UUID, segmentIDs: Set<UUID>) {
        guard !segmentIDs.isEmpty,
              let idx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        let beforeCount = meetingHistory.meetings[idx].transcript.count
        let remaining = TranscriptRangeHelper.removingSegments(in: meetingHistory.meetings[idx].transcript, ids: segmentIDs)
        let deletedCount = beforeCount - remaining.count
        guard deletedCount > 0 else { return }

        meetingHistory.meetings[idx].transcript = remaining
        meetingHistory.meetings[idx].fullTranscriptText = TranscriptRangeHelper.buildFullTranscriptText(from: remaining)
        WipaStore.shared.lastStatusBanner = L10n.t(
            "ลบข้อความถอดเสียงออกแล้ว \(deletedCount) ท่อน",
            "Deleted \(deletedCount) transcript segment\(deletedCount == 1 ? "" : "s")"
        )
        WipaLogger.shared.info("Meeting", "Deleted \(deletedCount) transcript segments from meeting \(meetingID)")
    }

    // MARK: - Segment & Range Re-Transcription

    func retranscribeSelectedSegments(
        meetingID: UUID,
        segmentIDs: Set<UUID>,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool = false
    ) async {
        guard !segmentIDs.isEmpty,
              let idx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        let meeting = meetingHistory.meetings[idx]
        let runs = TranscriptRangeHelper.contiguousRuns(for: segmentIDs, in: meeting.transcript)
        guard !runs.isEmpty else { return }

        for run in runs {
            guard let first = run.first, let last = run.last else { continue }
            guard let freshIdx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { break }
            let freshMeeting = meetingHistory.meetings[freshIdx]
            let firstRange = TranscriptRangeHelper.segmentTimeRange(
                for: first,
                in: freshMeeting.transcript,
                totalDuration: freshMeeting.durationSeconds
            )
            let lastRange = TranscriptRangeHelper.segmentTimeRange(
                for: last,
                in: freshMeeting.transcript,
                totalDuration: freshMeeting.durationSeconds
            )
            let targetID: UUID? = (run.count == 1) ? first.id : nil
            await retranscribeMeetingRange(
                meetingID: meetingID,
                targetSegmentID: targetID,
                startTime: firstRange.start,
                endTime: max(firstRange.end, lastRange.end),
                transcriptionMode: transcriptionMode,
                languageOverride: languageOverride,
                useVoiceIsolation: useVoiceIsolation
            )
        }
    }

    func retranscribeMeetingRange(
        meetingID: UUID,
        targetSegmentID: UUID? = nil,
        startTime: TimeInterval,
        endTime: TimeInterval,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool = false
    ) async {
        guard let index = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        let meeting = meetingHistory.meetings[index]

        let targetTrack = targetSegmentID.flatMap { id in
            meeting.transcript.first(where: { $0.id == id })?.sourceTrack
        }
        let sourceURL: URL = {
            if targetTrack == "mic", let micName = meeting.micAudioFileName {
                let u = meetingHistory.audioURL(for: micName)
                if FileManager.default.fileExists(atPath: u.path) { return u }
            }
            if targetTrack == "system", let sysName = meeting.systemAudioFileName {
                let u = meetingHistory.audioURL(for: sysName)
                if FileManager.default.fileExists(atPath: u.path) { return u }
            }
            return meetingHistory.audioURL(for: meeting.audioFileName)
        }()

        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            errorMessage = L10n.t("ไม่พบไฟล์เสียงสำหรับการถอดเสียงใหม่", "Audio file not found for re-transcription.")
            return
        }

        let measuredDuration = VoiceIsolationService.shared.audioDuration(of: sourceURL)
        let totalDuration = measuredDuration > 0 ? measuredDuration : meeting.durationSeconds
        let clampedStart = max(0, min(startTime, totalDuration))
        let clampedEnd = max(clampedStart, min(endTime, totalDuration))
        guard clampedEnd - clampedStart >= 0.2 else {
            errorMessage = L10n.t("ช่วงเวลาที่เลือกสั้นเกินไป (ต้องยาวอย่างน้อย 0.2 วินาที)", "Selected time range is too short (minimum 0.2 seconds).")
            return
        }

        if let segID = targetSegmentID {
            retranscribingSegmentIDs.insert(segID)
        } else {
            retranscribingRangeMeetingIDs.insert(meetingID)
        }
        defer {
            if let segID = targetSegmentID {
                retranscribingSegmentIDs.remove(segID)
            } else {
                retranscribingRangeMeetingIDs.remove(meetingID)
            }
        }

        let rangeLabel = "\(TranscriptRangeHelper.formatTimestamp(clampedStart))–\(TranscriptRangeHelper.formatTimestamp(clampedEnd))"
        WipaStore.shared.lastStatusBanner = L10n.t(
            "กำลังถอดเสียงช่วง \(rangeLabel) ใหม่...",
            "Re-transcribing \(rangeLabel)..."
        )

        guard let clipURL = await VoiceIsolationService.shared.extractAudioClip(
            from: sourceURL,
            startTime: clampedStart,
            endTime: clampedEnd
        ) else {
            errorMessage = L10n.t("ไม่สามารถตัดไฟล์เสียงช่วง \(rangeLabel) ได้", "Could not slice audio for \(rangeLabel).")
            return
        }
        defer { try? FileManager.default.removeItem(at: clipURL) }

        do {
            let result = try await AIUsageContext.$current.withValue(
                AIUsageContext(feature: .asrTranscription, meetingID: meetingID)
            ) {
                try await self.ai.transcribeMeetingAudioRange(
                    clipURL: clipURL,
                    startTime: clampedStart,
                    endTime: clampedEnd,
                    transcriptionMode: transcriptionMode,
                    languageOverride: languageOverride,
                    useVoiceIsolation: useVoiceIsolation,
                    dictionaryContext: self.libraryStore.dictionaryPromptContext(),
                    settings: self.settingsStore.settings
                )
            }

            let cleanedText = libraryStore.applyDictionary(to: result.text).trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanedDiarized = result.diarizedSegments?.map { seg -> TranscriptSegment in
                var copy = seg
                copy.text = libraryStore.applyDictionary(to: seg.text).trimmingCharacters(in: .whitespacesAndNewlines)
                return copy
            }.filter { !$0.text.isEmpty }

            guard !cleanedText.isEmpty || !(cleanedDiarized ?? []).isEmpty else {
                WipaStore.shared.lastStatusBanner = L10n.t(
                    "ไม่พบเสียงพูดในช่วง \(rangeLabel)",
                    "No speech detected in \(rangeLabel)"
                )
                return
            }

            if let updatedIdx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
                let updatedSegments = TranscriptRangeHelper.replacingRange(
                    in: meetingHistory.meetings[updatedIdx].transcript,
                    targetSegmentID: targetSegmentID,
                    startTime: clampedStart,
                    endTime: clampedEnd,
                    replacementText: cleanedText,
                    diarizedSegments: cleanedDiarized
                )
                meetingHistory.meetings[updatedIdx].transcript = updatedSegments
                meetingHistory.meetings[updatedIdx].fullTranscriptText = TranscriptRangeHelper.buildFullTranscriptText(from: updatedSegments)
                WipaStore.shared.lastStatusBanner = L10n.t(
                    "ถอดเสียงช่วง \(rangeLabel) ใหม่เรียบร้อยแล้ว",
                    "Re-transcribed \(rangeLabel)"
                )
                WipaLogger.shared.info("Meeting", "Re-transcribed range \(rangeLabel) for meeting \(meetingID) (targetSegment=\(targetSegmentID?.uuidString ?? "range"))")
            }
        } catch is CancellationError {
            return
        } catch {
            WipaLogger.shared.error("Meeting", "Range re-transcribe failed (\(rangeLabel)): \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            WipaStore.shared.lastStatusBanner = L10n.t(
                "ถอดเสียงช่วง \(rangeLabel) ไม่สำเร็จ: \(error.localizedDescription)",
                "Failed to re-transcribe \(rangeLabel): \(error.localizedDescription)"
            )
        }
    }

    // MARK: - Full Meeting Transcription & Summarization

    func processMeeting(
        meetingID: UUID,
        template: SummaryTemplate,
        micOnlyURL: URL? = nil,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool? = nil
    ) async {
        guard let index = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        meetingProcessingTasks[meetingID]?.cancel()
        meetingHistory.meetings[index].isProcessing = true
        activeProcessingMeetingIDs.insert(meetingID)
        processingStatusByMeeting[meetingID] = L10n.t("กำลังเตรียมประมวลผล...", "Preparing meeting processing...")

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.meetingProcessingTasks.removeValue(forKey: meetingID)
                self.activeProcessingMeetingIDs.remove(meetingID)
                self.processingStatusByMeeting.removeValue(forKey: meetingID)
            }

            await self.runSlideOCR(meetingID: meetingID, forceReprocess: false)
            if Task.isCancelled { return }

            guard let refreshedIdx = self.meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
            let meeting = self.meetingHistory.meetings[refreshedIdx]
            let hasAudioFile = !meeting.audioFileName.isEmpty
                && FileManager.default.fileExists(atPath: self.meetingHistory.audioURL(for: meeting.audioFileName).path)
            let audioURL = self.meetingHistory.audioURL(for: meeting.audioFileName)
            let resolvedMicURL = micOnlyURL ?? meeting.micAudioFileName.map { self.meetingHistory.audioURL(for: $0) }
            let systemAudioURL = meeting.systemAudioFileName.map { self.meetingHistory.audioURL(for: $0) }

            do {
                let measuredPreDuration = hasAudioFile ? VoiceIsolationService.shared.audioDuration(of: audioURL) : 0
                let effectiveDuration = measuredPreDuration > 0 ? measuredPreDuration : meeting.durationSeconds
                let liveWordCount = meeting.transcript
                    .map(\.text)
                    .joined(separator: " ")
                    .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
                    .count

                if effectiveDuration < 5.0 && liveWordCount < 6 && meeting.slides.isEmpty && transcriptionMode == .auto && languageOverride == nil {
                    if let updatedIdx = self.meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
                        self.meetingHistory.meetings[updatedIdx].durationSeconds = effectiveDuration
                        self.meetingHistory.meetings[updatedIdx].summary = MeetingSummary(
                            overview: L10n.t(
                                "บันทึกสั้นเกินไป (\(String(format: "%.1f", effectiveDuration)) วินาที) จึงข้ามการสรุปด้วย AI อัตโนมัติ คุณสามารถกดสรุปใหม่เองได้หากต้องการ",
                                "Recording was too short (\(String(format: "%.1f", effectiveDuration))s), so automatic AI summarization was skipped."
                            ),
                            keyPoints: [],
                            decisions: [],
                            actionItems: [],
                            mindMap: MindMapNode(title: meeting.title, children: []),
                            templateUsed: template
                        )
                        self.meetingHistory.meetings[updatedIdx].isProcessing = false
                        WipaStore.shared.lastStatusBanner = L10n.t("บันทึกสั้นเกินไป — ข้ามการสรุปด้วย AI", "Short recording — skipped AI summary")
                        WipaLogger.shared.info("Meeting", "Skipped AI summary for short recording \(meetingID) (duration=\(String(format: "%.1f", effectiveDuration))s, words=\(liveWordCount))")
                    }
                    return
                }

                if !hasAudioFile && meeting.transcript.isEmpty {
                    if let updatedIdx = self.meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
                        self.meetingHistory.meetings[updatedIdx].isProcessing = false
                    }
                    WipaStore.shared.lastStatusBanner = L10n.t(
                        "เก็บโน้ตและสไลด์ไว้แล้ว (ไม่มีไฟล์เสียงสำหรับถอดความ)",
                        "Saved meeting note and slides (no audio file available for transcription)."
                    )
                    WipaLogger.shared.info("Meeting", "Finished slide-only post-processing for \(meetingID) (no audio file, slides=\(meeting.slides.count))")
                    return
                }

                let canReuseLive = (!hasAudioFile && !meeting.transcript.isEmpty)
                    || (self.settingsStore.settings.postMeetingASRReuse == .reuseLiveTranscript
                        && !meeting.transcript.isEmpty
                        && transcriptionMode == .auto
                        && languageOverride == nil
                        && useVoiceIsolation == nil)

                let analysis: MeetingAnalysisResult
                if canReuseLive {
                    let alignAudioURL: URL? = hasAudioFile ? (systemAudioURL ?? (meeting.audioSource == .systemOnly ? audioURL : nil)) : nil
                    analysis = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .meetingSummary, meetingID: meetingID)) {
                        try await self.ai.finalizeFromLiveMeeting(
                            liveSegments: meeting.transcript,
                            liveDigests: meeting.liveDigests,
                            slides: meeting.slides,
                            systemAudioURL: alignAudioURL,
                            title: meeting.title,
                            template: template,
                            highlightTimestamps: meeting.highlightTimestamps,
                            settings: self.settingsStore.settings,
                            dictionaryContext: self.libraryStore.dictionaryPromptContext(),
                            onStatusUpdate: { [weak self] status in
                                self?.processingStatusByMeeting[meetingID] = status
                                WipaStore.shared.lastStatusBanner = status
                            },
                            onTranscriptReady: { [weak self] segments, fullText in
                                guard let self,
                                      let updatedIdx = self.meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
                                self.meetingHistory.meetings[updatedIdx].transcript = segments
                                self.meetingHistory.meetings[updatedIdx].fullTranscriptText = self.libraryStore.applyDictionary(to: fullText)
                            }
                        )
                    }
                } else {
                    analysis = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .meetingSummary, meetingID: meetingID)) {
                        try await self.ai.analyzeMeetingAudio(
                            audioURL: audioURL,
                            micTrackURL: resolvedMicURL,
                            systemAudioURL: systemAudioURL,
                            slides: meeting.slides,
                            title: meeting.title,
                            template: template,
                            highlightTimestamps: meeting.highlightTimestamps,
                            settings: self.settingsStore.settings,
                            dictionaryContext: self.libraryStore.dictionaryPromptContext(),
                            transcriptionMode: transcriptionMode,
                            languageOverride: languageOverride,
                            useVoiceIsolation: useVoiceIsolation,
                            onStatusUpdate: { [weak self] status in
                                self?.processingStatusByMeeting[meetingID] = status
                                WipaStore.shared.lastStatusBanner = status
                            },
                            onTranscriptReady: { [weak self] segments, fullText in
                                guard let self,
                                      let updatedIdx = self.meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
                                self.meetingHistory.meetings[updatedIdx].transcript = segments
                                self.meetingHistory.meetings[updatedIdx].fullTranscriptText = self.libraryStore.applyDictionary(to: fullText)
                                WipaLogger.shared.info("Meeting", "Saved intermediate transcript for \(meetingID): \(segments.count) segments, \(fullText.count) chars")
                            }
                        )
                    }
                }
                if Task.isCancelled { return }

                if let updatedIdx = self.meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
                    let measuredDuration = hasAudioFile ? VoiceIsolationService.shared.audioDuration(of: audioURL) : 0
                    if measuredDuration > 0 {
                        self.meetingHistory.meetings[updatedIdx].durationSeconds = measuredDuration
                    }
                    self.meetingHistory.meetings[updatedIdx].transcript = analysis.segments
                    self.meetingHistory.meetings[updatedIdx].fullTranscriptText = self.libraryStore.applyDictionary(to: analysis.fullText)
                    self.meetingHistory.meetings[updatedIdx].translationLanguage = nil
                    self.meetingHistory.meetings[updatedIdx].summary = analysis.summary
                    if let suggested = analysis.suggestedTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !suggested.isEmpty {
                        let currentTitle = self.meetingHistory.meetings[updatedIdx].title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let isGenericTitle = currentTitle.isEmpty
                            || currentTitle.hasPrefix("บันทึกการประชุม")
                            || currentTitle.hasPrefix("Meeting ")
                            || currentTitle.hasPrefix("Meeting Recording")
                        if isGenericTitle {
                            self.meetingHistory.meetings[updatedIdx].title = String(suggested.prefix(90))
                        }
                    }
                    self.meetingHistory.meetings[updatedIdx].isProcessing = false
                    WipaStore.shared.lastStatusBanner = L10n.t("ถอดเสียงและสรุปการประชุมเรียบร้อยแล้ว", "Meeting transcription & summary completed")
                    WipaLogger.shared.info("Meeting", "Completed processing for \(meetingID): \(analysis.segments.count) segments")

                    if !self.settingsStore.settings.saveMeetingAudio && !meeting.audioFileName.isEmpty {
                        try? FileManager.default.removeItem(at: audioURL)
                        if let micName = meeting.micAudioFileName {
                            try? FileManager.default.removeItem(at: self.meetingHistory.audioURL(for: micName))
                        }
                        if let sysName = meeting.systemAudioFileName {
                            try? FileManager.default.removeItem(at: self.meetingHistory.audioURL(for: sysName))
                        }
                        self.meetingHistory.meetings[updatedIdx].audioFileName = ""
                        self.meetingHistory.meetings[updatedIdx].micAudioFileName = nil
                        self.meetingHistory.meetings[updatedIdx].systemAudioFileName = nil
                    }
                }
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                let hasSavedTranscript: Bool
                if let updatedIdx = self.meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
                    self.meetingHistory.meetings[updatedIdx].isProcessing = false
                    hasSavedTranscript = !self.meetingHistory.meetings[updatedIdx].fullTranscriptText.isEmpty
                } else {
                    hasSavedTranscript = false
                }
                WipaLogger.shared.error("Meeting", "Processing failed for \(meetingID) (transcriptSaved=\(hasSavedTranscript)): \(error.localizedDescription)")
                if hasSavedTranscript {
                    self.errorMessage = L10n.t(
                        "บันทึกคำถอดเสียงไว้แล้ว แต่สรุปด้วย AI ไม่สำเร็จ: \(error.localizedDescription)",
                        "Transcript saved, but AI summary failed: \(error.localizedDescription)"
                    )
                } else {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
        meetingProcessingTasks[meetingID] = task
        await task.value
    }

    // MARK: - Translation & Ask Wipa

    func translateMeetingTranscript(meetingID: UUID, targetLanguageCode: String) async {
        guard let index = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        let segments = meetingHistory.meetings[index].transcript
        guard !segments.isEmpty else { return }

        translatingMeetingIDs.insert(meetingID)
        defer { translatingMeetingIDs.remove(meetingID) }

        do {
            let translations = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .meetingTranscriptTranslate, meetingID: meetingID)) {
                try await ai.translateTranscriptSegments(
                    segments,
                    targetLanguageCode: targetLanguageCode,
                    settings: settingsStore.settings
                )
            }
            guard let updatedIdx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
            var updatedSegments = meetingHistory.meetings[updatedIdx].transcript
            for i in updatedSegments.indices where i < translations.count {
                updatedSegments[i].translatedText = translations[i]
            }
            meetingHistory.meetings[updatedIdx].transcript = updatedSegments
            meetingHistory.meetings[updatedIdx].translationLanguage = targetLanguageCode
            WipaStore.shared.lastStatusBanner = targetLanguageCode == "en"
                ? L10n.t("แปลคำถอดเสียงเป็นภาษาอังกฤษแล้ว", "Translated transcript to English")
                : L10n.t("แปลคำถอดเสียงเป็นภาษาไทยแล้ว", "Translated transcript to Thai")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func askWipa(question: String, meetingID: UUID, includeSlideOCR: Bool = true) async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) else { return }

        meetingHistory.meetings[index].askHistory.append(ChatMessage(role: "user", content: trimmed))
        let snapshot = meetingHistory.meetings[index]

        do {
            let answer = try await ai.askAboutMeeting(
                question: trimmed,
                meeting: snapshot,
                settings: settingsStore.settings,
                includeSlideOCR: includeSlideOCR
            )
            if let idx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
                meetingHistory.meetings[idx].askHistory.append(ChatMessage(role: "assistant", content: answer))
            }
        } catch {
            if let idx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
                meetingHistory.meetings[idx].askHistory.append(ChatMessage(role: "assistant", content: "เกิดข้อผิดพลาด: \(error.localizedDescription)"))
            }
        }
    }

    func clearAskHistory(meetingID: UUID) {
        if let idx = meetingHistory.meetings.firstIndex(where: { $0.id == meetingID }) {
            meetingHistory.meetings[idx].askHistory.removeAll()
        }
    }
}
