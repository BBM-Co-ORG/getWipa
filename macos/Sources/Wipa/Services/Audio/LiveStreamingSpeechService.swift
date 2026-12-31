import Foundation
import AVFoundation
import Speech

/// True real-time (~0.3-0.5s) streaming speech-to-text for Live Video Subtitles
/// powered by Apple's `SFSpeechAudioBufferRecognitionRequest` (on-device Neural Engine when supported).
///
/// Feeds 16kHz mono Float32 system audio buffers directly into `SFSpeechRecognizer` without waiting
/// for multi-second WAV chunks, supports instant language switching (EN/TH/JA/KO/ZH/etc.),
/// and automatically rotates before Apple's ~60s streaming task limit.
@MainActor
final class LiveStreamingSpeechService: ObservableObject {
    static let shared = LiveStreamingSpeechService()

    @Published private(set) var isActive: Bool = false
    @Published private(set) var isPaused: Bool = false
    @Published private(set) var isOnDevice: Bool = false
    @Published private(set) var statusNote: String = ""

    /// Fires on every live partial word/phrase update (~200-400ms after audio arrives).
    var onPartialUpdate: ((_ text: String, _ audioCapturedAt: Date, _ asrAt: Date) -> Void)?

    /// Fires when a clause settles (punctuation, short pause, max length, or session rotation).
    var onClauseSettled: ((TranscriptSegment, LiveSegmentTiming) -> Void)?

    private let pcmFormat = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private var recognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var activeLocaleID: String = "en-US"
    private var elapsedProvider: (() -> TimeInterval)?

    private var taskStartedAt: Date = Date()
    private var lastAudioFrameAt: Date = Date()
    private var clauseStartedAt: Date? = nil
    private var committedPrefix: String = ""
    private var currentLiveTail: String = ""
    private var settleTimerTask: Task<Void, Never>?
    private var rotationTimerTask: Task<Void, Never>?
    private var taskGeneration: UInt64 = 0

    private init() {}

    // MARK: - Lifecycle

    func start(
        sourceLanguage: LiveSubtitleSourceLanguage,
        elapsedProvider: @escaping () -> TimeInterval
    ) async -> Bool {
        stop()

        let authorized = await SpeechService.shared.requestPermission()
        guard authorized else {
            statusNote = L10n.t(
                "ไม่ได้รับสิทธิ์ Apple Speech Recognition — สลับไปใช้ Local Whisper แทน",
                "Apple Speech permission denied — falling back to Local Whisper"
            )
            return false
        }

        let localeID = sourceLanguage.appleLocaleIdentifier ?? "en-US"
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: localeID)), rec.isAvailable else {
            statusNote = L10n.t(
                "Apple Speech ยังไม่พร้อมสำหรับ \(sourceLanguage.shortCode) — ใช้ Local Whisper แทน",
                "Apple Speech unavailable for \(sourceLanguage.shortCode) — falling back to Local Whisper"
            )
            return false
        }

        self.activeLocaleID = localeID
        self.elapsedProvider = elapsedProvider
        self.isActive = true
        self.isPaused = false
        self.isOnDevice = rec.supportsOnDeviceRecognition
        self.statusNote = rec.supportsOnDeviceRecognition
            ? L10n.t("สตรีมสดบนเครื่อง (\(sourceLanguage.shortCode))", "On-Device Stream (\(sourceLanguage.shortCode))")
            : L10n.t("สตรีมสด (\(sourceLanguage.shortCode))", "Live Stream (\(sourceLanguage.shortCode))")

        startRecognitionSession(localeID: localeID)

        SystemMeetingCaptureService.shared.onSystemAudioPCM16k = { [weak self] samples in
            self?.appendSystemAudio(samples)
        }
        WipaLogger.shared.info("LiveStreamASR", "Started Apple Speech streaming (locale=\(localeID), onDevice=\(rec.supportsOnDeviceRecognition))")
        return true
    }

    func switchLanguage(_ sourceLanguage: LiveSubtitleSourceLanguage) -> Bool {
        guard isActive else { return false }
        let localeID = sourceLanguage.appleLocaleIdentifier ?? "en-US"
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: localeID)), rec.isAvailable else {
            return false
        }
        flushCurrentTailAsSettled()
        activeLocaleID = localeID
        isOnDevice = rec.supportsOnDeviceRecognition
        statusNote = rec.supportsOnDeviceRecognition
            ? L10n.t("สตรีมสดบนเครื่อง (\(sourceLanguage.shortCode))", "On-Device Stream (\(sourceLanguage.shortCode))")
            : L10n.t("สตรีมสด (\(sourceLanguage.shortCode))", "Live Stream (\(sourceLanguage.shortCode))")
        startRecognitionSession(localeID: localeID)
        WipaLogger.shared.info("LiveStreamASR", "Switched Apple Speech streaming locale -> \(localeID) instantly")
        return true
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if paused {
            flushCurrentTailAsSettled()
            tearDownCurrentTask()
        } else if isActive {
            startRecognitionSession(localeID: activeLocaleID)
        }
    }

    func stop() {
        isActive = false
        isPaused = false
        settleTimerTask?.cancel()
        settleTimerTask = nil
        rotationTimerTask?.cancel()
        rotationTimerTask = nil
        SystemMeetingCaptureService.shared.onSystemAudioPCM16k = nil
        tearDownCurrentTask()
        committedPrefix = ""
        currentLiveTail = ""
        clauseStartedAt = nil
        statusNote = ""
    }

    // MARK: - Audio Buffer Ingestion

    private func appendSystemAudio(_ samples: [Float]) {
        guard isActive, !isPaused, !samples.isEmpty else { return }
        guard let request = recognitionRequest else { return }

        // Only update lastAudioFrameAt when actual audio energy is present
        var sumSq: Float = 0
        for s in samples { sumSq += s * s }
        let rms = sqrt(sumSq / Float(samples.count))
        if rms >= 0.004 {
            lastAudioFrameAt = Date()
            if clauseStartedAt == nil {
                clauseStartedAt = lastAudioFrameAt
            }
        }

        let frameCount = AVAudioFrameCount(samples.count)
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: frameCount) else { return }
        pcmBuffer.frameLength = frameCount
        if let channelData = pcmBuffer.floatChannelData {
            samples.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                channelData[0].update(from: base, count: samples.count)
            }
        }
        request.append(pcmBuffer)
    }

    // MARK: - Recognition Session & Rolling Rotation

    private func startRecognitionSession(localeID: String) {
        tearDownCurrentTask()
        committedPrefix = ""
        currentLiveTail = ""
        clauseStartedAt = nil
        taskStartedAt = Date()
        taskGeneration &+= 1
        let gen = taskGeneration

        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: localeID)), rec.isAvailable else {
            return
        }
        self.recognizer = rec

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if rec.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        self.recognitionRequest = request

        self.recognitionTask = rec.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.isActive, !self.isPaused, self.taskGeneration == gen else { return }

                if let result {
                    self.handleRecognitionResult(result)
                }

                if let error {
                    // Rotate cleanly on transient end-of-stream / timeout errors
                    let nsErr = error as NSError
                    let isExpectedCancel = (nsErr.code == 216 || nsErr.code == 1110) // cancelled or no speech
                    if !isExpectedCancel {
                        WipaLogger.shared.warning("LiveStreamASR", "Streaming task ended (\(nsErr.code)): \(error.localizedDescription)")
                    }
                    if self.isActive && !self.isPaused && self.taskGeneration == gen {
                        self.flushCurrentTailAsSettled()
                        self.startRecognitionSession(localeID: self.activeLocaleID)
                    }
                } else if result?.isFinal == true {
                    if self.isActive && !self.isPaused && self.taskGeneration == gen {
                        self.flushCurrentTailAsSettled()
                        self.startRecognitionSession(localeID: self.activeLocaleID)
                    }
                }
            }
        }

        // Proactively rotate at 50s before Apple's ~60s streaming session cap
        rotationTimerTask?.cancel()
        rotationTimerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isActive, !self.isPaused, self.taskGeneration == gen else { return }
                self.flushCurrentTailAsSettled()
                self.startRecognitionSession(localeID: self.activeLocaleID)
            }
        }
    }

    private func tearDownCurrentTask() {
        settleTimerTask?.cancel()
        settleTimerTask = nil
        rotationTimerTask?.cancel()
        rotationTimerTask = nil
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
    }

    // MARK: - Partial Tail Extraction & Clause Settling

    private func handleRecognitionResult(_ result: SFSpeechRecognitionResult) {
        let fullText = result.bestTranscription.formattedString
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fullText.isEmpty else { return }

        let tail = extractUncommittedTail(from: fullText)
        guard !tail.isEmpty else { return }

        let now = Date()
        currentLiveTail = tail
        let capturedAt = min(lastAudioFrameAt, now)
        onPartialUpdate?(tail, capturedAt, now)

        // Check if we should settle a completed sentence/clause right now
        if shouldSettleImmediately(tail: tail) || result.isFinal {
            commitTail(tail, fullText: fullText, asrCompletedAt: now)
            return
        }

        // Otherwise schedule a short pause-settle timer (0.9s without new words -> commit to history)
        settleTimerTask?.cancel()
        settleTimerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isActive, !self.isPaused else { return }
                guard !self.currentLiveTail.isEmpty else { return }
                self.commitTail(self.currentLiveTail, fullText: fullText, asrCompletedAt: Date())
            }
        }
    }

    private func extractUncommittedTail(from fullText: String) -> String {
        guard !committedPrefix.isEmpty else { return fullText }
        if fullText.hasPrefix(committedPrefix) {
            return String(fullText.dropFirst(committedPrefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Apple Speech occasionally revises punctuation/casing in the committed prefix;
        // anchor by character count bounded to fullText length.
        let count = committedPrefix.count
        if fullText.count > count {
            let idx = fullText.index(fullText.startIndex, offsetBy: count)
            return String(fullText[idx...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    private func shouldSettleImmediately(tail: String) -> Bool {
        if tail.count >= 120 { return true }
        guard tail.count >= 18 else { return false }
        if let last = tail.last, ".?!。？！".contains(last) {
            return true
        }
        return false
    }

    private func commitTail(_ tail: String, fullText: String, asrCompletedAt: Date) {
        settleTimerTask?.cancel()
        settleTimerTask = nil

        let cleaned = WipaStore.shared.applyDictionary(to: tail)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        committedPrefix = fullText
        currentLiveTail = ""

        guard !cleaned.isEmpty else {
            clauseStartedAt = nil
            return
        }

        let elapsed = elapsedProvider?() ?? 0
        let capturedAt = min(lastAudioFrameAt, asrCompletedAt)
        let clauseDurMs: Int = {
            if let start = clauseStartedAt {
                return max(200, Int((capturedAt.timeIntervalSince(start) * 1000.0).rounded()))
            }
            return 800
        }()
        clauseStartedAt = nil

        let segment = TranscriptSegment(
            speaker: L10n.t("วิดีโอ", "Video"),
            timestamp: Self.formatTimestamp(elapsed),
            text: cleaned,
            isHighlighted: false,
            startTime: max(0, elapsed - Double(clauseDurMs) / 1000.0),
            endTime: elapsed,
            sourceTrack: "system",
            refinementState: .settled
        )
        let timing = LiveSegmentTiming(
            audioCapturedAt: capturedAt,
            asrCompletedAt: asrCompletedAt,
            audioDurationMs: clauseDurMs
        )
        onClauseSettled?(segment, timing)
    }

    private func flushCurrentTailAsSettled() {
        guard !currentLiveTail.isEmpty else { return }
        let combined = committedPrefix.isEmpty ? currentLiveTail : "\(committedPrefix) \(currentLiveTail)"
        commitTail(currentLiveTail, fullText: combined, asrCompletedAt: Date())
    }

    private static func formatTimestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
