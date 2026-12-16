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

    // Known desktop conferencing apps (Bundle ID -> Display Name)
    private let conferencingBundleIDs: [String: String] = [
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams2": "Microsoft Teams",
        "com.microsoft.teams": "Microsoft Teams",
        "com.tinyspeck.slackmacgap": "Slack Huddle",
        "com.apple.FaceTime": "FaceTime",
        "com.hnc.Discord": "Discord",
        "com.cisco.webexmeetingsapp": "Webex",
        "jp.naver.line.mac": "LINE Call"
    ]

    // Browser bundle IDs where web conferencing tabs may run
    private let browserBundleIDs: Set<String> = [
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
    private let browserMeetingPatterns: [(keyword: String, label: String)] = [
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
        var runningConfApps: [(bundleID: String, name: String)] = []

        for app in runningApps {
            guard let bundleID = app.bundleIdentifier else { continue }
            pidToBundle[app.processIdentifier] = bundleID
            if let displayName = conferencingBundleIDs[bundleID], !ignoredIDs.contains(bundleID) {
                runningConfApps.append((bundleID, displayName))
            }
        }

        // First pass: check on-screen windows (prefer frontmost matching conferencing app or browser tab)
        if let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for win in windowList {
                guard let pid = win[kCGWindowOwnerPID as String] as? pid_t,
                      let bundleID = pidToBundle[pid],
                      let layer = win[kCGWindowLayer as String] as? Int,
                      layer == 0 else { continue }

                let title = (win[kCGWindowName as String] as? String) ?? ""

                // Desktop conferencing app with visible window
                if let displayName = conferencingBundleIDs[bundleID], !ignoredIDs.contains(bundleID) {
                    // For Zoom, avoid prompting on idle main window unless a meeting title or active mic is present
                    return DetectedMeetingContext(
                        appName: displayName,
                        identifier: bundleID,
                        windowTitle: title.isEmpty ? nil : title,
                        detectedAt: Date()
                    )
                }

                // Browser tab matching known web conferencing titles
                if browserBundleIDs.contains(bundleID), !title.isEmpty {
                    let lower = title.lowercased()
                    for pattern in browserMeetingPatterns {
                        if lower.contains(pattern.keyword) {
                            let webID = "web.\(pattern.label.lowercased().replacingOccurrences(of: " ", with: "_"))"
                            if !ignoredIDs.contains(webID) {
                                return DetectedMeetingContext(
                                    appName: pattern.label,
                                    identifier: webID,
                                    windowTitle: title,
                                    detectedAt: Date()
                                )
                            }
                        }
                    }
                }
            }
        }

        // Fallback: if a dedicated conferencing app is running and mic is active (e.g., minimized Zoom/Teams)
        if let first = runningConfApps.first {
            return DetectedMeetingContext(
                appName: first.name,
                identifier: first.bundleID,
                windowTitle: nil,
                detectedAt: Date()
            )
        }

        return nil
    }
}
