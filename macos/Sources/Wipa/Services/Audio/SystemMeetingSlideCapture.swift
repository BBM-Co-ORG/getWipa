import Foundation
import AppKit
import ScreenCaptureKit
import CoreGraphics

enum TargetWindowVisibility: Equatable {
    case visible
    case occluded
    case offScreen
}

enum LowResSampleOutcome {
    case frame(CGImage)
    case windowTemporarilyUnavailable
    case windowClosedOrMissing
}

extension SystemMeetingCaptureService {
    // MARK: - Window Visibility / Occlusion Detection

    /// Pure geometry helper that classifies whether `targetWindowID` is visible, occluded by
    /// opaque normal-layer windows in front of it, or off-screen (minimized / on another Space).
    /// `windowEntries` must be ordered front-to-back as returned by `CGWindowListCopyWindowInfo`.
    nonisolated static func evaluateWindowVisibility(
        targetWindowID: CGWindowID,
        windowEntries: [(windowID: CGWindowID, layer: Int, alpha: Double, ownerPID: pid_t, bounds: CGRect)],
        ownPID: pid_t
    ) -> TargetWindowVisibility {
        guard let targetIndex = windowEntries.firstIndex(where: { $0.windowID == targetWindowID }) else {
            return .offScreen
        }
        let targetRect = windowEntries[targetIndex].bounds
        guard targetRect.width >= 1, targetRect.height >= 1 else {
            return .offScreen
        }

        let frontRects: [CGRect] = windowEntries[..<targetIndex].compactMap { entry in
            guard entry.ownerPID != ownPID else { return nil }
            guard entry.layer == 0, entry.alpha >= 0.9 else { return nil }
            guard entry.bounds.width >= 1, entry.bounds.height >= 1 else { return nil }
            return entry.bounds
        }

        if frontRects.isEmpty {
            return .visible
        }

        // Sample a 5x5 grid inside the inner content rect (inset 8% X, 12% Y) to detect
        // occlusion by one maximized window or multiple tiled windows.
        let innerRect = targetRect.insetBy(dx: targetRect.width * 0.08, dy: targetRect.height * 0.12)
        guard innerRect.width >= 1, innerRect.height >= 1 else {
            return .visible
        }

        let gridSteps = 5
        var coveredPoints = 0
        for row in 0..<gridSteps {
            let fy = (Double(row) + 0.5) / Double(gridSteps)
            let py = innerRect.minY + innerRect.height * fy
            for col in 0..<gridSteps {
                let fx = (Double(col) + 0.5) / Double(gridSteps)
                let px = innerRect.minX + innerRect.width * fx
                let pt = CGPoint(x: px, y: py)
                if frontRects.contains(where: { $0.contains(pt) }) {
                    coveredPoints += 1
                }
            }
        }

        // >= 88% of inner content area covered by opaque windows in front -> occluded
        return coveredPoints >= 22 ? .occluded : .visible
    }

    func windowVisibilityState(for windowID: UInt32?) -> TargetWindowVisibility {
        guard let windowID else { return .offScreen }
        guard let rawList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] else {
            return .visible
        }
        let entries: [(windowID: CGWindowID, layer: Int, alpha: Double, ownerPID: pid_t, bounds: CGRect)] = rawList.compactMap { dict in
            guard let num = dict[kCGWindowNumber] as? NSNumber else { return nil }
            let layer = (dict[kCGWindowLayer] as? NSNumber)?.intValue ?? 0
            let alpha = (dict[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1.0
            let pid = (dict[kCGWindowOwnerPID] as? NSNumber)?.int32Value ?? 0
            var bounds = CGRect.zero
            if let boundsDict = dict[kCGWindowBounds] as? NSDictionary {
                bounds = CGRect(dictionaryRepresentation: boundsDict) ?? .zero
            }
            return (CGWindowID(num.uint32Value), layer, alpha, pid_t(pid), bounds)
        }
        return Self.evaluateWindowVisibility(
            targetWindowID: CGWindowID(windowID),
            windowEntries: entries,
            ownPID: ProcessInfo.processInfo.processIdentifier
        )
    }

    func selectedWindowVisibilityState() -> TargetWindowVisibility {
        windowVisibilityState(for: selectedWindowID)
    }

    nonisolated static func isBrowserApp(appName: String, bundleID: String) -> Bool {
        let browserBundlePrefixes = [
            "com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser",
            "com.microsoft.edgemac", "org.mozilla.firefox", "com.brave.Browser",
            "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "org.chromium.Chromium",
            "com.kagi.kagimacOS", "company.thebrowser.dia"
        ]
        let browserAppNames: Set<String> = [
            "Google Chrome", "Safari", "Arc", "Microsoft Edge", "Firefox",
            "Brave Browser", "Opera", "Vivaldi", "Chromium", "Orion", "Dia"
        ]
        return browserAppNames.contains(appName)
            || browserBundlePrefixes.contains(where: { bundleID.hasPrefix($0) })
    }

    /// Resolves the normalized crop rect for the active selective framing mode.
    nonisolated static func effectiveCropRect(
        framing: SlideWindowFraming,
        lockedCropRect: NormalizedCropRect?,
        isBrowser: Bool
    ) -> NormalizedCropRect? {
        switch framing {
        case .fullWindow:
            return nil
        case .hideBrowserChrome:
            // Trim top 12% browser tab/address/bookmarks chrome while keeping the full app viewport
            return isBrowser ? NormalizedCropRect(x: 0.0, y: 0.12, width: 1.0, height: 0.88) : nil
        case .lockedRegion:
            return lockedCropRect?.clamped()
        }
    }

    nonisolated static func applyCropIfNeeded(_ cgImage: CGImage, cropRect: NormalizedCropRect?) -> CGImage {
        guard let cropRect else { return cgImage }
        let pxRect = cropRect.pixelRect(in: cgImage.width, imageHeight: cgImage.height)
        guard let cropped = cgImage.cropping(to: pxRect) else { return cgImage }
        return cropped
    }

    /// Resolves the display backing scale factor for a Quartz top-left frame, preventing
    /// Retina/non-Retina resolution drift when keyboard focus moves between monitors.
    private func backingScaleFactor(for quartzFrame: CGRect) -> Double {
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first(where: { $0.frame.origin == .zero })?.frame.height ?? screens.first?.frame.height else {
            return Double(NSScreen.main?.backingScaleFactor ?? 2.0)
        }
        let cocoaCenter = CGPoint(
            x: quartzFrame.midX,
            y: primaryHeight - quartzFrame.midY
        )
        if let matched = screens.first(where: { $0.frame.contains(cocoaCenter) }) {
            return Double(matched.backingScaleFactor)
        }
        return Double(NSScreen.main?.backingScaleFactor ?? 2.0)
    }

    /// Conservative, title-aware re-bind selector used ONLY when the user's selected window ID
    /// no longer exists at all (e.g., closed/recreated). Prevents silently hijacking an unrelated
    /// browser window (like Gmail/Docs) when the user switches Spaces or closes a meeting tab.
    nonisolated static func selectSafeRebindCandidate(
        previousAppName: String,
        previousBundleID: String,
        previousTitle: String,
        candidates: [CapturableWindowOption]
    ) -> CapturableWindowOption? {
        guard !previousBundleID.isEmpty || !previousAppName.isEmpty else { return nil }
        let sameApp = candidates.filter { opt in
            let bundleMatch = !previousBundleID.isEmpty && opt.bundleIdentifier == previousBundleID
            let nameMatch = !previousAppName.isEmpty && opt.appName == previousAppName
            return bundleMatch || nameMatch
        }
        guard !sameApp.isEmpty else { return nil }

        let isBrowser = isBrowserApp(appName: previousAppName, bundleID: previousBundleID)

        let normalizedPrevTitle = previousTitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 1. Exact title match (strongest signal across all apps, including multi-window browsers)
        if !normalizedPrevTitle.isEmpty,
           let exactTitle = sameApp.first(where: {
               $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normalizedPrevTitle
           }) {
            return exactTitle
        }

        // 2. Shared meaningful title token (e.g. "zoom", "meet", "teams", slide deck name)
        if !normalizedPrevTitle.isEmpty {
            let stopWords: Set<String> = [
                "google", "chrome", "safari", "arc", "edge", "firefox", "brave", "window", "new", "tab", "the", "and", "for", "with"
            ]
            let prevTokens = Set(
                normalizedPrevTitle
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { $0.count >= 3 && !stopWords.contains($0) }
            )
            if !prevTokens.isEmpty {
                let scored: [(opt: CapturableWindowOption, overlap: Int)] = sameApp.compactMap { opt in
                    let candTokens = Set(
                        opt.title.lowercased()
                            .components(separatedBy: CharacterSet.alphanumerics.inverted)
                            .filter { $0.count >= 3 && !stopWords.contains($0) }
                    )
                    let overlap = prevTokens.intersection(candTokens).count
                    return overlap > 0 ? (opt, overlap) : nil
                }
                if let best = scored.max(by: { lhs, rhs in
                    if lhs.overlap != rhs.overlap { return lhs.overlap < rhs.overlap }
                    return (lhs.opt.width * lhs.opt.height) < (rhs.opt.width * rhs.opt.height)
                }) {
                    return best.opt
                }
            }
        }

        // 3. For browsers, NEVER guess an unrelated browser window when title does not match.
        if isBrowser {
            return nil
        }

        // 4. For dedicated single-purpose/meeting/presentation apps (Zoom, Teams, Keynote, PowerPoint),
        //    if there is only one window of that app left (e.g., lobby -> meeting room transition), re-bind safely.
        if sameApp.count == 1 {
            return sameApp[0]
        }

        return nil
    }

    // MARK: - Slide / Screen Snapshot Capture

    func refreshAvailableWindows() async {
        refreshPermissionStatus()
        guard isScreenCaptureAuthorized else {
            availableWindows = []
            return
        }
        do {
            // Query with onScreenWindowsOnly: false so we can tell the difference between
            // a selected window that is temporarily on another Space vs. genuinely closed.
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let ignoredApps: Set<String> = [
                "Window Server", "WindowManager", "Dock", "Control Center", "Notification Center",
                "SystemUIServer", "Wallpaper", "Spotlight", "UniversalControl"
            ]

            let allNormalWindows: [(win: SCWindow, option: CapturableWindowOption)] = content.windows.compactMap { win in
                guard let app = win.owningApplication else { return nil }
                guard app.processID != ownPID else { return nil }
                guard win.windowLayer == 0 else { return nil }
                let appName = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !appName.isEmpty, !ignoredApps.contains(appName) else { return nil }
                guard win.frame.width >= 200, win.frame.height >= 120 else { return nil }
                let title = (win.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let option = CapturableWindowOption(
                    id: win.windowID,
                    appName: appName,
                    title: title,
                    processID: app.processID,
                    bundleIdentifier: app.bundleIdentifier,
                    width: Int(win.frame.width.rounded()),
                    height: Int(win.frame.height.rounded())
                )
                return (win, option)
            }

            let rawOptions: [CapturableWindowOption] = allNormalWindows
                .filter { $0.win.isOnScreen }
                .map(\.option)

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

            // Enumerate connected displays for multi-monitor Full Screen selection
            let screens = NSScreen.screens
            let displayOptions: [CapturableDisplayOption] = content.displays.enumerated().map { idx, disp in
                let matchedScreen = screens.first { screen in
                    guard let screenNum = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                        return false
                    }
                    return screenNum.uint32Value == disp.displayID
                }
                let isMain = disp.displayID == CGMainDisplayID()
                let name = matchedScreen?.localizedName
                    ?? (isMain ? L10n.t("หน้าจอหลัก", "Main Display") : L10n.t("หน้าจอ \(idx + 1)", "Display \(idx + 1)"))
                return CapturableDisplayOption(
                    id: disp.displayID,
                    name: name,
                    width: disp.width,
                    height: disp.height,
                    isMain: isMain
                )
            }
            availableDisplays = displayOptions
            if let selDisp = selectedDisplayID, !displayOptions.contains(where: { $0.id == selDisp }) {
                selectedDisplayID = displayOptions.first(where: { $0.isMain })?.id ?? displayOptions.first?.id
            } else if selectedDisplayID == nil {
                selectedDisplayID = displayOptions.first(where: { $0.isMain })?.id ?? displayOptions.first?.id
            }

            if let selectedID {
                if let match = allNormalWindows.first(where: { $0.option.id == selectedID })?.option {
                    // Preserve exact window even if it is currently on another Space or minimized
                    selectedWindowLabel = match.displayLabel
                    selectedWindowAppName = match.appName
                    selectedWindowBundleID = match.bundleIdentifier
                    selectedWindowTitle = match.title
                } else if let rebound = Self.selectSafeRebindCandidate(
                    previousAppName: selectedWindowAppName,
                    previousBundleID: selectedWindowBundleID,
                    previousTitle: selectedWindowTitle,
                    candidates: options
                ) {
                    selectedWindowID = rebound.id
                    selectedWindowLabel = rebound.displayLabel
                    selectedWindowAppName = rebound.appName
                    selectedWindowBundleID = rebound.bundleIdentifier
                    selectedWindowTitle = rebound.title
                    WipaLogger.shared.info("Slide", "Safely re-bound closed window to \(rebound.displayLabel) (id=\(rebound.id))")
                } else {
                    selectedWindowID = nil
                    selectedWindowLabel = ""
                    selectedWindowAppName = ""
                    selectedWindowBundleID = ""
                    selectedWindowTitle = ""
                }
            }
        } catch {
            WipaLogger.shared.warning("Slide", "Failed to enumerate windows: \(error.localizedDescription)")
        }
    }

    func selectWindow(_ option: CapturableWindowOption?) {
        let changedWindow = selectedWindowID != option?.id
        selectedWindowID = option?.id
        selectedWindowLabel = option?.displayLabel ?? ""
        selectedWindowAppName = option?.appName ?? ""
        selectedWindowBundleID = option?.bundleIdentifier ?? ""
        selectedWindowTitle = option?.title ?? ""
        if changedWindow {
            // Clear custom crop when switching to a different window so old bounds don't mis-crop
            if slideWindowFraming == .lockedRegion {
                slideWindowFraming = .fullWindow
            }
            lockedCropRect = nil
            AutoSlideCaptureService.shared.notifyCaptureTargetChanged()
        }
    }

    func selectDisplay(_ displayID: UInt32) {
        if selectedDisplayID != displayID {
            selectedDisplayID = displayID
            if slideWindowFraming == .lockedRegion {
                slideWindowFraming = .fullWindow
            }
            lockedCropRect = nil
            AutoSlideCaptureService.shared.notifyCaptureTargetChanged()
        }
    }

    func setSlideWindowFraming(_ framing: SlideWindowFraming, lockedRect: NormalizedCropRect? = nil) {
        slideWindowFraming = framing
        if let lockedRect {
            lockedCropRect = lockedRect.clamped()
        } else if framing != .lockedRegion {
            lockedCropRect = nil
        }
        AutoSlideCaptureService.shared.notifyCaptureTargetChanged()
    }

    /// Returns the Quartz screen-space frame of the currently active capture target (selected window
    /// or selected display) so the interactive "Lock Slide Area" selector can anchor normalized bounds.
    func activeTargetQuartzFrame(mode: SlideCaptureMode) async -> CGRect? {
        guard isScreenCaptureAuthorized else { return nil }
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else {
            return nil
        }
        if mode == .selectedWindow, let targetID = selectedWindowID,
           let win = content.windows.first(where: { $0.windowID == targetID }) {
            return win.frame
        }
        let targetDisplay = content.displays.first(where: { $0.displayID == selectedDisplayID })
            ?? content.displays.first
        return targetDisplay?.frame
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

        // Include off-screen windows in selectedWindow mode so switching Spaces does not silently
        // hijack or lose the user's selected meeting window.
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: mode != .selectedWindow
        )
        let ownPID = ProcessInfo.processInfo.processIdentifier

        let filter: SCContentFilter
        let config = SCStreamConfiguration()
        config.showsCursor = false
        let captionSuffix: String
        var capturedTargetWindowID: UInt32? = nil

        if mode == .selectedWindow {
            let targetID = windowID ?? selectedWindowID
            guard let targetID else {
                throw NSError(
                    domain: "Wipa.ScreenCapture",
                    code: 6,
                    userInfo: [NSLocalizedDescriptionKey: L10n.t(
                        "ยังไม่ได้เลือกหน้าต่างเป้าหมาย กรุณาเลือกหน้าต่างประชุมก่อนหรือสลับเป็นโหมดทั้งหน้าจอ",
                        "No target window selected. Pick a meeting window first or switch to Full Screen mode."
                    )]
                )
            }

            let matchedWindow: SCWindow? = {
                if let exact = content.windows.first(where: { $0.windowID == targetID }) {
                    return exact
                }
                // Only attempt a safe, title-aware re-bind if the window was genuinely closed/recreated.
                let onScreenCandidates: [CapturableWindowOption] = content.windows.compactMap { win in
                    guard let app = win.owningApplication, app.processID != ownPID else { return nil }
                    guard win.isOnScreen, win.windowLayer == 0, win.frame.width >= 300, win.frame.height >= 200 else { return nil }
                    let appName = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !appName.isEmpty else { return nil }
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
                if let rebound = Self.selectSafeRebindCandidate(
                    previousAppName: selectedWindowAppName,
                    previousBundleID: selectedWindowBundleID,
                    previousTitle: selectedWindowTitle,
                    candidates: onScreenCandidates
                ), let win = content.windows.first(where: { $0.windowID == rebound.id }) {
                    selectedWindowID = rebound.id
                    selectedWindowLabel = rebound.displayLabel
                    selectedWindowAppName = rebound.appName
                    selectedWindowBundleID = rebound.bundleIdentifier
                    selectedWindowTitle = rebound.title
                    WipaLogger.shared.info("Slide", "Safely re-bound closed window during manual capture to \(rebound.displayLabel) (id=\(rebound.id))")
                    return win
                }
                return nil
            }()

            guard let targetWindow = matchedWindow else {
                throw NSError(
                    domain: "Wipa.ScreenCapture",
                    code: 6,
                    userInfo: [NSLocalizedDescriptionKey: L10n.t(
                        "ไม่พบหน้าต่างที่เลือกไว้ (อาจถูกปิดแล้ว) กรุณาเลือกหน้าต่างใหม่หรือสลับเป็นโหมดทั้งหน้าจอ",
                        "Selected window is no longer available (it may have been closed). Pick another window or switch to Full Screen mode."
                    )]
                )
            }

            capturedTargetWindowID = targetWindow.windowID
            let targetScale = backingScaleFactor(for: targetWindow.frame)
            filter = SCContentFilter(desktopIndependentWindow: targetWindow)
            let rawW = max(320.0, Double(targetWindow.frame.width) * targetScale)
            let rawH = max(200.0, Double(targetWindow.frame.height) * targetScale)
            let downscale = min(1.0, 2560.0 / max(rawW, rawH))
            config.width = Int(rawW * downscale)
            config.height = Int(rawH * downscale)
            let appName = targetWindow.owningApplication?.applicationName ?? L10n.t("หน้าต่าง", "Window")
            captionSuffix = appName
        } else {
            guard let display = content.displays.first(where: { $0.displayID == selectedDisplayID }) ?? content.displays.first else {
                throw NSError(domain: "Wipa.ScreenCapture", code: 4, userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่พบหน้าจอสำหรับบันทึกภาพสไลด์", "No display found for slide capture")])
            }
            let targetScale = backingScaleFactor(for: display.frame)
            // Exclude Wipa's own windows & floating bar so the screenshot captures slides cleanly
            let wipaApps = content.applications.filter { $0.processID == ownPID }
            filter = SCContentFilter(display: display, excludingApplications: wipaApps, exceptingWindows: [])
            let rawW = Double(display.width) * targetScale
            let rawH = Double(display.height) * targetScale
            let downscale = min(1.0, 2560.0 / max(rawW, rawH))
            config.width = Int(rawW * downscale)
            config.height = Int(rawH * downscale)
            captionSuffix = availableDisplays.first(where: { $0.id == display.displayID })?.name ?? L10n.t("ทั้งหน้าจอ", "Full Screen")
        }

        let rawCGImage: CGImage
        do {
            rawCGImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            if mode == .selectedWindow, windowVisibilityState(for: capturedTargetWindowID) != .visible {
                throw NSError(
                    domain: "Wipa.ScreenCapture",
                    code: 7,
                    userInfo: [NSLocalizedDescriptionKey: L10n.t(
                        "หน้าต่างที่เลือกถูกย่อหรืออยู่หน้าจออื่น กรุณาสลับกลับมาที่หน้าต่างประชุมแล้วลองเก็บภาพอีกครั้ง",
                        "The selected window is minimized or on another Space. Bring it into view and try capturing again."
                    )]
                )
            }
            throw error
        }

        let isBrowser = mode == .selectedWindow
            && Self.isBrowserApp(appName: selectedWindowAppName, bundleID: selectedWindowBundleID)
        let activeCrop = Self.effectiveCropRect(
            framing: slideWindowFraming,
            lockedCropRect: lockedCropRect,
            isBrowser: isBrowser
        )
        let cgImage = Self.applyCropIfNeeded(rawCGImage, cropRect: activeCrop)

        // Guard against occluded browser/Zoom windows rendering a blank/black canvas on macOS
        if mode == .selectedWindow,
           windowVisibilityState(for: capturedTargetWindowID) != .visible,
           SlideFrameFingerprint.from(cgImage: cgImage)?.isBlankOrBlackCanvas() == true {
            WipaLogger.shared.warning("Slide", "Rejected blank manual capture of occluded/off-screen window (id=\(capturedTargetWindowID ?? 0))")
            throw NSError(
                domain: "Wipa.ScreenCapture",
                code: 8,
                userInfo: [NSLocalizedDescriptionKey: L10n.t(
                    "หน้าต่างที่เลือกถูกบังหรืออยู่หน้าจออื่น ทำให้ระบบ macOS ส่งภาพว่างเปล่า — กรุณาสลับกลับมาที่หน้าต่างประชุมหรือเปิดให้เห็นบางส่วนแล้วกดเก็บภาพอีกครั้ง",
                    "The selected window rendered blank because it is hidden behind another window or on another Space. Bring the meeting window into view and try again."
                )]
            )
        }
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

    /// Captures small preview thumbnails (~160x100) for open windows in the picker so users can
    /// visually tell Chrome/Zoom/slide windows apart instead of relying on text labels alone.
    func captureWindowThumbnails(for windowIDs: [UInt32], maxCount: Int = 10) async -> [UInt32: NSImage] {
        guard isScreenCaptureAuthorized, !windowIDs.isEmpty else { return [:] }
        let targetIDs = Array(windowIDs.prefix(maxCount))
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            let windowsByID = Dictionary(uniqueKeysWithValues: content.windows.map { ($0.windowID, $0) })
            var results: [UInt32: NSImage] = [:]
            for winID in targetIDs {
                if Task.isCancelled { break }
                guard let scWin = windowsByID[winID] else { continue }
                let filter = SCContentFilter(desktopIndependentWindow: scWin)
                let config = SCStreamConfiguration()
                config.showsCursor = false
                let rawW = max(160.0, Double(scWin.frame.width))
                let rawH = max(100.0, Double(scWin.frame.height))
                let scale = min(1.0, 192.0 / max(rawW, rawH))
                config.width = max(64, Int(rawW * scale))
                config.height = max(40, Int(rawH * scale))
                if let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                    results[winID] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                }
            }
            return results
        } catch {
            return [:]
        }
    }

    /// Captures a lightweight low-resolution frame (~320x180) for slide change detection,
    /// distinguishing between a genuinely closed window and one that is temporarily minimized or on another Space.
    func captureLowResSampleOutcome(mode: SlideCaptureMode, windowID: UInt32?) async -> LowResSampleOutcome {
        guard isScreenCaptureAuthorized else { return .windowClosedOrMissing }
        do {
            // Include off-screen windows in selectedWindow mode so switching Spaces preserves
            // the user's selected window ID instead of rebinding to another window of the same app.
            let content = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: mode != .selectedWindow
            )
            guard let target = resolveCaptureTarget(
                content: content,
                mode: mode,
                windowID: windowID,
                allowFallbackToFrontmostWindow: false
            ) else {
                return .windowClosedOrMissing
            }
            let config = SCStreamConfiguration()
            config.showsCursor = false
            // Sample slightly higher when cropping so the cropped slide viewport retains crisp 320x180 detail
            let maxDim = target.cropRect != nil ? 640.0 : 384.0
            let scale = min(1.0, maxDim / max(target.rawW, target.rawH))
            config.width = max(64, Int(target.rawW * scale))
            config.height = max(36, Int(target.rawH * scale))
            do {
                let raw = try await SCScreenshotManager.captureImage(contentFilter: target.filter, configuration: config)
                let finalImage = Self.applyCropIfNeeded(raw, cropRect: target.cropRect)
                return .frame(finalImage)
            } catch {
                // Window still exists in SCShareableContent but macOS refused screenshot (e.g. minimized or off-Space)
                return .windowTemporarilyUnavailable
            }
        } catch {
            return .windowTemporarilyUnavailable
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
            let content = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: mode != .selectedWindow
            )
            guard let target = resolveCaptureTarget(
                content: content,
                mode: mode,
                windowID: windowID,
                allowFallbackToFrontmostWindow: false
            ) else {
                return nil
            }

            let config = SCStreamConfiguration()
            config.showsCursor = false
            let downscale = min(1.0, 2560.0 / max(target.rawW, target.rawH))
            config.width = max(320, Int(target.rawW * downscale))
            config.height = max(200, Int(target.rawH * downscale))

            let rawCGImage = try await SCScreenshotManager.captureImage(contentFilter: target.filter, configuration: config)
            let cgImage = Self.applyCropIfNeeded(rawCGImage, cropRect: target.cropRect)

            // Guard against the window becoming occluded/blank between the low-res sample and full-res capture.
            let isBlankFullRes = await Task.detached(priority: .utility) {
                SlideFrameFingerprint.from(cgImage: cgImage)?.isBlankOrBlackCanvas() ?? true
            }.value
            if isBlankFullRes {
                WipaLogger.shared.info("AutoSlide", "Discarded blank/occluded full-res auto slide capture at \(String(format: "%.1f", timestamp))s")
                return nil
            }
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
                caption: "\(L10n.t("อัตโนมัติ", "Auto")) \(formatTime(timestamp)) • \(target.captionSuffix)",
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
    ) -> (filter: SCContentFilter, rawW: Double, rawH: Double, captionSuffix: String, cropRect: NormalizedCropRect?)? {
        let ownPID = ProcessInfo.processInfo.processIdentifier

        if mode == .selectedWindow {
            let targetID = windowID ?? selectedWindowID
            let matchedWindow: SCWindow? = {
                if let targetID, let exact = content.windows.first(where: { $0.windowID == targetID }) {
                    return exact
                }
                // Only attempt a conservative, title-aware re-bind if the selected window no longer
                // exists at all (e.g. Zoom lobby -> meeting window, or Keynote slideshow).
                if !selectedWindowBundleID.isEmpty || !selectedWindowAppName.isEmpty {
                    let onScreenCandidates: [CapturableWindowOption] = content.windows.compactMap { win in
                        guard let app = win.owningApplication, app.processID != ownPID else { return nil }
                        guard win.isOnScreen, win.windowLayer == 0, win.frame.width >= 300, win.frame.height >= 200 else { return nil }
                        let appName = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !appName.isEmpty else { return nil }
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
                    if let rebound = Self.selectSafeRebindCandidate(
                        previousAppName: selectedWindowAppName,
                        previousBundleID: selectedWindowBundleID,
                        previousTitle: selectedWindowTitle,
                        candidates: onScreenCandidates
                    ), let best = content.windows.first(where: { $0.windowID == rebound.id }) {
                        selectedWindowID = rebound.id
                        selectedWindowLabel = rebound.displayLabel
                        selectedWindowAppName = rebound.appName
                        selectedWindowBundleID = rebound.bundleIdentifier
                        selectedWindowTitle = rebound.title
                        WipaLogger.shared.info("Slide", "Auto-rebound closed window to \(rebound.displayLabel) (id=\(rebound.id))")
                        return best
                    }
                }
                guard allowFallbackToFrontmostWindow else { return nil }
                return content.windows.first(where: { win in
                    guard let app = win.owningApplication, app.processID != ownPID else { return false }
                    let name = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !name.isEmpty
                        && win.isOnScreen
                        && win.windowLayer == 0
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
            let targetScale = backingScaleFactor(for: targetWindow.frame)
            let filter = SCContentFilter(desktopIndependentWindow: targetWindow)
            let rawW = max(320.0, Double(targetWindow.frame.width) * targetScale)
            let rawH = max(200.0, Double(targetWindow.frame.height) * targetScale)
            let appName = targetWindow.owningApplication?.applicationName ?? L10n.t("หน้าต่าง", "Window")
            let bundleID = targetWindow.owningApplication?.bundleIdentifier ?? selectedWindowBundleID
            let isBrowser = Self.isBrowserApp(appName: appName, bundleID: bundleID)
            let crop = Self.effectiveCropRect(
                framing: slideWindowFraming,
                lockedCropRect: lockedCropRect,
                isBrowser: isBrowser
            )
            return (filter, rawW, rawH, appName, crop)
        } else {
            guard let display = content.displays.first(where: { $0.displayID == selectedDisplayID }) ?? content.displays.first else { return nil }
            let targetScale = backingScaleFactor(for: display.frame)
            let wipaApps = content.applications.filter { $0.processID == ownPID }
            let filter = SCContentFilter(display: display, excludingApplications: wipaApps, exceptingWindows: [])
            let rawW = Double(display.width) * targetScale
            let rawH = Double(display.height) * targetScale
            let displayName = availableDisplays.first(where: { $0.id == display.displayID })?.name ?? L10n.t("ทั้งหน้าจอ", "Full Screen")
            let crop = slideWindowFraming == .lockedRegion ? lockedCropRect?.clamped() : nil
            return (filter, rawW, rawH, displayName, crop)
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
