import Foundation
import Combine

/// Independent Command-side runner for Live Meeting Capture & Audio Import (Phase 1.3).
///
/// Acquires exclusive hardware leases via `AudioSessionArbiter`, manages Silence Guard,
/// auto-slide capture, live transcription/digest, and commits finished recordings to
/// `MeetingHistoryStore` before handing off to `MeetingPostProcessRunner`.
@MainActor
final class MeetingCaptureRunner: ObservableObject {
    static let shared = MeetingCaptureRunner()

    @Published var draftMeetingTitle: String = ""
    @Published var draftMeetingTemplate: SummaryTemplate = .meetingNotes
    @Published var isConfirmingCancelMeeting: Bool = false
    @Published var isShowingSilenceGuardPrompt: Bool = false
    @Published var silenceGuardCountdownSeconds: Int? = nil
    @Published var pendingAccidentalMeetingStop: PendingAccidentalMeetingStop?
    @Published var continuousSilenceSeconds: Int = 0
    @Published var isFinishingMeetingRecording: Bool = false
    @Published var errorMessage: String?

    private let settingsStore: SettingsStore
    private let meetingHistory: MeetingHistoryStore
    private let postProcessRunner: MeetingPostProcessRunner
    private let ports: PlatformHardwarePorts
    private let systemCapture: SystemMeetingCaptureService
    private let ai: AIService
    private let hud: HUDStatusController

    private var activeLease: ResourceLease?
    private var activeMeetingSource: MeetingAudioSource = .micAndSystem
    private var isStartingMeetingRecording: Bool = false
    private var silenceGuardTimer: Timer?
    private var silenceGuardState = SilenceGuardState()
    private var isAutoStoppingForSilence: Bool = false

    convenience init() {
        self.init(
            settingsStore: .shared,
            meetingHistory: .shared,
            postProcessRunner: .shared,
            ports: .macOSDefault,
            systemCapture: .shared,
            ai: .shared,
            hud: .shared
        )
    }

    init(
        settingsStore: SettingsStore,
        meetingHistory: MeetingHistoryStore,
        postProcessRunner: MeetingPostProcessRunner,
        ports: PlatformHardwarePorts,
        systemCapture: SystemMeetingCaptureService,
        ai: AIService,
        hud: HUDStatusController
    ) {
        self.settingsStore = settingsStore
        self.meetingHistory = meetingHistory
        self.postProcessRunner = postProcessRunner
        self.ports = ports
        self.systemCapture = systemCapture
        self.ai = ai
        self.hud = hud
    }

    // MARK: - Live Recording State

    var activeMeetingAudioSource: MeetingAudioSource {
        activeMeetingSource
    }

    var isMeetingRecordingActive: Bool {
        (ports.audioCapture.isRecording && ports.audioCapture.activeMode == .meeting)
            || systemCapture.isCapturingSystemAudio
    }

    var isMeetingPaused: Bool {
        if activeMeetingSource == .systemOnly {
            return systemCapture.isPaused
        }
        return ports.audioCapture.isPaused
    }

    var activeMeetingElapsedTime: TimeInterval {
        if activeMeetingSource == .systemOnly {
            return systemCapture.currentElapsedTime()
        }
        return ports.audioCapture.elapsedTime
    }

    var activeMeetingWaveform: [Float] {
        if activeMeetingSource == .systemOnly {
            return systemCapture.waveformSamples
        }
        return ports.audioCapture.waveformSamples
    }

    var activeMeetingHighlightCount: Int {
        if activeMeetingSource == .systemOnly {
            return systemCapture.highlightTimestamps.count
        }
        return ports.audioCapture.highlightTimestamps.count
    }

    // MARK: - Start / Stop / Cancel

    private func requiredResources(for source: MeetingAudioSource) -> Set<HardwareResource> {
        switch source {
        case .micOnly:
            return [.microphone]
        case .systemOnly:
            return [.systemAudio, .screenCapture]
        case .micAndSystem:
            return [.microphone, .systemAudio, .screenCapture]
        }
    }

    func startMeetingRecording(source: MeetingAudioSource = .micAndSystem) async {
        guard !isStartingMeetingRecording && !isMeetingRecordingActive else {
            WipaLogger.shared.info("Meeting", "Ignored duplicate startMeetingRecording call (starting=\(isStartingMeetingRecording), active=\(isMeetingRecordingActive))")
            return
        }

        // Acquire hardware lease via AudioSessionArbiter (preempts short-lived dictation/assistantVoice cleanly)
        let acquireResult = ports.arbiter.acquire(requiredResources(for: source), owner: .meetingCapture)
        switch acquireResult {
        case .rejected(_, _, let reason):
            errorMessage = reason
            hud.showTransient(.error(reason))
            return
        case .acquired(let lease), .preemptedAndAcquired(let lease, _):
            activeLease = lease
        }

        isStartingMeetingRecording = true
        defer { isStartingMeetingRecording = false }

        let sessionID = UUID().uuidString
        let micURL = meetingHistory.audioURL(for: "meeting-\(sessionID)-mic.m4a")
        let sysURL = meetingHistory.audioURL(for: "meeting-\(sessionID)-sys.m4a")

        activeMeetingSource = source
        isConfirmingCancelMeeting = false
        MeetingDetectionService.shared.dismissPrompt(rememberCooldown: false)
        systemCapture.clearCapturedSlides()
        systemCapture.onSystemAudioStreamInterrupted = { [weak self] message in
            guard let self else { return }
            WipaStore.shared.lastStatusBanner = message
            self.errorMessage = message
            self.hud.showTransient(.error(L10n.t("ระบบดักเสียงหลุด — กรุณาตรวจสอบ", "System audio stream interrupted")))
        }
        WipaLogger.shared.info("Meeting", "Starting meeting recording (source=\(source.rawValue))")

        do {
            switch source {
            case .systemOnly:
                try await systemCapture.startSystemAudioCapture(to: sysURL)
            case .micOnly:
                try await ports.audioCapture.startRecording(to: micURL, purpose: .meeting)
            case .micAndSystem:
                try await ports.audioCapture.startRecording(to: micURL, purpose: .meeting)
                do {
                    try await systemCapture.startSystemAudioCapture(to: sysURL)
                } catch {
                    ports.audioCapture.cancelRecording()
                    releaseLease()
                    WipaLogger.shared.error("Meeting", "System audio start failed: \(error.localizedDescription)")
                    errorMessage = error.localizedDescription
                    return
                }
            }

            ports.floatingBar.show(minimizeMainWindow: settingsStore.settings.autoMinimizeOnMeetingRecord)
            startSilenceGuardTimer()
            if settingsStore.settings.autoCaptureSlidesEnabled {
                startAutoSlideCaptureIfAuthorized()
            }
            if settingsStore.settings.meetingLiveMode != .postOnly {
                let isCopilot = settingsStore.settings.meetingLiveMode == .liveCopilot
                if isCopilot {
                    LiveMeetingDigestService.shared.start(settings: settingsStore.settings)
                } else {
                    LiveMeetingDigestService.shared.cancel()
                }
                let elapsedProvider: () -> TimeInterval = { [weak self] in self?.activeMeetingElapsedTime ?? 0 }
                let handleSettled: (TranscriptSegment) -> Void = { [weak self] segment in
                    self?.handleLiveSegmentForSilenceGuard(segment)
                    if isCopilot {
                        LiveMeetingDigestService.shared.handleNewSettledSegment(segment)
                    }
                }

                LiveTranslationService.shared.attachToLiveMeeting(
                    audioSource: source,
                    elapsedProvider: elapsedProvider,
                    onExternalSegmentSettled: handleSettled
                )
                LiveMeetingTranscriptionService.shared.onSegmentSettled = nil
                LiveMeetingTranscriptionService.shared.onSegmentSettledWithTiming = { segment, timing in
                    handleSettled(segment)
                    LiveTranslationService.shared.handleIncomingSegment(segment, timing: timing)
                }

                let liveSourceOverride: LiveSubtitleSourceLanguage? =
                    settingsStore.settings.liveTranslateSourceLanguage == .auto
                        ? nil
                        : settingsStore.settings.liveTranslateSourceLanguage

                // Start LiveMeetingTranscriptionService first (keeps mic ASR + segment store active),
                // then hand off the system audio track to ~1s Apple Streaming if eligible!
                LiveMeetingTranscriptionService.shared.start(
                    source: source,
                    settings: settingsStore.settings,
                    sourceLanguageOverride: liveSourceOverride,
                    elapsedProvider: elapsedProvider
                )
                _ = await LiveTranslationService.shared.startLiveMeetingSystemStreamingIfEligible(
                    settings: settingsStore.settings
                )
            } else {
                LiveMeetingTranscriptionService.shared.cancel()
                LiveMeetingDigestService.shared.cancel()
                LiveTranslationService.shared.detachFromLiveMeeting()
            }
        } catch {
            releaseLease()
            WipaLogger.shared.error("Meeting", "Meeting recording start failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
        }
    }

    func toggleMeetingPause() {
        if activeMeetingSource == .systemOnly {
            let nextPaused = !systemCapture.isPaused
            systemCapture.setPaused(nextPaused)
            AutoSlideCaptureService.shared.setPaused(nextPaused)
            LiveMeetingTranscriptionService.shared.setPaused(nextPaused)
            LiveTranslationService.shared.setLiveMeetingPaused(nextPaused)
            if nextPaused {
                snoozeSilenceGuard()
            }
            return
        }
        if ports.audioCapture.isPaused {
            ports.audioCapture.resumeRecording()
            systemCapture.setPaused(false)
            AutoSlideCaptureService.shared.setPaused(false)
            LiveMeetingTranscriptionService.shared.setPaused(false)
            LiveTranslationService.shared.setLiveMeetingPaused(false)
        } else {
            ports.audioCapture.pauseRecording()
            systemCapture.setPaused(true)
            AutoSlideCaptureService.shared.setPaused(true)
            LiveMeetingTranscriptionService.shared.setPaused(true)
            LiveTranslationService.shared.setLiveMeetingPaused(true)
            snoozeSilenceGuard()
        }
    }

    func toggleAutoSlideCaptureDuringMeeting() {
        let next = !settingsStore.settings.autoCaptureSlidesEnabled
        settingsStore.settings.autoCaptureSlidesEnabled = next
        guard isMeetingRecordingActive else { return }
        if next {
            startAutoSlideCaptureIfAuthorized()
        } else {
            AutoSlideCaptureService.shared.stop()
        }
    }

    private func startAutoSlideCaptureIfAuthorized() {
        systemCapture.refreshPermissionStatus()
        guard systemCapture.isScreenCaptureAuthorized else {
            systemCapture.requestScreenCapturePermission()
            WipaStore.shared.lastStatusBanner = L10n.t("กรุณาอนุญาตสิทธิ์ Screen Recording เพื่อเปิดเก็บสไลด์อัตโนมัติ", "Grant Screen Recording permission for Auto Slide")
            return
        }
        AutoSlideCaptureService.shared.start(
            timestampProvider: { [weak self] in self?.activeMeetingElapsedTime ?? 0 },
            store: WipaStore.shared,
            systemCapture: systemCapture
        )
        if isMeetingPaused {
            AutoSlideCaptureService.shared.setPaused(true)
        }
    }

    private func recordHighlightTimestampOnly() {
        if activeMeetingSource == .systemOnly {
            systemCapture.addHighlight()
        } else {
            ports.audioCapture.addHighlight()
        }
    }

    func addMeetingHighlight() {
        guard isMeetingRecordingActive else { return }
        recordHighlightTimestampOnly()
        let captureMode: SlideCaptureMode = {
            let configured = settingsStore.settings.slideCaptureMode
            if configured == .cropRegion {
                return systemCapture.selectedWindowID != nil ? .selectedWindow : .fullScreen
            }
            return configured
        }()
        Task {
            await captureMeetingSlide(overrideMode: captureMode, alsoAddHighlight: false, markStarred: true)
        }
    }

    func captureMeetingSlide(
        overrideMode: SlideCaptureMode? = nil,
        alsoAddHighlight: Bool = false,
        markStarred: Bool = false
    ) async {
        guard isMeetingRecordingActive else { return }
        let ts = activeMeetingElapsedTime
        let mode = overrideMode ?? settingsStore.settings.slideCaptureMode
        do {
            let captured = try await systemCapture.captureSlideSnapshot(
                timestamp: ts,
                store: WipaStore.shared,
                mode: mode,
                windowID: systemCapture.selectedWindowID,
                onBeforeInteractiveCapture: { [weak self] in
                    self?.ports.floatingBar.setTemporarilyHidden(true)
                },
                onAfterInteractiveCapture: { [weak self] in
                    self?.ports.floatingBar.setTemporarilyHidden(false)
                }
            )
            if let captured {
                if markStarred {
                    systemCapture.setSlideStarred(captured.id, isStarred: true, syncHighlight: false)
                }
                if alsoAddHighlight {
                    recordHighlightTimestampOnly()
                }
                WipaLogger.shared.info("Slide", "Captured slide (mode=\(mode.rawValue), starred=\(markStarred), total=\(systemCapture.capturedSlides.count))")
            }
        } catch {
            WipaLogger.shared.error("Slide", "Slide capture failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            hud.showTransient(.error(error.localizedDescription))
        }
    }

    func cancelMeetingRecording() async {
        guard !isFinishingMeetingRecording && isMeetingRecordingActive else {
            isConfirmingCancelMeeting = false
            releaseLease()
            ports.floatingBar.hide(restoreMainWindow: true)
            return
        }

        AutoSlideCaptureService.shared.stop()
        stopSilenceGuardTimer()
        LiveMeetingTranscriptionService.shared.cancel()
        LiveMeetingDigestService.shared.cancel()
        LiveTranslationService.shared.detachFromLiveMeeting()
        let discardedSlides = systemCapture.capturedSlides
        for slide in discardedSlides {
            try? FileManager.default.removeItem(at: meetingHistory.slideURL(for: slide.imageFileName))
        }
        systemCapture.clearCapturedSlides()

        if ports.audioCapture.isRecording && ports.audioCapture.activeMode == .meeting {
            ports.audioCapture.cancelRecording()
        }
        if systemCapture.isCapturingSystemAudio {
            await systemCapture.stopSystemAudioCaptureAndDiscard()
        }

        releaseLease()
        isConfirmingCancelMeeting = false
        ports.floatingBar.hide(restoreMainWindow: true)
        WipaStore.shared.selectedSection = .meetings
        WipaStore.shared.lastStatusBanner = L10n.t("ยกเลิกการอัดเสียงแล้ว (ไม่ได้บันทึก)", "Recording discarded")
        WipaLogger.shared.info("Meeting", "Cancelled and discarded meeting recording (discardedSlides=\(discardedSlides.count))")
    }

    func finishMeetingRecording(
        title: String,
        template: SummaryTemplate,
        skipAutoSummarize: Bool = false,
        unattendedStopNote: String? = nil
    ) async {
        guard !isFinishingMeetingRecording && isMeetingRecordingActive else {
            WipaLogger.shared.info("Meeting", "Ignored duplicate finishMeetingRecording call (finishing=\(isFinishingMeetingRecording), active=\(isMeetingRecordingActive))")
            return
        }
        isFinishingMeetingRecording = true
        defer {
            isFinishingMeetingRecording = false
            releaseLease()
        }

        AutoSlideCaptureService.shared.stop()
        stopSilenceGuardTimer()
        systemCapture.cancelLiveOCRQueue()
        isConfirmingCancelMeeting = false
        ports.floatingBar.hide(restoreMainWindow: true)
        WipaStore.shared.selectedSection = .meetings

        let liveSegments = await LiveMeetingTranscriptionService.shared.flushAndStop()
        LiveTranslationService.shared.detachFromLiveMeeting()
        let liveDigests = LiveMeetingDigestService.shared.stopAndCollectDigests()
        let slides = systemCapture.capturedSlides
        let timeline = systemCapture.slideTimeline
        let source = activeMeetingSource

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "บันทึกการประชุม \(formattedDateNow())"
            : title

        let pending: PendingAccidentalMeetingStop
        var systemCaptureNotice: String? = nil
        if source == .systemOnly {
            let capturedElapsed = systemCapture.currentElapsedTime()
            let capturedHighlights = systemCapture.highlightTimestamps
            let sysCapture = await systemCapture.stopSystemAudioCapture()
            let captureErrorDetail = systemCapture.lastCaptureError?.trimmingCharacters(in: .whitespacesAndNewlines)
            systemCapture.clearCapturedSlides()

            if let sysCapture {
                let actualDuration = VoiceIsolationService.shared.audioDuration(of: sysCapture.url)
                let finalDuration = actualDuration > 0 ? actualDuration : sysCapture.duration

                if let captureErrorDetail, !captureErrorDetail.isEmpty {
                    systemCaptureNotice = Self.systemAudioPartialSavedNotice(detail: captureErrorDetail)
                }

                pending = PendingAccidentalMeetingStop(
                    title: cleanTitle,
                    template: template,
                    audioSource: .systemOnly,
                    durationSeconds: finalDuration,
                    audioFileName: sysCapture.url.lastPathComponent,
                    micAudioFileName: nil,
                    systemAudioFileName: nil,
                    micOnlyURL: nil,
                    highlightTimestamps: sysCapture.highlights,
                    slides: slides,
                    slideTimeline: timeline,
                    transcript: liveSegments,
                    liveDigests: liveDigests,
                    filesToDeleteOnDiscard: [sysCapture.url]
                )
            } else if !slides.isEmpty || !liveSegments.isEmpty || !liveDigests.isEmpty {
                // Never discard captured slides or live transcript just because system audio failed mid-recording.
                let notice = Self.systemAudioMissingButPreservedNotice(
                    detail: captureErrorDetail,
                    slideCount: slides.count,
                    transcriptCount: liveSegments.count
                )
                WipaLogger.shared.warning("Meeting", notice)
                systemCaptureNotice = notice
                errorMessage = notice

                pending = PendingAccidentalMeetingStop(
                    title: cleanTitle,
                    template: template,
                    audioSource: .systemOnly,
                    durationSeconds: capturedElapsed,
                    audioFileName: "",
                    micAudioFileName: nil,
                    systemAudioFileName: nil,
                    micOnlyURL: nil,
                    highlightTimestamps: capturedHighlights,
                    slides: slides,
                    slideTimeline: timeline,
                    transcript: liveSegments,
                    liveDigests: liveDigests,
                    filesToDeleteOnDiscard: []
                )
            } else {
                let msg = Self.systemAudioUnavailableMessage(detail: captureErrorDetail)
                WipaLogger.shared.warning("Meeting", msg)
                errorMessage = msg
                return
            }
        } else {
            guard let capture = ports.audioCapture.stopRecording() else { return }
            let systemResult = await systemCapture.stopSystemAudioCapture()
            let systemAudioURL = systemResult?.url
            systemCapture.clearCapturedSlides()

            var playbackFileName = capture.url.lastPathComponent
            var savedMicFileName: String? = nil
            var savedSystemFileName: String? = systemAudioURL?.lastPathComponent
            var filesToDelete: [URL] = [capture.url]
            if let sysURL = systemAudioURL {
                filesToDelete.append(sysURL)
                savedMicFileName = capture.url.lastPathComponent
                let mixFileName = "meeting-\(UUID().uuidString)-mix.m4a"
                let mixURL = meetingHistory.audioURL(for: mixFileName)
                if let merged = await systemCapture.mergeAudioTracks(micURL: capture.url, systemURL: sysURL, outputURL: mixURL) {
                    playbackFileName = merged.lastPathComponent
                    filesToDelete.append(merged)
                }
            } else {
                savedSystemFileName = nil
            }

            let playbackURL = meetingHistory.audioURL(for: playbackFileName)
            let actualDuration = VoiceIsolationService.shared.audioDuration(of: playbackURL)
            let finalDuration = actualDuration > 0 ? actualDuration : capture.duration

            pending = PendingAccidentalMeetingStop(
                title: cleanTitle,
                template: template,
                audioSource: systemAudioURL != nil ? .micAndSystem : .micOnly,
                durationSeconds: finalDuration,
                audioFileName: playbackFileName,
                micAudioFileName: savedMicFileName,
                systemAudioFileName: savedSystemFileName,
                micOnlyURL: systemAudioURL != nil ? capture.url : nil,
                highlightTimestamps: capture.highlights,
                slides: slides,
                slideTimeline: timeline,
                transcript: liveSegments,
                liveDigests: liveDigests,
                filesToDeleteOnDiscard: filesToDelete
            )
        }

        let liveWordCount = countWords(in: pending.transcript)
        if pending.durationSeconds < 15 && liveWordCount < 5 && pending.slides.isEmpty {
            pendingAccidentalMeetingStop = pending
            WipaLogger.shared.info("Meeting", "Accidental start guard triggered (duration=\(String(format: "%.1f", pending.durationSeconds))s, words=\(liveWordCount), slides=0)")
            return
        }

        await commitAndProcessMeeting(
            pending,
            skipAutoSummarize: skipAutoSummarize,
            unattendedStopNote: unattendedStopNote ?? systemCaptureNotice
        )
    }

    nonisolated static func systemAudioUnavailableMessage(detail: String?) -> String {
        if let detail, !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return L10n.t(
                "ไม่สามารถบันทึกเสียงจากระบบ (System Audio) ได้: \(detail)",
                "Could not save System Audio recording: \(detail)"
            )
        }
        return L10n.t(
            "ไม่ได้รับเสียงจากระบบ (System Audio) ระหว่างอัด กรุณาตรวจว่ามีเสียงเล่นอยู่ในเครื่องและเปิดสิทธิ์ Screen & System Audio Recording แล้ว",
            "No System Audio was received during recording. Please make sure audio is playing and Screen & System Audio Recording permission is enabled."
        )
    }

    nonisolated static func systemAudioMissingButPreservedNotice(
        detail: String?,
        slideCount: Int,
        transcriptCount: Int
    ) -> String {
        let reason = (detail?.isEmpty == false) ? detail! : L10n.t("ระบบเขียนไฟล์เสียงขัดข้องระหว่างอัด", "system audio writer was interrupted")
        return L10n.t(
            "บันทึกไฟล์เสียงระบบไม่สำเร็จ (\(reason)) แต่ Wipa ได้เก็บโน้ตพร้อมสไลด์ \(slideCount) แผ่น และคำถอดเสียงสด \(transcriptCount) ช่วงไว้ให้แล้ว",
            "System audio could not be saved (\(reason)), but Wipa preserved your meeting note with \(slideCount) slides and \(transcriptCount) live transcript segments."
        )
    }

    nonisolated static func systemAudioPartialSavedNotice(detail: String) -> String {
        L10n.t(
            "ไฟล์เสียงระบบหยุดเขียนกลางทาง (\(detail)) — Wipa เก็บไฟล์เสียงช่วงก่อนหน้าไว้ให้พร้อมสไลด์และคำถอดเสียงสดแล้ว",
            "System audio stopped writing mid-session (\(detail)) — Wipa preserved the audio recorded before the interruption along with your slides and live transcript."
        )
    }

    func confirmKeepPendingMeeting() async {
        guard let pending = pendingAccidentalMeetingStop else { return }
        pendingAccidentalMeetingStop = nil
        WipaLogger.shared.info("Meeting", "User chose to keep short meeting (duration=\(String(format: "%.1f", pending.durationSeconds))s)")
        await commitAndProcessMeeting(pending)
    }

    func discardPendingMeeting() {
        guard let pending = pendingAccidentalMeetingStop else { return }
        pendingAccidentalMeetingStop = nil
        for url in pending.filesToDeleteOnDiscard {
            try? FileManager.default.removeItem(at: url)
        }
        WipaStore.shared.lastStatusBanner = L10n.t("ยกเลิกการอัดเสียงแล้ว (ไม่ได้บันทึก)", "Recording discarded")
        WipaLogger.shared.info("Meeting", "User discarded accidental meeting recording (duration=\(String(format: "%.1f", pending.durationSeconds))s)")
    }

    func importMeetingAudio(from sourceURL: URL, template: SummaryTemplate) async {
        let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension
        let fileName = "imported-\(UUID().uuidString).\(ext)"
        let destURL = meetingHistory.audioURL(for: fileName)
        do {
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            let actualDuration = VoiceIsolationService.shared.audioDuration(of: destURL)
            let baseTitle = sourceURL.deletingPathExtension().lastPathComponent
            let meeting = MeetingRecording(
                title: baseTitle,
                durationSeconds: actualDuration,
                audioFileName: fileName,
                audioSource: .micOnly,
                isProcessing: true
            )
            meetingHistory.upsert(meeting)
            WipaStore.shared.selectedMeetingID = meeting.id
            await postProcessRunner.processMeeting(meetingID: meeting.id, template: template)
        } catch {
            errorMessage = "นำเข้าไฟล์เสียงไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    // MARK: - Silence Guard

    func snoozeSilenceGuard() {
        silenceGuardState.reset()
        syncSilenceGuardPublishedState()
    }

    private func syncSilenceGuardPublishedState() {
        if continuousSilenceSeconds != silenceGuardState.continuousSilenceSeconds {
            continuousSilenceSeconds = silenceGuardState.continuousSilenceSeconds
        }
        if isShowingSilenceGuardPrompt != silenceGuardState.isShowingPrompt {
            isShowingSilenceGuardPrompt = silenceGuardState.isShowingPrompt
        }
        if silenceGuardCountdownSeconds != silenceGuardState.countdownSeconds {
            silenceGuardCountdownSeconds = silenceGuardState.countdownSeconds
        }
    }

    private func startSilenceGuardTimer() {
        stopSilenceGuardTimer()
        silenceGuardTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickSilenceGuard()
            }
        }
    }

    private func stopSilenceGuardTimer() {
        silenceGuardTimer?.invalidate()
        silenceGuardTimer = nil
        silenceGuardState.reset()
        syncSilenceGuardPublishedState()
    }

    private func handleLiveSegmentForSilenceGuard(_ segment: TranscriptSegment) {
        guard isMeetingRecordingActive, !isMeetingPaused else { return }
        silenceGuardState.recordLiveSegment(text: segment.text)
    }

    private func tickSilenceGuard() {
        guard isMeetingRecordingActive, !isMeetingPaused, !isAutoStoppingForSilence else { return }

        let currentLevel: Float
        switch activeMeetingSource {
        case .micOnly:
            currentLevel = ports.audioCapture.rawAudioLevel
        case .systemOnly:
            currentLevel = systemCapture.rawAudioLevel
        case .micAndSystem:
            currentLevel = max(ports.audioCapture.rawAudioLevel, systemCapture.rawAudioLevel)
        }

        let suppressSilence = (activeMeetingSource == .systemOnly || activeMeetingSource == .micAndSystem)
            && systemCapture.shouldSuppressSilenceGuard

        let action = silenceGuardState.tick(
            audioLevel: currentLevel,
            enabled: settingsStore.settings.enableSilenceGuard,
            thresholdMinutes: settingsStore.settings.silenceGuardMinutes,
            autoStopEnabled: settingsStore.settings.silenceGuardAutoStop,
            elapsedSeconds: activeMeetingElapsedTime,
            maxRecordingHours: settingsStore.settings.maxRecordingHours,
            suppressSilence: suppressSilence
        )
        syncSilenceGuardPublishedState()

        switch action {
        case .none:
            break
        case .showPrompt:
            let reason = silenceGuardState.consecutiveHallucinationSegments >= SilenceGuardState.hallucinationTriggerCount
                ? "hallucination-loop(\(silenceGuardState.consecutiveHallucinationSegments))"
                : "silence(\(continuousSilenceSeconds)s)"
            let countdownNote = settingsStore.settings.silenceGuardAutoStop
                ? " (auto-stop countdown \(SilenceGuardState.autoStopCountdownDuration)s)"
                : ""
            WipaLogger.shared.info("SilenceGuard", "Triggered by \(reason) — prompting user on Mini-Bar\(countdownNote)")
            if settingsStore.settings.enableSoundFeedback {
                ports.soundFeedback.playStart()
            }
        case .autoStop:
            isAutoStoppingForSilence = true
            let wasHallucination = silenceGuardState.consecutiveHallucinationSegments >= SilenceGuardState.hallucinationTriggerCount
            WipaLogger.shared.info("SilenceGuard", "Auto-stop countdown reached 0 (hallucinationLoop=\(wasHallucination)) — finishing meeting recording automatically")
            stopSilenceGuardTimer()
            let title = draftMeetingTitle
            let template = draftMeetingTemplate
            let skipSummary = settingsStore.settings.skipAutoSummarizeOnUnattendedStop
            let note = skipSummary
                ? L10n.t(
                    "หยุดการบันทึกอัตโนมัติ (เงียบต่อเนื่อง) — บันทึกเสียงและคำถอดเสียงแล้วโดยยังไม่เรียก AI สรุปเพื่อประหยัดค่า API",
                    "Recording auto-stopped (sustained silence) — saved audio & transcript locally without calling paid AI."
                )
                : L10n.t(
                    "หยุดการบันทึกอัตโนมัติเนื่องจากเงียบต่อเนื่อง",
                    "Recording auto-stopped due to sustained silence"
                )
            Task { [weak self] in
                guard let self else { return }
                await self.finishMeetingRecording(
                    title: title,
                    template: template,
                    skipAutoSummarize: skipSummary,
                    unattendedStopNote: note
                )
                if self.settingsStore.settings.enableSoundFeedback {
                    ports.soundFeedback.playSuccess()
                }
                self.isAutoStoppingForSilence = false
            }
        case .maxDurationStop:
            isAutoStoppingForSilence = true
            let maxHrs = settingsStore.settings.maxRecordingHours
            WipaLogger.shared.warning("SilenceGuard", "Max recording duration cap (\(maxHrs)h) reached — auto-stopping recording")
            stopSilenceGuardTimer()
            let title = draftMeetingTitle
            let template = draftMeetingTemplate
            let skipSummary = settingsStore.settings.skipAutoSummarizeOnUnattendedStop
            let note = L10n.t(
                "หยุดการบันทึกอัตโนมัติเมื่อครบเพดาน \(maxHrs) ชม. — บันทึกไฟล์ไว้แล้วโดยยังไม่เรียก AI สรุปอัตโนมัติ",
                "Recording auto-stopped at \(maxHrs)h safety cap — saved locally without auto-calling paid AI."
            )
            Task { [weak self] in
                guard let self else { return }
                await self.finishMeetingRecording(
                    title: title,
                    template: template,
                    skipAutoSummarize: skipSummary,
                    unattendedStopNote: note
                )
                if self.settingsStore.settings.enableSoundFeedback {
                    ports.soundFeedback.playSuccess()
                }
                self.isAutoStoppingForSilence = false
            }
        }
    }

    // MARK: - Helpers

    private func releaseLease() {
        ports.arbiter.release(activeLease)
        activeLease = nil
    }

    private func countWords(in segments: [TranscriptSegment]) -> Int {
        segments
            .map(\.text)
            .joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .count
    }

    private func isPaidCloudProvider(_ provider: AIProvider) -> Bool {
        switch provider {
        case .gemini, .claudeAPI, .openAI, .openAICompatible, .anthropicCompatible:
            return true
        case .onDevice, .openThai, .claudeCLI, .codexCLI, .agyCLI, .thClawsCLI:
            return false
        }
    }

    private func commitAndProcessMeeting(
        _ pending: PendingAccidentalMeetingStop,
        skipAutoSummarize: Bool = false,
        unattendedStopNote: String? = nil
    ) async {
        let fullText = pending.transcript.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
        let effectiveSummaryProvider = ai.effectiveProvider(settings: settingsStore.settings)
        let isHugePaidRecording = settingsStore.settings.skipAutoSummarizeOnUnattendedStop
            && isPaidCloudProvider(effectiveSummaryProvider)
            && (pending.durationSeconds >= 7200 || fullText.count >= 100_000)
        let shouldSkipAutoSummarize = skipAutoSummarize || isHugePaidRecording

        let meeting = MeetingRecording(
            title: pending.title,
            durationSeconds: pending.durationSeconds,
            audioFileName: pending.audioFileName,
            micAudioFileName: pending.micAudioFileName,
            systemAudioFileName: pending.systemAudioFileName,
            audioSource: pending.audioSource,
            highlightTimestamps: pending.highlightTimestamps,
            slides: pending.slides,
            slideTimeline: pending.slideTimeline,
            transcript: pending.transcript,
            fullTranscriptText: fullText,
            liveDigests: pending.liveDigests,
            isProcessing: !shouldSkipAutoSummarize
        )
        meetingHistory.upsert(meeting)
        WipaStore.shared.selectedMeetingID = meeting.id
        WipaLogger.shared.info("Meeting", "Committed meeting recording (source=\(pending.audioSource.rawValue), duration=\(String(format: "%.1f", pending.durationSeconds))s, slides=\(pending.slides.count), skipAutoSummarize=\(shouldSkipAutoSummarize))")

        if shouldSkipAutoSummarize {
            WipaStore.shared.lastStatusBanner = unattendedStopNote ?? L10n.t(
                "บันทึกยาวมาก (\(Int(pending.durationSeconds / 60)) นาที) — บันทึกไว้แล้วโดยยังไม่เรียก Paid AI อัตโนมัติ (ลบช่วงเงียบก่อนแล้วกด Summarize ได้เลย)",
                "Long recording (\(Int(pending.durationSeconds / 60)) min) — saved locally without auto-calling paid AI. Trim quiet sections first, then click Summarize."
            )
            return
        }

        await postProcessRunner.processMeeting(meetingID: meeting.id, template: pending.template, micOnlyURL: pending.micOnlyURL)
    }

    private func formattedDateNow() -> String {
        let df = DateFormatter()
        df.dateFormat = "dd/MM HH:mm"
        return df.string(from: Date())
    }
}
