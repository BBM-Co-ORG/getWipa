import Foundation
import AVFoundation

@MainActor
final class LiveMeetingTranscriptionService: ObservableObject {
    static let shared = LiveMeetingTranscriptionService()

    enum ChunkProfile {
        case meeting
        case liveSubtitle

        var minSpeechSeconds: Double {
            switch self {
            case .meeting: return 0.8
            case .liveSubtitle: return 0.55
            }
        }

        var minChunkSeconds: Double {
            switch self {
            case .meeting: return 2.5
            case .liveSubtitle: return 1.4
            }
        }

        var silenceSplitSeconds: Double {
            switch self {
            case .meeting: return 0.50
            case .liveSubtitle: return 0.36
            }
        }

        var maxChunkSeconds: Double {
            switch self {
            case .meeting: return 7.5
            case .liveSubtitle: return 4.2
            }
        }
    }

    enum Track: String {
        case mic = "mic"
        case system = "system"

        var defaultSpeakerLabel: String {
            switch self {
            case .mic: return L10n.t("ฉัน", "Me")
            case .system: return L10n.t("คู่สนทนา", "Participant")
            }
        }
    }

    private struct ChunkJob {
        let track: Track
        let samples: [Float]
        let startTime: TimeInterval
        let endTime: TimeInterval
        let capturedAt: Date
    }

    private struct TrackVADState {
        var buffer: [Float] = []
        var chunkStartTime: TimeInterval? = nil
        var speechSeconds: Double = 0
        var trailingSilenceSeconds: Double = 0
        var noiseFloorRMS: Float = 0.005
    }

    @Published var isActive: Bool = false
    @Published var isPaused: Bool = false
    @Published var isTranscribingChunk: Bool = false
    @Published var segments: [TranscriptSegment] = []
    @Published var latestCaption: String = ""
    @Published var statusNote: String = ""

    var onSegmentSettled: ((TranscriptSegment) -> Void)?
    var onSegmentSettledWithTiming: ((TranscriptSegment, LiveSegmentTiming) -> Void)?
    var onSegmentSettledWithAudio: ((TranscriptSegment, LiveSegmentTiming, [Float]) -> Void)?

    private let sampleRate: Double = 16_000.0
    private let speechRMSThreshold: Float = 0.005
    private var chunkProfile: ChunkProfile = .meeting
    private var minSpeechSeconds: Double { chunkProfile.minSpeechSeconds }
    private var minChunkSeconds: Double { chunkProfile.minChunkSeconds }
    private var silenceSplitSeconds: Double {
        if chunkProfile == .liveSubtitle {
            // Scale Whisper VAD pause threshold with user's Pause setting (clamped 0.30s..1.80s)
            return max(0.30, min(1.80, SettingsStore.shared.settings.liveSubtitlePauseSeconds * 0.45))
        }
        return chunkProfile.silenceSplitSeconds
    }
    private var maxChunkSeconds: Double { chunkProfile.maxChunkSeconds }
    private let overlapSeconds: Double = 0.25
    private var sourceLanguageOverride: LiveSubtitleSourceLanguage? = nil

    private var micEngine: AVAudioEngine?
    private var micVAD = TrackVADState()
    private var systemVAD = TrackVADState()
    private var elapsedProvider: (() -> TimeInterval)?
    private var pendingChunks: [ChunkJob] = []
    private var workerTask: Task<Void, Never>?
    private var settingsSnapshot: AppSettings = AppSettings()

    private init() {}

    // MARK: - Lifecycle

    func start(
        source: MeetingAudioSource,
        settings: AppSettings,
        profile: ChunkProfile = .meeting,
        sourceLanguageOverride: LiveSubtitleSourceLanguage? = nil,
        elapsedProvider: @escaping () -> TimeInterval
    ) {
        cancel()
        self.chunkProfile = profile
        self.sourceLanguageOverride = sourceLanguageOverride
        self.settingsSnapshot = settings
        self.elapsedProvider = elapsedProvider
        self.isActive = true
        self.isPaused = false
        self.segments = []
        self.latestCaption = ""
        self.statusNote = profile == .liveSubtitle
            ? L10n.t("กำลังฟังเสียงวิดีโอ (~1.5–4 วิ/ช่วง)...", "Listening to video audio (~1.5–4s chunks)...")
            : L10n.t("กำลังฟังและถอดเสียงสด (~3–6 วิ/ช่วง)...", "Listening for live VAD transcription (~3–6s chunks)...")

        if source == .micOnly || source == .micAndSystem {
            startMicTap()
        }
        if source == .systemOnly || source == .micAndSystem {
            SystemMeetingCaptureService.shared.onSystemAudioPCM16k = { [weak self] samples in
                self?.ingestSamples(samples, track: .system)
            }
        }
        WipaLogger.shared.info("LiveMeetingASR", "Started live VAD transcription (source=\(source.rawValue), mode=\(settings.meetingLiveMode.rawValue))")
    }

    func updateSourceLanguageOverride(_ override: LiveSubtitleSourceLanguage?) {
        self.sourceLanguageOverride = override
    }

    func updateSegmentTranslation(id: UUID, translatedText: String) {
        guard let idx = segments.firstIndex(where: { $0.id == id }) else { return }
        segments[idx].translatedText = translatedText
    }

    /// Appends a settled segment produced by `LiveStreamingSpeechService` (e.g. remote system audio
    /// in ~1s Apple Streaming mode during a live meeting) so it is preserved in the saved meeting transcript.
    func appendExternalSegment(_ segment: TranscriptSegment) {
        segments.append(segment)
        segments.sort { ($0.startTime ?? 0) < ($1.startTime ?? 0) }
        latestCaption = "\(segment.speaker): \(segment.text)"
        statusNote = L10n.t("ถอดสดแล้ว \(segments.count) ท่อน", "\(segments.count) live turns transcribed")
    }

    func ingestExternalSystemSamples(_ samples: [Float]) {
        ingestSamples(samples, track: .system)
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if paused {
            flushVADIfNeeded(track: .mic, force: true)
            flushVADIfNeeded(track: .system, force: true)
        }
    }

    func flushAndStop() async -> [TranscriptSegment] {
        guard isActive else { return segments }
        isActive = false
        stopMicTap()
        SystemMeetingCaptureService.shared.onSystemAudioPCM16k = nil

        flushVADIfNeeded(track: .mic, force: true)
        flushVADIfNeeded(track: .system, force: true)

        // Wait for any in-flight tail chunk to finish cleanly (cap at 20s so stop never hangs)
        let deadline = Date().addingTimeInterval(20.0)
        while (workerTask != nil || !pendingChunks.isEmpty) && Date() < deadline {
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        workerTask?.cancel()
        workerTask = nil
        pendingChunks.removeAll()
        isTranscribingChunk = false

        let sorted = segments.sorted { ($0.startTime ?? 0) < ($1.startTime ?? 0) }
        WipaLogger.shared.info("LiveMeetingASR", "Stopped live transcription with \(sorted.count) settled segments")
        return sorted
    }

    func cancel() {
        isActive = false
        isPaused = false
        stopMicTap()
        SystemMeetingCaptureService.shared.onSystemAudioPCM16k = nil
        workerTask?.cancel()
        workerTask = nil
        pendingChunks.removeAll()
        micVAD = TrackVADState()
        systemVAD = TrackVADState()
        isTranscribingChunk = false
        segments = []
        latestCaption = ""
        statusNote = ""
    }

    // MARK: - Mic Tap (16kHz Mono)

    private func startMicTap() {
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { return }

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let mono = Self.extractMono16k(from: buffer) else { return }
            Task { @MainActor in
                self?.ingestSamples(mono, track: .mic)
            }
        }

        do {
            engine.prepare()
            try engine.start()
            self.micEngine = engine
        } catch {
            WipaLogger.shared.warning("LiveMeetingASR", "Mic tap start failed (recording unaffected): \(error.localizedDescription)")
            inputNode.removeTap(onBus: 0)
        }
    }

    private func stopMicTap() {
        if let engine = micEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            micEngine = nil
        }
    }

    private static func extractMono16k(from buffer: AVAudioPCMBuffer) -> [Float]? {
        guard let channelData = buffer.floatChannelData else { return nil }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return nil }
        let channels = max(1, Int(buffer.format.channelCount))
        let srcRate = max(8000.0, buffer.format.sampleRate)
        let step = max(1.0, srcRate / 16000.0)
        let outCount = max(1, Int(Double(frameCount) / step))
        var mono = [Float]()
        mono.reserveCapacity(outCount)

        for outIdx in 0..<outCount {
            let srcFrame = min(frameCount - 1, Int(Double(outIdx) * step))
            var sum: Float = 0
            for ch in 0..<channels {
                let v = channelData[ch][srcFrame]
                if v.isFinite { sum += v }
            }
            mono.append(sum / Float(channels))
        }
        return mono
    }

    // MARK: - Energy VAD Chunker

    private func ingestSamples(_ samples: [Float], track: Track) {
        guard isActive, !isPaused, !samples.isEmpty else { return }

        let duration = Double(samples.count) / sampleRate
        let rms = computeRMS(samples)
        let nowElapsed = elapsedProvider?() ?? 0

        var state = (track == .mic) ? micVAD : systemVAD

        // Adaptive noise floor (capped at 0.018 so speech never raises the threshold above quiet voices)
        if rms < state.noiseFloorRMS {
            state.noiseFloorRMS = state.noiseFloorRMS * 0.7 + rms * 0.3
        } else if state.buffer.isEmpty || rms < 0.025 {
            state.noiseFloorRMS = min(0.018, state.noiseFloorRMS * 0.995 + rms * 0.005)
        }
        let adaptiveThreshold = min(0.024, max(speechRMSThreshold, state.noiseFloorRMS * 1.35))
        let isSpeech = rms >= adaptiveThreshold

        if state.buffer.isEmpty {
            if !isSpeech {
                // Don't start buffering leading silence
                if track == .mic { micVAD = state } else { systemVAD = state }
                return
            }
            state.chunkStartTime = max(0, nowElapsed - duration)
            state.speechSeconds = 0
            state.trailingSilenceSeconds = 0
        }

        state.buffer.append(contentsOf: samples)
        if isSpeech {
            state.speechSeconds += duration
            state.trailingSilenceSeconds = 0
        } else {
            state.trailingSilenceSeconds += duration
        }

        let bufferedSeconds = Double(state.buffer.count) / sampleRate
        let shouldSplitOnSilence = state.trailingSilenceSeconds >= silenceSplitSeconds
            && bufferedSeconds >= minChunkSeconds
            && state.speechSeconds >= minSpeechSeconds
        let shouldForceSplit = bufferedSeconds >= maxChunkSeconds

        if shouldSplitOnSilence || shouldForceSplit {
            let startT = state.chunkStartTime ?? max(0, nowElapsed - bufferedSeconds)
            let endT = max(startT + 0.2, nowElapsed)
            let hadEnoughSpeech = state.speechSeconds >= minSpeechSeconds
            let preservedNoiseFloor = state.noiseFloorRMS

            var chunkSamples = state.buffer
            var chunkEndT = endT

            if shouldForceSplit && hadEnoughSpeech {
                // Find the quietest energy dip in the last 1.0s so forced splits land between words/clauses
                // instead of chopping syllables in half during fast speech with BGM.
                let splitIdx = Self.findQuietestSplitIndex(
                    in: state.buffer,
                    sampleRate: sampleRate,
                    searchTailSeconds: 1.0,
                    minPrefixSeconds: minChunkSeconds
                )
                chunkSamples = Array(state.buffer.prefix(splitIdx))
                let remainder = Array(state.buffer.dropFirst(splitIdx))
                let chunkDur = Double(chunkSamples.count) / sampleRate
                chunkEndT = startT + chunkDur

                let overlapCount = min(chunkSamples.count, Int(0.20 * sampleRate))
                let overlapPrefix = Array(chunkSamples.suffix(overlapCount))
                state = TrackVADState(noiseFloorRMS: preservedNoiseFloor)
                state.buffer = overlapPrefix + remainder
                state.chunkStartTime = max(0, chunkEndT - Double(overlapCount) / sampleRate)
                state.speechSeconds = Double(remainder.count) / sampleRate
                state.trailingSilenceSeconds = 0
            } else {
                state = TrackVADState(noiseFloorRMS: preservedNoiseFloor)
            }

            if track == .mic { micVAD = state } else { systemVAD = state }

            if hadEnoughSpeech && !chunkSamples.isEmpty {
                enqueueChunk(ChunkJob(track: track, samples: chunkSamples, startTime: startT, endTime: chunkEndT, capturedAt: Date()))
            }
        } else {
            if track == .mic { micVAD = state } else { systemVAD = state }
        }
    }

    private func flushVADIfNeeded(track: Track, force: Bool) {
        let state = (track == .mic) ? micVAD : systemVAD
        let bufferedSeconds = Double(state.buffer.count) / sampleRate
        guard force, bufferedSeconds >= 0.8, state.speechSeconds >= 0.5 else {
            if force {
                if track == .mic { micVAD = TrackVADState() } else { systemVAD = TrackVADState() }
            }
            return
        }
        let nowElapsed = elapsedProvider?() ?? 0
        let startT = state.chunkStartTime ?? max(0, nowElapsed - bufferedSeconds)
        let endT = max(startT + 0.2, nowElapsed)
        let samples = state.buffer
        if track == .mic { micVAD = TrackVADState() } else { systemVAD = TrackVADState() }
        enqueueChunk(ChunkJob(track: track, samples: samples, startTime: startT, endTime: endT, capturedAt: Date()))
    }

    private func enqueueChunk(_ job: ChunkJob) {
        // In live video subtitle mode, never let a stale backlog pile up behind slow ASR/model reloads:
        // drop older unstarted chunks and keep only the newest chunk.
        if chunkProfile == .liveSubtitle && !pendingChunks.isEmpty {
            pendingChunks.removeAll(keepingCapacity: true)
        }
        pendingChunks.append(job)
        if workerTask == nil {
            workerTask = Task(priority: .utility) { [weak self] in
                await self?.drainChunkQueue()
            }
        }
    }

    private func drainChunkQueue() async {
        defer {
            isTranscribingChunk = false
            workerTask = nil
        }
        while !Task.isCancelled, !pendingChunks.isEmpty {
            let job = pendingChunks.removeFirst()
            isTranscribingChunk = true
            statusNote = L10n.t("กำลังถอดช่วง \(Self.formatTimestamp(job.startTime))...", "Transcribing \(Self.formatTimestamp(job.startTime))...")

            guard let wavURL = Self.writeTempWAV16kMono(samples: job.samples) else { continue }
            defer { try? FileManager.default.removeItem(at: wavURL) }

            do {
                let recentTrackTexts = segments
                    .filter { $0.sourceTrack == job.track.rawValue }
                    .suffix(4)
                    .map(\.text)
                let rawText = try await transcribeLiveChunkLocalFirst(
                    wavURL: wavURL,
                    settings: settingsSnapshot,
                    recentTrackTexts: recentTrackTexts
                )
                if Task.isCancelled { break }
                let rawCleaned = WipaStore.shared.applyDictionary(to: rawText)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let previousSameTrack = segments.last(where: {
                    $0.sourceTrack == job.track.rawValue
                        && abs(($0.endTime ?? -999) - job.startTime) <= 1.5
                })
                let cleaned: String
                if let prevText = previousSameTrack?.text {
                    cleaned = Self.deduplicateOverlapPrefix(previousText: prevText, newText: rawCleaned)
                } else {
                    cleaned = rawCleaned
                }
                guard !cleaned.isEmpty else { continue }

                let segment = TranscriptSegment(
                    speaker: job.track.defaultSpeakerLabel,
                    timestamp: Self.formatTimestamp(job.startTime),
                    text: cleaned,
                    isHighlighted: false,
                    startTime: job.startTime,
                    endTime: job.endTime,
                    sourceTrack: job.track.rawValue,
                    refinementState: .settled
                )
                let asrFinishedAt = Date()
                let audioDurMs = Int((Double(job.samples.count) / sampleRate * 1000.0).rounded())
                let timing = LiveSegmentTiming(
                    audioCapturedAt: job.capturedAt,
                    asrCompletedAt: asrFinishedAt,
                    audioDurationMs: audioDurMs
                )
                segments.append(segment)
                segments.sort { ($0.startTime ?? 0) < ($1.startTime ?? 0) }
                latestCaption = "\(segment.speaker): \(cleaned)"
                statusNote = L10n.t("ถอดสดแล้ว \(segments.count) ท่อน", "\(segments.count) live turns transcribed")
                onSegmentSettled?(segment)
                onSegmentSettledWithTiming?(segment, timing)
                onSegmentSettledWithAudio?(segment, timing, job.samples)
            } catch {
                statusNote = L10n.t("ถอดช่วง \(Self.formatTimestamp(job.startTime)) ไม่สำเร็จ", "Chunk failed at \(Self.formatTimestamp(job.startTime))")
                WipaLogger.shared.warning("LiveMeetingASR", "Chunk transcription failed at \(Self.formatTimestamp(job.startTime)): \(error.localizedDescription)")
            }
        }
    }

    /// Prefers free local ASR (Local Whisper Multilingual for bilingual/English when installed,
    /// OpenThai 2.0 for Thai-only, -> Apple Speech On-Device) so live transcription never unexpectedly
    /// burns Cloud API quota and handles mixed Thai-English accurately.
    private func transcribeLiveChunkLocalFirst(
        wavURL: URL,
        settings: AppSettings,
        recentTrackTexts: [String] = []
    ) async throws -> String {
        let openThai = OpenThaiStreamingService.shared
        if !openThai.serverReachable && !openThai.whisperReady {
            _ = await openThai.pingASRServer(baseURL: settings.openThaiASRBaseURL)
        }

        let hasExplicitForeignSource = sourceLanguageOverride != nil && sourceLanguageOverride != .auto && sourceLanguageOverride != .thai
        let preferWhisper = (settings.asrEngine == .localWhisper && openThai.whisperReady)
            || (hasExplicitForeignSource && openThai.whisperReady)
            || (sourceLanguageOverride == .auto && openThai.whisperReady)
            || (settings.asrEngine == .auto && settings.language != .thai && openThai.whisperReady)

        if preferWhisper {
            let whisperLang: String
            if let override = sourceLanguageOverride {
                whisperLang = override.whisperLanguageCode
            } else {
                whisperLang = Self.preferredWhisperLanguage(
                    configured: settings.language,
                    recentTrackTexts: recentTrackTexts
                )
            }
            do {
                let text = try await openThai.transcribeFile(
                    audioURL: wavURL,
                    baseURL: settings.openThaiASRBaseURL,
                    engine: "whisper",
                    language: whisperLang
                )
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return text
                }
            } catch {
                WipaLogger.shared.warning("LiveMeetingASR", "Local Whisper chunk failed, falling back: \(error.localizedDescription)")
            }
        }

        if settings.asrEngine == .appleSpeech || settings.language == .english || hasExplicitForeignSource {
            do {
                return try await SpeechService.shared.transcribeAudioFile(
                    url: wavURL,
                    language: settings.language,
                    localeIdentifierOverride: sourceLanguageOverride?.appleLocaleIdentifier,
                    treatNoSpeechAsEmpty: true
                )
            } catch {
                // Only fall back to Cloud API if Apple Speech is unavailable/unauthorized, not for empty/silent chunks
                WipaLogger.shared.warning("LiveMeetingASR", "Apple Speech live chunk failed, falling back to configured ASR: \(error.localizedDescription)")
                return try await AIService.shared.transcribeAudioOnly(audioURL: wavURL, settings: settings)
            }
        }

        if openThai.serverReachable {
            do {
                let text = try await openThai.transcribeFile(audioURL: wavURL, baseURL: settings.openThaiASRBaseURL)
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return text
                }
            } catch {
                WipaLogger.shared.warning("LiveMeetingASR", "Local OpenThai chunk failed, falling back to Apple Speech: \(error.localizedDescription)")
            }
        }
        do {
            return try await SpeechService.shared.transcribeAudioFile(
                url: wavURL,
                language: settings.language,
                treatNoSpeechAsEmpty: true
            )
        } catch {
            return try await AIService.shared.transcribeAudioOnly(audioURL: wavURL, settings: settings)
        }
    }

    // MARK: - Helpers

    private func computeRMS(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for s in samples {
            sum += s * s
        }
        return sqrt(sum / Float(samples.count))
    }

    /// Scans the tail of a buffer in 50ms windows and returns the sample index of the lowest-energy dip
    /// so forced splits occur between words/clauses instead of mid-syllable.
    nonisolated static func findQuietestSplitIndex(
        in samples: [Float],
        sampleRate: Double,
        searchTailSeconds: Double,
        minPrefixSeconds: Double
    ) -> Int {
        let total = samples.count
        let minStart = min(total, max(0, Int(minPrefixSeconds * sampleRate)))
        let searchStart = max(minStart, total - Int(searchTailSeconds * sampleRate))
        let windowSize = max(160, Int(0.05 * sampleRate)) // 50ms
        let stepSize = max(80, windowSize / 2)
        guard searchStart + windowSize < total else { return total }

        var bestIndex = total
        var bestEnergy: Float = .greatestFiniteMagnitude
        var idx = searchStart
        while idx + windowSize <= total {
            var sum: Float = 0
            for i in idx..<(idx + windowSize) {
                let v = samples[i]
                sum += v * v
            }
            if sum < bestEnergy {
                bestEnergy = sum
                bestIndex = idx + (windowSize / 2)
            }
            idx += stepSize
        }
        return bestIndex
    }

    private static func formatTimestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    private static func writeTempWAV16kMono(samples: [Float]) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wipa-live-chunk-\(UUID().uuidString).wav")
        var data = Data()
        let numSamples = samples.count
        let dataSize = UInt32(numSamples * 2)
        let chunkSize = UInt32(36) + dataSize
        let sampleRateU32: UInt32 = 16000
        let byteRate: UInt32 = 16000 * 2
        let blockAlign: UInt16 = 2
        let bitsPerSample: UInt16 = 16
        let channels: UInt16 = 1
        let audioFormat: UInt16 = 1
        let subchunk1Size: UInt32 = 16

        data.append("RIFF".data(using: .ascii)!)
        withUnsafeBytes(of: chunkSize.littleEndian) { data.append(contentsOf: $0) }
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        withUnsafeBytes(of: subchunk1Size.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: audioFormat.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: channels.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: sampleRateU32.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: byteRate.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: blockAlign.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: bitsPerSample.littleEndian) { data.append(contentsOf: $0) }
        data.append("data".data(using: .ascii)!)
        withUnsafeBytes(of: dataSize.littleEndian) { data.append(contentsOf: $0) }

        var pcm16 = [Int16]()
        pcm16.reserveCapacity(numSamples)
        for s in samples {
            let clamped = max(-1.0, min(1.0, s))
            pcm16.append(Int16(clamped * 32767.0))
        }
        pcm16.withUnsafeBytes { data.append(contentsOf: $0) }

        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// Strips short repeated word overlap at forced chunk boundaries (e.g. "closer you can get to" / "can get to the edit").
    nonisolated static func deduplicateOverlapPrefix(previousText: String, newText: String) -> String {
        let prevWords = previousText.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let newWords = newText.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard prevWords.count >= 2, newWords.count >= 2 else { return newText }

        func normalize(_ word: String) -> String {
            word.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        }

        let maxK = min(6, prevWords.count, newWords.count)
        for k in stride(from: maxK, through: 2, by: -1) {
            let prevTail = prevWords.suffix(k).map(normalize)
            let newHead = newWords.prefix(k).map(normalize)
            if prevTail.allSatisfy({ !$0.isEmpty }) && prevTail == newHead {
                let remaining = newWords.dropFirst(k)
                return remaining.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return newText
    }

    /// Locks Whisper to "th" when a bilingual/auto session is predominantly Thai so short chunks
    /// don't randomly misdetect as English and hallucinate translations, while preserving English tech terms.
    nonisolated static func preferredWhisperLanguage(
        configured: SpeechLanguage,
        recentTrackTexts: [String]
    ) -> String {
        switch configured {
        case .thai:
            return "th"
        case .english:
            return "en"
        case .auto:
            var thaiDominantSegments = 0
            for text in recentTrackTexts.suffix(4) {
                var thaiCount = 0
                var latinCount = 0
                for scalar in text.unicodeScalars {
                    if (0x0E00...0x0E7F).contains(scalar.value) {
                        thaiCount += 1
                    } else if (0x0041...0x005A).contains(scalar.value) || (0x0061...0x007A).contains(scalar.value) {
                        latinCount += 1
                    }
                }
                if thaiCount >= 4 && thaiCount >= latinCount {
                    thaiDominantSegments += 1
                }
            }
            return thaiDominantSegments >= 2 ? "th" : "auto"
        }
    }
}
