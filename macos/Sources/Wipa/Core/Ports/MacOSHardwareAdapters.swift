import Foundation
import AppKit

/// macOS native service conformances for `HardwarePorts` and AppKit presentation hooks.
/// Zero runtime behavior change — existing services remain the concrete macOS adapters.

extension AudioRecorderService: AudioCapturePort, AudioPlaybackPort {}
extension SystemMeetingCaptureService: SystemAudioCapturePort, SlideCapturePort {}
extension HotkeyAndPasteService: TextInjectionPort, HotkeyPort {}
extension AgentExecutorService: LocalActionPort {}
extension WipaSoundService: SoundFeedbackPort {}
extension FloatingMeetingBarController: FloatingBarPresentationPort {}

@MainActor
extension SettingsStore {
    func applyAppearance() {
        switch settings.appearance {
        case .system:
            NSApp?.appearance = nil
        case .light:
            NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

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
            soundFeedback: WipaSoundService.shared,
            floatingBar: FloatingMeetingBarController.shared,
            arbiter: AudioSessionArbiter.shared
        )
    }
}
