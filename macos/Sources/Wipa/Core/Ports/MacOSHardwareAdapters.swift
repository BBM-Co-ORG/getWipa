import Foundation

/// macOS native service conformances for `HardwarePorts`.
/// Zero runtime behavior change — existing services remain the concrete macOS adapters.

extension AudioRecorderService: AudioCapturePort, AudioPlaybackPort {}
extension SystemMeetingCaptureService: SystemAudioCapturePort, SlideCapturePort {}
extension HotkeyAndPasteService: TextInjectionPort, HotkeyPort {}
extension AgentExecutorService: LocalActionPort {}

@MainActor
extension PlatformHardwarePorts {
    static var macOSDefault: PlatformHardwarePorts {
        PlatformHardwarePorts(
            audioCapture: AudioRecorderService.shared,
            audioPlayback: AudioRecorderService.shared,
            systemAudio: SystemMeetingCaptureService.shared,
            slideCapture: SystemMeetingCaptureService.shared,
            textInjection: HotkeyAndPasteService.shared,
            hotkeys: HotkeyAndPasteService.shared,
            localActions: AgentExecutorService.shared,
            arbiter: AudioSessionArbiter.shared
        )
    }
}
