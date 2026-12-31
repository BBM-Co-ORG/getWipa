import Foundation
import Combine

/// Hardware or exclusive local-runtime resources that cannot be freely shared
/// across concurrent feature sessions without explicit arbitration.
enum HardwareResource: String, CaseIterable, Hashable, Sendable {
    case microphone
    case systemAudio
    case screenCapture
    case localASRStream
}

/// Identifies which feature owns a hardware resource lease.
enum FeatureOwner: String, CaseIterable, Hashable, Sendable {
    case dictation
    case meetingCapture
    case assistantVoice
    case liveSubtitle

    var displayName: String {
        switch self {
        case .dictation:
            return L10n.t("พิมพ์เสียงทันที", "Quick Dictate")
        case .meetingCapture:
            return L10n.t("บันทึกการประชุม", "Meeting Recording")
        case .assistantVoice:
            return L10n.t("สั่งงานผู้ช่วยด้วยเสียง", "Assistant Voice")
        case .liveSubtitle:
            return L10n.t("ซับแปลวิดีโอสด", "Live Video Subtitles")
        }
    }

    /// Priority rank used for deterministic preemption policies.
    /// Long-running meeting capture is protected against short-lived voice tools.
    var priority: Int {
        switch self {
        case .meetingCapture:
            return 100
        case .liveSubtitle:
            return 70
        case .assistantVoice:
            return 50
        case .dictation:
            return 50
        }
    }
}

/// Represents an active exclusive lease over one or more hardware resources.
struct ResourceLease: Identifiable, Equatable, Sendable {
    let id: UUID
    let resources: Set<HardwareResource>
    let owner: FeatureOwner
    let acquiredAt: Date

    init(
        id: UUID = UUID(),
        resources: Set<HardwareResource>,
        owner: FeatureOwner,
        acquiredAt: Date = Date()
    ) {
        self.id = id
        self.resources = resources
        self.owner = owner
        self.acquiredAt = acquiredAt
    }
}

/// Result of requesting exclusive hardware resources from `AudioSessionArbiter`.
enum ResourceAcquireResult: Equatable {
    case acquired(ResourceLease)
    case preemptedAndAcquired(lease: ResourceLease, preemptedLeases: [ResourceLease])
    case rejected(conflictOwners: [FeatureOwner], conflictingResources: Set<HardwareResource>, reason: String)

    var lease: ResourceLease? {
        switch self {
        case .acquired(let lease), .preemptedAndAcquired(let lease, _):
            return lease
        case .rejected:
            return nil
        }
    }

    var isGranted: Bool {
        lease != nil
    }
}

/// Governs non-shareable hardware resources (microphone, system audio, screen capture,
/// and exclusive local ASR streams) using deterministic lease & conflict policies.
///
/// Note: History audio playback is intentionally outside this arbiter so users can
/// listen to past recordings without colliding with capture leases.
@MainActor
final class AudioSessionArbiter: ObservableObject {
    static let shared = AudioSessionArbiter()

    @Published private(set) var activeLeases: [ResourceLease] = []

    private var preemptionHandlers: [UUID: () -> Void] = [:]

    init() {}

    /// Attempts to acquire exclusive ownership over `resources` for `owner`.
    ///
    /// Conflict Policy (per `docs/MODULAR_REDESIGN.md` §5.3):
    /// - Idle resources → granted immediately.
    /// - Active `meetingCapture` vs incoming `dictation`/`assistantVoice` → rejected safely
    ///   with a bilingual notice so long-running meeting capture is never disrupted.
    /// - Active `dictation`/`assistantVoice` vs incoming `meetingCapture` → preempted cleanly
    ///   and transferred to `meetingCapture`.
    /// - Active `dictation` vs `assistantVoice` (equal short-lived priority) → existing lease
    ///   is preempted cleanly and transferred to the newest request.
    /// - Same owner re-acquiring overlapping resources → replaces its previous overlapping lease.
    @discardableResult
    func acquire(
        _ resources: Set<HardwareResource>,
        owner: FeatureOwner,
        onPreempt: (() -> Void)? = nil
    ) -> ResourceAcquireResult {
        guard !resources.isEmpty else {
            let emptyLease = ResourceLease(resources: [], owner: owner)
            return .acquired(emptyLease)
        }

        let conflictingLeases = activeLeases.filter { !$0.resources.isDisjoint(with: resources) }

        if conflictingLeases.isEmpty {
            let lease = ResourceLease(resources: resources, owner: owner)
            activeLeases.append(lease)
            if let onPreempt {
                preemptionHandlers[lease.id] = onPreempt
            }
            return .acquired(lease)
        }

        // Check whether any conflicting lease has strictly higher priority (e.g., meetingCapture).
        let blockingLeases = conflictingLeases.filter { $0.owner != owner && $0.owner.priority > owner.priority }
        if !blockingLeases.isEmpty {
            let blockingOwners = Array(Set(blockingLeases.map(\.owner))).sorted { $0.rawValue < $1.rawValue }
            let conflictingSet = blockingLeases.reduce(into: Set<HardwareResource>()) { acc, lease in
                acc.formUnion(lease.resources.intersection(resources))
            }
            let ownerNames = blockingOwners.map(\.displayName).joined(separator: ", ")
            let reason = L10n.t(
                "ไม่สามารถเริ่ม\(owner.displayName)ได้ เพราะ\(ownerNames)กำลังใช้งานไมโครโฟน/ระบบเสียงอยู่ (สามารถพิมพ์คำสั่งหรือพักการอัดประชุมก่อนได้)",
                "Cannot start \(owner.displayName) while \(ownerNames) is using the microphone/audio device. Type a command or pause the recording first."
            )
            return .rejected(
                conflictOwners: blockingOwners,
                conflictingResources: conflictingSet,
                reason: reason
            )
        }

        // All conflicting leases are either same-owner or preemptable (equal/lower priority).
        var preempted: [ResourceLease] = []
        let conflictIDs = Set(conflictingLeases.map(\.id))
        activeLeases.removeAll { conflictIDs.contains($0.id) }

        for lease in conflictingLeases {
            let handler = preemptionHandlers.removeValue(forKey: lease.id)
            if lease.owner != owner {
                preempted.append(lease)
                handler?()
            }
        }

        let newLease = ResourceLease(resources: resources, owner: owner)
        activeLeases.append(newLease)
        if let onPreempt {
            preemptionHandlers[newLease.id] = onPreempt
        }

        if preempted.isEmpty {
            return .acquired(newLease)
        }
        return .preemptedAndAcquired(lease: newLease, preemptedLeases: preempted)
    }

    /// Releases a specific lease by ID.
    func release(_ leaseID: UUID) {
        activeLeases.removeAll { $0.id == leaseID }
        preemptionHandlers.removeValue(forKey: leaseID)
    }

    /// Releases a specific lease handle.
    func release(_ lease: ResourceLease?) {
        guard let lease else { return }
        release(lease.id)
    }

    /// Releases all leases currently held by `owner`.
    func releaseAll(for owner: FeatureOwner) {
        let removedIDs = activeLeases.filter { $0.owner == owner }.map(\.id)
        activeLeases.removeAll { $0.owner == owner }
        for id in removedIDs {
            preemptionHandlers.removeValue(forKey: id)
        }
    }

    /// Returns whether `resource` is currently leased by any feature.
    func isResourceInUse(_ resource: HardwareResource) -> Bool {
        activeLeases.contains { $0.resources.contains(resource) }
    }

    /// Returns the current owner of `resource`, if any.
    func activeOwner(for resource: HardwareResource) -> FeatureOwner? {
        activeLeases.first { $0.resources.contains(resource) }?.owner
    }

    /// Returns all active leases owned by `owner`.
    func leases(for owner: FeatureOwner) -> [ResourceLease] {
        activeLeases.filter { $0.owner == owner }
    }
}
