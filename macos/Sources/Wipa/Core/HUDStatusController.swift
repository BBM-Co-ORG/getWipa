import Foundation

/// Shared transient HUD controller decoupled from `WipaCoordinator` so independent
/// feature runners can report status without depending on each other.
@MainActor
final class HUDStatusController {
    static let shared = HUDStatusController()

    private var dismissTask: Task<Void, Never>?

    private init() {}

    func setHUD(_ mode: HUDMode) {
        dismissTask?.cancel()
        WipaStore.shared.hudMode = mode
    }

    func showTransient(_ mode: HUDMode, durationNanoseconds: UInt64 = 2_600_000_000) {
        dismissTask?.cancel()
        WipaStore.shared.hudMode = mode
        dismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: durationNanoseconds)
            if !Task.isCancelled {
                WipaStore.shared.hudMode = .idle
            }
        }
    }
}
