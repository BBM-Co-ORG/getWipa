import Foundation
import AppKit
import UniformTypeIdentifiers

struct ToolboxActionFeedback: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let badge: String
    let text: String
    let isError: Bool
    var opensAISettings: Bool = false
    var targetSettingsTab: SettingsTab = .aiModels
}

@MainActor
final class WipaToolboxService: ObservableObject {
    static let shared = WipaToolboxService()

    @Published var isMicrophoneMuted: Bool = false
    @Published var isKeepAwakeActive: Bool = false
    @Published var keepAwakeStartedAt: Date?
    @Published var isRunningOCR: Bool = false
    @Published var isTranslating: Bool = false
    @Published var lastFeedback: ToolboxActionFeedback?

    private var savedMicInputVolume: Int = 75
    private var caffeinateProcess: Process?

    private init() {
        Task { await refreshMicrophoneMuteState() }
    }

    // MARK: - Unified 1-Click Tool Launcher

    func isToolActive(_ tool: WipaToolboxToolID) -> Bool {
        let coordinator = WipaCoordinator.shared
        switch tool {
        case .quickDictate, .aiPromptDictate, .promptEnhancerDictate, .voiceEdit:
            return coordinator.isDictationRecordingActive
        case .recordMeeting:
            return coordinator.isMeetingRecordingActive && coordinator.activeMeetingAudioSource == .micAndSystem
        case .recordSystemAudio:
            return coordinator.isMeetingRecordingActive && coordinator.activeMeetingAudioSource == .systemOnly
        case .recordVoiceMemo:
            return coordinator.isMeetingRecordingActive && coordinator.activeMeetingAudioSource == .micOnly
        case .recognizeTextOCR:
            return isRunningOCR
        case .voiceAssistant:
            return coordinator.isAgentVoiceRecordingActive
        case .quickTranslate:
            return isTranslating
        case .liveVideoTranslate:
            return LiveTranslationService.shared.isStandaloneActive
        case .muteMicrophone:
            return isMicrophoneMuted
        case .keepAwake:
            return isKeepAwakeActive
        default:
            return false
        }
    }

    func launch(
        _ tool: WipaToolboxToolID,
        dismissPopover: (() -> Void)? = nil,
        openMainWindow: (() -> Void)? = nil
    ) {
        let store = WipaStore.shared
        let coordinator = WipaCoordinator.shared

        // Guard inactive/unconfigured tools gracefully instead of failing mid-action (always allow stopping active tools)
        let readiness = WipaReadinessService.shared.readiness(for: tool)
        if !readiness.isReady && !isToolActive(tool) {
            let reason = readiness.reason ?? L10n.t("ยังไม่พร้อมใช้งาน กรุณาตรวจสอบการตั้งค่า", "Not ready yet — check Settings.")
            let title: String
            switch readiness.kind {
            case .needsConfig:
                title = L10n.t("ต้องตั้งค่าก่อนใช้งาน (\(tool.title))", "Setup Required (\(tool.title))")
            case .needsPermission:
                title = L10n.t("ต้องเปิดสิทธิ์ macOS (\(tool.title))", "Permission Required (\(tool.title))")
            case .needsData:
                title = L10n.t("ยังไม่มีข้อมูล (\(tool.title))", "Not Available Yet (\(tool.title))")
            case .ready:
                title = tool.title
            }
            lastFeedback = ToolboxActionFeedback(
                title: title,
                badge: readiness.needsSettings ? L10n.t("ตั้งค่า", "Setup") : L10n.t("รอข้อมูล", "Info"),
                text: reason,
                isError: readiness.needsSettings,
                opensAISettings: readiness.needsSettings,
                targetSettingsTab: readiness.kind == .needsPermission ? .permissionsHotkeys : .aiModels
            )
            return
        }

        store.recordToolUsage(tool)

        switch tool {
        case .quickDictate:
            dismissPopover?()
            Task {
                try? await Task.sleep(nanoseconds: 140_000_000)
                await coordinator.toggleDictationRecording()
            }

        case .aiPromptDictate:
            dismissPopover?()
            Task {
                try? await Task.sleep(nanoseconds: 140_000_000)
                if coordinator.isDictationRecordingActive {
                    await coordinator.finishDictationRecording()
                } else if coordinator.isAgentVoiceRecordingActive {
                    await coordinator.finishAgentVoiceRecording()
                } else {
                    await coordinator.startDictationRecording(isHold: false, isHandsFree: false, styleOverride: .aiPrompt)
                }
            }

        case .promptEnhancerDictate:
            dismissPopover?()
            Task {
                try? await Task.sleep(nanoseconds: 140_000_000)
                if coordinator.isDictationRecordingActive {
                    await coordinator.finishDictationRecording()
                } else if coordinator.isAgentVoiceRecordingActive {
                    await coordinator.finishAgentVoiceRecording()
                } else {
                    await coordinator.startDictationRecording(isHold: false, isHandsFree: false, styleOverride: .promptEnhancer)
                }
            }

        case .voiceEdit:
            if store.settings.provider == .onDevice {
                let msg = L10n.t(
                    "สั่งแก้ข้อความ (Voice Edit) ต้องเลือก AI Provider เช่น Claude CLI, Gemini, OpenAI หรือ OpenThai LLM ในหน้าตั้งค่า",
                    "Voice Edit requires an AI Provider (Claude CLI, Gemini, OpenAI, or OpenThai LLM) in Settings."
                )
                coordinator.showHUDTransient(.error(L10n.t("ต้องเลือก AI Provider ก่อนใช้ Voice Edit", "Select an AI Provider for Voice Edit")))
                lastFeedback = ToolboxActionFeedback(
                    title: L10n.t("ต้องตั้งค่า AI Provider", "AI Provider Required"),
                    badge: "Voice Edit",
                    text: msg,
                    isError: true,
                    opensAISettings: true
                )
                return
            }
            dismissPopover?()
            Task {
                try? await Task.sleep(nanoseconds: 220_000_000)
                await coordinator.toggleDictationRecording()
            }

        case .copyLastDictation:
            if let latest = store.dictations.first {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(latest.polishedText, forType: .string)
                WipaSoundService.shared.playSuccess()
                let msg = L10n.t("คัดลอกข้อความล่าสุดแล้ว", "Copied latest dictation")
                coordinator.showHUDTransient(.completed(msg))
                lastFeedback = ToolboxActionFeedback(
                    title: msg,
                    badge: latest.style.shortName,
                    text: latest.polishedText,
                    isError: false
                )
            } else {
                let msg = L10n.t("ยังไม่มีประวัติการพิมพ์เสียง", "No dictation history yet")
                coordinator.showHUDTransient(.error(msg))
                lastFeedback = ToolboxActionFeedback(title: msg, badge: "Info", text: "", isError: true)
            }

        case .recordMeeting:
            dismissPopover?()
            Task { await toggleOrStartMeeting(source: .micAndSystem) }

        case .recordSystemAudio:
            dismissPopover?()
            Task { await toggleOrStartMeeting(source: .systemOnly) }

        case .recordVoiceMemo:
            dismissPopover?()
            Task { await toggleOrStartMeeting(source: .micOnly) }

        case .importAudio:
            dismissPopover?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                self?.importAudioFile(openMainWindow: openMainWindow)
            }

        case .recognizeTextOCR:
            dismissPopover?()
            Task { await runScreenAreaOCR() }

        case .captureSlideFull:
            dismissPopover?()
            Task { await runCapture(mode: .fullScreen) }

        case .captureSlideWindow:
            dismissPopover?()
            Task { await runCapture(mode: .selectedWindow) }

        case .captureSlideArea:
            dismissPopover?()
            Task { await runCapture(mode: .cropRegion) }

        case .voiceAssistant:
            dismissPopover?()
            Task {
                try? await Task.sleep(nanoseconds: 140_000_000)
                await coordinator.toggleAgentVoiceRecording()
            }

        case .quickTranslate:
            Task { await runQuickTranslateClipboard() }

        case .liveVideoTranslate:
            dismissPopover?()
            Task { await LiveTranslationService.shared.toggleStandalone() }

        case .copySummaryChat:
            if let meeting = targetMeeting(in: store) {
                if meeting.summary == nil && meeting.fullTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let msg = L10n.t("บันทึก \"\(meeting.title)\" ยังไม่ได้สรุปผล กรุณากดสรุปก่อนส่งออก", "\"\(meeting.title)\" has no summary yet — summarize it first.")
                    coordinator.showHUDTransient(.error(L10n.t("บันทึกประชุมล่าสุดยังไม่ได้สรุปผล", "Latest meeting not summarized yet")))
                    lastFeedback = ToolboxActionFeedback(title: L10n.t("ยังไม่มีสรุปการประชุม", "Not Summarized Yet"), badge: meeting.title, text: msg, isError: true)
                    return
                }
                let text = MeetingExportService.shared.formatForChat(meeting)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                WipaSoundService.shared.playSuccess()
                let msg = L10n.t("คัดลอกสรุปสำหรับ LINE / Slack แล้ว", "Copied summary for LINE / Slack")
                coordinator.showHUDTransient(.completed(msg))
                lastFeedback = ToolboxActionFeedback(
                    title: msg,
                    badge: meeting.title,
                    text: text,
                    isError: false
                )
            } else {
                let msg = L10n.t("ยังไม่มีบันทึกการประชุม", "No meeting notes yet")
                coordinator.showHUDTransient(.error(msg))
                lastFeedback = ToolboxActionFeedback(title: msg, badge: "Info", text: "", isError: true)
            }

        case .draftFollowUpEmail:
            if let meeting = targetMeeting(in: store) {
                if meeting.summary == nil && meeting.fullTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let msg = L10n.t("บันทึก \"\(meeting.title)\" ยังไม่ได้สรุปผล กรุณากดสรุปก่อนร่างอีเมล", "\"\(meeting.title)\" has no summary yet — summarize it first.")
                    coordinator.showHUDTransient(.error(L10n.t("บันทึกประชุมล่าสุดยังไม่ได้สรุปผล", "Latest meeting not summarized yet")))
                    lastFeedback = ToolboxActionFeedback(title: L10n.t("ยังไม่มีสรุปการประชุม", "Not Summarized Yet"), badge: meeting.title, text: msg, isError: true)
                    return
                }
                dismissPopover?()
                MeetingExportService.shared.draftFollowUpEmail(meeting, store: store)
                WipaSoundService.shared.playSuccess()
                coordinator.showHUDTransient(.completed(L10n.t("เปิดร่างอีเมลใน Apple Mail แล้ว", "Opened follow-up draft in Mail")))
            } else {
                let msg = L10n.t("ยังไม่มีบันทึกการประชุม", "No meeting notes yet")
                coordinator.showHUDTransient(.error(msg))
                lastFeedback = ToolboxActionFeedback(title: msg, badge: "Info", text: "", isError: true)
            }

        case .muteMicrophone:
            Task { await toggleMicrophoneMute() }

        case .keepAwake:
            toggleKeepAwake()
        }
    }

    // MARK: - Meeting & Capture Helpers

    private func targetMeeting(in store: WipaStore) -> MeetingRecording? {
        if let id = store.selectedMeetingID, let found = store.meetings.first(where: { $0.id == id }) {
            return found
        }
        return store.meetings.first
    }

    private func toggleOrStartMeeting(source: MeetingAudioSource) async {
        let coordinator = WipaCoordinator.shared
        if coordinator.isMeetingRecordingActive {
            let title = coordinator.draftMeetingTitle
            let tpl = coordinator.draftMeetingTemplate
            coordinator.draftMeetingTitle = ""
            await coordinator.finishMeetingRecording(title: title, template: tpl)
        } else {
            WipaStore.shared.selectedSection = .meetings
            await coordinator.startMeetingRecording(source: source)
        }
    }

    private func importAudioFile(openMainWindow: (() -> Void)?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            WipaStore.shared.selectedSection = .meetings
            openMainWindow?()
            Task {
                await WipaCoordinator.shared.importMeetingAudio(
                    from: url,
                    template: WipaCoordinator.shared.draftMeetingTemplate
                )
            }
        }
    }

    private func runCapture(mode: SlideCaptureMode) async {
        let coordinator = WipaCoordinator.shared
        if coordinator.isMeetingRecordingActive {
            await coordinator.captureMeetingSlide(overrideMode: mode)
            return
        }

        // Standalone capture outside a meeting -> save to Desktop & copy image to Clipboard
        try? await Task.sleep(nanoseconds: 300_000_000)
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
        let stamp = Self.filenameTimestamp()
        let prefix: String
        let args: [String]
        switch mode {
        case .fullScreen:
            prefix = "Wipa-Screen"
            args = ["-x"]
        case .selectedWindow:
            prefix = "Wipa-Window"
            args = ["-i", "-W", "-x"]
        case .cropRegion:
            prefix = "Wipa-Area"
            args = ["-i", "-x"]
        }
        let destURL = desktop.appendingPathComponent("\(prefix)-\(stamp).png")
        let captured = await runScreenCapture(arguments: args + [destURL.path], outputURL: destURL)
        guard captured else { return }

        if let image = NSImage(contentsOf: destURL) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([image])
        }
        WipaSoundService.shared.playSuccess()
        let msg = L10n.t("บันทึกภาพลง Desktop และคัดลอกแล้ว", "Saved to Desktop & copied to clipboard")
        coordinator.showHUDTransient(.completed(msg))
        lastFeedback = ToolboxActionFeedback(
            title: msg,
            badge: destURL.lastPathComponent,
            text: destURL.path,
            isError: false
        )
    }

    // MARK: - Micro-Tool 1: Recognize Text (Screen Area OCR)

    func runScreenAreaOCR() async {
        guard !isRunningOCR else { return }
        let coordinator = WipaCoordinator.shared
        let store = WipaStore.shared

        try? await Task.sleep(nanoseconds: 180_000_000)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("wipa-ocr-\(UUID().uuidString).png")
        let captured = await runScreenCapture(arguments: ["-i", "-x", tempURL.path], outputURL: tempURL)
        guard captured else { return }

        isRunningOCR = true
        coordinator.setHUD(.processing(L10n.t("กำลังอ่านข้อความจากหน้าจอ (OCR)...", "Recognizing screen text (OCR)...")))
        defer {
            try? FileManager.default.removeItem(at: tempURL)
            isRunningOCR = false
        }

        let result = await SlideOCRService.shared.extractText(from: tempURL, settings: store.settings)
        let clean = result.text.trimmingCharacters(in: .whitespacesAndNewlines)

        if clean.isEmpty {
            let msg = L10n.t("ไม่พบข้อความในพื้นที่ที่เลือก", "No text detected in selected area")
            coordinator.showHUDTransient(.error(msg))
            lastFeedback = ToolboxActionFeedback(title: msg, badge: result.engineUsed, text: "", isError: true)
            return
        }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(clean, forType: .string)
        WipaSoundService.shared.playSuccess()
        let msg = L10n.t("คัดลอกข้อความ OCR แล้ว (\(clean.count) ตัวอักษร)", "Copied OCR text (\(clean.count) chars)")
        coordinator.showHUDTransient(.completed(msg))
        lastFeedback = ToolboxActionFeedback(
            title: msg,
            badge: result.engineUsed.isEmpty ? "OCR" : result.engineUsed,
            text: clean,
            isError: false
        )
        WipaLogger.shared.info("Toolbox", "Screen OCR (\(result.engineUsed)) copied \(clean.count) chars")
    }

    // MARK: - Micro-Tool 2: Quick Translate Clipboard (Thai <-> English)

    func runQuickTranslateClipboard() async {
        guard !isTranslating else { return }
        let coordinator = WipaCoordinator.shared
        let store = WipaStore.shared

        let source = (NSPasteboard.general.string(forType: .string) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            let msg = L10n.t("คัดลอกข้อความที่ต้องการแปลก่อนกดปุ่มนี้", "Copy text to clipboard before translating")
            coordinator.showHUDTransient(.error(msg))
            lastFeedback = ToolboxActionFeedback(title: msg, badge: "Translate", text: "", isError: true)
            return
        }

        isTranslating = true
        coordinator.setHUD(.processing(L10n.t("กำลังแปลข้อความด้วย AI...", "Translating clipboard text...")))
        defer { isTranslating = false }

        do {
            let res = try await AIService.shared.translateText(source, settings: store.settings)
            guard !res.translated.isEmpty else {
                let msg = L10n.t("ไม่ได้รับคำแปลจาก AI", "Empty translation returned")
                coordinator.showHUDTransient(.error(msg))
                lastFeedback = ToolboxActionFeedback(title: msg, badge: "Error", text: "", isError: true)
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(res.translated, forType: .string)
            WipaSoundService.shared.playSuccess()
            let msg = L10n.t("แปลและคัดลอกแล้ว (\(res.directionLabel))", "Translated & copied (\(res.directionLabel))")
            coordinator.showHUDTransient(.completed(msg))
            lastFeedback = ToolboxActionFeedback(
                title: msg,
                badge: res.directionLabel,
                text: res.translated,
                isError: false
            )
            WipaLogger.shared.info("Toolbox", "Quick Translate (\(res.directionLabel)) copied \(res.translated.count) chars")
        } catch {
            let msg = error.localizedDescription
            coordinator.showHUDTransient(.error(msg))
            lastFeedback = ToolboxActionFeedback(
                title: L10n.t("แปลข้อความไม่สำเร็จ", "Translation Failed"),
                badge: "AI",
                text: msg,
                isError: true,
                opensAISettings: store.settings.provider == .onDevice
            )
        }
    }

    // MARK: - Micro-Tool 3: Mute / Unmute System Microphone

    func refreshMicrophoneMuteState() async {
        let output = await runCommandOutput(executable: "/usr/bin/osascript", arguments: ["-e", "input volume of (get volume settings)"])
        if let vol = Int(output.trimmingCharacters(in: .whitespacesAndNewlines)) {
            isMicrophoneMuted = (vol == 0)
            if vol > 0 {
                savedMicInputVolume = vol
            }
        }
    }

    func toggleMicrophoneMute() async {
        await refreshMicrophoneMuteState()
        let coordinator = WipaCoordinator.shared
        if isMicrophoneMuted {
            let restore = max(40, savedMicInputVolume)
            _ = await runCommandOutput(executable: "/usr/bin/osascript", arguments: ["-e", "set volume input volume \(restore)"])
            isMicrophoneMuted = false
            WipaSoundService.shared.playStart()
            coordinator.showHUDTransient(.completed(L10n.t("เปิดไมโครโฟนแล้ว (\(restore)%)", "Microphone Unmuted (\(restore)%)")))
        } else {
            _ = await runCommandOutput(executable: "/usr/bin/osascript", arguments: ["-e", "set volume input volume 0"])
            isMicrophoneMuted = true
            WipaSoundService.shared.playCancel()
            coordinator.showHUDTransient(.completed(L10n.t("ปิดเสียงไมโครโฟนแล้ว", "Microphone Muted")))
        }
    }

    // MARK: - Micro-Tool 4: Keep Awake (caffeinate -di)

    func toggleKeepAwake() {
        let coordinator = WipaCoordinator.shared
        if isKeepAwakeActive {
            stopKeepAwake()
            WipaSoundService.shared.playCancel()
            coordinator.showHUDTransient(.completed(L10n.t("ปิดโหมดกันหน้าจอหลับแล้ว", "Keep Awake Turned Off")))
        } else {
            startKeepAwake()
            WipaSoundService.shared.playSuccess()
            coordinator.showHUDTransient(.completed(L10n.t("เปิดโหมดกันหน้าจอหลับแล้ว", "Keep Awake Active")))
        }
    }

    private func startKeepAwake() {
        stopKeepAwake()
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        proc.arguments = ["-d", "-i", "-w", "\(ProcessInfo.processInfo.processIdentifier)"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            caffeinateProcess = proc
            isKeepAwakeActive = true
            keepAwakeStartedAt = Date()
            WipaLogger.shared.info("Toolbox", "Keep Awake started (caffeinate pid=\(proc.processIdentifier))")
        } catch {
            WipaLogger.shared.error("Toolbox", "Failed to start caffeinate: \(error.localizedDescription)")
        }
    }

    func stopKeepAwake() {
        if let proc = caffeinateProcess, proc.isRunning {
            proc.terminate()
        }
        caffeinateProcess = nil
        isKeepAwakeActive = false
        keepAwakeStartedAt = nil
    }

    func cleanupOnTerminate() {
        stopKeepAwake()
    }

    // MARK: - Subprocess Utilities

    private func runScreenCapture(arguments: [String], outputURL: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                proc.arguments = arguments
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    let fileSize = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int) ?? 0
                    let ok = proc.terminationStatus == 0 && fileSize > 0
                    if !ok {
                        try? FileManager.default.removeItem(at: outputURL)
                    }
                    continuation.resume(returning: ok)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func runCommandOutput(executable: String, arguments: [String]) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    continuation.resume(returning: String(data: data, encoding: .utf8) ?? "")
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }

    private static func filenameTimestamp() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        return df.string(from: Date())
    }
}
