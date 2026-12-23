import SwiftUI
import AppKit

@MainActor
final class WipaAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSWindow.allowsAutomaticWindowTabbing = false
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
