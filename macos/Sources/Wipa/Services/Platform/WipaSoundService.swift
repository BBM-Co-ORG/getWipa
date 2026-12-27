import Foundation
import AppKit

@MainActor
final class WipaSoundService {
    static let shared = WipaSoundService()

    private init() {}

    func playStart() {
        play(named: "Tink", fallback: "Pop", volume: 0.26)
    }

    func playSuccess() {
        play(named: "Glass", fallback: "Pop", volume: 0.20)
    }

    func playCancel() {
        play(named: "Morse", fallback: "Bottle", volume: 0.18)
    }

    private func play(named primary: String, fallback: String, volume: Float) {
        guard WipaStore.shared.settings.enableSoundFeedback else { return }
        // Never leak earcons while a meeting recording is active
        guard !WipaCoordinator.shared.isMeetingRecordingActive else { return }

        guard let base = NSSound(named: NSSound.Name(primary)) ?? NSSound(named: NSSound.Name(fallback)),
              let sound = base.copy() as? NSSound else {
            return
        }
        sound.volume = volume
        sound.play()
    }
}
