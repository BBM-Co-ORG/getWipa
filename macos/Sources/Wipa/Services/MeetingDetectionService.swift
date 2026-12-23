import Foundation
import AppKit
import CoreAudio
import CoreGraphics

struct DetectedMeetingContext: Equatable {
    let appName: String
    let identifier: String
    let windowTitle: String?
    let detectedAt: Date
}

struct MeetingWindowSnapshot: Equatable {
    let bundleID: String
    let title: String
}

@MainActor
final class MeetingDetectionService: ObservableObject {
    static let shared = MeetingDetectionService()

    @Published var activePrompt: DetectedMeetingContext? = nil

    private var pollTimer: Timer?
    private var micActiveStreakSeconds: Int = 0
    private var lastDetectedID: String? = nil
    private var dismissedSessionID: String? = nil
    private var dismissedAt: Date? = nil
    private var wasMicActive: Bool = false

    private let requiredDebounceSeconds: Int = 4
    private let dismissCooldownSeconds: TimeInterval = 30 * 60

    // Dedicated desktop conferencing apps (Bundle ID -> Display Name).
    // Matched when frontmost, when a visible window has a meeting/call title, or for call-only apps (FaceTime).
    private nonisolated static let dedicatedConferencingBundleIDs: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.microsoft.teams": "Microsoft Teams",
        "com.apple.FaceTime": "FaceTime",
        "com.cisco.webexmeetingsapp": "Webex"
    ]

    // Always-open chat apps (Bundle ID -> Display Name + required call/huddle window title keywords).
    // Never matched via background fallback to avoid false positives when another app uses the mic.
    private nonisolated static let chatAppCallRules: [String: (displayName: String, titleKeywords: [String])] = [
        "jp.naver.line.mac": ("LINE Call", ["call", "โทร", "วิดีโอคอล"]),
        "com.tinyspeck.slackmacgap": ("Slack Huddle", ["huddle", "call"]),
        "com.hnc.Discord": ("Discord", ["voice", "call", "stage", "huddle"])
    ]

    // Active meeting/call title keywords for dedicated conferencing apps when running behind another frontmost app.
    private nonisolated static let dedicatedMeetingTitleKeywords: [String] = [
        "meeting",
        "call",
        "webinar",
        "huddle",
        "facetime"
    ]

    // Browser bundle IDs where web conferencing tabs may run
    private nonisolated static let browserBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.apple.Safari",
        "company.thebrowser.Browser", // Arc
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi"
    ]

    // Window title patterns for browser-based meetings
    private nonisolated static let browserMeetingPatterns: [(keyword: String, label: String)] = [
        ("meet -", "Google Meet"),
        ("google meet", "Google Meet"),
        ("zoom meeting", "Zoom Web"),
        ("zoom workplace", "Zoom Web"),
        ("microsoft teams", "Microsoft Teams"),
        ("huddle", "Slack Huddle"),
        ("gather", "Gather"),
        ("whereby", "Whereby")
    ]

    private init() {}

    func startMonitoring() {
        stopMonitoring()
        guard WipaStore.shared.settings.enableAutoMeetingDetection else { return }

        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        WipaLogger.shared.info("MeetingDetect", "Auto Meeting Detection started")
    }

    func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
        micActiveStreakSeconds = 0
        wasMicActive = false
        if activePrompt != nil {
            dismissPrompt(rememberCooldown: false)
        }
    }

    func dismissPrompt(rememberCooldown: Bool = true) {
        if rememberCooldown, let current = activePrompt {
            dismissedSessionID = current.identifier
            dismissedAt = Date()
        }
        activePrompt = nil
        MeetingPromptToastController.shared.hide()
    }

    func ignoreApp(_ context: DetectedMeetingContext) {
        var ignored = WipaStore.shared.settings.ignoredMeetingApps
        if !ignored.contains(context.identifier) {
            ignored.append(context.identifier)
            WipaStore.shared.settings.ignoredMeetingApps = ignored
        }
        dismissPrompt(rememberCooldown: true)
    }

    func acceptAndStartRecording(source: MeetingAudioSource = .micAndSystem) {
        dismissPrompt(rememberCooldown: true)
        Task { @MainActor in
            await WipaCoordinator.shared.startMeetingRecording(source: source)
        }
    }

    private func tick() {
        let settings = WipaStore.shared.settings
        guard settings.enableAutoMeetingDetection else {
            stopMonitoring()
            return
        }

        let coordinator = WipaCoordinator.shared
        // Never prompt if Wipa itself is already recording or dictating
        if coordinator.isMeetingRecordingActive
            || AudioRecorderService.shared.isRecording
            || OpenThaiStreamingService.shared.isStreaming {
            micActiveStreakSeconds = 0
            if activePrompt != nil {
                dismissPrompt(rememberCooldown: false)
            }
            return
        }

        let micInUse = isDefaultInputMicRunningSomewhere()
        if !micInUse {
            if wasMicActive {
                // Mic turned off -> clear session dismissal so next call can trigger
                dismissedSessionID = nil
                dismissedAt = nil
            }
            wasMicActive = false
            micActiveStreakSeconds = 0
            lastDetectedID = nil
            if activePrompt != nil {
                dismissPrompt(rememberCooldown: false)
            }
            return
        }

        wasMicActive = true

        // Signal 2: Identify active conferencing app or browser meeting window
        guard let detected = detectActiveConferencingApp(ignoredIDs: Set(settings.ignoredMeetingApps)) else {
            micActiveStreakSeconds = 0
            return
        }

        // Cooldown check for dismissed session
        if dismissedSessionID == detected.identifier,
           let dismissedAt,
           Date().timeIntervalSince(dismissedAt) < dismissCooldownSeconds {
            return
        }

        if lastDetectedID == detected.identifier {
            micActiveStreakSeconds += 1
        } else {
            lastDetectedID = detected.identifier
            micActiveStreakSeconds = 1
        }

        if micActiveStreakSeconds == requiredDebounceSeconds && activePrompt == nil {
            activePrompt = detected
            WipaLogger.shared.info("MeetingDetect", "Detected active meeting: \(detected.appName) (\(detected.identifier))")
            if settings.enableSoundFeedback {
                WipaSoundService.shared.playStart()
            }
            MeetingPromptToastController.shared.show(context: detected)
        }
    }

    // MARK: - Signal 1: CoreAudio Mic-In-Use Check (No mic opened by Wipa)

    private func isDefaultInputMicRunningSomewhere() -> Bool {
        var defaultDeviceID = AudioDeviceID(kAudioObjectUnknown)
        var propertySize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &propertySize,
            &defaultDeviceID
        )
        guard status == noErr, defaultDeviceID != kAudioObjectUnknown else {
            return false
        }

        var isRunning: UInt32 = 0
        var runSize = UInt32(MemoryLayout<UInt32>.size)
        var runAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let runStatus = AudioObjectGetPropertyData(
            defaultDeviceID,
            &runAddress,
            0,
            nil,
            &runSize,
            &isRunning
        )
        return runStatus == noErr && isRunning != 0
    }

    // MARK: - Signal 2: Active Conferencing App / Browser Window Matcher

    private func detectActiveConferencingApp(ignoredIDs: Set<String>) -> DetectedMeetingContext? {
        let runningApps = NSWorkspace.shared.runningApplications
        var pidToBundle: [pid_t: String] = [:]
        var runningBundleIDs: Set<String> = []

        for app in runningApps {
            guard let bundleID = app.bundleIdentifier else { continue }
            pidToBundle[app.processIdentifier] = bundleID
            runningBundleIDs.insert(bundleID)
        }

        let frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        var visibleWindows: [MeetingWindowSnapshot] = []

        if let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for win in windowList {
                guard let pid = win[kCGWindowOwnerPID as String] as? pid_t,
                      let bundleID = pidToBundle[pid],
                      let layer = win[kCGWindowLayer as String] as? Int,
                      layer == 0 else { continue }

                let title = (win[kCGWindowName as String] as? String) ?? ""
                visibleWindows.append(MeetingWindowSnapshot(bundleID: bundleID, title: title))
            }
        }

        return Self.matchConferencingApp(
            visibleWindows: visibleWindows,
            runningBundleIDs: runningBundleIDs,
            frontmostBundleID: frontmostBundleID,
            ignoredIDs: ignoredIDs
        )
    }

    nonisolated static func matchConferencingApp(
        visibleWindows: [MeetingWindowSnapshot],
        runningBundleIDs: Set<String>,
        frontmostBundleID: String?,
        ignoredIDs: Set<String>,
        now: Date = Date()
    ) -> DetectedMeetingContext? {
        // First pass: check on-screen windows in front-to-back order.
        for win in visibleWindows {
            let bundleID = win.bundleID
            let title = win.title
            let lowerTitle = title.lowercased()

            // Always-open chat apps (LINE, Slack, Discord): require an explicit call/huddle window title.
            if let rule = chatAppCallRules[bundleID], !ignoredIDs.contains(bundleID) {
                if !lowerTitle.isEmpty, rule.titleKeywords.contains(where: { lowerTitle.contains($0) }) {
                    return DetectedMeetingContext(
                        appName: rule.displayName,
                        identifier: bundleID,
                        windowTitle: title,
                        detectedAt: now
                    )
                }
                continue
            }

            // Dedicated conferencing apps (Zoom, Teams, FaceTime, Webex):
            // match if frontmost, call-only (FaceTime), or the window title indicates an active meeting/call.
            if let displayName = dedicatedConferencingBundleIDs[bundleID], !ignoredIDs.contains(bundleID) {
                let isFrontmost = (bundleID == frontmostBundleID)
                let isCallOnlyApp = (bundleID == "com.apple.FaceTime")
                let hasMeetingTitle = !lowerTitle.isEmpty
                    && dedicatedMeetingTitleKeywords.contains(where: { lowerTitle.contains($0) })

                if isFrontmost || isCallOnlyApp || hasMeetingTitle {
                    return DetectedMeetingContext(
                        appName: displayName,
                        identifier: bundleID,
                        windowTitle: title.isEmpty ? nil : title,
                        detectedAt: now
                    )
                }
                continue
            }

            // Browser tab matching known web conferencing titles
            if browserBundleIDs.contains(bundleID), !lowerTitle.isEmpty {
                for pattern in browserMeetingPatterns {
                    if lowerTitle.contains(pattern.keyword) {
                        let webID = "web.\(pattern.label.lowercased().replacingOccurrences(of: " ", with: "_"))"
                        if !ignoredIDs.contains(webID) {
                            return DetectedMeetingContext(
                                appName: pattern.label,
                                identifier: webID,
                                windowTitle: title,
                                detectedAt: now
                            )
                        }
                    }
                }
            }
        }

        // Fallback: only match a dedicated conferencing app if it is currently frontmost and running
        // (never fall back to background chat apps like LINE/Slack/Discord or idle background Zoom/Teams).
        if let frontmost = frontmostBundleID,
           runningBundleIDs.contains(frontmost),
           !ignoredIDs.contains(frontmost),
           let displayName = dedicatedConferencingBundleIDs[frontmost] {
            return DetectedMeetingContext(
                appName: displayName,
                identifier: frontmost,
                windowTitle: nil,
                detectedAt: now
            )
        }

        return nil
    }
}
