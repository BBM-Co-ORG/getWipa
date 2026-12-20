import Foundation
import AppKit
import AVFoundation
import ScreenCaptureKit
import CoreMedia
import CoreGraphics

private final class SystemAudioWriterOutput: NSObject, SCStreamOutput {
    private let assetWriter: AVAssetWriter
    private let audioInput: AVAssetWriterInput
    private var hasStartedSession = false
    private(set) var sampleCount = 0
    var isPaused = false {
        didSet {
            if isPaused && !pcmBatch.isEmpty {
                let batch = pcmBatch
                pcmBatch.removeAll(keepingCapacity: true)
                onPCMMono16k?(batch)
            }
        }
    }
    var onAudioLevel: ((Float) -> Void)?
    var onPCMMono16k: (([Float]) -> Void)?
    private var lastLevelDispatchTime: CFAbsoluteTime = 0
    private var pcmBatch: [Float] = []
    private let pcmBatchTargetSamples = 2400 // ~150ms at 16kHz to avoid ~100+ MainActor hops/sec

    init(outputURL: URL) throws {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }
        self.assetWriter = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 128000
        ]
        self.audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        self.audioInput.expectsMediaDataInRealTime = true
        if assetWriter.canAdd(audioInput) {
            assetWriter.add(audioInput)
        }
        super.init()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, !isPaused else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer),
              CMSampleBufferIsValid(sampleBuffer) else { return }

        if let level = Self.computeRMSLevel(from: sampleBuffer) {
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastLevelDispatchTime >= 0.10 {
                lastLevelDispatchTime = now
                onAudioLevel?(level)
            }
        }
        if let onPCMMono16k, let mono16k = Self.extractMono16k(from: sampleBuffer) {
            pcmBatch.append(contentsOf: mono16k)
            if pcmBatch.count >= pcmBatchTargetSamples {
                let batch = pcmBatch
                pcmBatch.removeAll(keepingCapacity: true)
                onPCMMono16k(batch)
            }
        }

        if !hasStartedSession {
            guard assetWriter.startWriting() else { return }
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            assetWriter.startSession(atSourceTime: pts)
            hasStartedSession = true
        }

        if audioInput.isReadyForMoreMediaData && assetWriter.status == .writing {
            if audioInput.append(sampleBuffer) {
                sampleCount += 1
            }
        }
    }

    private static func computeRMSLevel(from sampleBuffer: CMSampleBuffer) -> Float? {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return nil }
        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
        guard status == kCMBlockBufferNoErr, let ptr = dataPointer, length >= MemoryLayout<Float>.size else { return nil }

        let floatCount = min(length / MemoryLayout<Float>.size, 1024)
        let floatPtr = UnsafeRawPointer(ptr).bindMemory(to: Float.self, capacity: floatCount)
        var sum: Float = 0
        for i in 0..<floatCount {
            let v = floatPtr[i]
            if v.isFinite {
                sum += v * v
            }
        }
        let rms = sqrt(sum / Float(max(floatCount, 1)))
        return min(1.0, rms * 8.0)
    }

    /// Extracts Float32 PCM samples from ScreenCaptureKit's CMSampleBuffer (handles both interleaved & non-interleaved AudioBufferList) and downsamples to 16kHz mono.
    private static func extractMono16k(from sampleBuffer: CMSampleBuffer) -> [Float]? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return nil
        }
        let asbd = asbdPtr.pointee
        guard asbd.mFormatID == kAudioFormatLinearPCM,
              (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0 else {
            return nil
        }

        let numSamples = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numSamples > 0 else { return nil }

        var blockBuffer: CMBlockBuffer?
        let maxBuffers = 2
        let listSize = MemoryLayout<AudioBufferList>.size + max(0, maxBuffers - 1) * MemoryLayout<AudioBuffer>.size
        let rawList = UnsafeMutableRawPointer.allocate(byteCount: listSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawList.deallocate() }
        let ablPtr = rawList.bindMemory(to: AudioBufferList.self, capacity: 1)

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: listSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }

        let buffers = UnsafeMutableAudioBufferListPointer(ablPtr)
        guard let firstBuf = buffers.first, let firstData = firstBuf.mData else { return nil }

        let sampleRate = max(8000.0, asbd.mSampleRate)
        let step = max(1.0, sampleRate / 16000.0)
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0

        if isNonInterleaved {
            let framesPerBuf = Int(firstBuf.mDataByteSize) / MemoryLayout<Float>.size
            guard framesPerBuf > 0 else { return nil }
            let outCount = max(1, Int(Double(framesPerBuf) / step))
            var mono = [Float]()
            mono.reserveCapacity(outCount)
            let bufCount = buffers.count
            for outIdx in 0..<outCount {
                let srcFrame = min(framesPerBuf - 1, Int(Double(outIdx) * step))
                var sum: Float = 0
                var validCh = 0
                for bIdx in 0..<bufCount {
                    guard let mData = buffers[bIdx].mData else { continue }
                    let bFrames = Int(buffers[bIdx].mDataByteSize) / MemoryLayout<Float>.size
                    guard srcFrame < bFrames else { continue }
                    let v = mData.assumingMemoryBound(to: Float.self)[srcFrame]
                    if v.isFinite {
                        sum += v
                        validCh += 1
                    }
                }
                mono.append(validCh > 0 ? (sum / Float(validCh)) : 0)
            }
            return mono
        } else {
            let channels = max(1, Int(asbd.mChannelsPerFrame))
            let totalFloats = Int(firstBuf.mDataByteSize) / MemoryLayout<Float>.size
            let frameCount = totalFloats / channels
            guard frameCount > 0 else { return nil }
            let floatPtr = firstData.assumingMemoryBound(to: Float.self)
            let outCount = max(1, Int(Double(frameCount) / step))
            var mono = [Float]()
            mono.reserveCapacity(outCount)
            for outIdx in 0..<outCount {
                let srcFrame = min(frameCount - 1, Int(Double(outIdx) * step))
                var sum: Float = 0
                for ch in 0..<channels {
                    let v = floatPtr[srcFrame * channels + ch]
                    if v.isFinite { sum += v }
                }
                mono.append(sum / Float(channels))
            }
            return mono
        }
    }

    func finish() async -> Bool {
        if !pcmBatch.isEmpty {
            let batch = pcmBatch
            pcmBatch.removeAll(keepingCapacity: false)
            onPCMMono16k?(batch)
        }
        guard hasStartedSession, assetWriter.status == .writing else {
            assetWriter.cancelWriting()
            return false
        }
        audioInput.markAsFinished()
        await withCheckedContinuation { continuation in
            assetWriter.finishWriting {
                continuation.resume()
            }
        }
        return assetWriter.status == .completed && sampleCount > 0
    }
}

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
    @Published var selectedWindowID: UInt32? = nil
    @Published var selectedWindowLabel: String = ""
    @Published var latestSlidePreview: MeetingSlideSnapshot? = nil
    @Published var isCapturingSlide: Bool = false
    @Published var liveOCRPendingSlideIDs: Set<UUID> = []
    @Published var liveOCRActiveSlideID: UUID? = nil
    @Published var lastCaptureError: String?

    var onSystemAudioPCM16k: (([Float]) -> Void)?

    private var stream: SCStream?
    private var outputHandler: SystemAudioWriterOutput?
    private var currentSystemAudioURL: URL?
    private var meterTimer: Timer?
    private var captureStartedAt: Date?
    private var accumulatedElapsed: TimeInterval = 0
    private var activityToken: NSObjectProtocol?
    private var slidePreviewDismissTask: Task<Void, Never>?
    private var liveOCRQueue: [UUID] = []
    private var liveOCRTask: Task<Void, Never>?
    private var latestLevel: Float = 0.08
    private var latestRawLevel: Float = 0.0
    private var lastAudioBufferAt: Date? = nil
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
        refreshPermissionStatus()
        guard isScreenCaptureAuthorized else {
            requestScreenCapturePermission()
            throw NSError(
                domain: "Wipa.ScreenCapture",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "ยังไม่ได้เปิดสิทธิ์ Screen & System Audio Recording กรุณาอนุญาตให้ Wipa ใน System Settings > Privacy & Security > Screen & System Audio Recording แล้วเปิดแอปใหม่"]
            )
        }

        await stopSystemAudioCaptureAndDiscard()

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else {
            throw NSError(domain: "Wipa.ScreenCapture", code: 2, userInfo: [NSLocalizedDescriptionKey: "ไม่พบหน้าจอหลักสำหรับดักเสียงระบบ"])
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

        let writer = try SystemAudioWriterOutput(outputURL: outputURL)
        writer.onAudioLevel = { [weak self] level in
            Task { @MainActor in
                self?.latestRawLevel = level
                self?.latestLevel = max(0.06, level)
                self?.lastAudioBufferAt = Date()
            }
        }
        writer.onPCMMono16k = { [weak self] samples in
            Task { @MainActor in
                self?.onSystemAudioPCM16k?(samples)
            }
        }
        let scStream = SCStream(filter: filter, configuration: config, delegate: nil)
        try scStream.addStreamOutput(writer, type: .audio, sampleHandlerQueue: audioQueue)
        try await scStream.startCapture()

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
        self.waveformSamples = Array(repeating: 0.08, count: 36)
        self.highlightTimestamps = []
        self.capturedSlides = []
        self.slideTimeline = []
        self.lastCaptureError = nil
        self.activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Wipa live meeting system audio and slide capture"
        )

        startMeterTimer()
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
            }
        }
    }

    func stopSystemAudioCapture() async -> (url: URL, duration: TimeInterval, highlights: [TimeInterval])? {
        guard let scStream = stream, let writer = outputHandler, let url = currentSystemAudioURL else {
            resetState()
            return nil
        }

        let duration = currentElapsedTime()
        let highlights = highlightTimestamps
        try? await scStream.stopCapture()
        let wroteAudio = await writer.finish()
        resetState()

        if wroteAudio && FileManager.default.fileExists(atPath: url.path) {
            return (url, duration, highlights)
        } else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    func stopSystemAudioCaptureAndDiscard() async {
        if let scStream = stream {
            try? await scStream.stopCapture()
        }
        if let url = currentSystemAudioURL {
            try? FileManager.default.removeItem(at: url)
        }
        resetState()
    }

    private func resetState() {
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
        audioLevel = 0.08
        rawAudioLevel = 0.0
        latestLevel = 0.08
        latestRawLevel = 0.0
        lastAudioBufferAt = nil
    }

    // MARK: - Slide / Screen Snapshot Capture

    func refreshAvailableWindows() async {
        refreshPermissionStatus()
        guard isScreenCaptureAuthorized else {
            availableWindows = []
            return
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let ignoredApps: Set<String> = [
                "Window Server", "WindowManager", "Dock", "Control Center", "Notification Center",
                "SystemUIServer", "Wallpaper", "Spotlight", "UniversalControl"
            ]

            let rawOptions: [CapturableWindowOption] = content.windows.compactMap { win in
                guard let app = win.owningApplication else { return nil }
                guard app.processID != ownPID else { return nil }
                let appName = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !appName.isEmpty, !ignoredApps.contains(appName) else { return nil }
                guard win.isOnScreen, win.frame.width >= 200, win.frame.height >= 120 else { return nil }
                let title = (win.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return CapturableWindowOption(
                    id: win.windowID,
                    appName: appName,
                    title: title,
                    processID: app.processID,
                    bundleIdentifier: app.bundleIdentifier,
                    width: Int(win.frame.width.rounded()),
                    height: Int(win.frame.height.rounded())
                )
            }

            let selectedID = selectedWindowID
            let prioritizedApps: Set<String> = [
                "zoom.us", "Zoom", "Google Chrome", "Safari", "Arc", "Microsoft Edge",
                "Firefox", "Brave Browser", "Opera", "Vivaldi", "Chromium",
                "Microsoft Teams", "Microsoft Teams (work or school)", "Slack", "Webex",
                "Discord", "Keynote", "Microsoft PowerPoint", "Preview", "Figma", "Miro",
                "Notion", "Canva", "Adobe Acrobat", "Google Meet"
            ]
            let deprioritizedApps: Set<String> = [
                "Finder", "System Settings", "System Preferences"
            ]

            func windowPriority(_ opt: CapturableWindowOption) -> Int {
                if let selectedID, opt.id == selectedID { return 0 }
                if prioritizedApps.contains(opt.appName) { return 1 }
                let lowerTitle = opt.title.lowercased()
                if lowerTitle.contains("zoom") || lowerTitle.contains("meet") || lowerTitle.contains("slide") || lowerTitle.contains("presentation") {
                    return 1
                }
                if deprioritizedApps.contains(opt.appName) { return 3 }
                return 2
            }

            // Preserve original front-to-back order within each priority tier
            let options = rawOptions.enumerated().sorted { lhs, rhs in
                let lp = windowPriority(lhs.element)
                let rp = windowPriority(rhs.element)
                if lp != rp { return lp < rp }
                return lhs.offset < rhs.offset
            }.map(\.element)

            availableWindows = options

            if let selectedID {
                if let match = options.first(where: { $0.id == selectedID }) {
                    selectedWindowLabel = match.displayLabel
                } else {
                    selectedWindowID = nil
                    selectedWindowLabel = ""
                }
            }
        } catch {
            WipaLogger.shared.warning("Slide", "Failed to enumerate windows: \(error.localizedDescription)")
        }
    }

    func selectWindow(_ option: CapturableWindowOption?) {
        selectedWindowID = option?.id
        selectedWindowLabel = option?.displayLabel ?? ""
    }

    func selectWindow(id: UInt32, appName: String, title: String, processID: pid_t = 0, bundleIdentifier: String = "", width: Int = 0, height: Int = 0) {
        let option = CapturableWindowOption(
            id: id,
            appName: appName,
            title: title,
            processID: processID,
            bundleIdentifier: bundleIdentifier,
            width: width,
            height: height
        )
        selectWindow(option)
        if !availableWindows.contains(where: { $0.id == id }) {
            availableWindows.insert(option, at: 0)
        }
    }

    func showSlidePreview(_ snapshot: MeetingSlideSnapshot, durationSeconds: Double = 4.0) {
        slidePreviewDismissTask?.cancel()
        latestSlidePreview = snapshot
        slidePreviewDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(durationSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if self?.latestSlidePreview?.id == snapshot.id {
                self?.latestSlidePreview = nil
            }
        }
    }

    func dismissSlidePreview() {
        slidePreviewDismissTask?.cancel()
        latestSlidePreview = nil
    }

    func removeCapturedSlide(_ slide: MeetingSlideSnapshot, store: WipaStore) {
        capturedSlides.removeAll { $0.id == slide.id }
        slideTimeline.removeAll { $0.slideID == slide.id }
        liveOCRQueue.removeAll { $0 == slide.id }
        liveOCRPendingSlideIDs.remove(slide.id)
        if latestSlidePreview?.id == slide.id {
            dismissSlidePreview()
        }
        let url = store.slideURL(for: slide.imageFileName)
        try? FileManager.default.removeItem(at: url)
    }

    func cancelLiveOCRQueue() {
        liveOCRTask?.cancel()
        liveOCRTask = nil
        liveOCRQueue.removeAll()
        liveOCRPendingSlideIDs.removeAll()
        liveOCRActiveSlideID = nil
    }

    private func enqueueLiveOCRIfEnabled(for snapshot: MeetingSlideSnapshot, store: WipaStore) {
        guard store.settings.slideOCRTiming == .whileRecording else { return }
        guard !liveOCRPendingSlideIDs.contains(snapshot.id) else { return }
        liveOCRQueue.append(snapshot.id)
        liveOCRPendingSlideIDs.insert(snapshot.id)
        if liveOCRTask == nil {
            liveOCRTask = Task(priority: .utility) { [weak self] in
                await self?.drainLiveOCRQueue(store: store)
            }
        }
    }

    private func drainLiveOCRQueue(store: WipaStore) async {
        defer {
            liveOCRActiveSlideID = nil
            liveOCRTask = nil
        }
        while !Task.isCancelled, !liveOCRQueue.isEmpty {
            let slideID = liveOCRQueue.removeFirst()
            liveOCRPendingSlideIDs.remove(slideID)
            guard let slide = capturedSlides.first(where: { $0.id == slideID }) else { continue }
            guard slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }

            liveOCRActiveSlideID = slideID
            let imgURL = store.slideURL(for: slide.imageFileName)
            let settingsSnapshot = store.settings
            let result = await SlideOCRService.shared.extractText(from: imgURL, settings: settingsSnapshot)
            if Task.isCancelled { break }

            if !result.text.isEmpty, let idx = capturedSlides.firstIndex(where: { $0.id == slideID }) {
                capturedSlides[idx].ocrText = result.text
                capturedSlides[idx].ocrEngineUsed = result.engineUsed
                if latestSlidePreview?.id == slideID {
                    latestSlidePreview = capturedSlides[idx]
                }
                WipaLogger.shared.info("SlideOCR", "Live background OCR finished for \(slide.imageFileName) (\(result.text.count) chars via \(result.engineUsed))")
            }
            liveOCRActiveSlideID = nil
        }
    }

    func captureSlideSnapshot(
        timestamp: TimeInterval,
        store: WipaStore,
        mode: SlideCaptureMode = .fullScreen,
        windowID: UInt32? = nil,
        onBeforeInteractiveCapture: (() -> Void)? = nil,
        onAfterInteractiveCapture: (() -> Void)? = nil
    ) async throws -> MeetingSlideSnapshot? {
        guard !isCapturingSlide else { return nil }
        isCapturingSlide = true
        defer { isCapturingSlide = false }

        let fileName = "slide-\(UUID().uuidString).png"
        let destURL = store.slideURL(for: fileName)

        // Mode 3: Interactive drag-to-crop using native macOS screencapture -i -x
        if mode == .cropRegion {
            onBeforeInteractiveCapture?()
            // Brief settle so floating panel hides before crosshair appears
            try? await Task.sleep(nanoseconds: 120_000_000)
            let captured = await runInteractiveRegionCapture(to: destURL)
            onAfterInteractiveCapture?()

            guard captured, FileManager.default.fileExists(atPath: destURL.path) else {
                // User pressed Esc to cancel — return nil gracefully
                return nil
            }

            let snapshot = MeetingSlideSnapshot(
                timestamp: timestamp,
                imageFileName: fileName,
                caption: "\(L10n.t("สไลด์", "Slide")) \(formatTime(timestamp)) • \(L10n.t("ลากครอบ", "Crop"))"
            )
            capturedSlides.append(snapshot)
            slideTimeline.append(SlideTimelineEvent(timestamp: timestamp, slideID: snapshot.id))
            enqueueLiveOCRIfEnabled(for: snapshot, store: store)
            showSlidePreview(snapshot)
            return snapshot
        }

        // Modes 1 & 2 require ScreenCaptureKit permission
        refreshPermissionStatus()
        guard isScreenCaptureAuthorized else {
            requestScreenCapturePermission()
            throw NSError(
                domain: "Wipa.ScreenCapture",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "กรุณาอนุญาตสิทธิ์ Screen & System Audio Recording ก่อนเก็บภาพสไลด์"]
            )
        }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let scale = Double(NSScreen.main?.backingScaleFactor ?? 2.0)

        let filter: SCContentFilter
        let config = SCStreamConfiguration()
        config.showsCursor = false
        let captionSuffix: String

        if mode == .selectedWindow {
            let targetID = windowID ?? selectedWindowID
            let matchedWindow: SCWindow? = {
                if let targetID, let exact = content.windows.first(where: { $0.windowID == targetID }) {
                    return exact
                }
                // Fallback to first sensible non-Wipa on-screen window
                return content.windows.first(where: { win in
                    guard let app = win.owningApplication, app.processID != ownPID else { return false }
                    let name = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !name.isEmpty
                        && win.isOnScreen
                        && win.frame.width >= 200
                        && win.frame.height >= 120
                        && !["Window Server", "WindowManager", "Dock", "Control Center", "Notification Center", "SystemUIServer", "Wallpaper", "Spotlight", "UniversalControl"].contains(name)
                })
            }()

            guard let targetWindow = matchedWindow else {
                throw NSError(
                    domain: "Wipa.ScreenCapture",
                    code: 6,
                    userInfo: [NSLocalizedDescriptionKey: "ไม่พบหน้าต่างเป้าหมายที่เปิดอยู่ กรุณาเลือกหน้าต่างใหม่หรือสลับเป็นโหมดทั้งหน้าจอ"]
                )
            }

            filter = SCContentFilter(desktopIndependentWindow: targetWindow)
            let rawW = max(320.0, Double(targetWindow.frame.width) * scale)
            let rawH = max(200.0, Double(targetWindow.frame.height) * scale)
            let downscale = min(1.0, 2560.0 / max(rawW, rawH))
            config.width = Int(rawW * downscale)
            config.height = Int(rawH * downscale)
            let appName = targetWindow.owningApplication?.applicationName ?? "หน้าต่าง"
            captionSuffix = appName
        } else {
            guard let display = content.displays.first else {
                throw NSError(domain: "Wipa.ScreenCapture", code: 4, userInfo: [NSLocalizedDescriptionKey: "ไม่พบหน้าจอสำหรับบันทึกภาพสไลด์"])
            }
            // Exclude Wipa's own windows & floating bar so the screenshot captures slides cleanly
            let wipaApps = content.applications.filter { $0.processID == ownPID }
            filter = SCContentFilter(display: display, excludingApplications: wipaApps, exceptingWindows: [])
            let rawW = Double(display.width) * scale
            let rawH = Double(display.height) * scale
            let downscale = min(1.0, 2560.0 / max(rawW, rawH))
            config.width = Int(rawW * downscale)
            config.height = Int(rawH * downscale)
            captionSuffix = "ทั้งหน้าจอ"
        }

        let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "Wipa.ScreenCapture", code: 5, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถเข้ารหัสภาพสไลด์เป็น PNG ได้"])
        }

        try pngData.write(to: destURL, options: .atomic)

        let snapshot = MeetingSlideSnapshot(
            timestamp: timestamp,
            imageFileName: fileName,
            caption: "\(L10n.t("สไลด์", "Slide")) \(formatTime(timestamp)) • \(captionSuffix)"
        )
        capturedSlides.append(snapshot)
        slideTimeline.append(SlideTimelineEvent(timestamp: timestamp, slideID: snapshot.id))
        AutoSlideCaptureService.shared.registerManualSlide(snapshot, cgImage: cgImage)
        enqueueLiveOCRIfEnabled(for: snapshot, store: store)
        showSlidePreview(snapshot)
        return snapshot
    }

    // MARK: - Auto Slide Capture Helpers (Low-Res Sample + Compact Full-Res Save)

    /// Captures a lightweight low-resolution frame (~320x180) for slide change detection.
    func captureLowResSampleCGImage(mode: SlideCaptureMode, windowID: UInt32?) async -> CGImage? {
        guard isScreenCaptureAuthorized else { return nil }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let (filter, rawW, rawH, _) = resolveCaptureTarget(
                content: content,
                mode: mode,
                windowID: windowID,
                allowFallbackToFrontmostWindow: false
            ) else {
                return nil
            }
            let config = SCStreamConfiguration()
            config.showsCursor = false
            let scale = min(1.0, 384.0 / max(rawW, rawH))
            config.width = max(64, Int(rawW * scale))
            config.height = max(36, Int(rawH * scale))
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            return nil
        }
    }

    /// Captures a full-resolution unique slide detected automatically and saves it as a compact JPEG.
    func captureAutoSlideFullRes(
        timestamp: TimeInterval,
        store: WipaStore,
        mode: SlideCaptureMode,
        windowID: UInt32?,
        perceptualHash: UInt64
    ) async -> MeetingSlideSnapshot? {
        guard !isCapturingSlide, isScreenCaptureAuthorized else { return nil }
        isCapturingSlide = true
        defer { isCapturingSlide = false }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let (filter, rawW, rawH, captionSuffix) = resolveCaptureTarget(
                content: content,
                mode: mode,
                windowID: windowID,
                allowFallbackToFrontmostWindow: false
            ) else {
                return nil
            }

            let config = SCStreamConfiguration()
            config.showsCursor = false
            let downscale = min(1.0, 2560.0 / max(rawW, rawH))
            config.width = max(320, Int(rawW * downscale))
            config.height = max(200, Int(rawH * downscale))

            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let rep = NSBitmapImageRep(cgImage: cgImage)
            let fileName = "slide-auto-\(UUID().uuidString).jpg"
            let destURL = store.slideURL(for: fileName)
            guard let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else {
                return nil
            }
            try jpegData.write(to: destURL, options: .atomic)

            let snapshot = MeetingSlideSnapshot(
                timestamp: timestamp,
                imageFileName: fileName,
                caption: "\(L10n.t("อัตโนมัติ", "Auto")) \(formatTime(timestamp)) • \(captionSuffix)",
                isAutoCaptured: true,
                perceptualHash: perceptualHash
            )
            capturedSlides.append(snapshot)
            slideTimeline.append(SlideTimelineEvent(timestamp: timestamp, slideID: snapshot.id))
            enqueueLiveOCRIfEnabled(for: snapshot, store: store)
            showSlidePreview(snapshot, durationSeconds: 2.8)
            return snapshot
        } catch {
            WipaLogger.shared.warning("AutoSlide", "Full-res auto slide capture failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Records that a previously captured unique slide reappeared at `timestamp` without duplicating storage.
    func registerSlideRevisit(slideID: UUID, timestamp: TimeInterval) {
        slideTimeline.append(SlideTimelineEvent(timestamp: timestamp, slideID: slideID))
    }

    private func resolveCaptureTarget(
        content: SCShareableContent,
        mode: SlideCaptureMode,
        windowID: UInt32?,
        allowFallbackToFrontmostWindow: Bool = true
    ) -> (filter: SCContentFilter, rawW: Double, rawH: Double, captionSuffix: String)? {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let scale = Double(NSScreen.main?.backingScaleFactor ?? 2.0)

        if mode == .selectedWindow {
            let targetID = windowID ?? selectedWindowID
            let matchedWindow: SCWindow? = {
                if let targetID, let exact = content.windows.first(where: { $0.windowID == targetID }) {
                    return exact
                }
                guard allowFallbackToFrontmostWindow else { return nil }
                return content.windows.first(where: { win in
                    guard let app = win.owningApplication, app.processID != ownPID else { return false }
                    let name = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !name.isEmpty
                        && win.isOnScreen
                        && win.frame.width >= 200
                        && win.frame.height >= 120
                        && ![
                            "Window Server", "WindowManager", "Dock", "Control Center",
                            "Notification Center", "SystemUIServer", "Wallpaper", "Spotlight",
                            "UniversalControl", "storeuid", "UserNotificationCenter",
                            "CoreServicesUIAgent", "AppSSOAgent", "SecurityAgent"
                        ].contains(name)
                })
            }()

            guard let targetWindow = matchedWindow else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: targetWindow)
            let rawW = max(320.0, Double(targetWindow.frame.width) * scale)
            let rawH = max(200.0, Double(targetWindow.frame.height) * scale)
            let appName = targetWindow.owningApplication?.applicationName ?? L10n.t("หน้าต่าง", "Window")
            return (filter, rawW, rawH, appName)
        } else {
            guard let display = content.displays.first else { return nil }
            let wipaApps = content.applications.filter { $0.processID == ownPID }
            let filter = SCContentFilter(display: display, excludingApplications: wipaApps, exceptingWindows: [])
            let rawW = Double(display.width) * scale
            let rawH = Double(display.height) * scale
            return (filter, rawW, rawH, L10n.t("ทั้งหน้าจอ", "Full Screen"))
        }
    }

    private func runInteractiveRegionCapture(to destURL: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                // -i interactive selection, -x mute shutter sound so it doesn't leak into mic
                process.arguments = ["-i", "-x", destURL.path]
                do {
                    try process.run()
                    process.waitUntilExit()
                    let ok = process.terminationStatus == 0 && FileManager.default.fileExists(atPath: destURL.path)
                    continuation.resume(returning: ok)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    func clearCapturedSlides() {
        cancelLiveOCRQueue()
        capturedSlides = []
        slideTimeline = []
        dismissSlidePreview()
    }

    // MARK: - Merge Mic + System Audio into a single playback M4A

    func mergeAudioTracks(micURL: URL, systemURL: URL, outputURL: URL) async -> URL? {
        let composition = AVMutableComposition()
        let micAsset = AVURLAsset(url: micURL)
        let sysAsset = AVURLAsset(url: systemURL)

        do {
            if let micTrack = try await micAsset.loadTracks(withMediaType: .audio).first,
               let compMic = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let dur = try await micAsset.load(.duration)
                try compMic.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: micTrack, at: .zero)
            }
            if let sysTrack = try await sysAsset.loadTracks(withMediaType: .audio).first,
               let compSys = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let dur = try await sysAsset.load(.duration)
                try compSys.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: sysTrack, at: .zero)
            }
        } catch {
            return nil
        }

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            return nil
        }
        exporter.outputURL = outputURL
        exporter.outputFileType = .m4a

        await exporter.export()
        return exporter.status == .completed ? outputURL : nil
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
