import SwiftUI
import AppKit

/// Pure decision helper for `applicationShouldTerminate(_:)` so background macOS daemons
/// (such as `linkd` / AppIntents idle grace timers) cannot silently kill Wipa while recording.
enum WipaTerminationDecision: Equatable {
    case allow
    case cancelSilently
    case confirmWithUser
    case saveAndQuit
}

enum WipaTerminationGuard {
    /// FourCharCode values for macOS `kAEQuitReason` AppleEvent attribute (`why?`).
    private static let systemLogoutOrShutdownReasons: Set<OSType> = [
        0x6C6F676F, // 'logo' (kAELogOut)
        0x726C676F, // 'rlgo' (kAEReallyLogOut)
        0x72727374, // 'rrst' (kAEShowRestartDialog)
        0x7273646E  // 'rsdn' (kAEShowShutdownDialog)
    ]

    static func evaluate(
        hasActiveRecording: Bool,
        isAppActive: Bool,
        quitReasonCode: OSType?
    ) -> WipaTerminationDecision {
        guard hasActiveRecording else { return .allow }
        if let reason = quitReasonCode, systemLogoutOrShutdownReasons.contains(reason) {
            return .saveAndQuit
        }
        if !isAppActive {
            return .cancelSilently
        }
        return .confirmWithUser
    }

    static func currentQuitReasonCode() -> OSType? {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return nil }
        // kAEQuitReason = 'why?' = 0x7768793F
        let reasonAttr = event.attributeDescriptor(forKeyword: 0x7768793F)
        let code = reasonAttr?.enumCodeValue ?? 0
        return code == 0 ? nil : code
    }
}

@MainActor
final class WipaAppDelegate: NSObject, NSApplicationDelegate {
    private var isFinishingTermination = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSWindow.allowsAutomaticWindowTabbing = false
        ProcessInfo.processInfo.disableAutomaticTermination("Wipa background hotkey, meeting detection, and recording service")
        ProcessInfo.processInfo.disableSuddenTermination()
        if let appIcon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns").flatMap({ NSImage(contentsOf: $0) })
            ?? WipaBrandAssets.logoImage {
            NSApp.applicationIconImage = appIcon
        }
        WipaStore.shared.applyAppearance()
        L10n.applyLanguage(WipaStore.shared.settings.appLanguage)
        WipaCoordinator.shared.setup()
        WipaReadinessService.shared.refreshAllChecks()
        Task {
            await OpenThaiStreamingService.shared.autoStartLocalSidecarIfNeeded(settings: WipaStore.shared.settings)
            await LocalOllamaService.shared.autoStartIfNeeded(settings: WipaStore.shared.settings)
        }
        FloatingHUDController.shared.startObserving()
        FloatingMeetingBarController.shared.startObserving()
        MeetingDetectionService.shared.startMonitoring()
        WipaMCPServerService.shared.startIfEnabled(settings: WipaStore.shared.settings)
        NSApp.activate(ignoringOtherApps: true)
        handleLaunchAssistantCommandIfRequested()
    }

    private func handleLaunchAssistantCommandIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "--run-assistant"), idx + 1 < args.count else { return }
        let command = args[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return }
        let autoApprove = args.contains("--approve-actions")

        WipaStore.shared.selectedSection = .agent
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            await WipaCoordinator.shared.runAgentCommand(command)
            if autoApprove, let latestLog = WipaStore.shared.agentLogs.first {
                for action in latestLog.actions where !action.executed {
                    await WipaCoordinator.shared.approveAndExecuteAction(logID: latestLog.id, actionID: action.id)
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if FloatingMeetingBarController.shared.restoreHiddenMainWindowIfNeeded() {
            return false
        }
        WipaWindowModeController.shared.showMainWindow()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isFinishingTermination {
            return .terminateNow
        }

        let coordinator = WipaCoordinator.shared
        let hasActiveMeeting = coordinator.isMeetingRecordingActive
        let hasActiveRecording = hasActiveMeeting
            || coordinator.isDictationRecordingActive
            || coordinator.isAgentVoiceRecordingActive

        let decision = WipaTerminationGuard.evaluate(
            hasActiveRecording: hasActiveRecording,
            isAppActive: NSApp.isActive,
            quitReasonCode: WipaTerminationGuard.currentQuitReasonCode()
        )

        switch decision {
        case .allow:
            return .terminateNow

        case .cancelSilently:
            WipaLogger.shared.warning(
                "App",
                "Blocked background termination request while recording is active (meeting=\(hasActiveMeeting))"
            )
            return .terminateCancel

        case .saveAndQuit:
            WipaLogger.shared.warning("App", "System logout/shutdown requested during active recording — saving before exit")
            saveActiveMeetingAndTerminate(sender, hasActiveMeeting: hasActiveMeeting)
            return .terminateLater

        case .confirmWithUser:
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.t("กำลังบันทึกเสียงอยู่", "Recording in Progress")
            alert.informativeText = hasActiveMeeting
                ? L10n.t(
                    "Wipa กำลังบันทึกการประชุมอยู่ หากออกตอนนี้ระบบจะบันทึกไฟล์เสียงที่อัดไว้ก่อนปิดแอป คุณต้องการออกหรือไม่?",
                    "Wipa is currently recording a meeting. If you quit now, Wipa will save the captured audio before exiting. Do you want to quit?"
                )
                : L10n.t(
                    "Wipa กำลังบันทึกเสียงอยู่ คุณต้องการยกเลิกและปิดแอปหรือไม่?",
                    "Wipa is currently recording audio. Do you want to stop recording and quit?"
                )
            alert.addButton(withTitle: L10n.t("อัดต่อ", "Keep Recording"))
            alert.addButton(withTitle: hasActiveMeeting
                ? L10n.t("บันทึกแล้วออก", "Save & Quit")
                : L10n.t("ปิดแอป", "Quit"))

            let response = alert.runModal()
            if response == .alertSecondButtonReturn {
                if hasActiveMeeting {
                    saveActiveMeetingAndTerminate(sender, hasActiveMeeting: true)
                    return .terminateLater
                }
                return .terminateNow
            }
            return .terminateCancel
        }
    }

    private func saveActiveMeetingAndTerminate(_ sender: NSApplication, hasActiveMeeting: Bool) {
        isFinishingTermination = true
        guard hasActiveMeeting else {
            sender.reply(toApplicationShouldTerminate: true)
            return
        }
        Task { @MainActor in
            let coordinator = WipaCoordinator.shared
            await coordinator.finishMeetingRecording(
                title: coordinator.draftMeetingTitle,
                template: coordinator.draftMeetingTemplate,
                skipAutoSummarize: true
            )
            sender.reply(toApplicationShouldTerminate: true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        WipaStore.shared.flushPendingSaves()
        MeetingDetectionService.shared.stopMonitoring()
        HotkeyAndPasteService.shared.unregisterHotkeys()
        OpenThaiStreamingService.shared.stopLocalSidecar()
        LocalOllamaService.shared.stopOllama(forceExternal: false)
        WipaToolboxService.shared.cleanupOnTerminate()
        WipaMCPServerService.shared.stop()
    }
}

@main
struct WipaApp: App {
    @NSApplicationDelegateAdaptor(WipaAppDelegate.self) var appDelegate

    var body: some Scene {
        Window("Wipa • วิภา", id: "main") {
            MainWindowView()
        }
        .defaultSize(width: 1040, height: 680)
        .commands {
            WipaMenuCommands()
        }

        Window("Wipa Live Meeting Studio", id: "meeting-studio") {
            ZStack {
                LiquidGlassStageBackdrop(finish: SettingsStore.shared.settings.glassFinish)
                MeetingsView(initialSurface: .liveStudio, isPopoutWindow: true)
            }
            .frame(minWidth: 340, minHeight: 380)
        }
        .defaultSize(width: 390, height: 480)

        Window("Wipa Meeting Library", id: "meeting-library") {
            ZStack {
                LiquidGlassStageBackdrop(finish: SettingsStore.shared.settings.glassFinish)
                MeetingsView(initialSurface: .library, isPopoutWindow: true)
            }
            .frame(minWidth: 780, minHeight: 540)
        }
        .defaultSize(width: 920, height: 640)

        Window("Wipa Quick Assistant", id: "assistant-command") {
            ZStack {
                LiquidGlassStageBackdrop(finish: SettingsStore.shared.settings.glassFinish)
                AgentWorkspaceView(initialSurface: .command, isPopoutWindow: true)
            }
            .frame(minWidth: 340, minHeight: 300)
        }
        .defaultSize(width: 420, height: 380)

        Window("Wipa Assistant Logs & Tasks", id: "assistant-archive") {
            ZStack {
                LiquidGlassStageBackdrop(finish: SettingsStore.shared.settings.glassFinish)
                AgentWorkspaceView(initialSurface: .archive, isPopoutWindow: true)
            }
            .frame(minWidth: 740, minHeight: 500)
        }
        .defaultSize(width: 880, height: 600)

        Window("Wipa Quick Dictate", id: "dictation-command") {
            ZStack {
                LiquidGlassStageBackdrop(finish: SettingsStore.shared.settings.glassFinish)
                DictationView(initialSurface: .command, isPopoutWindow: true)
            }
            .frame(minWidth: 340, minHeight: 320)
        }
        .defaultSize(width: 400, height: 390)

        Window("Wipa Dictation History", id: "dictation-history") {
            ZStack {
                LiquidGlassStageBackdrop(finish: SettingsStore.shared.settings.glassFinish)
                DictationView(initialSurface: .history, isPopoutWindow: true)
            }
            .frame(minWidth: 640, minHeight: 480)
        }
        .defaultSize(width: 780, height: 600)

        MenuBarExtra {
            MenuBarContentView()
        } label: {
            Image(nsImage: WipaBrandAssets.menuBarIcon)
                .accessibilityLabel("Wipa • วิภา")
        }
        .menuBarExtraStyle(.window)
    }
}
