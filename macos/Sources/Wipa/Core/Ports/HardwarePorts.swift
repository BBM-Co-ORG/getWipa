import Foundation

/// Platform-agnostic hardware & OS service contracts ("Ports").
///
/// Feature runners depend on these protocols rather than concrete macOS frameworks
/// (`AVAudioEngine`, `ScreenCaptureKit`, `Carbon`, `AppleScript`), keeping orchestration
/// portable to future Windows (WinUI/WASAPI) and Web (WebAudio/getDisplayMedia) targets.
/// See `docs/MODULAR_REDESIGN.md` §6.

@MainActor
protocol AudioCapturePort: AnyObject {
    var isRecording: Bool { get }
    var isPaused: Bool { get }
    var elapsedTime: TimeInterval { get }
    var audioLevel: Float { get }
    var rawAudioLevel: Float { get }
    var waveformSamples: [Float] { get }
    var highlightTimestamps: [TimeInterval] { get }
    var activeMode: AudioRecorderService.RecordingPurpose? { get }
    var microphoneAuthorized: Bool { get }

    func refreshMicrophoneStatus()
    func requestMicrophonePermission() async -> Bool
    func startRecording(to url: URL, purpose: AudioRecorderService.RecordingPurpose) async throws
    func pauseRecording()
    func resumeRecording()
    func addHighlight()
    func stopRecording() -> (url: URL, duration: TimeInterval, highlights: [TimeInterval])?
    func cancelRecording()
}

/// Intentionally separated from `AudioCapturePort` so History playback never couples to
/// microphone capture or `AudioSessionArbiter` capture leases.
@MainActor
protocol AudioPlaybackPort: AnyObject {
    var isPlaying: Bool { get }
    var isPlaybackPaused: Bool { get }
    var playingURL: URL? { get }
    var playbackProgress: Double { get }
    var playbackCurrentTime: TimeInterval { get }
    var playbackDuration: TimeInterval { get }

    func togglePlayback(url: URL)
    func pausePlayback()
    func resumePlayback()
    func skipPlayback(by deltaSeconds: TimeInterval, url: URL?)
    func playAndSeek(url: URL, to seconds: TimeInterval)
    func seekPlayback(toFraction fraction: Double)
    func stopPlayback()
}

@MainActor
protocol SystemAudioCapturePort: AnyObject {
    var isCapturingSystemAudio: Bool { get }
    var isScreenCaptureAuthorized: Bool { get }

    func refreshPermissionStatus()
    func startSystemAudioCapture(to outputURL: URL) async throws
    func setPaused(_ paused: Bool)
    func addHighlight()
    func stopSystemAudioCapture() async -> (url: URL, duration: TimeInterval, highlights: [TimeInterval])?
    func stopSystemAudioCaptureAndDiscard() async
}

@MainActor
protocol SlideCapturePort: AnyObject {
    func clearCapturedSlides()
    func cancelLiveOCRQueue()
    func registerSlideRevisit(slideID: UUID, timestamp: TimeInterval)
}

@MainActor
protocol TextInjectionPort: AnyObject {
    var isAccessibilityTrusted: Bool { get }

    @discardableResult
    func copyAndAutoPaste(
        text: String,
        autoPaste: Bool,
        preserveClipboard: Bool,
        pressEnterAfterPaste: Bool
    ) -> Bool
}

@MainActor
protocol HotkeyPort: AnyObject {
    var isHotkeyRegistered: Bool { get }

    func registerHotkeys(
        dictationPreset: DictationHotkeyPreset?,
        agentPreset: AgentHotkeyPreset?,
        slidePreset: SlideHotkeyPreset?
    )
    func unregisterHotkeys()
    func configureHoldToTalkMonitor(preset: HoldToTalkKeyPreset?, doubleTapEnabled: Bool?)
    func stopHoldToTalkMonitor()
}

@MainActor
protocol LocalActionPort: AnyObject {
    func execute(action: AgentActionPlan, store: WipaStore) async -> String
}

@MainActor
protocol SoundFeedbackPort: AnyObject {
    func playStart()
    func playSuccess()
    func playCancel()
}

@MainActor
protocol FloatingBarPresentationPort: AnyObject {
    func show(minimizeMainWindow: Bool)
    func hide(restoreMainWindow: Bool)
    func setTemporarilyHidden(_ hidden: Bool)
}

/// Dependency bundle of platform hardware ports injected into feature runners.
@MainActor
struct PlatformHardwarePorts {
    let audioCapture: any AudioCapturePort
    let audioPlayback: any AudioPlaybackPort
    let systemAudio: any SystemAudioCapturePort
    let slideCapture: any SlideCapturePort
    let textInjection: any TextInjectionPort
    let hotkeys: any HotkeyPort
    let localActions: any LocalActionPort
    let soundFeedback: any SoundFeedbackPort
    let floatingBar: any FloatingBarPresentationPort
    let arbiter: AudioSessionArbiter
}
