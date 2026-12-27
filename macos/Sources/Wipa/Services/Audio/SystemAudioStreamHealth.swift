import Foundation

struct SystemAudioStreamHealth: Equatable {
    static let stallThresholdSeconds: TimeInterval = 15.0
    static let maxStallRecoveryAttempts: Int = 2
    static let maxErrorRecoveryAttempts: Int = 5

    enum Action: Equatable {
        case none
        case recoverFromStall(attempt: Int)
    }

    var hasReceivedAnyBuffer: Bool = false
    var stallRecoveryAttempts: Int = 0
    var errorRecoveryAttempts: Int = 0
    var isRecovering: Bool = false
    var isWaitingForDisplayWake: Bool = false
    var hasPermanentStreamError: Bool = false

    /// True while system audio capture is actively reconnecting, waiting for a sleeping
    /// display to wake, or has failed permanently, so SilenceGuard does not misclassify
    /// a dropped capture stream as meeting silence.
    var shouldSuppressSilenceGuard: Bool {
        isRecovering || isWaitingForDisplayWake || hasPermanentStreamError
    }

    mutating func recordBufferReceived() {
        hasReceivedAnyBuffer = true
        stallRecoveryAttempts = 0
        errorRecoveryAttempts = 0
        isRecovering = false
        isWaitingForDisplayWake = false
        hasPermanentStreamError = false
    }

    mutating func evaluateStall(secondsSinceLastActivity: TimeInterval?, isPaused: Bool) -> Action {
        guard !isPaused, !isRecovering, !isWaitingForDisplayWake, !hasPermanentStreamError else { return .none }
        guard hasReceivedAnyBuffer, let elapsed = secondsSinceLastActivity else { return .none }
        guard elapsed >= Self.stallThresholdSeconds else { return .none }
        guard stallRecoveryAttempts < Self.maxStallRecoveryAttempts else { return .none }

        stallRecoveryAttempts += 1
        isRecovering = true
        return .recoverFromStall(attempt: stallRecoveryAttempts)
    }

    mutating func beginErrorRecovery() -> Int? {
        guard !hasPermanentStreamError else { return nil }
        guard errorRecoveryAttempts < Self.maxErrorRecoveryAttempts else {
            isRecovering = false
            hasPermanentStreamError = true
            return nil
        }
        isWaitingForDisplayWake = false
        errorRecoveryAttempts += 1
        isRecovering = true
        return errorRecoveryAttempts
    }

    mutating func finishRecoveryAttempt(succeeded: Bool, wasErrorRecovery: Bool) {
        isRecovering = false
        if !succeeded && wasErrorRecovery && errorRecoveryAttempts >= Self.maxErrorRecoveryAttempts {
            hasPermanentStreamError = true
        }
    }

    mutating func enterWaitingForDisplayWake() {
        isRecovering = false
        isWaitingForDisplayWake = true
        hasPermanentStreamError = false
    }

    mutating func resumeFromDisplayWake() -> Int {
        isWaitingForDisplayWake = false
        hasPermanentStreamError = false
        errorRecoveryAttempts = 1
        isRecovering = true
        return errorRecoveryAttempts
    }

    mutating func reset() {
        hasReceivedAnyBuffer = false
        stallRecoveryAttempts = 0
        errorRecoveryAttempts = 0
        isRecovering = false
        isWaitingForDisplayWake = false
        hasPermanentStreamError = false
    }
}
