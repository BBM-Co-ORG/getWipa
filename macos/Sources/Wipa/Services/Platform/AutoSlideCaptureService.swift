import Foundation
import CoreGraphics
import AppKit

/// Compact grayscale grid + 64-bit content-focused dHash fingerprint for accurate, low-CPU slide change detection.
struct SlideFrameFingerprint: Sendable {
    static let width = 320
    static let height = 180
    static let gridCols = 16
    static let gridRows = 9
    static let tileWidth = width / gridCols   // 20
    static let tileHeight = height / gridRows // 20
    static let tileCount = gridCols * gridRows // 144

    struct TileDiff {
        let mad: Double
        let strokePixelRatio: Double
    }

    let pixels: [UInt8]
    let dHash: UInt64

    static func from(cgImage: CGImage) -> SlideFrameFingerprint? {
        let w = width
        let h = height
        var pixels = [UInt8](repeating: 0, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        let hash = computeContentDHash(from: pixels, width: w, height: h)
        return SlideFrameFingerprint(pixels: pixels, dHash: hash)
    }

    /// Computes a 64-bit difference hash (9x8 grid) on the inner content area (cropping outer browser/Zoom chrome).
    private static func computeContentDHash(from pixels: [UInt8], width: Int, height: Int) -> UInt64 {
        let marginX = Int(Double(width) * 0.08)
        let marginY = Int(Double(height) * 0.12)
        let innerW = max(9, width - marginX * 2)
        let innerH = max(8, height - marginY * 2)

        let cols = 9
        let rows = 8
        let cellW = max(1, innerW / cols)
        let cellH = max(1, innerH / rows)
        var grid = [UInt8](repeating: 0, count: cols * rows)

        for r in 0..<rows {
            let y0 = marginY + r * cellH
            let y1 = min(height - marginY, y0 + cellH)
            for c in 0..<cols {
                let x0 = marginX + c * cellW
                let x1 = min(width - marginX, x0 + cellW)
                var sum = 0
                var count = 0
                for y in y0..<y1 {
                    let rowOffset = y * width
                    for x in x0..<x1 {
                        sum += Int(pixels[rowOffset + x])
                        count += 1
                    }
                }
                grid[r * cols + c] = UInt8(clamping: count > 0 ? (sum / count) : 0)
            }
        }

        // Delegate 64-bit dHash computation to shared Rust `wipa-core` FFI for cross-platform parity.
        return WipaCoreBridge.computeDHash64(luma9x8: grid)
    }

    /// Computes per-tile mean absolute grayscale difference AND stroke-pixel change ratio (catches thin handwriting & minimalist text).
    func tileDiffs(against other: SlideFrameFingerprint, pixelDeltaThreshold: Int = 24) -> [TileDiff] {
        var diffs = [TileDiff](repeating: TileDiff(mad: 0, strokePixelRatio: 0), count: Self.tileCount)
        let w = Self.width
        let tw = Self.tileWidth
        let th = Self.tileHeight
        let tilePixels = Double(tw * th)

        for row in 0..<Self.gridRows {
            let yStart = row * th
            for col in 0..<Self.gridCols {
                let xStart = col * tw
                var diffSum = 0
                var strokeChanged = 0
                for dy in 0..<th {
                    let base = (yStart + dy) * w + xStart
                    for dx in 0..<tw {
                        let d = abs(Int(pixels[base + dx]) - Int(other.pixels[base + dx]))
                        diffSum += d
                        if d >= pixelDeltaThreshold {
                            strokeChanged += 1
                        }
                    }
                }
                diffs[row * Self.gridCols + col] = TileDiff(
                    mad: Double(diffSum) / tilePixels,
                    strokePixelRatio: Double(strokeChanged) / tilePixels
                )
            }
        }
        return diffs
    }

    /// De-emphasizes outer browser/Zoom toolbars (top/bottom/edge rows & cols) so UI chrome hide/show doesn't dominate slide diffing.
    static func tileWeight(for index: Int) -> Double {
        let row = index / gridCols
        let col = index % gridCols
        let isBorder = (row == 0 || row == gridRows - 1 || col == 0 || col == gridCols - 1)
        return isBorder ? 0.2 : 1.0
    }

    /// Returns true if the frame is nearly solid color (e.g. blank/black loading screen).
    func isMostlyUniform() -> Bool {
        var sum = 0
        let step = 4
        var count = 0
        var i = 0
        while i < pixels.count {
            sum += Int(pixels[i])
            count += 1
            i += step
        }
        guard count > 0 else { return true }
        let mean = Double(sum) / Double(count)
        var varSum = 0.0
        i = 0
        while i < pixels.count {
            let d = Double(pixels[i]) - mean
            varSum += d * d
            i += step
        }
        let stdDev = sqrt(varSum / Double(count))
        return stdDev < 4.0
    }

    /// Returns true if the frame is effectively blank or an occluded black video canvas
    /// (e.g. browser/Zoom window hidden behind another app where outer toolbars or tiny
    /// corner overlays remain visible, while the inner slide/video canvas is solid black).
    func isBlankOrBlackCanvas() -> Bool {
        if isMostlyUniform() {
            return true
        }

        let w = Self.width
        let tw = Self.tileWidth
        let th = Self.tileHeight
        let tilePixels = Double(tw * th)

        // Inspect core slide canvas (rows 2...7, cols 1...14 -> 84 tiles),
        // excluding top browser/Zoom chrome and outer window borders.
        let rowStart = 2
        let rowEnd = Self.gridRows - 1 // exclusive -> rows 2..7
        let colStart = 1
        let colEnd = Self.gridCols - 1 // exclusive -> cols 1..14

        struct CoreTileStats {
            let mean: Double
            let isFlat: Bool
        }

        var coreStats: [CoreTileStats] = []
        coreStats.reserveCapacity((rowEnd - rowStart) * (colEnd - colStart))
        var flatMeans: [Double] = []
        flatMeans.reserveCapacity((rowEnd - rowStart) * (colEnd - colStart))

        for row in rowStart..<rowEnd {
            let yStart = row * th
            for col in colStart..<colEnd {
                let xStart = col * tw
                var sum = 0
                var minVal = 255
                var maxVal = 0
                for dy in 0..<th {
                    let base = (yStart + dy) * w + xStart
                    for dx in 0..<tw {
                        let v = Int(pixels[base + dx])
                        sum += v
                        if v < minVal { minVal = v }
                        if v > maxVal { maxVal = v }
                    }
                }
                let mean = Double(sum) / tilePixels
                var varSum = 0.0
                for dy in 0..<th {
                    let base = (yStart + dy) * w + xStart
                    for dx in 0..<tw {
                        let d = Double(pixels[base + dx]) - mean
                        varSum += d * d
                    }
                }
                let stdDev = sqrt(varSum / tilePixels)
                let range = maxVal - minVal
                let isFlat = stdDev < 5.0 || range < 18
                coreStats.append(CoreTileStats(mean: mean, isFlat: isFlat))
                if isFlat {
                    flatMeans.append(mean)
                }
            }
        }

        guard !coreStats.isEmpty else { return true }
        // Require at least 75% of the core canvas to be flat before treating as blank/occluded.
        guard Double(flatMeans.count) / Double(coreStats.count) >= 0.75 else {
            return false
        }

        flatMeans.sort()
        let bgLuma = flatMeans[flatMeans.count / 2]

        var activeCoreTiles = 0
        for stat in coreStats {
            if !stat.isFlat || abs(stat.mean - bgLuma) >= 16.0 {
                activeCoreTiles += 1
            }
        }

        // Completely empty inner canvas (black, white, or solid gray) with zero content tiles.
        if activeCoreTiles == 0 {
            return true
        }

        // Occluded dark/black video canvas (e.g., Chromium/Zoom WebRTC surface suspended when
        // window is covered or moved to Picture-in-Picture) with up to 5 tiny overlay tiles
        // (~6% of the 84-tile core area: floating reactions, mute badge, etc.).
        if bgLuma <= 28.0 && activeCoreTiles <= 5 {
            return true
        }

        return false
    }

    /// Computes weighted changed-tile ratio between two fingerprints while ignoring dynamically masked tiles.
    static func computeChangedRatio(
        current: SlideFrameFingerprint,
        reference: SlideFrameFingerprint,
        mask: [Bool],
        sensitivity: AutoSlideSensitivity
    ) -> Double {
        let diffs = current.tileDiffs(against: reference)
        let madThreshold = sensitivity.tileMADThreshold
        let strokeThreshold = sensitivity.tileStrokePixelRatioThreshold
        var totalWeight = 0.0
        var changedWeight = 0.0
        for i in 0..<tileCount where !mask[i] {
            let w = tileWeight(for: i)
            totalWeight += w
            if diffs[i].mad >= madThreshold || diffs[i].strokePixelRatio >= strokeThreshold {
                changedWeight += w
            }
        }
        guard totalWeight > 0 else { return 0 }
        return changedWeight / totalWeight
    }

    /// Strict revisit thresholds that are always strictly below `sensitivity.changedTileRatioThreshold`
    /// so real slide changes on the same template/background are never swallowed as revisits.
    static func revisitThresholds(for sensitivity: AutoSlideSensitivity) -> (nearIdentical: Double, strict: Double, strongHash: Double) {
        let nearIdentical = min(0.02, sensitivity.changedTileRatioThreshold * 0.25)
        let strict = min(0.04, sensitivity.changedTileRatioThreshold * 0.40)
        let strongHash = min(0.075, sensitivity.changedTileRatioThreshold * 0.65)
        return (nearIdentical, strict, strongHash)
    }

    /// Minimum cooldown between consecutive unique captures (bypassed on major full-slide flips).
    static func minCooldownSeconds(for sensitivity: AutoSlideSensitivity) -> TimeInterval {
        switch sensitivity {
        case .conservative: return 4.0
        case .balanced: return 2.5
        case .sensitive: return 1.5
        }
    }

    /// Required consecutive settled ticks before committing a candidate slide.
    /// Allows a clean, rock-steady major full-slide flip (`frameMotionRatio < 0.06`) to commit
    /// after 1 settled tick so fast presenter transitions (< 4s) are not missed.
    static func requiredStableTicks(
        for sensitivity: AutoSlideSensitivity,
        isMajorSlideFlip: Bool,
        frameMotionRatio: Double
    ) -> Int {
        if isMajorSlideFlip && frameMotionRatio < 0.06 {
            return 1
        }
        return sensitivity.stableTicksRequired
    }

    /// Returns true if a frame should be considered a revisit of `reference` under `sensitivity`.
    static func isRevisitMatch(
        hamming: Int,
        changedRatio: Double,
        sensitivity: AutoSlideSensitivity
    ) -> Bool {
        let t = revisitThresholds(for: sensitivity)
        return (hamming <= 2 && changedRatio < t.strongHash)
            || (hamming <= 4 && changedRatio < t.strict)
            || changedRatio < t.nearIdentical
    }

    /// Off-main-actor helper that finds the closest matching previously committed slide.
    /// Pre-filters older slides by dHash distance (`<= 12`) while always checking the 5 most recent slides.
    static func findBestRevisitMatch(
        fingerprint: SlideFrameFingerprint,
        committed: [(slideID: UUID, fingerprint: SlideFrameFingerprint)],
        mask: [Bool],
        sensitivity: AutoSlideSensitivity
    ) -> (slideID: UUID, hamming: Int, ratio: Double)? {
        var bestMatch: (slideID: UUID, hamming: Int, ratio: Double)? = nil
        for (offset, entry) in committed.reversed().enumerated() {
            let hamming = hammingDistance(fingerprint.dHash, entry.fingerprint.dHash)
            if offset >= 5 && hamming > 12 {
                continue
            }
            let ratio = computeChangedRatio(
                current: fingerprint,
                reference: entry.fingerprint,
                mask: mask,
                sensitivity: sensitivity
            )
            if isRevisitMatch(hamming: hamming, changedRatio: ratio, sensitivity: sensitivity) {
                if let currentBest = bestMatch {
                    if ratio < currentBest.ratio || (abs(ratio - currentBest.ratio) < 0.005 && hamming < currentBest.hamming) {
                        bestMatch = (entry.slideID, hamming, ratio)
                    }
                } else {
                    bestMatch = (entry.slideID, hamming, ratio)
                }
            }
        }
        return bestMatch
    }

    static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }
}

enum AutoSlideMonitorHealth: Equatable {
    case idle
    case watching
    case hiddenOrBlank
    case needsWindow
    case paused
}

/// Automatically detects unique presentation slides during meeting recordings using:
/// 1. Low-resolution ScreenCaptureKit sampling (1-5s interval)
/// 2. 12x8 Grid/Tile-based diffing
/// 3. Dynamic motion masking (automatically ignores moving PiP speaker boxes, timers, waveforms)
/// 4. Stability debounce (waits for slide transitions/animations to settle)
/// 5. 64-bit dHash + tile similarity deduplication (reuses existing slide when presenter goes back)
@MainActor
final class AutoSlideCaptureService: ObservableObject {
    static let shared = AutoSlideCaptureService()

    @Published var isRunning: Bool = false
    @Published var isPaused: Bool = false
    @Published var autoCapturedCount: Int = 0
    @Published var revisitedCount: Int = 0
    @Published var maskedTileCount: Int = 0
    @Published var lastStatusNote: String = ""
    @Published var monitorHealth: AutoSlideMonitorHealth = .idle
    @Published var livePreviewImage: NSImage? = nil

    private var loopTask: Task<Void, Never>?
    private var prevFrame: SlideFrameFingerprint?
    private var lastCommittedFrame: SlideFrameFingerprint?
    private var lastCommittedTimestamp: TimeInterval?
    private var lastActiveSlideID: UUID?
    private var committedFingerprints: [(slideID: UUID, fingerprint: SlideFrameFingerprint)] = []

    /// Rolling 8-tick motion bitmask per tile. Tiles moving in >= 4 of the last 8 ticks are masked out.
    private var tileMotionHistory: [UInt8] = Array(repeating: 0, count: SlideFrameFingerprint.tileCount)
    private var candidateStableTicks: Int = 0
    private var consecutivePendingChangeTicks: Int = 0
    private var ticksObserved: Int = 0
    private var isSkippingBlankFrame: Bool = false

    private init() {}

    func start(
        timestampProvider: @escaping @MainActor () -> TimeInterval,
        store: WipaStore,
        systemCapture: SystemMeetingCaptureService
    ) {
        stop()

        guard systemCapture.isScreenCaptureAuthorized else {
            lastStatusNote = L10n.t("ต้องเปิดสิทธิ์บันทึกหน้าจอก่อนใช้เก็บสไลด์อัตโนมัติ", "Screen recording permission required for Auto Slide")
            return
        }

        resetInternalState()
        isRunning = true
        isPaused = false
        monitorHealth = .watching
        lastStatusNote = L10n.t("กำลังตรวจจับสไลด์อัตโนมัติ...", "Auto-detecting slides...")
        WipaLogger.shared.info("AutoSlide", "Started auto slide capture (interval=\(store.settings.autoSlideIntervalSeconds)s, sensitivity=\(store.settings.autoSlideSensitivity.rawValue))")

        loopTask = Task { [weak self] in
            // Short initial settle before first sample
            try? await Task.sleep(nanoseconds: 900_000_000)
            while !Task.isCancelled {
                guard let self else { break }
                if !self.isPaused && !systemCapture.isCapturingSlide {
                    await self.evaluateTick(
                        timestamp: timestampProvider(),
                        store: store,
                        systemCapture: systemCapture
                    )
                }
                let interval = max(1.0, min(5.0, store.settings.autoSlideIntervalSeconds))
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        if paused {
            candidateStableTicks = 0
            if isRunning {
                monitorHealth = .paused
            }
        } else if isRunning {
            monitorHealth = .watching
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        if isRunning {
            WipaLogger.shared.info("AutoSlide", "Stopped auto slide capture (unique=\(autoCapturedCount), revisits=\(revisitedCount))")
        }
        isRunning = false
        isPaused = false
        resetInternalState()
    }

    /// Keeps auto-capture deduplication in sync when the user manually captures a slide.
    func registerManualSlide(_ snapshot: MeetingSlideSnapshot, cgImage: CGImage?) {
        guard isRunning, let cgImage else { return }
        lastCommittedTimestamp = snapshot.timestamp
        candidateStableTicks = 0
        consecutivePendingChangeTicks = 0
        Task.detached(priority: .utility) {
            guard let fp = SlideFrameFingerprint.from(cgImage: cgImage) else { return }
            await MainActor.run { [weak self] in
                guard let self, self.isRunning else { return }
                self.lastCommittedFrame = fp
                self.lastActiveSlideID = snapshot.id
                self.committedFingerprints.append((slideID: snapshot.id, fingerprint: fp))
                self.candidateStableTicks = 0
                self.consecutivePendingChangeTicks = 0
            }
        }
    }

    /// Resets transient motion-mask & frame-diff state when the user switches target window,
    /// display, or selective crop framing mid-recording so stale masks never block the first slide.
    func notifyCaptureTargetChanged() {
        prevFrame = nil
        tileMotionHistory = Array(repeating: 0, count: SlideFrameFingerprint.tileCount)
        maskedTileCount = 0
        candidateStableTicks = 0
        consecutivePendingChangeTicks = 0
        isSkippingBlankFrame = false
        livePreviewImage = nil
    }

    private func resetInternalState() {
        prevFrame = nil
        lastCommittedFrame = nil
        lastCommittedTimestamp = nil
        lastActiveSlideID = nil
        committedFingerprints = []
        tileMotionHistory = Array(repeating: 0, count: SlideFrameFingerprint.tileCount)
        candidateStableTicks = 0
        consecutivePendingChangeTicks = 0
        ticksObserved = 0
        isSkippingBlankFrame = false
        autoCapturedCount = 0
        revisitedCount = 0
        maskedTileCount = 0
        lastStatusNote = ""
        monitorHealth = .idle
        livePreviewImage = nil
    }

    private func evaluateTick(
        timestamp: TimeInterval,
        store: WipaStore,
        systemCapture: SystemMeetingCaptureService
    ) async {
        // Resolve effective capture mode (cropRegion falls back to selectedWindow or fullScreen for unattended sampling)
        let configuredMode = store.settings.slideCaptureMode
        let effectiveMode: SlideCaptureMode = {
            if configuredMode == .cropRegion {
                return systemCapture.selectedWindowID != nil ? .selectedWindow : .fullScreen
            }
            return configuredMode
        }()

        // When configured for Selected Window, wait until the user picks a target window
        // instead of falling back to an unrelated system popup (e.g. storeuid).
        if effectiveMode == .selectedWindow && systemCapture.selectedWindowID == nil {
            monitorHealth = .needsWindow
            livePreviewImage = nil
            lastStatusNote = L10n.t("รอเลือกหน้าต่างสำหรับเก็บสไลด์อัตโนมัติ...", "Waiting for window selection for Auto Slide...")
            return
        }

        let sampleCG: CGImage
        switch await systemCapture.captureLowResSampleOutcome(
            mode: effectiveMode,
            windowID: systemCapture.selectedWindowID
        ) {
        case .frame(let img):
            sampleCG = img
        case .windowTemporarilyUnavailable:
            candidateStableTicks = 0
            consecutivePendingChangeTicks = 0
            monitorHealth = .hiddenOrBlank
            isSkippingBlankFrame = true
            lastStatusNote = L10n.t(
                "หน้าต่างถูกย่อหรืออยู่หน้าจออื่น — รอจนกว่าจะกลับมา",
                "Window is minimized or on another Space — waiting"
            )
            return
        case .windowClosedOrMissing:
            if effectiveMode == .selectedWindow {
                monitorHealth = .needsWindow
                livePreviewImage = nil
                lastStatusNote = L10n.t(
                    "ไม่พบหน้าต่างที่เลือกไว้ (อาจถูกปิด) — กรุณาเลือกหน้าต่างใหม่",
                    "Selected window closed or unavailable — pick another window"
                )
            }
            return
        }

        // Reuse the already-captured low-res sample as the live monitor preview (zero extra GPU/SCKit calls)
        livePreviewImage = NSImage(
            cgImage: sampleCG,
            size: NSSize(width: sampleCG.width, height: sampleCG.height)
        )

        let prevSnapshot = prevFrame
        let lastCommittedSnapshot = lastCommittedFrame
        let prevHistory = tileMotionHistory
        let sensitivity = store.settings.autoSlideSensitivity

        // Compute fingerprint, blank-frame check, tile motion mask, and change ratio off MainActor
        let analysis: (
            current: SlideFrameFingerprint,
            isBlank: Bool,
            updatedHistory: [UInt8],
            activeMask: [Bool],
            maskedCount: Int,
            frameMotionRatio: Double,
            changedRatio: Double
        )? = await Task.detached(priority: .utility) {
            guard let current = SlideFrameFingerprint.from(cgImage: sampleCG) else { return nil }
            if current.isBlankOrBlackCanvas() {
                return (current, true, prevHistory, [Bool](repeating: false, count: SlideFrameFingerprint.tileCount), 0, 0.0, 0.0)
            }

            var history = prevHistory
            var activeMask = [Bool](repeating: false, count: SlideFrameFingerprint.tileCount)
            var maskedCount = 0
            var frameMotionRatio = 0.0

            if let prev = prevSnapshot {
                let prevDiffs = current.tileDiffs(against: prev)
                for i in 0..<SlideFrameFingerprint.tileCount {
                    let moved = prevDiffs[i].mad > 10.0 || prevDiffs[i].strokePixelRatio > 0.04
                    history[i] = (history[i] &<< 1) | (moved ? 1 : 0)
                }

                // Tiles moving in >= 4 of the last 8 ticks are dynamically masked out (catches intermittent PiP/captions)
                for i in 0..<SlideFrameFingerprint.tileCount {
                    if history[i].nonzeroBitCount >= 4 {
                        activeMask[i] = true
                        maskedCount += 1
                    }
                }

                // Safety guard: if >65% of the screen is constantly moving (e.g., full-screen video),
                // do not mask everything — instead treat as unstable motion and wait for it to settle.
                if maskedCount > Int(Double(SlideFrameFingerprint.tileCount) * 0.65) {
                    activeMask = [Bool](repeating: false, count: SlideFrameFingerprint.tileCount)
                    maskedCount = 0
                }

                // Check stability across unmasked tiles (weighted toward inner slide content)
                var unmaskedWeight = 0.0
                var movingWeight = 0.0
                for i in 0..<SlideFrameFingerprint.tileCount where !activeMask[i] {
                    let w = SlideFrameFingerprint.tileWeight(for: i)
                    unmaskedWeight += w
                    if prevDiffs[i].mad > 10.0 || prevDiffs[i].strokePixelRatio > 0.04 {
                        movingWeight += w
                    }
                }
                frameMotionRatio = unmaskedWeight > 0 ? (movingWeight / unmaskedWeight) : 1.0
            }

            let changedRatio: Double
            if let lastCommitted = lastCommittedSnapshot {
                changedRatio = SlideFrameFingerprint.computeChangedRatio(
                    current: current,
                    reference: lastCommitted,
                    mask: activeMask,
                    sensitivity: sensitivity
                )
            } else {
                changedRatio = 0.0
            }

            return (current, false, history, activeMask, maskedCount, frameMotionRatio, changedRatio)
        }.value

        guard let analysis else { return }

        if analysis.isBlank {
            candidateStableTicks = 0
            consecutivePendingChangeTicks = 0
            monitorHealth = .hiddenOrBlank
            let isWindowHidden = effectiveMode == .selectedWindow && systemCapture.selectedWindowVisibilityState() != .visible
            if !isSkippingBlankFrame {
                WipaLogger.shared.info("AutoSlide", "Skipping blank/occluded frame (windowHidden=\(isWindowHidden))")
            }
            isSkippingBlankFrame = true
            lastStatusNote = isWindowHidden
                ? L10n.t("หน้าต่างที่เลือกถูกบังหรืออยู่หน้าจออื่น — ข้ามภาพว่าง", "Selected window is hidden or on another Space — skipping blank frame")
                : L10n.t("ข้ามหน้าจอว่าง/สีดำ...", "Skipping blank/black frame...")
            return
        }

        monitorHealth = .watching
        if isSkippingBlankFrame {
            isSkippingBlankFrame = false
            lastStatusNote = autoCapturedCount > 0
                ? L10n.t("เก็บสไลด์อัตโนมัติแล้ว \(autoCapturedCount) หน้า", "Auto-captured \(autoCapturedCount) slides")
                : L10n.t("กำลังตรวจจับสไลด์อัตโนมัติ...", "Auto-detecting slides...")
        }

        let current = analysis.current
        let activeMask = analysis.activeMask
        let frameMotionRatio = analysis.frameMotionRatio
        let changedRatio = analysis.changedRatio

        ticksObserved += 1
        tileMotionHistory = analysis.updatedHistory
        maskedTileCount = analysis.maskedCount
        prevFrame = current

        // 1. First slide capture once frame is non-blank and reasonably settled
        if lastCommittedFrame == nil {
            guard ticksObserved >= 2, frameMotionRatio < 0.12 else { return }
            await commitSlide(
                fingerprint: current,
                timestamp: timestamp,
                mode: effectiveMode,
                store: store,
                systemCapture: systemCapture,
                activeMask: activeMask,
                sensitivity: sensitivity
            )
            return
        }

        // 2. Compare current frame against last committed slide (ignoring masked PiP/timer tiles)
        let isChanged = changedRatio >= sensitivity.changedTileRatioThreshold
        let isMajorSlideFlip = changedRatio >= max(0.35, sensitivity.changedTileRatioThreshold * 2.5)

        if !isChanged {
            candidateStableTicks = 0
            consecutivePendingChangeTicks = 0
            return
        }

        consecutivePendingChangeTicks += 1

        // Wait if unmasked slide area is actively animating/scrolling/transitioning.
        // Allow up to 12% minor background motion (e.g. unmasked speaker/captions), and if a clear
        // slide change persists for 3+ ticks with moderate motion (<20%), don't starve forever.
        if frameMotionRatio >= 0.20 || (frameMotionRatio >= 0.12 && consecutivePendingChangeTicks < 3) {
            candidateStableTicks = 0
            return
        }

        candidateStableTicks += 1
        let neededStableTicks = SlideFrameFingerprint.requiredStableTicks(
            for: sensitivity,
            isMajorSlideFlip: isMajorSlideFlip,
            frameMotionRatio: frameMotionRatio
        )
        guard candidateStableTicks >= neededStableTicks else {
            return
        }

        // Enforce minimum cooldown between consecutive unique captures (checked AFTER stability accumulates
        // so slides don't pay cooldown + settle penalty; bypassed on clear full-slide flips).
        if !isMajorSlideFlip,
           let lastTS = lastCommittedTimestamp,
           (timestamp - lastTS) < SlideFrameFingerprint.minCooldownSeconds(for: sensitivity) {
            return
        }

        candidateStableTicks = 0
        consecutivePendingChangeTicks = 0
        await commitSlide(
            fingerprint: current,
            timestamp: timestamp,
            mode: effectiveMode,
            store: store,
            systemCapture: systemCapture,
            activeMask: activeMask,
            sensitivity: sensitivity
        )
    }

    private func commitSlide(
        fingerprint: SlideFrameFingerprint,
        timestamp: TimeInterval,
        mode: SlideCaptureMode,
        store: WipaStore,
        systemCapture: SystemMeetingCaptureService,
        activeMask: [Bool],
        sensitivity: AutoSlideSensitivity
    ) async {
        // 1. Strict best-match deduplication off MainActor: check if presenter truly returned to an already-captured slide.
        // Never overwrite `lastCommittedFrame` when rejecting active-slide noise to prevent boiled-frog drift.
        let activeIDSnapshot = lastActiveSlideID
        let committedSnapshot = committedFingerprints

        let dedupResult: (stillActive: Bool, bestMatch: (slideID: UUID, hamming: Int, ratio: Double)?) = await Task.detached(priority: .utility) {
            if let activeID = activeIDSnapshot,
               let activeEntry = committedSnapshot.last(where: { $0.slideID == activeID }) {
                let activeHamming = SlideFrameFingerprint.hammingDistance(fingerprint.dHash, activeEntry.fingerprint.dHash)
                let activeRatio = SlideFrameFingerprint.computeChangedRatio(
                    current: fingerprint,
                    reference: activeEntry.fingerprint,
                    mask: activeMask,
                    sensitivity: sensitivity
                )
                if SlideFrameFingerprint.isRevisitMatch(hamming: activeHamming, changedRatio: activeRatio, sensitivity: sensitivity) {
                    return (true, nil)
                }
            }

            let match = SlideFrameFingerprint.findBestRevisitMatch(
                fingerprint: fingerprint,
                committed: committedSnapshot,
                mask: activeMask,
                sensitivity: sensitivity
            )
            return (false, match)
        }.value

        if dedupResult.stillActive {
            return
        }

        if let match = dedupResult.bestMatch {
            if lastActiveSlideID != match.slideID {
                systemCapture.registerSlideRevisit(slideID: match.slideID, timestamp: timestamp)
                lastActiveSlideID = match.slideID
                if let matchedEntry = committedFingerprints.last(where: { $0.slideID == match.slideID }) {
                    lastCommittedFrame = matchedEntry.fingerprint
                } else {
                    lastCommittedFrame = fingerprint
                }
                lastCommittedTimestamp = timestamp
                revisitedCount += 1
                lastStatusNote = L10n.t("พบสไลด์ซ้ำหน้าเดิม (ผูกเวลาเพิ่มโดยไม่เซฟซ้ำ)", "Matched previous slide (linked timestamp)")
                WipaLogger.shared.info("AutoSlide", "Revisited existing slide \(match.slideID) at \(String(format: "%.1f", timestamp))s (hamming=\(match.hamming), ratio=\(String(format: "%.2f", match.ratio)))")
            }
            return
        }

        // 2. Brand new unique slide — capture full resolution & save compact JPEG
        if let snapshot = await systemCapture.captureAutoSlideFullRes(
            timestamp: timestamp,
            store: store,
            mode: mode,
            windowID: systemCapture.selectedWindowID,
            perceptualHash: fingerprint.dHash
        ) {
            committedFingerprints.append((slideID: snapshot.id, fingerprint: fingerprint))
            lastCommittedFrame = fingerprint
            lastCommittedTimestamp = timestamp
            lastActiveSlideID = snapshot.id
            autoCapturedCount += 1
            lastStatusNote = L10n.t("เก็บสไลด์อัตโนมัติแล้ว \(autoCapturedCount) หน้า", "Auto-captured \(autoCapturedCount) slides")
            WipaLogger.shared.info("AutoSlide", "Auto-captured unique slide #\(autoCapturedCount) at \(String(format: "%.1f", timestamp))s (maskedTiles=\(maskedTileCount))")
        }
    }
}
