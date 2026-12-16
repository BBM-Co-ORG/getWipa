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
        var grid = [Int](repeating: 0, count: cols * rows)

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
                grid[r * cols + c] = count > 0 ? (sum / count) : 0
            }
        }

        var hash: UInt64 = 0
        var bit: UInt64 = 1
        for r in 0..<rows {
            for c in 0..<8 {
                if grid[r * cols + c] > grid[r * cols + c + 1] {
                    hash |= bit
                }
                bit &<<= 1
            }
        }
        return hash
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

    static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }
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

    private var loopTask: Task<Void, Never>?
    private var prevFrame: SlideFrameFingerprint?
    private var lastCommittedFrame: SlideFrameFingerprint?
    private var lastCommittedTimestamp: TimeInterval?
    private var lastActiveSlideID: UUID?
    private var committedFingerprints: [(slideID: UUID, fingerprint: SlideFrameFingerprint)] = []

    /// Rolling 8-tick motion bitmask per tile. Tiles moving in >= 5 of the last 8 ticks are masked out.
    private var tileMotionHistory: [UInt8] = Array(repeating: 0, count: SlideFrameFingerprint.tileCount)
    private var candidateStableTicks: Int = 0
    private var ticksObserved: Int = 0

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
        Task.detached(priority: .utility) {
            guard let fp = SlideFrameFingerprint.from(cgImage: cgImage) else { return }
            await MainActor.run { [weak self] in
                guard let self, self.isRunning else { return }
                self.lastCommittedFrame = fp
                self.lastActiveSlideID = snapshot.id
                self.committedFingerprints.append((slideID: snapshot.id, fingerprint: fp))
                self.candidateStableTicks = 0
            }
        }
    }

    private func resetInternalState() {
        prevFrame = nil
        lastCommittedFrame = nil
        lastCommittedTimestamp = nil
        lastActiveSlideID = nil
        committedFingerprints = []
        tileMotionHistory = Array(repeating: 0, count: SlideFrameFingerprint.tileCount)
        candidateStableTicks = 0
        ticksObserved = 0
        autoCapturedCount = 0
        revisitedCount = 0
        maskedTileCount = 0
        lastStatusNote = ""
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
            lastStatusNote = L10n.t("รอเลือกหน้าต่างสำหรับเก็บสไลด์อัตโนมัติ...", "Waiting for window selection for Auto Slide...")
            return
        }

        guard let sampleCG = await systemCapture.captureLowResSampleCGImage(
            mode: effectiveMode,
            windowID: systemCapture.selectedWindowID
        ) else {
            return
        }

        guard let current = await Task.detached(priority: .utility, operation: {
            SlideFrameFingerprint.from(cgImage: sampleCG)
        }).value else {
            return
        }

        ticksObserved += 1
        let sensitivity = store.settings.autoSlideSensitivity

        // 1. Update rolling per-tile motion history (identifies PiP webcam, running timer, waveforms)
        var frameMotionRatio: Double = 0.0
        var activeMask = [Bool](repeating: false, count: SlideFrameFingerprint.tileCount)

        if let prev = prevFrame {
            let prevDiffs = current.tileDiffs(against: prev)
            for i in 0..<SlideFrameFingerprint.tileCount {
                let moved = prevDiffs[i].mad > 10.0 || prevDiffs[i].strokePixelRatio > 0.04
                tileMotionHistory[i] = (tileMotionHistory[i] &<< 1) | (moved ? 1 : 0)
            }

            // Tiles moving in >= 5 of the last 8 ticks are dynamically masked out
            var maskedCount = 0
            for i in 0..<SlideFrameFingerprint.tileCount {
                if tileMotionHistory[i].nonzeroBitCount >= 5 {
                    activeMask[i] = true
                    maskedCount += 1
                }
            }

            // Safety guard: if >65% of the screen is constantly moving (e.g., full-screen video),
            // do not mask everything — instead treat as unstable motion and wait for it to settle.
            if maskedCount > Int(Double(SlideFrameFingerprint.tileCount) * 0.65) {
                activeMask = [Bool](repeating: false, count: SlideFrameFingerprint.tileCount)
                maskedTileCount = 0
            } else {
                maskedTileCount = maskedCount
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

        prevFrame = current

        // Wait if unmasked slide area is actively animating/scrolling/transitioning
        if frameMotionRatio >= 0.06 {
            candidateStableTicks = 0
            return
        }

        // 2. First slide capture once frame is non-blank and stable
        if lastCommittedFrame == nil {
            guard ticksObserved >= 2, !current.isMostlyUniform() else { return }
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

        // 3. Compare current stable frame against last committed slide (ignoring masked PiP/timer tiles)
        guard let lastCommitted = lastCommittedFrame else { return }
        let changedRatio = computeChangedRatio(
            current: current,
            reference: lastCommitted,
            mask: activeMask,
            sensitivity: sensitivity
        )

        if changedRatio >= sensitivity.changedTileRatioThreshold {
            // Enforce minimum cooldown between consecutive unique captures to avoid slide flooding during live-coding/scrolling
            let minCooldownSeconds: TimeInterval = {
                switch sensitivity {
                case .conservative: return 10.0
                case .balanced: return 6.0
                case .sensitive: return 3.0
                }
            }()
            if let lastTS = lastCommittedTimestamp, (timestamp - lastTS) < minCooldownSeconds {
                return
            }

            candidateStableTicks += 1
            if candidateStableTicks >= sensitivity.stableTicksRequired {
                candidateStableTicks = 0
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
        } else {
            candidateStableTicks = 0
        }
    }

    private func computeChangedRatio(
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
        for i in 0..<SlideFrameFingerprint.tileCount where !mask[i] {
            let w = SlideFrameFingerprint.tileWeight(for: i)
            totalWeight += w
            if diffs[i].mad >= madThreshold || diffs[i].strokePixelRatio >= strokeThreshold {
                changedWeight += w
            }
        }
        guard totalWeight > 0 else { return 0 }
        return changedWeight / totalWeight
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
        // 1. Strict best-match deduplication: check if presenter truly returned to an already-captured slide.
        // Avoids false-positive revisits on minimalist white slides or thin-stroke whiteboards, and avoids
        // oldest-first ping-pong immediately after manual captures.
        let strictRevisitRatio = min(0.045, sensitivity.changedTileRatioThreshold * 0.35)
        let strongHashRevisitRatio = min(0.18, max(0.12, sensitivity.changedTileRatioThreshold * 1.15))
        let nearIdenticalRatio = 0.025

        // First check if the frame still matches the currently active slide (e.g. Zoom toolbar hid/showed or video scrubber/cursor moved)
        if let activeID = lastActiveSlideID,
           let activeEntry = committedFingerprints.last(where: { $0.slideID == activeID }) {
            let activeHamming = SlideFrameFingerprint.hammingDistance(fingerprint.dHash, activeEntry.fingerprint.dHash)
            let activeRatio = computeChangedRatio(
                current: fingerprint,
                reference: activeEntry.fingerprint,
                mask: activeMask,
                sensitivity: sensitivity
            )
            if (activeHamming <= 2 && activeRatio < strongHashRevisitRatio)
                || (activeHamming <= 4 && activeRatio < strictRevisitRatio)
                || activeRatio < nearIdenticalRatio {
                lastCommittedFrame = fingerprint
                return
            }
        }

        // Scan all committed slides and pick the closest match (not first-match from index 0)
        var bestMatch: (slideID: UUID, hamming: Int, ratio: Double)? = nil
        for entry in committedFingerprints.reversed() {
            let hamming = SlideFrameFingerprint.hammingDistance(fingerprint.dHash, entry.fingerprint.dHash)
            let ratio = computeChangedRatio(
                current: fingerprint,
                reference: entry.fingerprint,
                mask: activeMask,
                sensitivity: sensitivity
            )
            let isMatch = (hamming <= 2 && ratio < strongHashRevisitRatio)
                || (hamming <= 4 && ratio < strictRevisitRatio)
                || ratio < nearIdenticalRatio
            if isMatch {
                if let currentBest = bestMatch {
                    if ratio < currentBest.ratio || (abs(ratio - currentBest.ratio) < 0.005 && hamming < currentBest.hamming) {
                        bestMatch = (entry.slideID, hamming, ratio)
                    }
                } else {
                    bestMatch = (entry.slideID, hamming, ratio)
                }
            }
        }

        if let match = bestMatch {
            if lastActiveSlideID != match.slideID {
                systemCapture.registerSlideRevisit(slideID: match.slideID, timestamp: timestamp)
                lastActiveSlideID = match.slideID
                lastCommittedFrame = fingerprint
                revisitedCount += 1
                lastStatusNote = L10n.t("พบสไลด์ซ้ำหน้าเดิม (ผูกเวลาเพิ่มโดยไม่เซฟซ้ำ)", "Matched previous slide (linked timestamp)")
                WipaLogger.shared.info("AutoSlide", "Revisited existing slide \(match.slideID) at \(String(format: "%.1f", timestamp))s (hamming=\(match.hamming), ratio=\(String(format: "%.2f", match.ratio)))")
            } else {
                lastCommittedFrame = fingerprint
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
