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
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        WipaStore.shared.flushPendingSaves()
        MeetingDetectionService.shared.stopMonitoring()
        HotkeyAndPasteService.shared.unregisterHotkeys()
        OpenThaiStreamingService.shared.stopLocalSidecar()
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
        .defaultSize(width: 1120, height: 740)
        .commands {
            WipaMenuCommands()
        }

        MenuBarExtra {
            MenuBarContentView()
        } label: {
            Image(nsImage: WipaBrandAssets.menuBarIcon)
                .accessibilityLabel("Wipa • วิภา")
        }
        .menuBarExtraStyle(.window)
    }
}
