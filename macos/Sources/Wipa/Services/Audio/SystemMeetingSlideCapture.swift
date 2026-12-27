import Foundation
import AppKit
import ScreenCaptureKit
import CoreGraphics

extension SystemMeetingCaptureService {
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
                    selectedWindowAppName = match.appName
                    selectedWindowBundleID = match.bundleIdentifier
                } else if let sameApp = options.first(where: { opt in
                    (!selectedWindowBundleID.isEmpty && opt.bundleIdentifier == selectedWindowBundleID)
                        || (!selectedWindowAppName.isEmpty && opt.appName == selectedWindowAppName)
                }) {
                    selectedWindowID = sameApp.id
                    selectedWindowLabel = sameApp.displayLabel
                    selectedWindowAppName = sameApp.appName
                    selectedWindowBundleID = sameApp.bundleIdentifier
                    WipaLogger.shared.info("Slide", "Re-bound selected window to \(sameApp.displayLabel) (id=\(sameApp.id))")
                } else {
                    selectedWindowID = nil
                    selectedWindowLabel = ""
                    selectedWindowAppName = ""
                    selectedWindowBundleID = ""
                }
            }
        } catch {
            WipaLogger.shared.warning("Slide", "Failed to enumerate windows: \(error.localizedDescription)")
        }
    }

    func selectWindow(_ option: CapturableWindowOption?) {
        selectedWindowID = option?.id
        selectedWindowLabel = option?.displayLabel ?? ""
        selectedWindowAppName = option?.appName ?? ""
        selectedWindowBundleID = option?.bundleIdentifier ?? ""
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

    func toggleSlideStar(_ slideID: UUID) {
        guard let idx = capturedSlides.firstIndex(where: { $0.id == slideID }) else { return }
        let next = !capturedSlides[idx].isStarred
        setSlideStarred(slideID, isStarred: next, syncHighlight: true)
    }

    func setSlideStarred(_ slideID: UUID, isStarred: Bool, syncHighlight: Bool = true) {
        guard let idx = capturedSlides.firstIndex(where: { $0.id == slideID }) else { return }
        capturedSlides[idx].isStarred = isStarred
        if latestSlidePreview?.id == slideID {
            latestSlidePreview = capturedSlides[idx]
        }
        guard syncHighlight else { return }
        let ts = capturedSlides[idx].timestamp
        if isStarred {
            if !highlightTimestamps.contains(where: { abs($0 - ts) < 0.5 }) {
                highlightTimestamps.append(ts)
                highlightTimestamps.sort()
            }
        } else {
            highlightTimestamps.removeAll { abs($0 - ts) < 0.5 }
        }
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
                // If the selected app recreated its window (e.g. Zoom screen-share or Keynote/PowerPoint slideshow),
                // seamlessly re-bind to the largest on-screen window of the same app.
                if !selectedWindowBundleID.isEmpty || !selectedWindowAppName.isEmpty {
                    let sameAppCandidates = content.windows.filter { win in
                        guard let app = win.owningApplication, app.processID != ownPID else { return false }
                        guard win.isOnScreen, win.frame.width >= 300, win.frame.height >= 200 else { return false }
                        let bundleMatches = !selectedWindowBundleID.isEmpty && app.bundleIdentifier == selectedWindowBundleID
                        let nameMatches = !selectedWindowAppName.isEmpty && app.applicationName == selectedWindowAppName
                        return bundleMatches || nameMatches
                    }
                    if let best = sameAppCandidates.max(by: { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }) {
                        selectedWindowID = best.windowID
                        let appName = best.owningApplication?.applicationName ?? selectedWindowAppName
                        let title = (best.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        selectedWindowLabel = title.isEmpty ? appName : "\(appName) — \(title)"
                        WipaLogger.shared.info("Slide", "Auto-rebound missing window to same app: \(selectedWindowLabel) (id=\(best.windowID))")
                        return best
                    }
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
}
