import Foundation
import AppKit
import AVFoundation
import ScreenCaptureKit
import CoreMedia
import CoreGraphics


@MainActor
final class SystemMeetingCaptureService: ObservableObject {
    static let shared = SystemMeetingCaptureService()

    @Published var isScreenCaptureAuthorized: Bool = CGPreflightScreenCaptureAccess()
    @Published var isCapturingSystemAudio: Bool = false
    @Published var isPaused: Bool = false
    @Published var elapsedTime: TimeInterval = 0
    @Published var audioLevel: Float = 0.08
    /// Unclamped 0...1 system audio level for accurate silence detection (decays to 0.0 when silent or idle).
    private(set) var rawAudioLevel: Float = 0.0
    @Published var waveformSamples: [Float] = Array(repeating: 0.08, count: 36)
    @Published var highlightTimestamps: [TimeInterval] = []
    @Published var capturedSlides: [MeetingSlideSnapshot] = []
    @Published var slideTimeline: [SlideTimelineEvent] = []
    @Published var availableWindows: [CapturableWindowOption] = []
    @Published var availableDisplays: [CapturableDisplayOption] = []
    @Published var selectedDisplayID: UInt32? = nil
    @Published var selectedWindowID: UInt32? = nil
    @Published var selectedWindowLabel: String = ""
    @Published var slideWindowFraming: SlideWindowFraming = .fullWindow
    @Published var lockedCropRect: NormalizedCropRect? = nil
    var selectedWindowAppName: String = ""
    var selectedWindowBundleID: String = ""
    var selectedWindowTitle: String = ""
    @Published var latestSlidePreview: MeetingSlideSnapshot? = nil
    @Published var isCapturingSlide: Bool = false
    @Published var liveOCRPendingSlideIDs: Set<UUID> = []
    @Published var liveOCRActiveSlideID: UUID? = nil
    @Published var lastCaptureError: String?
    @Published var needsScreenCapturePermissionRecovery: Bool = false
    @Published private(set) var isRecoveringSystemAudio: Bool = false

    var onSystemAudioPCM16k: (([Float]) -> Void)?
    var onSystemAudioStreamInterrupted: ((String) -> Void)?

    /// True while system audio capture is reconnecting or has permanently failed,
    /// preventing SilenceGuard from misinterpreting a dropped stream as meeting silence.
    var shouldSuppressSilenceGuard: Bool {
        streamHealth.shouldSuppressSilenceGuard
    }

    private var stream: SCStream?
    private var outputHandler: SystemAudioWriterOutput?
    private var currentSystemAudioURL: URL?
    private var meterTimer: Timer?
    private var captureStartedAt: Date?
    private var accumulatedElapsed: TimeInterval = 0
    private var activityToken: NSObjectProtocol?
    var slidePreviewDismissTask: Task<Void, Never>?
    var liveOCRQueue: [UUID] = []
    var liveOCRTask: Task<Void, Never>?
    private var latestLevel: Float = 0.08
    private var latestRawLevel: Float = 0.0
    private var lastAudioBufferAt: Date? = nil
    private var lastRecoveryCompletedAt: Date? = nil
    private var streamHealth = SystemAudioStreamHealth()
    private var streamRecoveryTask: Task<Void, Never>?
    private var workspaceWakeObservers: [NSObjectProtocol] = []
    private var defaultCenterWakeObservers: [NSObjectProtocol] = []
    private var distributedWakeObservers: [NSObjectProtocol] = []
    private let audioQueue = DispatchQueue(label: "com.wipa.system-audio", qos: .userInitiated)

    private init() {}

    // MARK: - Permissions

    func refreshPermissionStatus() {
        isScreenCaptureAuthorized = CGPreflightScreenCaptureAccess()
    }

    func requestScreenCapturePermission() {
        _ = CGRequestScreenCaptureAccess()
        refreshPermissionStatus()
    }

    func openScreenCaptureSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - System Audio Capture (Bot-Free via ScreenCaptureKit)

    func startSystemAudioCapture(to outputURL: URL) async throws {
        try await startSystemAudioCaptureInternal(to: outputURL)
    }

    /// Starts ScreenCaptureKit system audio streaming without writing an `.m4a` file to disk
    /// (used by standalone Live Video Subtitles so long movies use 0 MB disk and never hit Disk Full).
    func startSystemAudioStreamOnly() async throws {
        try await startSystemAudioCaptureInternal(to: nil)
    }

    private func startSystemAudioCaptureInternal(to outputURL: URL?) async throws {
        refreshPermissionStatus()
        guard isScreenCaptureAuthorized else {
            needsScreenCapturePermissionRecovery = true
            requestScreenCapturePermission()
            throw NSError(
                domain: "Wipa.ScreenCapture",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t(
                    "ยังไม่ได้เปิดสิทธิ์ Screen & System Audio Recording กรุณาอนุญาตให้ Wipa ใน System Settings > Privacy & Security > Screen & System Audio Recording แล้วเปิดแอปใหม่",
                    "Screen & System Audio Recording permission is not granted. Enable Wipa in System Settings > Privacy & Security > Screen & System Audio Recording, then reopen Wipa."
                )]
            )
        }

        await stopSystemAudioCaptureAndDiscard()

        let writer = try SystemAudioWriterOutput(outputURL: outputURL)
        writer.onAudioLevel = { [weak self] level in
            Task { @MainActor in
                guard let self else { return }
                let wasRecovering = self.streamHealth.isRecovering || self.streamHealth.stallRecoveryAttempts > 0 || self.streamHealth.errorRecoveryAttempts > 0
                self.latestRawLevel = level
                self.latestLevel = max(0.06, level)
                self.lastAudioBufferAt = Date()
                self.streamHealth.recordBufferReceived()
                self.isRecoveringSystemAudio = false
                if wasRecovering {
                    WipaLogger.shared.info("SystemAudio", "Audio buffers resumed after SCStream recovery")
                }
            }
        }
        writer.onPCMMono16k = { [weak self] samples in
            Task { @MainActor in
                self?.onSystemAudioPCM16k?(samples)
            }
        }
        writer.onStreamStoppedWithError = { [weak self] failedStream, error in
            Task { @MainActor in
                self?.handleStreamStoppedWithError(failedStream, error: error)
            }
        }
        writer.onWriterError = { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                let detail = error.localizedDescription
                WipaLogger.shared.error("SystemAudio", "AVAssetWriter failed while recording system audio: \(detail)")
                self.lastCaptureError = detail
                let banner = Self.writerFailureBanner(for: error)
                self.onSystemAudioStreamInterrupted?(banner)
            }
        }

        let scStream = try await createAndStartSCStream(using: writer)
        self.needsScreenCapturePermissionRecovery = false

        self.stream = scStream
        self.outputHandler = writer
        self.currentSystemAudioURL = outputURL
        self.isCapturingSystemAudio = true
        self.isPaused = false
        self.accumulatedElapsed = 0
        self.captureStartedAt = Date()
        self.elapsedTime = 0
        self.audioLevel = 0.08
        self.rawAudioLevel = 0.0
        self.latestLevel = 0.08
        self.latestRawLevel = 0.0
        self.lastAudioBufferAt = nil
        self.lastRecoveryCompletedAt = nil
        self.streamHealth.reset()
        self.isRecoveringSystemAudio = false
        self.waveformSamples = Array(repeating: 0.08, count: 36)
        self.highlightTimestamps = []
        self.capturedSlides = []
        self.slideTimeline = []
        self.lastCaptureError = nil
        self.activityToken = ProcessInfo.processInfo.beginActivity(
            options: [
                .userInitiated,
                .idleSystemSleepDisabled,
                .idleDisplaySleepDisabled,
                .suddenTerminationDisabled,
                .automaticTerminationDisabled
            ],
            reason: "Wipa live meeting system audio and slide capture"
        )

        installDisplayWakeObservers()
        startMeterTimer()
    }

    nonisolated static func isDisplayUnavailableError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == "Wipa.ScreenCapture" && nsError.code == 2 {
            return true
        }
        if nsError.domain == SCStreamErrorDomain {
            if nsError.code == SCStreamError.noCaptureSource.rawValue {
                return true
            }
            if #available(macOS 15.0, *), nsError.code == SCStreamError.systemStoppedStream.rawValue {
                return true
            }
        }
        let lower = error.localizedDescription.lowercased()
        return lower.contains("find any displays")
            || lower.contains("no primary display")
            || lower.contains("no display")
    }

    nonisolated static func isScreenCaptureUserDeclinedError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == SCStreamErrorDomain && nsError.code == SCStreamError.userDeclined.rawValue {
            return true
        }
        return nsError.code == -3801
    }

    nonisolated static func isDiskFullError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == AVFoundationErrorDomain && nsError.code == AVError.Code.diskFull.rawValue {
            return true
        }
        if nsError.code == -11807 || nsError.code == Int(ENOSPC) {
            return true
        }
        let desc = nsError.localizedDescription.lowercased()
        return desc.contains("disk full") || desc.contains("no space left")
    }

    nonisolated static func writerFailureBanner(for error: Error) -> String {
        if isDiskFullError(error) {
            return L10n.t(
                "พื้นที่ดิสก์เหลือน้อยจน macOS หยุดเขียนไฟล์เสียงระบบกลางทาง (Disk Full) — ระบบยังเก็บสไลด์และคำถอดเสียงสดต่อให้ และจะพยายามเก็บไฟล์เสียงช่วงก่อนหน้าไว้ให้ตอนกดหยุด",
                "macOS stopped writing system audio due to low disk space (Disk Full) — slides and live transcript are still being captured, and Wipa will preserve any previously flushed audio when you stop."
            )
        }
        let detail = error.localizedDescription
        return L10n.t(
            "เกิดข้อผิดพลาดระหว่างเขียนไฟล์เสียงระบบ (\(detail)) — สไลด์และคำถอดเสียงสดยังทำงานต่อได้",
            "System audio writer encountered an error (\(detail)) — slides and live transcript will still be preserved."
        )
    }

    nonisolated static func screenCaptureDeclinedMessage() -> String {
        L10n.t(
            "macOS ปฏิเสธสิทธิ์ Screen & System Audio Recording (-3801) — มักเกิดจากสิทธิ์ค้างหลังอัปเดต/rebuild แอป กรุณาเปิด System Settings > Privacy & Security > Screen & System Audio Recording ลบ Wipa ออก (-) แล้วเพิ่มใหม่ จากนั้นปิด-เปิด Wipa ใหม่อีกครั้ง",
            "macOS declined Screen & System Audio Recording permission (-3801) — this often happens when permissions become stale after rebuilding or updating the app. Open System Settings > Privacy & Security > Screen & System Audio Recording, remove Wipa (-), re-add it, and reopen Wipa."
        )
    }

    private func createAndStartSCStream(using writer: SystemAudioWriterOutput) async throws -> SCStream {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else {
                throw NSError(domain: "Wipa.ScreenCapture", code: 2, userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่พบหน้าจอหลักสำหรับดักเสียงระบบ", "No primary display found for system audio capture.")])
            }

            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48000
            config.channelCount = 2
            // Minimal video footprint since we only need the system audio stream here
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            config.showsCursor = false

            let scStream = SCStream(filter: filter, configuration: config, delegate: writer)
            try scStream.addStreamOutput(writer, type: .audio, sampleHandlerQueue: audioQueue)
            try await scStream.startCapture()
            return scStream
        } catch {
            if Self.isScreenCaptureUserDeclinedError(error) {
                isScreenCaptureAuthorized = false
                needsScreenCapturePermissionRecovery = true
                let msg = Self.screenCaptureDeclinedMessage()
                lastCaptureError = msg
                WipaLogger.shared.error("SystemAudio", "ScreenCaptureKit rejected permission (-3801): \(error.localizedDescription)")
                throw NSError(domain: "Wipa.ScreenCapture", code: -3801, userInfo: [NSLocalizedDescriptionKey: msg])
            }
            throw error
        }
    }

    private func handleStreamStoppedWithError(_ failedStream: SCStream, error: Error) {
        guard isCapturingSystemAudio, stream === failedStream else { return }
        WipaLogger.shared.warning("SystemAudio", "SCStream stopped unexpectedly: \(error.localizedDescription)")
        if Self.isScreenCaptureUserDeclinedError(error) {
            isScreenCaptureAuthorized = false
            needsScreenCapturePermissionRecovery = true
            isRecoveringSystemAudio = false
            let msg = Self.screenCaptureDeclinedMessage()
            lastCaptureError = msg
            onSystemAudioStreamInterrupted?(msg)
            return
        }
        guard let attempt = streamHealth.beginErrorRecovery() else {
            if Self.isDisplayUnavailableError(error) {
                streamHealth.enterWaitingForDisplayWake()
                isRecoveringSystemAudio = true
                WipaLogger.shared.warning(
                    "SystemAudio",
                    "Display unavailable (screen asleep/locked) — pausing SCStream recovery until display wakes"
                )
            } else {
                isRecoveringSystemAudio = false
                reportPermanentStreamFailure(error: error)
            }
            return
        }
        isRecoveringSystemAudio = true
        scheduleStreamRecovery(reason: "stream-error: \(error.localizedDescription)", attempt: attempt, wasErrorRecovery: true)
    }

    private func scheduleStreamRecovery(reason: String, attempt: Int, wasErrorRecovery: Bool) {
        streamRecoveryTask?.cancel()
        streamRecoveryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let backoffSeconds: Double = wasErrorRecovery ? min(8.0, pow(2.0, Double(max(0, attempt - 1)))) : 0.5
            WipaLogger.shared.warning(
                "SystemAudio",
                "Attempting SCStream recovery (reason=\(reason), attempt=\(attempt), backoff=\(String(format: "%.1f", backoffSeconds))s)"
            )
            try? await Task.sleep(nanoseconds: UInt64(backoffSeconds * 1_000_000_000))
            guard !Task.isCancelled, self.isCapturingSystemAudio, let writer = self.outputHandler else { return }

            if let oldStream = self.stream {
                self.stream = nil
                try? await oldStream.stopCapture()
            }
            guard !Task.isCancelled, self.isCapturingSystemAudio else { return }

            do {
                let newStream = try await self.createAndStartSCStream(using: writer)
                guard !Task.isCancelled, self.isCapturingSystemAudio else {
                    try? await newStream.stopCapture()
                    return
                }
                self.stream = newStream
                self.lastRecoveryCompletedAt = Date()
                self.streamHealth.finishRecoveryAttempt(succeeded: true, wasErrorRecovery: wasErrorRecovery)
                self.isRecoveringSystemAudio = self.streamHealth.isRecovering
                WipaLogger.shared.info("SystemAudio", "SCStream restarted successfully (attempt=\(attempt))")
            } catch {
                guard !Task.isCancelled, self.isCapturingSystemAudio else { return }
                WipaLogger.shared.warning("SystemAudio", "SCStream recovery attempt \(attempt) failed: \(error.localizedDescription)")
                self.lastRecoveryCompletedAt = Date()
                self.streamHealth.finishRecoveryAttempt(succeeded: false, wasErrorRecovery: wasErrorRecovery)
                self.isRecoveringSystemAudio = self.streamHealth.isRecovering
                if wasErrorRecovery {
                    if let nextAttempt = self.streamHealth.beginErrorRecovery() {
                        self.isRecoveringSystemAudio = true
                        self.scheduleStreamRecovery(reason: "retry-after-error", attempt: nextAttempt, wasErrorRecovery: true)
                    } else if Self.isDisplayUnavailableError(error) {
                        self.streamHealth.enterWaitingForDisplayWake()
                        self.isRecoveringSystemAudio = true
                        WipaLogger.shared.warning(
                            "SystemAudio",
                            "Display unavailable (screen asleep/locked) — pausing SCStream recovery until display wakes"
                        )
                    } else {
                        self.reportPermanentStreamFailure(error: error)
                    }
                }
            }
        }
    }

    private func installDisplayWakeObservers() {
        removeDisplayWakeObservers()

        let wsCenter = NSWorkspace.shared.notificationCenter
        let wsNames: [NSNotification.Name] = [
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]
        workspaceWakeObservers = wsNames.map { name in
            wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.handleDisplayWakeNotification(source: name.rawValue)
                }
            }
        }

        let screenParamObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleDisplayWakeNotification(source: NSApplication.didChangeScreenParametersNotification.rawValue)
            }
        }
        defaultCenterWakeObservers = [screenParamObserver]

        let unlockObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleDisplayWakeNotification(source: "com.apple.screenIsUnlocked")
            }
        }
        distributedWakeObservers = [unlockObserver]
    }

    private func removeDisplayWakeObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceWakeObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceWakeObservers.removeAll()

        for observer in defaultCenterWakeObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        defaultCenterWakeObservers.removeAll()

        let distCenter = DistributedNotificationCenter.default()
        for observer in distributedWakeObservers {
            distCenter.removeObserver(observer)
        }
        distributedWakeObservers.removeAll()
    }

    private func handleDisplayWakeNotification(source: String) {
        guard isCapturingSystemAudio else { return }
        guard streamHealth.isWaitingForDisplayWake || streamHealth.hasPermanentStreamError || stream == nil else { return }
        let attempt = streamHealth.resumeFromDisplayWake()
        isRecoveringSystemAudio = true
        WipaLogger.shared.info("SystemAudio", "Display wake detected (\(source)) — scheduling SCStream reconnect")
        scheduleStreamRecovery(reason: "display-wake:\(source)", attempt: attempt, wasErrorRecovery: true)
    }

    private func reportPermanentStreamFailure(error: Error) {
        let detail = error.localizedDescription
        lastCaptureError = detail
        WipaLogger.shared.error("SystemAudio", "SCStream recovery exhausted — system audio capture interrupted: \(detail)")
        let banner = L10n.t(
            "ระบบดักเสียงหยุดทำงานกะทันหันและต่อใหม่ไม่สำเร็จ (\(detail)) — กรุณาตรวจสอบสิทธิ์หรือเริ่มอัดใหม่",
            "System audio capture was interrupted and could not reconnect (\(detail)) — please check audio/permissions or restart recording."
        )
        onSystemAudioStreamInterrupted?(banner)
    }

    /// Wall-clock accurate elapsed recording duration (immune to App Nap / timer throttling).
    func currentElapsedTime() -> TimeInterval {
        guard isCapturingSystemAudio else { return elapsedTime }
        if isPaused { return accumulatedElapsed }
        guard let startedAt = captureStartedAt else { return accumulatedElapsed }
        return accumulatedElapsed + max(0, Date().timeIntervalSince(startedAt))
    }

    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        if paused {
            accumulatedElapsed = currentElapsedTime()
            captureStartedAt = nil
            elapsedTime = accumulatedElapsed
            audioLevel = 0.06
            latestLevel = 0.06
        } else if isCapturingSystemAudio {
            captureStartedAt = Date()
        }
        isPaused = paused
        outputHandler?.isPaused = paused
    }

    func addHighlight() {
        guard isCapturingSystemAudio else { return }
        highlightTimestamps.append(currentElapsedTime())
    }

    private func startMeterTimer() {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isCapturingSystemAudio, !self.isPaused else { return }
                self.elapsedTime = self.currentElapsedTime()
                let isAudioBufferStale: Bool = {
                    guard let last = self.lastAudioBufferAt else { return true }
                    return Date().timeIntervalSince(last) > 0.5
                }()
                let effectiveRaw: Float = isAudioBufferStale ? 0.0 : self.latestRawLevel
                let effectiveVisual: Float = isAudioBufferStale ? 0.06 : self.latestLevel
                self.rawAudioLevel = effectiveRaw
                self.audioLevel = effectiveVisual
                var updated = self.waveformSamples
                if updated.count >= 36 { updated.removeFirst() }
                updated.append(effectiveVisual)
                self.waveformSamples = updated

                let lastActivity = [self.lastAudioBufferAt, self.lastRecoveryCompletedAt].compactMap { $0 }.max()
                let stallAction = self.streamHealth.evaluateStall(
                    secondsSinceLastActivity: lastActivity.map { Date().timeIntervalSince($0) },
                    isPaused: self.isPaused
                )
                if case .recoverFromStall(let attempt) = stallAction {
                    self.isRecoveringSystemAudio = true
                    self.scheduleStreamRecovery(reason: "audio-buffer-stall", attempt: attempt, wasErrorRecovery: false)
                }
            }
        }
    }

    func stopSystemAudioCapture() async -> (url: URL, duration: TimeInterval, highlights: [TimeInterval])? {
        streamRecoveryTask?.cancel()
        streamRecoveryTask = nil
        guard let writer = outputHandler, let url = currentSystemAudioURL else {
            if let scStream = stream {
                try? await scStream.stopCapture()
            }
            resetState()
            return nil
        }

        let duration = currentElapsedTime()
        let highlights = highlightTimestamps
        if let scStream = stream {
            try? await scStream.stopCapture()
        }
        let finishResult = await writer.finish()
        resetState()

        let fileExists = FileManager.default.fileExists(atPath: url.path)
        if finishResult.completed && fileExists {
            return (url, duration, highlights)
        }

        // If writer failed mid-recording (e.g. Disk Full), fragmented MP4 data flushed before
        // the failure may still be readable. Preserve and return it instead of deleting user audio!
        if fileExists && finishResult.sampleCount > 0 {
            let salvagedDuration = VoiceIsolationService.shared.audioDuration(of: url)
            if salvagedDuration > 0 {
                WipaLogger.shared.warning(
                    "SystemAudio",
                    "Preserved partial fragmented system audio (\(String(format: "%.1f", salvagedDuration))s, samples=\(finishResult.sampleCount)) after writer interruption"
                )
                return (url, salvagedDuration, highlights)
            }
            // Even if duration could not be read, never silently delete a non-empty recording file.
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
            if fileSize >= 4096 {
                WipaLogger.shared.warning(
                    "SystemAudio",
                    "Kept unfinalized system audio file on disk (\(fileSize) bytes, samples=\(finishResult.sampleCount)) for manual inspection instead of deleting"
                )
                return nil
            }
        }

        try? FileManager.default.removeItem(at: url)
        return nil
    }

    func stopSystemAudioCaptureAndDiscard() async {
        streamRecoveryTask?.cancel()
        streamRecoveryTask = nil
        if let scStream = stream {
            try? await scStream.stopCapture()
        }
        if let url = currentSystemAudioURL {
            try? FileManager.default.removeItem(at: url)
        }
        resetState()
    }

    private func resetState() {
        removeDisplayWakeObservers()
        streamRecoveryTask?.cancel()
        streamRecoveryTask = nil
        meterTimer?.invalidate()
        meterTimer = nil
        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
        }
        captureStartedAt = nil
        accumulatedElapsed = 0
        stream = nil
        outputHandler = nil
        currentSystemAudioURL = nil
        isCapturingSystemAudio = false
        isPaused = false
        isRecoveringSystemAudio = false
        audioLevel = 0.08
        rawAudioLevel = 0.0
        latestLevel = 0.08
        latestRawLevel = 0.0
        lastAudioBufferAt = nil
        lastRecoveryCompletedAt = nil
        streamHealth.reset()
    }
}
