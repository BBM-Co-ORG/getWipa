import Foundation
import Combine

/// Dedicated high-frequency observable store for Floating HUD state (`mode` and 30Hz `level`),
/// isolated from `WipaStore` so waveform updates never trigger redraws across main windows.
@MainActor
final class HUDStateStore: ObservableObject {
    static let shared = HUDStateStore()

    @Published var mode: HUDMode = .idle
    @Published var level: Float = 0.0

    private init() {}
}

/// Shared transient HUD controller decoupled from `WipaCoordinator` so independent
/// feature runners can report status without depending on each other.
@MainActor
final class HUDStatusController {
    static let shared = HUDStatusController()

    private var dismissTask: Task<Void, Never>?

    private init() {}

    func setHUD(_ mode: HUDMode) {
        dismissTask?.cancel()
        HUDStateStore.shared.mode = mode
    }

    func showTransient(_ mode: HUDMode, durationNanoseconds: UInt64 = 2_600_000_000) {
        dismissTask?.cancel()
        HUDStateStore.shared.mode = mode
        dismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: durationNanoseconds)
            if !Task.isCancelled {
                HUDStateStore.shared.mode = .idle
            }
        }
    }
}
