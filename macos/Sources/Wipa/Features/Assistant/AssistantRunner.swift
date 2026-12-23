import Foundation
import Combine

/// Independent Command-side runner for Wipa Assistant (Phase 1.2).
///
/// Owns its own `isBusy`, `errorMessage`, and `runningActionStartTimes` state.
/// Text commands and action approvals run completely independently of microphone
/// leases, Dictation, and Meeting capture/post-processing.
@MainActor
final class AssistantRunner: ObservableObject {
    static let shared = AssistantRunner()

    @Published var isBusy: Bool = false
    @Published var errorMessage: String?
    @Published var runningActionStartTimes: [UUID: Date] = [:]
    @Published private(set) var isStreamingActive: Bool = false

    private let settingsStore: SettingsStore
    private let historyStore: AssistantHistoryStore
    private let taskStore: TaskStore
    private let meetingHistory: MeetingHistoryStore
    private let ports: PlatformHardwarePorts
    private let openThaiStream: OpenThaiStreamingService
    private let ai: AIService
    private let hud: HUDStatusController

    private var activeLease: ResourceLease?

    convenience init() {
        self.init(
            settingsStore: .shared,
            historyStore: .shared,
            taskStore: .shared,
            meetingHistory: .shared,
            ports: .macOSDefault,
            openThaiStream: .shared,
            ai: .shared,
            hud: .shared
        )
    }

    init(
        settingsStore: SettingsStore,
        historyStore: AssistantHistoryStore,
        taskStore: TaskStore,
        meetingHistory: MeetingHistoryStore,
        ports: PlatformHardwarePorts,
        openThaiStream: OpenThaiStreamingService,
        ai: AIService,
        hud: HUDStatusController
    ) {
        self.settingsStore = settingsStore
        self.historyStore = historyStore
        self.taskStore = taskStore
        self.meetingHistory = meetingHistory
        self.ports = ports
        self.openThaiStream = openThaiStream
        self.ai = ai
        self.hud = hud
    }

    var isVoiceRecordingActive: Bool {
        (ports.audioCapture.isRecording && AudioRecorderService.shared.activeMode == .agentCommand)
            || (openThaiStream.isStreaming && isStreamingActive)
    }

    private var shouldUseLiveOpenThaiStream: Bool {
        settingsStore.settings.asrEngine == .openThaiStreaming || settingsStore.settings.asrEngine == .auto
    }

    // MARK: - Voice Command Flow

    func toggleVoiceRecording() async {
        if isVoiceRecordingActive {
            await finishVoiceRecording()
            return
        }

        let acquireResult = ports.arbiter.acquire([.microphone], owner: .assistantVoice) { [weak self] in
            Task { @MainActor in
                await self?.cancelVoiceRecording(silent: true)
            }
        }
        switch acquireResult {
        case .rejected(_, _, let reason):
            WipaLogger.shared.info("Assistant", "Arbiter rejected mic lease: \(reason)")
            hud.showTransient(.error(L10n.t("กำลังอัดเสียงประชุมอยู่ กรุณาหยุดการประชุมก่อน", "A meeting recording is currently active")))
            return
        case .acquired(let lease), .preemptedAndAcquired(let lease, _):
            activeLease = lease
        }

        if shouldUseLiveOpenThaiStream, await openThaiStream.pingASRServer(baseURL: settingsStore.settings.openThaiASRBaseURL) {
            do {
                isStreamingActive = true
                try await openThaiStream.startLiveStreaming(baseURL: settingsStore.settings.openThaiASRBaseURL)
                armEscapeCancel()
                hud.setHUD(.recordingAgent)
                return
            } catch {
                isStreamingActive = false
            }
        }

        let fileName = "agent-\(UUID().uuidString).m4a"
        let url = meetingHistory.audioURL(for: fileName)
        do {
            try await ports.audioCapture.startRecording(to: url, purpose: .agentCommand)
            armEscapeCancel()
            hud.setHUD(.recordingAgent)
        } catch {
            releaseLease()
            errorMessage = error.localizedDescription
            hud.showTransient(.error(error.localizedDescription))
        }
    }

    func cancelVoiceRecording(silent: Bool = false) async {
        HotkeyAndPasteService.shared.stopEscapeCancelMonitor()
        var cancelled = false
        if openThaiStream.isStreaming && isStreamingActive {
            isStreamingActive = false
            _ = await openThaiStream.stopLiveStreaming()
            cancelled = true
        }
        if ports.audioCapture.isRecording && AudioRecorderService.shared.activeMode == .agentCommand {
            ports.audioCapture.cancelRecording()
            cancelled = true
        }
        releaseLease()

        if cancelled && !silent {
            WipaSoundService.shared.playCancel()
            WipaLogger.shared.info("Assistant", "Cancelled active assistant voice recording")
            hud.showTransient(.completed(L10n.t("ยกเลิกการอัดเสียงแล้ว", "Recording cancelled")))
        }
    }

    func finishVoiceRecording() async {
        HotkeyAndPasteService.shared.stopEscapeCancelMonitor()

        if openThaiStream.isStreaming && isStreamingActive {
            isStreamingActive = false
            let streamed = await openThaiStream.stopLiveStreaming()
            releaseLease()
            guard !streamed.text.isEmpty else {
                hud.showTransient(.error(L10n.t("ไม่ได้รับคำสั่งเสียง", "No voice command detected")))
                return
            }
            isBusy = true
            hud.setHUD(.processing(L10n.t("กำลังวิเคราะห์คำสั่งผู้ช่วยวิภา...", "Analyzing Wipa Assistant command...")))
            await runCommand(streamed.text)
            hud.showTransient(.completed(L10n.t("ผู้ช่วยวิภาประมวลผลคำสั่งแล้ว", "Wipa Assistant completed command")))
            isBusy = false
            return
        }

        guard let capture = ports.audioCapture.stopRecording() else {
            releaseLease()
            return
        }
        releaseLease()
        defer { try? FileManager.default.removeItem(at: capture.url) }

        isBusy = true
        hud.setHUD(.processing(L10n.t("กำลังวิเคราะห์คำสั่งผู้ช่วยวิภา...", "Analyzing Wipa Assistant command...")))
        do {
            let command = try await ai.transcribeAudioOnly(audioURL: capture.url, settings: settingsStore.settings)
            await runCommand(command)
            hud.showTransient(.completed(L10n.t("ผู้ช่วยวิภาประมวลผลคำสั่งแล้ว", "Wipa Assistant completed command")))
        } catch {
            errorMessage = error.localizedDescription
            hud.showTransient(.error(error.localizedDescription))
        }
        isBusy = false
    }

    // MARK: - Text Command & Action Approval (Zero Hardware Lease Required)

    func runCommand(_ command: String) async {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }

        let meetingsContext = meetingHistory.meetings.prefix(3).map { m in
            "- \(m.title): \(m.summary?.overview ?? String(m.fullTranscriptText.prefix(200)))"
        }.joined(separator: "\n")

        let tasksContext = taskStore.tasks.prefix(8).map { t in
            "- [\(t.isCompleted ? "x" : " ")] \(t.title) (\(t.priority.displayName))"
        }.joined(separator: "\n")

        do {
            let plan = try await ai.planAgentActions(
                command: trimmed,
                meetingsContext: meetingsContext.isEmpty ? "No meetings yet." : meetingsContext,
                tasksContext: tasksContext.isEmpty ? "No tasks yet." : tasksContext,
                settings: settingsStore.settings
            )

            var executedActions: [AgentActionPlan] = []
            for var action in plan.actions {
                if !action.requiresConfirmation {
                    let result = await ports.localActions.execute(action: action, store: WipaStore.shared)
                    action.executed = true
                    action.executionResult = result
                }
                executedActions.append(action)
            }

            let log = AgentRunLog(
                userCommand: trimmed,
                assistantReply: plan.reply,
                actions: executedActions
            )
            historyStore.append(log)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func approveAndExecuteAction(logID: UUID, actionID: UUID) async {
        guard runningActionStartTimes[actionID] == nil else { return }
        guard let logIdx = historyStore.logs.firstIndex(where: { $0.id == logID }),
              let actIdx = historyStore.logs[logIdx].actions.firstIndex(where: { $0.id == actionID }) else { return }

        let action = historyStore.logs[logIdx].actions[actIdx]
        guard !action.executed else { return }

        runningActionStartTimes[actionID] = Date()
        defer { runningActionStartTimes.removeValue(forKey: actionID) }

        let result = await ports.localActions.execute(action: action, store: WipaStore.shared)

        guard let updatedLogIdx = historyStore.logs.firstIndex(where: { $0.id == logID }),
              let updatedActIdx = historyStore.logs[updatedLogIdx].actions.firstIndex(where: { $0.id == actionID }) else { return }
        historyStore.logs[updatedLogIdx].actions[updatedActIdx].executed = true
        historyStore.logs[updatedLogIdx].actions[updatedActIdx].executionResult = result
    }

    // MARK: - Helpers

    private func releaseLease() {
        ports.arbiter.release(activeLease)
        activeLease = nil
    }

    private func armEscapeCancel() {
        WipaSoundService.shared.playStart()
        HotkeyAndPasteService.shared.startEscapeCancelMonitor { [weak self] in
            Task { @MainActor in
                await self?.cancelVoiceRecording()
            }
        }
    }
}
