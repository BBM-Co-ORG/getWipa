import Foundation
import AVFoundation
import Combine

@MainActor
final class AudioRecorderService: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    static let shared = AudioRecorderService()

    @Published var isRecording: Bool = false
    @Published var isPaused: Bool = false
    @Published var elapsedTime: TimeInterval = 0
    @Published var audioLevel: Float = 0
    /// Unclamped 0...1 audio energy level for accurate silence detection (0.0 in true silence).
    private(set) var rawAudioLevel: Float = 0
    @Published var waveformSamples: [Float] = Array(repeating: 0.08, count: 36)
    @Published var highlightTimestamps: [TimeInterval] = []
    @Published var activeMode: RecordingPurpose?

    @Published var isPlaying: Bool = false
    @Published var isPlaybackPaused: Bool = false
    @Published var playingURL: URL?
    @Published var playbackProgress: Double = 0
    @Published var playbackCurrentTime: TimeInterval = 0
    @Published var playbackDuration: TimeInterval = 0
    @Published var microphoneAuthorized: Bool = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized

    enum RecordingPurpose: Equatable {
        case dictation
        case meeting
        case agentCommand
    }

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var meterTimer: Timer?
    private var playbackTimer: Timer?
    private var currentFileURL: URL?

    private override init() {
        super.init()
    }

    // MARK: - Permissions

    func refreshMicrophoneStatus() {
        microphoneAuthorized = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    func requestMicrophonePermission() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            microphoneAuthorized = true
            return true
        case .notDetermined:
            let granted = await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
            microphoneAuthorized = granted
            return granted
        default:
            microphoneAuthorized = false
            return false
        }
    }

    // MARK: - Recording

    func startRecording(to url: URL, purpose: RecordingPurpose) async throws {
        let granted = await requestMicrophonePermission()
        guard granted else {
            throw NSError(
                domain: "Wipa.Audio",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "ไม่ได้รับสิทธิ์ไมโครโฟน กรุณาเปิดสิทธิ์ใน System Settings > Privacy & Security > Microphone"]
            )
        }

        if isRecording {
            _ = stopRecording()
        }
        stopPlayback()

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        let newRecorder = try AVAudioRecorder(url: url, settings: settings)
        newRecorder.delegate = self
        newRecorder.isMeteringEnabled = true
        guard newRecorder.prepareToRecord(), newRecorder.record() else {
            throw NSError(
                domain: "Wipa.Audio",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถเริ่มบันทึกเสียงจากไมโครโฟนได้"]
            )
        }

        self.recorder = newRecorder
        self.currentFileURL = url
        self.activeMode = purpose
        self.isRecording = true
        self.isPaused = false
        self.elapsedTime = 0
        self.highlightTimestamps = []
        self.waveformSamples = Array(repeating: 0.08, count: 36)

        startMetering()
    }

    func pauseRecording() {
        guard isRecording, !isPaused else { return }
        recorder?.pause()
        isPaused = true
        audioLevel = 0
    }

    func resumeRecording() {
        guard isRecording, isPaused else { return }
        recorder?.record()
        isPaused = false
    }

    func addHighlight() {
        guard isRecording else { return }
        highlightTimestamps.append(elapsedTime)
    }

    func stopRecording() -> (url: URL, duration: TimeInterval, highlights: [TimeInterval])? {
        guard let recorder, let url = currentFileURL else {
            resetRecordingState()
            return nil
        }

        let duration = max(recorder.currentTime, elapsedTime)
        let highlights = highlightTimestamps
        recorder.stop()
        resetRecordingState()
        return (url, duration, highlights)
    }

    func cancelRecording() {
        if let url = currentFileURL {
            recorder?.stop()
            try? FileManager.default.removeItem(at: url)
        }
        resetRecordingState()
    }

    private func resetRecordingState() {
        meterTimer?.invalidate()
        meterTimer = nil
        recorder = nil
        currentFileURL = nil
        activeMode = nil
        isRecording = false
        isPaused = false
        audioLevel = 0
        rawAudioLevel = 0
        HUDStateStore.shared.level = 0
    }

    private func startMetering() {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollMeter()
            }
        }
    }

    private func pollMeter() {
        guard let recorder, isRecording, !isPaused else { return }
        recorder.updateMeters()
        elapsedTime = recorder.currentTime
        let power = recorder.averagePower(forChannel: 0) // -160...0 dB
        rawAudioLevel = max(0.0, min(1.0, (power + 50.0) / 50.0))
        let normalized = max(0.05, min(1.0, (power + 55.0) / 50.0))
        audioLevel = normalized
        HUDStateStore.shared.level = normalized

        var updated = waveformSamples
        if updated.count >= 36 {
            updated.removeFirst()
        }
        updated.append(normalized)
        waveformSamples = updated
    }

    // MARK: - Playback & Click-to-Seek

    func togglePlayback(url: URL) {
        if playingURL == url, player != nil {
            if isPlaying {
                pausePlayback()
            } else if isPlaybackPaused {
                resumePlayback()
            } else {
                playAndSeek(url: url, to: 0)
            }
            return
        }
        playAndSeek(url: url, to: 0)
    }

    func pausePlayback() {
        guard let player, isPlaying else { return }
        player.pause()
        playbackTimer?.invalidate()
        playbackTimer = nil
        isPlaying = false
        isPlaybackPaused = true
        playbackCurrentTime = player.currentTime
        playbackDuration = player.duration
        playbackProgress = player.duration > 0 ? player.currentTime / player.duration : 0
    }

    func resumePlayback() {
        guard let player, isPlaybackPaused else { return }
        player.play()
        isPlaying = true
        isPlaybackPaused = false
        startPlaybackTimer()
    }

    func skipPlayback(by deltaSeconds: TimeInterval, url: URL? = nil) {
        if let existing = player, existing.duration > 0 {
            let target = max(0, min(existing.currentTime + deltaSeconds, max(existing.duration - 0.1, 0)))
            existing.currentTime = target
            playbackCurrentTime = target
            playbackDuration = existing.duration
            playbackProgress = target / existing.duration
            return
        }
        if let url, deltaSeconds > 0 {
            playAndSeek(url: url, to: deltaSeconds)
        }
    }

    func playAndSeek(url: URL, to seconds: TimeInterval) {
        if (isPlaying || isPlaybackPaused), playingURL == url, let existing = player {
            let clamped = max(0, min(seconds, max(existing.duration - 0.1, 0)))
            existing.currentTime = clamped
            playbackCurrentTime = clamped
            playbackDuration = existing.duration
            playbackProgress = existing.duration > 0 ? clamped / existing.duration : 0
            if !existing.isPlaying {
                existing.play()
            }
            isPlaying = true
            isPlaybackPaused = false
            startPlaybackTimer()
            return
        }

        stopPlayback()
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: url)
            newPlayer.delegate = self
            newPlayer.prepareToPlay()
            let clamped = max(0, min(seconds, max(newPlayer.duration - 0.1, 0)))
            newPlayer.currentTime = clamped
            newPlayer.play()

            self.player = newPlayer
            self.playingURL = url
            self.isPlaying = true
            self.isPlaybackPaused = false
            self.playbackDuration = newPlayer.duration
            self.playbackCurrentTime = clamped
            self.playbackProgress = newPlayer.duration > 0 ? clamped / newPlayer.duration : 0

            startPlaybackTimer()
        } catch {
            isPlaying = false
            isPlaybackPaused = false
            playingURL = nil
        }
    }

    private func startPlaybackTimer() {
        playbackTimer?.invalidate()
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let player = self.player, player.duration > 0 else { return }
                self.playbackCurrentTime = player.currentTime
                self.playbackDuration = player.duration
                self.playbackProgress = player.currentTime / player.duration
            }
        }
    }

    func seekPlayback(toFraction fraction: Double) {
        guard let player, player.duration > 0 else { return }
        let clampedFraction = max(0, min(1, fraction))
        let target = clampedFraction * player.duration
        player.currentTime = target
        playbackCurrentTime = target
        playbackProgress = clampedFraction
    }

    func stopPlayback() {
        playbackTimer?.invalidate()
        playbackTimer = nil
        player?.stop()
        player = nil
        isPlaying = false
        isPlaybackPaused = false
        playingURL = nil
        playbackProgress = 0
        playbackCurrentTime = 0
        playbackDuration = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.stopPlayback()
        }
    }
}
