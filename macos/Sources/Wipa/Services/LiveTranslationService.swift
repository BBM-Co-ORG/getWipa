import Foundation
import NaturalLanguage
#if canImport(Translation)
import Translation
#endif

/// Coordinates real-time dual-language subtitles for both:
/// 1. Standalone playing-video mode (system audio -> faster VAD ASR -> live translation -> floating overlay)
/// 2. Live meeting mode (attaches to active `LiveMeetingTranscriptionService` segments and populates `translatedText` in real time)
///
/// Supports both Apple On-Device Translation (macOS 15+, `$0` offline, per-language packs)
/// and Wipa AI Provider (any language pair, context-aware, metered via `AIUsageTracker`).
@MainActor
final class LiveTranslationService: ObservableObject {
    static let shared = LiveTranslationService()

    enum Mode: Equatable {
        case idle
        case standaloneVideo
        case liveMeeting
    }

    @Published private(set) var mode: Mode = .idle
    @Published var isPaused: Bool = false
    @Published private(set) var entries: [LiveSubtitleEntry] = []
    @Published private(set) var latestOriginal: String = ""
    @Published private(set) var latestTranslated: String = ""
    @Published private(set) var liveDisplayEntry: LiveSubtitleEntry? = nil
    @Published private(set) var isUsingAppleStreaming: Bool = false
    @Published private(set) var isTranslatingLatest: Bool = false
    @Published private(set) var isSlowAIWarningVisible: Bool = false
    @Published private(set) var statusNote: String = ""
    @Published private(set) var lastError: String? = nil
    @Published private(set) var appleAvailability: LiveTranslationAvailabilityState = .unknown
    @Published var applePackDownloadTrigger: UUID? = nil

    /// Optional macOS 15+ SwiftUI `.translationTask` session bridge for on-device translation.
    var appleSessionTranslateBridge: ((String) async throws -> String)? = nil

    var isStandaloneActive: Bool { mode == .standaloneVideo }
    var isLiveMeetingAttached: Bool { mode == .liveMeeting }
    var isActive: Bool { mode != .idle }

    private var activeLease: ResourceLease? = nil
    private var activeMeetingID: UUID? = nil
    private var activeMeetingAudioSource: MeetingAudioSource = .micAndSystem
    private var activeMeetingElapsedProvider: (() -> TimeInterval)? = nil
    private var activeMeetingOnSegmentSettled: ((TranscriptSegment) -> Void)? = nil
    private var tempAudioURL: URL? = nil
    private var startedAt: Date? = nil
    private var pendingTasks: [UUID: Task<Void, Never>] = [:]
    private var partialTranslateTask: Task<Void, Never>? = nil
    private var lastPartialTranslatedText: String = ""
    private var lastPartialTranslateAt: Date = .distantPast

    private init() {
        Task { await refreshAppleAvailability() }
    }

    // MARK: - Standalone Video Subtitle Lifecycle

    func toggleStandalone() async {
        if isStandaloneActive {
            await stopStandalone()
        } else {
            await startStandalone()
        }
    }

    func startStandalone() async {
        if isStandaloneActive {
            LiveSubtitleOverlayController.shared.show()
            return
        }

        let acquire = AudioSessionArbiter.shared.acquire(
            [.systemAudio],
            owner: .liveSubtitle,
            onPreempt: { [weak self] in
                Task { @MainActor in
                    await self?.stopStandalone()
                }
            }
        )
        guard let lease = acquire.lease else {
            if case .rejected(_, _, let reason) = acquire {
                lastError = reason
                statusNote = reason
                WipaCoordinator.shared.showHUDTransient(.error(reason))
            }
            return
        }

        activeLease = lease
        lastError = nil
        entries = []
        latestOriginal = ""
        latestTranslated = ""
        isTranslatingLatest = false
        isPaused = false
        startedAt = Date()

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("wipa-live-subtitle-\(UUID().uuidString).m4a")
        tempAudioURL = tempURL

        do {
            try await SystemMeetingCaptureService.shared.startSystemAudioCapture(to: tempURL)
        } catch {
            releaseLease()
            cleanupTempAudio()
            lastError = error.localizedDescription
            statusNote = error.localizedDescription
            WipaCoordinator.shared.showHUDTransient(.error(error.localizedDescription))
            return
        }

        mode = .standaloneVideo
        let settings = SettingsStore.shared.settings
        statusNote = L10n.t("กำลังฟังเสียงวิดีโอ...", "Listening to playing video...")

        await startStandaloneASRPipeline(settings: settings)

        LiveSubtitleOverlayController.shared.show()
        await refreshAppleAvailability()
        WipaLogger.shared.info(
            "LiveTranslate",
            "Started standalone video subtitles (src=\(settings.liveTranslateSourceLanguage.rawValue), tgt=\(settings.liveTranslateTargetLanguage.rawValue), asr=\(isUsingAppleStreaming ? "apple_streaming" : "whisper"), backend=\(settings.liveTranslationBackend.rawValue))"
        )
    }

    private func startStandaloneASRPipeline(settings: AppSettings) async {
        LiveStreamingSpeechService.shared.stop()
        LiveMeetingTranscriptionService.shared.onSegmentSettled = nil
        LiveMeetingTranscriptionService.shared.onSegmentSettledWithTiming = nil
        LiveMeetingTranscriptionService.shared.cancel()
        partialTranslateTask?.cancel()
        partialTranslateTask = nil

        let elapsedBlock: () -> TimeInterval = { [weak self] in
            guard let started = self?.startedAt else { return 0 }
            return max(0, Date().timeIntervalSince(started))
        }

        let wantsStreaming = settings.liveSubtitleASREngine == .appleStreaming
            && settings.liveTranslateSourceLanguage != .auto

        if wantsStreaming {
            LiveStreamingSpeechService.shared.onPartialUpdate = { [weak self] text, capturedAt, asrAt in
                self?.handleStreamingPartial(text: text, audioCapturedAt: capturedAt, asrAt: asrAt)
            }
            LiveStreamingSpeechService.shared.onClauseSettled = { [weak self] segment, timing in
                self?.handleIncomingSegment(segment, timing: timing)
            }
            let started = await LiveStreamingSpeechService.shared.start(
                sourceLanguage: settings.liveTranslateSourceLanguage,
                elapsedProvider: elapsedBlock
            )
            if started {
                isUsingAppleStreaming = true
                statusNote = LiveStreamingSpeechService.shared.statusNote
                return
            }
        }

        isUsingAppleStreaming = false
        LiveMeetingTranscriptionService.shared.onSegmentSettled = nil
        LiveMeetingTranscriptionService.shared.onSegmentSettledWithTiming = { [weak self] segment, timing in
            self?.handleIncomingSegment(segment, timing: timing)
        }
        LiveMeetingTranscriptionService.shared.start(
            source: .systemOnly,
            settings: settings,
            profile: .liveSubtitle,
            sourceLanguageOverride: settings.liveTranslateSourceLanguage,
            elapsedProvider: elapsedBlock
        )
        if settings.liveSubtitleASREngine == .appleStreaming && settings.liveTranslateSourceLanguage == .auto {
            statusNote = L10n.t("โหมด Auto ใช้ Whisper (ระบุภาษาเพื่อเปิดสตรีม ~1 วิ)", "Auto uses Whisper (pick a language for ~1s Stream)")
        }
    }

    func togglePause() {
        guard isStandaloneActive else { return }
        isPaused.toggle()
        SystemMeetingCaptureService.shared.setPaused(isPaused)
        if isUsingAppleStreaming {
            LiveStreamingSpeechService.shared.setPaused(isPaused)
        } else {
            LiveMeetingTranscriptionService.shared.setPaused(isPaused)
        }
        statusNote = isPaused
            ? L10n.t("พักการฟังชั่วคราว", "Paused")
            : L10n.t("กำลังฟังเสียงวิดีโอ...", "Listening to playing video...")
    }

    func stopStandalone() async {
        guard isStandaloneActive else { return }
        cancelAllTranslationTasks()
        partialTranslateTask?.cancel()
        partialTranslateTask = nil
        LiveStreamingSpeechService.shared.stop()
        LiveMeetingTranscriptionService.shared.onSegmentSettled = nil
        LiveMeetingTranscriptionService.shared.onSegmentSettledWithTiming = nil
        LiveMeetingTranscriptionService.shared.cancel()
        await SystemMeetingCaptureService.shared.stopSystemAudioCaptureAndDiscard()
        cleanupTempAudio()
        releaseLease()
        mode = .idle
        isUsingAppleStreaming = false
        isPaused = false
        isTranslatingLatest = false
        liveDisplayEntry = nil
        startedAt = nil
        statusNote = ""
        LiveSubtitleOverlayController.shared.hide()
        WipaLogger.shared.info("LiveTranslate", "Stopped standalone video subtitles")
    }

    func clearHistory() {
        entries.removeAll()
        latestOriginal = ""
        latestTranslated = ""
        liveDisplayEntry = nil
    }

    /// Saves the current standalone bilingual subtitle session as a MeetingRecording in the Library.
    @discardableResult
    func saveStandaloneSessionToLibrary() -> MeetingRecording? {
        guard !entries.isEmpty else { return nil }
        let segments: [TranscriptSegment] = entries.map { entry in
            TranscriptSegment(
                id: entry.segmentID,
                speaker: entry.speaker,
                timestamp: entry.timestamp,
                text: entry.originalText,
                isHighlighted: false,
                translatedText: entry.translatedText,
                sourceTrack: "system",
                refinementState: .settled
            )
        }
        let settings = SettingsStore.shared.settings
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let title = L10n.t(
            "ซับวิดีโอสด \(settings.liveTranslateSourceLanguage.shortCode) → \(settings.liveTranslateTargetLanguage.shortCode) (\(formatter.string(from: Date())))",
            "Live Video Subtitles \(settings.liveTranslateSourceLanguage.shortCode) → \(settings.liveTranslateTargetLanguage.shortCode) (\(formatter.string(from: Date())))"
        )
        let fullText = segments.map { "[\($0.timestamp)] \($0.text)" }.joined(separator: "\n")
        let note = MeetingRecording(
            title: title,
            createdAt: startedAt ?? Date(),
            durationSeconds: max(1, Date().timeIntervalSince(startedAt ?? Date())),
            audioFileName: "",
            audioSource: .systemOnly,
            transcript: segments,
            fullTranscriptText: fullText,
            translationLanguage: settings.liveTranslateTargetLanguage.rawValue,
            summary: nil
        )
        MeetingHistoryStore.shared.upsert(note)
        statusNote = L10n.t("บันทึกเข้าคลังเรียบร้อยแล้ว", "Saved to Library")
        return note
    }

    // MARK: - Live Meeting Attachment

    func attachToLiveMeeting(
        meetingID: UUID? = nil,
        audioSource: MeetingAudioSource = .micAndSystem,
        elapsedProvider: (() -> TimeInterval)? = nil,
        onExternalSegmentSettled: ((TranscriptSegment) -> Void)? = nil
    ) {
        guard mode != .standaloneVideo else { return }
        mode = .liveMeeting
        activeMeetingID = meetingID
        activeMeetingAudioSource = audioSource
        if let elapsedProvider {
            activeMeetingElapsedProvider = elapsedProvider
        }
        if let onExternalSegmentSettled {
            activeMeetingOnSegmentSettled = onExternalSegmentSettled
        }
        entries = []
        latestOriginal = ""
        latestTranslated = ""
        liveDisplayEntry = nil
        lastError = nil
        Task { await refreshAppleAvailability() }
    }

    /// Starts real-time Apple Speech Streaming on the system audio track during a live meeting
    /// when `liveSubtitleASREngine == .appleStreaming` and an explicit source language is selected.
    /// Returns `true` if system audio is now handled by `LiveStreamingSpeechService` (so `LiveMeetingTranscriptionService`
    /// only needs to handle the mic track if `.micAndSystem`).
    func startLiveMeetingSystemStreamingIfEligible(settings: AppSettings) async -> Bool {
        guard mode == .liveMeeting else { return false }
        guard activeMeetingAudioSource == .systemOnly || activeMeetingAudioSource == .micAndSystem else {
            isUsingAppleStreaming = false
            return false
        }
        let wantsStreaming = settings.liveSubtitleASREngine == .appleStreaming
            && settings.liveTranslateSourceLanguage != .auto
        guard wantsStreaming else {
            LiveStreamingSpeechService.shared.stop()
            isUsingAppleStreaming = false
            return false
        }

        let elapsedBlock = activeMeetingElapsedProvider ?? { 0 }
        LiveStreamingSpeechService.shared.onPartialUpdate = { [weak self] text, capturedAt, asrAt in
            self?.handleStreamingPartial(text: text, audioCapturedAt: capturedAt, asrAt: asrAt)
        }
        LiveStreamingSpeechService.shared.onClauseSettled = { [weak self] rawSegment, timing in
            guard let self else { return }
            var seg = rawSegment
            seg.speaker = L10n.t("คู่สนทนา", "Participant")
            LiveMeetingTranscriptionService.shared.appendExternalSegment(seg)
            self.activeMeetingOnSegmentSettled?(seg)
            self.handleIncomingSegment(seg, timing: timing)
        }
        let started = await LiveStreamingSpeechService.shared.start(
            sourceLanguage: settings.liveTranslateSourceLanguage,
            elapsedProvider: elapsedBlock
        )
        isUsingAppleStreaming = started
        if started {
            statusNote = LiveStreamingSpeechService.shared.statusNote
        }
        return started
    }

    func setLiveMeetingPaused(_ paused: Bool) {
        guard mode == .liveMeeting else { return }
        isPaused = paused
        if isUsingAppleStreaming {
            LiveStreamingSpeechService.shared.setPaused(paused)
        }
    }

    func detachFromLiveMeeting() {
        guard mode == .liveMeeting else { return }
        cancelAllTranslationTasks()
        partialTranslateTask?.cancel()
        partialTranslateTask = nil
        if isUsingAppleStreaming {
            LiveStreamingSpeechService.shared.stop()
            isUsingAppleStreaming = false
        }
        mode = .idle
        activeMeetingID = nil
        activeMeetingElapsedProvider = nil
        activeMeetingOnSegmentSettled = nil
        isPaused = false
        isTranslatingLatest = false
        liveDisplayEntry = nil
    }

    func handleLanguageConfigChanged() {
        let settings = SettingsStore.shared.settings
        if settings.liveTranslationBackend == .appleOnDevice {
            isSlowAIWarningVisible = false
        }
        if isStandaloneActive {
            let wantsStreaming = settings.liveSubtitleASREngine == .appleStreaming
                && settings.liveTranslateSourceLanguage != .auto
            if wantsStreaming && isUsingAppleStreaming {
                if !LiveStreamingSpeechService.shared.switchLanguage(settings.liveTranslateSourceLanguage) {
                    Task { await startStandaloneASRPipeline(settings: settings) }
                } else {
                    statusNote = LiveStreamingSpeechService.shared.statusNote
                }
            } else if wantsStreaming != isUsingAppleStreaming {
                Task { await startStandaloneASRPipeline(settings: settings) }
            } else {
                LiveMeetingTranscriptionService.shared.updateSourceLanguageOverride(settings.liveTranslateSourceLanguage)
            }
        } else if isLiveMeetingAttached {
            let wantsStreaming = settings.liveSubtitleASREngine == .appleStreaming
                && settings.liveTranslateSourceLanguage != .auto
                && (activeMeetingAudioSource == .systemOnly || activeMeetingAudioSource == .micAndSystem)
            if wantsStreaming && isUsingAppleStreaming {
                if !LiveStreamingSpeechService.shared.switchLanguage(settings.liveTranslateSourceLanguage) {
                    LiveStreamingSpeechService.shared.stop()
                    isUsingAppleStreaming = false
                } else {
                    statusNote = LiveStreamingSpeechService.shared.statusNote
                }
            } else if wantsStreaming && !isUsingAppleStreaming {
                Task { _ = await startLiveMeetingSystemStreamingIfEligible(settings: settings) }
            } else if !wantsStreaming && isUsingAppleStreaming {
                LiveStreamingSpeechService.shared.stop()
                isUsingAppleStreaming = false
                // Re-attach system audio callback back to LiveMeetingTranscriptionService if still active
                if LiveMeetingTranscriptionService.shared.isActive {
                    SystemMeetingCaptureService.shared.onSystemAudioPCM16k = { samples in
                        LiveMeetingTranscriptionService.shared.ingestExternalSystemSamples(samples)
                    }
                }
            }
            LiveMeetingTranscriptionService.shared.updateSourceLanguageOverride(
                settings.liveTranslateSourceLanguage == .auto ? nil : settings.liveTranslateSourceLanguage
            )
        }
        Task { await refreshAppleAvailability() }
    }

    // MARK: - Real-Time Streaming Partial Updates (~0.3-1.0s)

    private func handleStreamingPartial(text: String, audioCapturedAt: Date, asrAt: Date) {
        guard (mode == .standaloneVideo || mode == .liveMeeting), !isPaused else { return }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        latestOriginal = cleaned
        let now = Date()
        let speakerLabel = mode == .liveMeeting ? L10n.t("คู่สนทนา", "Participant") : L10n.t("วิดีโอ", "Video")
        liveDisplayEntry = LiveSubtitleEntry(
            segmentID: UUID(),
            timestamp: "",
            speaker: speakerLabel,
            originalText: cleaned,
            translatedText: latestTranslated.isEmpty ? nil : latestTranslated,
            isTranslating: true,
            audioCapturedAt: audioCapturedAt,
            asrCompletedAt: asrAt,
            translationCompletedAt: liveDisplayEntry?.translationCompletedAt,
            audioDurationMs: nil
        )

        // With free Apple On-Device Translation (~100ms), translate live partials every ~280ms
        // so both Original and Target lines stream smoothly in ~0.5-1.0s!
        let settings = SettingsStore.shared.settings
        if mode == .liveMeeting && !settings.enableLiveMeetingTranslation {
            isTranslatingLatest = false
            return
        }
        guard settings.liveTranslationBackend == .appleOnDevice else { return }
        guard cleaned != lastPartialTranslatedText else { return }

        let sinceLast = now.timeIntervalSince(lastPartialTranslateAt)
        let delayNs: UInt64 = sinceLast >= 0.28 ? 40_000_000 : UInt64((0.28 - sinceLast) * 1_000_000_000)

        partialTranslateTask?.cancel()
        partialTranslateTask = Task { [weak self] in
            if delayNs > 0 {
                try? await Task.sleep(nanoseconds: delayNs)
            }
            guard !Task.isCancelled, let self, (self.mode == .standaloneVideo || self.mode == .liveMeeting) else { return }
            self.lastPartialTranslateAt = Date()
            self.lastPartialTranslatedText = cleaned
            let start = Date()
            if let translated = await self.tryAppleOnDeviceTranslate(
                text: cleaned,
                source: settings.liveTranslateSourceLanguage,
                target: settings.liveTranslateTargetLanguage,
                meetingID: self.activeMeetingID
            ) {
                guard !Task.isCancelled else { return }
                let doneAt = Date()
                let trimmed = translated.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    self.latestTranslated = trimmed
                    self.isTranslatingLatest = false
                    self.liveDisplayEntry = LiveSubtitleEntry(
                        segmentID: self.liveDisplayEntry?.segmentID ?? UUID(),
                        timestamp: "",
                        speaker: speakerLabel,
                        originalText: cleaned,
                        translatedText: trimmed,
                        isTranslating: false,
                        audioCapturedAt: audioCapturedAt,
                        asrCompletedAt: asrAt,
                        translationCompletedAt: doneAt,
                        audioDurationMs: nil
                    )
                    let ms = Int(doneAt.timeIntervalSince(start) * 1000)
                    self.statusNote = "\(L10n.t("สตรีม + Apple", "Stream + Apple")) • \(ms) ms"
                }
            }
        }
    }

    // MARK: - Segment Ingestion & Translation

    func handleIncomingSegment(_ segment: TranscriptSegment, timing: LiveSegmentTiming? = nil) {
        guard mode != .idle else { return }
        let settings = SettingsStore.shared.settings
        if mode == .liveMeeting && !settings.enableLiveMeetingTranslation {
            return
        }

        let original = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !original.isEmpty else { return }

        let now = Date()
        let entry = LiveSubtitleEntry(
            segmentID: segment.id,
            timestamp: segment.timestamp,
            speaker: segment.speaker,
            originalText: original,
            translatedText: nil,
            isTranslating: true,
            audioCapturedAt: timing?.audioCapturedAt ?? now,
            asrCompletedAt: timing?.asrCompletedAt ?? now,
            translationCompletedAt: nil,
            audioDurationMs: timing?.audioDurationMs
        )
        entries.append(entry)
        if entries.count > 120 {
            entries.removeFirst(entries.count - 120)
        }
        latestOriginal = original
        // Keep previous translation visible (dimmed) until the new translation arrives so it never flickers blank
        isTranslatingLatest = true
        lastError = nil

        // In standalone video mode, cancel older in-flight slow translations so CLI/API calls don't pile up
        if mode == .standaloneVideo && pendingTasks.count >= 2 {
            for (oldID, oldTask) in pendingTasks {
                oldTask.cancel()
                if let idx = entries.firstIndex(where: { $0.id == oldID }) {
                    entries[idx].isTranslating = false
                }
            }
            pendingTasks.removeAll()
        }

        let recentContext = entries.dropLast().suffix(2).map(\.originalText)
        let entryID = entry.id
        let segmentID = segment.id
        let meetingID = activeMeetingID

        let task = Task { [weak self] in
            guard let self else { return }
            let started = Date()
            do {
                let (translated, backendLabel) = try await self.translateText(
                    original,
                    recentContext: recentContext,
                    settings: settings,
                    meetingID: meetingID
                )
                guard !Task.isCancelled else { return }
                let translationDoneAt = Date()
                let cleaned = translated.trimmingCharacters(in: .whitespacesAndNewlines)
                if let idx = self.entries.firstIndex(where: { $0.id == entryID }) {
                    self.entries[idx].translatedText = cleaned
                    self.entries[idx].isTranslating = false
                    self.entries[idx].backendLabel = backendLabel
                    self.entries[idx].translationCompletedAt = translationDoneAt
                }
                // Always update latestTranslated if this is the newest entry OR if nothing newer has finished translating yet
                let isNewest = self.entries.last?.id == entryID
                if isNewest || self.latestTranslated.isEmpty || self.isTranslatingLatest {
                    self.latestTranslated = cleaned
                }
                if isNewest {
                    self.isTranslatingLatest = false
                    if let updated = self.entries.first(where: { $0.id == entryID }) {
                        self.liveDisplayEntry = updated
                    }
                }
                LiveMeetingTranscriptionService.shared.updateSegmentTranslation(id: segmentID, translatedText: cleaned)
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                self.statusNote = "\(backendLabel) • \(ms) ms"
                if #available(macOS 15.0, *) {
                    self.isSlowAIWarningVisible = (settings.liveTranslationBackend == .aiProvider && ms >= 3000)
                } else {
                    self.isSlowAIWarningVisible = false
                }
            } catch is CancellationError {
                return
            } catch {
                if let idx = self.entries.firstIndex(where: { $0.id == entryID }) {
                    self.entries[idx].isTranslating = false
                }
                if self.entries.last?.id == entryID {
                    self.isTranslatingLatest = false
                }
                self.lastError = error.localizedDescription
                WipaLogger.shared.warning("LiveTranslate", "Subtitle translation failed: \(error.localizedDescription)")
            }
            self.pendingTasks.removeValue(forKey: entryID)
        }
        pendingTasks[entryID] = task
    }

    // MARK: - Dual Translation Engine (Apple On-Device + Wipa AI)

    private func translateText(
        _ text: String,
        recentContext: [String],
        settings: AppSettings,
        meetingID: UUID?
    ) async throws -> (String, String) {
        let source = settings.liveTranslateSourceLanguage
        let target = settings.liveTranslateTargetLanguage

        if settings.liveTranslationBackend == .appleOnDevice {
            if let appleResult = await tryAppleOnDeviceTranslate(
                text: text,
                source: source,
                target: target,
                meetingID: meetingID
            ) {
                return (appleResult, L10n.t("Apple ออฟไลน์", "Apple Offline"))
            }
            // Graceful fallback to Wipa AI if Apple pack is not installed or pair is unsupported
            let aiSettings = settings.settings(for: .quickText)
            if AIService.shared.effectiveProvider(settings: aiSettings) != .onDevice {
                let aiText = try await AIService.shared.translateLiveSubtitleLine(
                    text,
                    sourceLanguage: source,
                    targetLanguage: target,
                    recentContext: recentContext,
                    settings: settings,
                    meetingID: meetingID
                )
                return (aiText, "Wipa AI (Fallback)")
            }
            throw NSError(
                domain: "Wipa.LiveTranslate",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: L10n.t(
                    "แพ็กภาษา Apple ออฟไลน์ยังไม่พร้อม — กดดาวน์โหลดแพ็กภาษา หรือสลับเป็น Wipa AI",
                    "Apple offline language pack not ready — click Download Pack or switch to Wipa AI."
                )]
            )
        }

        let aiText = try await AIService.shared.translateLiveSubtitleLine(
            text,
            sourceLanguage: source,
            targetLanguage: target,
            recentContext: recentContext,
            settings: settings,
            meetingID: meetingID
        )
        return (aiText, "Wipa AI")
    }

    // MARK: - Apple On-Device Translation (macOS 15+)

    func refreshAppleAvailability() async {
        let settings = SettingsStore.shared.settings
        guard #available(macOS 15.0, *) else {
            appleAvailability = .unavailableOS
            return
        }
        #if canImport(Translation)
        let source = settings.liveTranslateSourceLanguage
        let target = settings.liveTranslateTargetLanguage
        let tgtLang = Locale.Language(identifier: target.appleLocaleIdentifier)
        let srcLang: Locale.Language
        if let explicitID = source.appleLocaleIdentifier {
            srcLang = Locale.Language(identifier: explicitID)
        } else {
            // For Auto source, probe English -> Target as baseline availability indicator
            srcLang = Locale.Language(identifier: target == .english ? "th-TH" : "en-US")
        }
        let availability = LanguageAvailability()
        let status = await availability.status(from: srcLang, to: tgtLang)
        switch status {
        case .installed:
            appleAvailability = .installed
        case .supported:
            appleAvailability = .downloadRequired
        case .unsupported:
            appleAvailability = .unsupported
        @unknown default:
            appleAvailability = .unsupported
        }
        #else
        appleAvailability = .unavailableOS
        #endif
    }

    func requestApplePackDownload() {
        applePackDownloadTrigger = UUID()
    }

    private func tryAppleOnDeviceTranslate(
        text: String,
        source: LiveSubtitleSourceLanguage,
        target: LiveSubtitleTargetLanguage,
        meetingID: UUID?
    ) async -> String? {
        guard #available(macOS 15.0, *) else { return nil }
        #if canImport(Translation)
        let resolvedSourceID: String
        if let explicit = source.appleLocaleIdentifier {
            resolvedSourceID = explicit
        } else if let detected = Self.detectLanguageCode(for: text) {
            resolvedSourceID = detected
        } else {
            return nil
        }

        let srcLang = Locale.Language(identifier: resolvedSourceID)
        let tgtLang = Locale.Language(identifier: target.appleLocaleIdentifier)

        // Skip redundant translation if source and target are the same language
        if srcLang.languageCode?.identifier == tgtLang.languageCode?.identifier {
            return text
        }

        let availability = LanguageAvailability()
        let status = await availability.status(from: srcLang, to: tgtLang)
        guard status == .installed else {
            if status == .supported {
                appleAvailability = .downloadRequired
            } else {
                appleAvailability = .unsupported
            }
            return nil
        }

        let started = Date()
        do {
            let translatedText: String
            if #available(macOS 26.0, *) {
                let session = TranslationSession(installedSource: srcLang, target: tgtLang)
                let response = try await session.translate(text)
                translatedText = response.targetText
            } else if let bridge = appleSessionTranslateBridge {
                translatedText = try await bridge(text)
            } else {
                return nil
            }
            let latencyMs = Int(Date().timeIntervalSince(started) * 1000)
            AIUsageTracker.shared.record(
                feature: .liveTranslate,
                meetingID: meetingID,
                provider: "apple_translation",
                model: "apple-on-device-\(srcLang.languageCode?.identifier ?? "auto")-\(target.rawValue)",
                inputTokens: max(1, text.count / 3),
                outputTokens: max(1, translatedText.count / 3),
                latencyMs: latencyMs,
                status: .success,
                isEstimated: true
            )
            appleAvailability = .installed
            return translatedText
        } catch {
            WipaLogger.shared.warning("LiveTranslate", "Apple On-Device translate failed: \(error.localizedDescription)")
            return nil
        }
        #else
        return nil
        #endif
    }

    nonisolated static func detectLanguageCode(for text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let dominant = recognizer.dominantLanguage else { return nil }
        switch dominant {
        case .english: return "en-US"
        case .thai: return "th-TH"
        case .japanese: return "ja-JP"
        case .korean: return "ko-KR"
        case .simplifiedChinese: return "zh-CN"
        case .traditionalChinese: return "zh-TW"
        case .vietnamese: return "vi-VN"
        case .spanish: return "es-ES"
        case .french: return "fr-FR"
        case .german: return "de-DE"
        default: return dominant.rawValue
        }
    }

    // MARK: - Cleanup

    private func cancelAllTranslationTasks() {
        for (_, task) in pendingTasks {
            task.cancel()
        }
        pendingTasks.removeAll()
    }

    private func releaseLease() {
        if let lease = activeLease {
            AudioSessionArbiter.shared.release(lease)
            activeLease = nil
        }
    }

    private func cleanupTempAudio() {
        if let url = tempAudioURL {
            try? FileManager.default.removeItem(at: url)
            tempAudioURL = nil
        }
    }
}
