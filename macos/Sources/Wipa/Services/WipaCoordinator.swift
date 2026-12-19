import Foundation
import AppKit

struct PendingAccidentalMeetingStop {
    let title: String
    let template: SummaryTemplate
    let audioSource: MeetingAudioSource
    let durationSeconds: TimeInterval
    let audioFileName: String
    let micAudioFileName: String?
    let systemAudioFileName: String?
    let micOnlyURL: URL?
    let highlightTimestamps: [TimeInterval]
    let slides: [MeetingSlideSnapshot]
    let slideTimeline: [SlideTimelineEvent]
    let transcript: [TranscriptSegment]
    let liveDigests: [LiveMeetingBlockDigest]
    let filesToDeleteOnDiscard: [URL]
}

@MainActor
final class WipaCoordinator: ObservableObject {
    static let shared = WipaCoordinator()

    @Published var isBusy: Bool = false
    @Published var errorMessage: String?
    @Published var draftMeetingTitle: String = ""
    @Published var draftMeetingTemplate: SummaryTemplate = .meetingNotes
    @Published var isConfirmingCancelMeeting: Bool = false
    @Published var isShowingSilenceGuardPrompt: Bool = false
    @Published var pendingAccidentalMeetingStop: PendingAccidentalMeetingStop?
    @Published var continuousSilenceSeconds: Int = 0
    @Published var activeDictationContext: DictationContextSnapshot = .empty
    @Published var activeDictationTriggerIsHold: Bool = false
    @Published var activeDictationIsHandsFreeLocked: Bool = false

    let store = WipaStore.shared
    let recorder = AudioRecorderService.shared
    let openThaiStream = OpenThaiStreamingService.shared
    let systemCapture = SystemMeetingCaptureService.shared
    let contextService = ActiveContextService.shared
    let ai = AIService.shared
    let hotkeys = HotkeyAndPasteService.shared
    let executor = AgentExecutorService.shared

    @Published var activeStreamingPurpose: AudioRecorderService.RecordingPurpose?
    private var hudDismissTask: Task<Void, Never>?
    private var silenceGuardTimer: Timer?
    private var activeMeetingSource: MeetingAudioSource = .micAndSystem
    private var oneShotDictationStyleOverride: DictationStyle?
    private var dictationStartTime: Date?
    private var isStartingDictation: Bool = false
    private var pendingHoldToTalkRelease: Bool = false
    private var activeDictationProcessingTask: Task<Void, Never>?
    private var meetingProcessingTasks: [UUID: Task<Void, Never>] = [:]
    @Published var activeProcessingMeetingIDs: Set<UUID> = []
    @Published var processingStatusByMeeting: [UUID: String] = [:]
    @Published var translatingMeetingIDs: Set<UUID> = []
    @Published var runningActionStartTimes: [UUID: Date] = [:]

    var activeMeetingAudioSource: MeetingAudioSource {
        activeMeetingSource
    }

    var isDictationRecordingActive: Bool {
        (recorder.isRecording && recorder.activeMode == .dictation)
            || (openThaiStream.isStreaming && activeStreamingPurpose == .dictation)
    }

    var isAgentVoiceRecordingActive: Bool {
        (recorder.isRecording && recorder.activeMode == .agentCommand)
            || (openThaiStream.isStreaming && activeStreamingPurpose == .agentCommand)
    }

    private init() {}

    func setup() {
        WipaLogger.shared.info("App", "WipaCoordinator setup started (provider=\(store.settings.provider.rawValue), asr=\(store.settings.asrEngine.rawValue))")
        hotkeys.onDictationHotkey = { [weak self] in
            Task { @MainActor in
                await self?.toggleDictationRecording()
            }
        }
        hotkeys.onAgentHotkey = { [weak self] in
            Task { @MainActor in
                await self?.toggleAgentVoiceRecording()
            }
        }
        hotkeys.onSlideCaptureHotkey = { [weak self] in
            Task { @MainActor in
                await self?.handleSlideHotkeyTriggered()
            }
        }
        hotkeys.onHoldToTalkStart = { [weak self] isHandsFree in
            Task { @MainActor in
                await self?.startDictationRecording(isHold: !isHandsFree, isHandsFree: isHandsFree)
            }
        }
        hotkeys.onHoldToTalkRelease = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let isDictating = (self.openThaiStream.isStreaming && self.activeStreamingPurpose == .dictation)
                    || (self.recorder.isRecording && self.recorder.activeMode == .dictation)
                if isDictating {
                    await self.finishDictationRecording()
                } else if self.isStartingDictation {
                    self.pendingHoldToTalkRelease = true
                }
            }
        }
        hotkeys.onHoldToTalkAbort = { [weak self] in
            Task { @MainActor in
                await self?.cancelActiveVoiceRecording()
            }
        }
        hotkeys.registerHotkeys(
            dictationPreset: store.settings.dictationHotkey,
            agentPreset: store.settings.agentHotkey,
            slidePreset: store.settings.slideCaptureHotkey
        )
        hotkeys.configureHoldToTalkMonitor(
            preset: store.settings.holdToTalkKey,
            doubleTapEnabled: store.settings.enableDoubleTapHandsFree
        )
    }

    private func handleSlideHotkeyTriggered() async {
        guard isMeetingRecordingActive else {
            showHUDTransient(.error(L10n.t("เริ่มอัดเสียงใน 'บันทึก & สรุป' ก่อนกดเก็บสไลด์", "Start a meeting recording before capturing slides")))
            return
        }
        await captureMeetingSlide()
    }

    // MARK: - Quick Dictate Flow

    func toggleDictationRecording() async {
        if openThaiStream.isStreaming {
            if activeStreamingPurpose == .dictation {
                await finishDictationRecording()
            } else if activeStreamingPurpose == .agentCommand {
                await finishAgentVoiceRecording()
            } else {
                await cancelActiveVoiceRecording()
            }
            return
        }

        if recorder.isRecording {
            if recorder.activeMode == .dictation {
                await finishDictationRecording()
            } else if recorder.activeMode == .agentCommand {
                await finishAgentVoiceRecording()
            } else {
                showHUDTransient(.error(L10n.t("กำลังอัดเสียงประชุมอยู่ กรุณาหยุดการประชุมก่อน", "A meeting recording is currently active")))
            }
            return
        }

        await startDictationRecording(isHold: false, isHandsFree: false)
    }

    func startDictationRecording(isHold: Bool, isHandsFree: Bool, styleOverride: DictationStyle? = nil) async {
        guard !openThaiStream.isStreaming && !recorder.isRecording && !isStartingDictation else { return }

        // Prevent race condition when user re-triggers while previous dictation is still processing
        if isBusy {
            let msg = L10n.t("กำลังประมวลผลเสียงรอบก่อนหน้าอยู่ กรุณารอสักครู่", "Still processing previous audio — please wait")
            WipaLogger.shared.warning("Dictation", "Ignored start while busy")
            showHUDTransient(.error(msg))
            hotkeys.resetHoldToTalkState()
            return
        }

        // Fail loud if selected AI provider is missing required credentials/CLI
        if let issue = ai.configurationIssue(settings: store.settings) {
            errorMessage = issue
            showHUDTransient(.error(L10n.t("ยังไม่ได้ตั้งค่า AI — ตรวจสอบหน้าตั้งค่า", "AI not configured — check Settings")))
            hotkeys.resetHoldToTalkState()
            return
        }

        isStartingDictation = true
        pendingHoldToTalkRelease = false
        defer { isStartingDictation = false }

        oneShotDictationStyleOverride = styleOverride
        activeDictationTriggerIsHold = isHold
        activeDictationIsHandsFreeLocked = isHandsFree

        // Capture active macOS app, window title, selected text & nearby text BEFORE starting HUD
        activeDictationContext = contextService.captureSnapshot(readScreenText: store.settings.enableContextAwareness)

        // Check OpenThai 2.0 ASR Streaming (real-time live stream, no 60s limit)
        if store.settings.asrEngine == .openThaiStreaming {
            let ready = await openThaiStream.pingASRServer(baseURL: store.settings.openThaiASRBaseURL)
            guard ready else {
                let msg = "ไม่สามารถเชื่อมต่อ OpenThai 2.0 ASR Streaming ที่ \(store.settings.openThaiASRBaseURL) ได้ กรุณากด \"เปิด Local ASR\" ในหน้าตั้งค่าหรือตรวจสอบเซิร์ฟเวอร์"
                WipaLogger.shared.error("Dictation", msg)
                errorMessage = msg
                showHUDTransient(.error(L10n.t("OpenThai ASR Server ไม่ตอบสนอง", "OpenThai ASR Server unreachable")))
                return
            }
            do {
                activeStreamingPurpose = .dictation
                try await openThaiStream.startLiveStreaming(baseURL: store.settings.openThaiASRBaseURL)
                dictationStartTime = Date()
                armEscapeCancel()
                setHUD(.recordingDictation)
                if pendingHoldToTalkRelease {
                    pendingHoldToTalkRelease = false
                    await finishDictationRecording()
                }
                return
            } catch {
                activeStreamingPurpose = nil
                WipaLogger.shared.error("Dictation", "OpenThai live stream failed: \(error.localizedDescription)")
                errorMessage = L10n.t("เริ่มสตรีม OpenThai ASR ไม่สำเร็จ: \(error.localizedDescription)", "Failed to start OpenThai ASR stream: \(error.localizedDescription)")
                showHUDTransient(.error(L10n.t("เริ่มสตรีม OpenThai ASR ไม่สำเร็จ", "OpenThai ASR stream failed")))
                return
            }
        } else if store.settings.asrEngine == .auto {
            // In auto mode: if bilingual/English is selected and Local Whisper Multilingual is ready,
            // use file capture -> Local Whisper for accurate mixed Thai-English.
            // Otherwise prefer live OpenThai 2.0 ASR Streaming whenever ready.
            let openThaiReady = await openThaiStream.pingASRServer(baseURL: store.settings.openThaiASRBaseURL)
            let preferWhisperForBilingual = store.settings.language != .thai && openThaiStream.whisperReady
            if openThaiReady && !preferWhisperForBilingual {
                do {
                    activeStreamingPurpose = .dictation
                    try await openThaiStream.startLiveStreaming(baseURL: store.settings.openThaiASRBaseURL)
                    dictationStartTime = Date()
                    WipaLogger.shared.info("Dictation", "Auto mode connected to live OpenThai 2.0 ASR Streaming")
                    armEscapeCancel()
                    setHUD(.recordingDictation)
                    if pendingHoldToTalkRelease {
                        pendingHoldToTalkRelease = false
                        await finishDictationRecording()
                    }
                    return
                } catch {
                    activeStreamingPurpose = nil
                    WipaLogger.shared.warning("Dictation", "Auto OpenThai stream error: \(error.localizedDescription) — falling back to file capture")
                }
            } else if preferWhisperForBilingual {
                WipaLogger.shared.info("Dictation", "Auto mode routing bilingual dictation to Local Whisper Multilingual")
            }
        }

        let fileName = "dictation-\(UUID().uuidString).m4a"
        let url = store.audioURL(for: fileName)
        do {
            try await recorder.startRecording(to: url, purpose: .dictation)
            dictationStartTime = Date()
            WipaLogger.shared.info("Dictation", "Started file recording -> \(fileName)")
            armEscapeCancel()
            setHUD(.recordingDictation)
            if pendingHoldToTalkRelease {
                pendingHoldToTalkRelease = false
                await finishDictationRecording()
            }
        } catch {
            WipaLogger.shared.error("Dictation", "Mic recording failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            showHUDTransient(.error(error.localizedDescription))
        }
    }

    private func armEscapeCancel() {
        WipaSoundService.shared.playStart()
        hotkeys.startEscapeCancelMonitor { [weak self] in
            Task { @MainActor in
                await self?.cancelActiveVoiceRecording()
            }
        }
    }

    func cancelActiveVoiceRecording() async {
        pendingHoldToTalkRelease = false
        hotkeys.stopEscapeCancelMonitor()
        hotkeys.resetHoldToTalkState()
        activeDictationTriggerIsHold = false
        activeDictationIsHandsFreeLocked = false
        dictationStartTime = nil
        var cancelled = false
        if openThaiStream.isStreaming {
            activeStreamingPurpose = nil
            _ = await openThaiStream.stopLiveStreaming()
            cancelled = true
        }
        if recorder.isRecording && (recorder.activeMode == .dictation || recorder.activeMode == .agentCommand) {
            recorder.cancelRecording()
            cancelled = true
        }
        if cancelled {
            WipaSoundService.shared.playCancel()
            WipaLogger.shared.info("Dictation", "Cancelled active voice recording via Esc / HUD")
            showHUDTransient(.completed(L10n.t("ยกเลิกการอัดเสียงแล้ว", "Recording cancelled")))
        }
    }

    func cancelActiveProcessing() async {
        hotkeys.stopEscapeCancelMonitor()
        if let task = activeDictationProcessingTask {
            task.cancel()
            activeDictationProcessingTask = nil
            isBusy = false
            WipaSoundService.shared.playCancel()
            WipaLogger.shared.info("Dictation", "Cancelled active dictation processing via Esc / HUD")
            showHUDTransient(.completed(L10n.t("ยกเลิกการประมวลผลแล้ว", "Processing cancelled")))
        } else if isBusy {
            isBusy = false
            WipaSoundService.shared.playCancel()
            showHUDTransient(.completed(L10n.t("ยกเลิกการประมวลผลแล้ว", "Processing cancelled")))
        }
    }

    private func armProcessingEscapeCancel() {
        hotkeys.startEscapeCancelMonitor { [weak self] in
            Task { @MainActor in
                await self?.cancelActiveProcessing()
            }
        }
    }

    var isVoiceCommandEditActive: Bool {
        store.settings.enableVoiceCommandMode && activeDictationContext.hasSelectedText
    }

    private func extractVoiceSubmitIntent(from text: String) -> (cleanedText: String, shouldSubmit: Bool) {
        guard store.settings.enableVoiceAutoSubmit else {
            return (text, false)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trailingPunctuation = CharacterSet(charactersIn: " .!?,;:\"'")
        let strippedTail = trimmed.trimmingCharacters(in: trailingPunctuation)
        let lower = strippedTail.lowercased()

        let cues = [
            "ส่งข้อความเลยครับ", "ส่งข้อความเลยค่ะ", "ส่งข้อความเลย",
            "กดส่งเลยครับ", "กดส่งเลยค่ะ", "กดส่งเลย",
            "ส่งเลยครับ", "ส่งเลยค่ะ", "ส่งเลย",
            "submit now", "send it", "hit enter"
        ]

        for cue in cues {
            if lower.hasSuffix(cue) {
                let prefixEnd = strippedTail.index(strippedTail.endIndex, offsetBy: -cue.count)
                let remaining = String(strippedTail[..<prefixEnd])
                    .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.:;-")))
                // Only auto-submit when there is real message content before the cue
                if !remaining.isEmpty {
                    return (remaining, true)
                }
            }
        }
        return (text, false)
    }

    func finishDictationRecording() async {
        hotkeys.stopEscapeCancelMonitor()
        hotkeys.resetHoldToTalkState()
        activeDictationTriggerIsHold = false
        activeDictationIsHandsFreeLocked = false
        if openThaiStream.isStreaming && activeStreamingPurpose == .dictation {
            activeStreamingPurpose = nil
            let elapsed = dictationStartTime.map { Date().timeIntervalSince($0) }
            dictationStartTime = nil
            let streamed = await openThaiStream.stopLiveStreaming()
            let duration = streamed.duration > 0 ? streamed.duration : (elapsed ?? 0)
            let trimmedRaw = streamed.text.trimmingCharacters(in: .whitespacesAndNewlines)

            if duration < 0.5 || trimmedRaw.isEmpty {
                WipaSoundService.shared.playCancel()
                if duration < 0.5 {
                    WipaLogger.shared.info("Dictation", "Short-audio guard cancelled live dictation (duration=\(String(format: "%.2f", duration))s)")
                    showHUDTransient(.completed(L10n.t("กดสั้นเกินไป — ยกเลิกอัตโนมัติ", "Too short — ignored")))
                } else {
                    let msg = "ไม่พบคำพูดจาก OpenThai 2.0 ASR Streaming (ระยะเวลา \(String(format: "%.1f", duration)) วินาที) กรุณาเช็กไมโครโฟน"
                    WipaLogger.shared.warning("Dictation", msg)
                    errorMessage = msg
                    showHUDTransient(.error(L10n.t("ไม่พบคำพูดจากไมโครโฟน", "No speech detected from microphone")))
                }
                return
            }

            let ctx = activeDictationContext
            let styleOverride = oneShotDictationStyleOverride
            oneShotDictationStyleOverride = nil
            let resolvedStyle = styleOverride ?? ctx.effectiveStyle(for: store.settings.dictationStyle)
            let contextBlock = store.settings.enableContextAwareness
                ? ctx.promptContextBlock(includeScreenText: !isVoiceCommandEditActive)
                : ""
            let commandMode = isVoiceCommandEditActive

            let polishStart = Date()
            let submitCheck = commandMode
                ? (cleanedText: streamed.text, shouldSubmit: false)
                : extractVoiceSubmitIntent(from: streamed.text)
            let spokenForProcessing = submitCheck.cleanedText
            let shouldAutoSubmit = submitCheck.shouldSubmit

            // Fast-path: Exact Voice Snippet match expands immediately (<10ms) with zero LLM wait!
            if !commandMode, let snippet = store.exactSnippetMatch(for: spokenForProcessing) {
                let expanded = store.expandSnippetTemplate(snippet.expansion)
                let pasted = hotkeys.copyAndAutoPaste(
                    text: expanded,
                    autoPaste: store.settings.autoPasteEnabled,
                    preserveClipboard: store.settings.preserveClipboardOnAutoPaste,
                    pressEnterAfterPaste: shouldAutoSubmit
                )
                let entry = DictationEntry(
                    rawText: streamed.text,
                    polishedText: expanded,
                    style: resolvedStyle,
                    language: store.settings.language,
                    durationSeconds: streamed.duration,
                    pastedAutomatically: pasted,
                    providerUsed: .onDevice,
                    targetAppName: ctx.appName.isEmpty ? nil : ctx.appName,
                    polishLatencySeconds: Date().timeIntervalSince(polishStart)
                )
                store.dictations.insert(entry, at: 0)
                let msg = pasted
                    ? (shouldAutoSubmit
                       ? L10n.t("แทรกและส่ง Snippet แล้ว ↵", "Inserted & sent snippet ↵")
                       : L10n.t("แทรก Snippet \"\(snippet.triggerPhrase)\" แล้ว", "Inserted snippet \"\(snippet.triggerPhrase)\""))
                    : L10n.t("คัดลอก Snippet แล้ว", "Copied snippet")
                WipaSoundService.shared.playSuccess()
                WipaLogger.shared.info("Snippet", "Instant snippet match '\(snippet.triggerPhrase)' (\(expanded.count) chars, autoSubmit=\(shouldAutoSubmit))")
                store.lastStatusBanner = msg
                showHUDTransient(.completed(msg))
                return
            }

            isBusy = true
            armProcessingEscapeCancel()
            setHUD(.processing(commandMode
                               ? L10n.t("กำลังแก้ข้อความตามคำสั่งเสียง...", "Editing selected text by voice...")
                               : L10n.t("กำลังเกลาคำ (\(resolvedStyle.shortName))...", "Polishing (\(resolvedStyle.shortName))...")))
            let liveTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    self.hotkeys.stopEscapeCancelMonitor()
                    self.isBusy = false
                    self.activeDictationProcessingTask = nil
                }
                do {
                    try Task.checkCancellation()
                    let outputRaw: String
                    if commandMode {
                        outputRaw = try await self.ai.transformSelectedText(
                            selectedText: ctx.selectedText,
                            instruction: streamed.text,
                            settings: self.store.settings,
                            dictionaryContext: self.store.dictionaryPromptContext(),
                            extraContext: contextBlock
                        )
                    } else {
                        outputRaw = try await self.ai.polishExistingText(
                            rawText: spokenForProcessing,
                            settings: self.store.settings,
                            dictionaryContext: self.store.dictionaryPromptContext(),
                            styleOverride: resolvedStyle,
                            extraContext: contextBlock
                        )
                    }
                    try Task.checkCancellation()
                    let finalPolished = self.store.applySnippets(to: self.store.applyDictionary(to: outputRaw)).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !finalPolished.isEmpty else {
                        throw NSError(domain: "Wipa.Dictation", code: 10, userInfo: [NSLocalizedDescriptionKey: "AI ส่งผลลัพธ์ว่างเปล่ากลับมา"])
                    }
                    let pasted = self.hotkeys.copyAndAutoPaste(
                        text: finalPolished,
                        autoPaste: self.store.settings.autoPasteEnabled,
                        preserveClipboard: self.store.settings.preserveClipboardOnAutoPaste,
                        pressEnterAfterPaste: shouldAutoSubmit
                    )
                    let latency = Date().timeIntervalSince(polishStart)

                    let rawRecord = commandMode
                        ? "คำสั่ง: \(streamed.text)\nต้นฉบับ: \(ctx.selectedText)"
                        : streamed.text

                    let entry = DictationEntry(
                        rawText: rawRecord,
                        polishedText: finalPolished,
                        style: resolvedStyle,
                        language: self.store.settings.language,
                        durationSeconds: streamed.duration,
                        pastedAutomatically: pasted,
                        providerUsed: self.store.settings.provider,
                        targetAppName: ctx.appName.isEmpty ? nil : ctx.appName,
                        isVoiceCommandEdit: commandMode,
                        polishLatencySeconds: latency
                    )
                    self.store.dictations.insert(entry, at: 0)
                    let statusMsg: String
                    if let fallbackWarning = self.ai.lastPolishFallbackWarning {
                        statusMsg = fallbackWarning
                    } else if commandMode {
                        statusMsg = pasted ? L10n.t("แก้ข้อความแทนที่แล้ว", "Replaced selected text") : L10n.t("คัดลอกข้อความที่แก้แล้ว", "Copied edited text")
                    } else if pasted && shouldAutoSubmit {
                        statusMsg = L10n.t("พิมพ์และส่งข้อความแล้ว ↵", "Pasted & submitted ↵")
                    } else {
                        statusMsg = pasted ? L10n.t("พิมพ์ข้อความลงแอปแล้ว", "Pasted into app") : L10n.t("คัดลอกข้อความลงคลิปบอร์ดแล้ว", "Copied to clipboard")
                    }
                    WipaSoundService.shared.playSuccess()
                    WipaLogger.shared.info("Dictation", "Live \(commandMode ? "voice-edit" : "dictation") complete (\(finalPolished.count) chars, pasted=\(pasted))")
                    self.store.lastStatusBanner = statusMsg
                    self.showHUDTransient(.completed(statusMsg))
                } catch is CancellationError {
                    WipaLogger.shared.info("Dictation", "Live dictation task cancelled")
                } catch {
                    if Task.isCancelled { return }
                    WipaLogger.shared.error("Dictation", "Polish/edit failed (preserving raw transcript): \(error.localizedDescription)")
                    let fallbackText = self.store.applyDictionary(to: streamed.text)
                    let savedEntry = DictationEntry(
                        rawText: streamed.text,
                        polishedText: fallbackText,
                        style: resolvedStyle,
                        language: self.store.settings.language,
                        durationSeconds: streamed.duration,
                        pastedAutomatically: false,
                        providerUsed: .onDevice,
                        targetAppName: ctx.appName.isEmpty ? nil : ctx.appName,
                        isVoiceCommandEdit: commandMode
                    )
                    self.store.dictations.insert(savedEntry, at: 0)
                    self.errorMessage = "ถอดเสียงสำเร็จ (\(streamed.text.count) ตัวอักษร — เก็บข้อความดิบไว้ในประวัติให้แล้ว) แต่ประมวลผลด้วย \(self.store.settings.provider.shortName) ไม่สำเร็จ:\n\n\(error.localizedDescription)"
                    self.showHUDTransient(.error(L10n.t("ประมวลผลไม่สำเร็จ — เก็บข้อความดิบไว้แล้ว", "Polish failed — raw text saved")))
                }
            }
            activeDictationProcessingTask = liveTask
            await liveTask.value
            return
        }

        guard let capture = recorder.stopRecording() else {
            dictationStartTime = nil
            return
        }
        let elapsed = dictationStartTime.map { Date().timeIntervalSince($0) }
        dictationStartTime = nil
        let effectiveDuration = capture.duration > 0 ? capture.duration : (elapsed ?? 0)
        WipaLogger.shared.info("Dictation", "Stopped file recording (duration=\(String(format: "%.2f", effectiveDuration))s)")

        if effectiveDuration < 0.5 {
            try? FileManager.default.removeItem(at: capture.url)
            WipaSoundService.shared.playCancel()
            WipaLogger.shared.info("Dictation", "Short-audio guard cancelled file dictation (duration=\(String(format: "%.2f", effectiveDuration))s)")
            showHUDTransient(.completed(L10n.t("กดสั้นเกินไป — ยกเลิกอัตโนมัติ", "Too short — ignored")))
            return
        }

        let ctx = activeDictationContext
        let styleOverride = oneShotDictationStyleOverride
        oneShotDictationStyleOverride = nil
        let resolvedStyle = styleOverride ?? ctx.effectiveStyle(for: store.settings.dictationStyle)
        let contextBlock = store.settings.enableContextAwareness
            ? ctx.promptContextBlock(includeScreenText: !isVoiceCommandEditActive)
            : ""
        let commandMode = isVoiceCommandEditActive

        let filePolishStart = Date()
        isBusy = true
        armProcessingEscapeCancel()
        setHUD(.processing(commandMode
                           ? L10n.t("กำลังแก้ข้อความตามคำสั่งเสียง...", "Editing selected text by voice...")
                           : L10n.t("กำลังถอดเสียงและเกลาคำ (\(resolvedStyle.shortName))...", "Transcribing & polishing (\(resolvedStyle.shortName))...")))

        let fileTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.hotkeys.stopEscapeCancelMonitor()
                self.isBusy = false
                self.activeDictationProcessingTask = nil
            }
            do {
                try Task.checkCancellation()
                let rawText: String
                let outputRaw: String
                let providerUsed: AIProvider

                if commandMode {
                    let instruction = try await self.ai.transcribeAudioOnly(audioURL: capture.url, settings: self.store.settings)
                    try Task.checkCancellation()
                    guard !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw NSError(domain: "Wipa.Dictation", code: 11, userInfo: [NSLocalizedDescriptionKey: "ไม่ได้รับคำสั่งเสียงสำหรับแก้ข้อความ"])
                    }
                    rawText = "คำสั่ง: \(instruction)\nต้นฉบับ: \(ctx.selectedText)"
                    outputRaw = try await self.ai.transformSelectedText(
                        selectedText: ctx.selectedText,
                        instruction: instruction,
                        settings: self.store.settings,
                        dictionaryContext: self.store.dictionaryPromptContext(),
                        extraContext: contextBlock
                    )
                    providerUsed = self.store.settings.provider
                } else {
                    let result = try await self.ai.transcribeAndPolishDictation(
                        audioURL: capture.url,
                        settings: self.store.settings,
                        dictionaryContext: self.store.dictionaryPromptContext(),
                        styleOverride: resolvedStyle,
                        extraContext: contextBlock
                    )
                    rawText = result.rawText
                    outputRaw = result.polishedText
                    providerUsed = result.providerUsed
                }
                try Task.checkCancellation()

                let rawSubmitCheck = commandMode
                    ? (cleanedText: outputRaw, shouldSubmit: false)
                    : self.extractVoiceSubmitIntent(from: outputRaw)
                let finalPolished = self.store.applySnippets(to: self.store.applyDictionary(to: rawSubmitCheck.cleanedText)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !finalPolished.isEmpty else {
                    let preserved = self.preserveFailedAudio(capture.url)
                    let msg = "ถอดเสียงได้ค่าว่าง (อัดไป \(String(format: "%.1f", capture.duration)) วินาที) — เก็บไฟล์เสียงสำรองไว้ให้แล้วที่ \(preserved.lastPathComponent) กรุณาตรวจไมโครโฟนหรือเปิดใช้ OpenThai 2.0 ASR Streaming"
                    WipaLogger.shared.error("Dictation", msg)
                    self.errorMessage = msg
                    self.showHUDTransient(.error(L10n.t("ถอดเสียงได้ค่าว่าง (เก็บไฟล์สำรองไว้แล้ว)", "Empty transcript (audio backup saved)")))
                    return
                }

                try? FileManager.default.removeItem(at: capture.url)
                let pasted = self.hotkeys.copyAndAutoPaste(
                    text: finalPolished,
                    autoPaste: self.store.settings.autoPasteEnabled,
                    preserveClipboard: self.store.settings.preserveClipboardOnAutoPaste,
                    pressEnterAfterPaste: rawSubmitCheck.shouldSubmit
                )

                let entry = DictationEntry(
                    rawText: rawText,
                    polishedText: finalPolished,
                    style: resolvedStyle,
                    language: self.store.settings.language,
                    durationSeconds: capture.duration,
                    pastedAutomatically: pasted,
                    providerUsed: providerUsed,
                    targetAppName: ctx.appName.isEmpty ? nil : ctx.appName,
                    isVoiceCommandEdit: commandMode,
                    polishLatencySeconds: Date().timeIntervalSince(filePolishStart)
                )
                self.store.dictations.insert(entry, at: 0)

                let statusMsg: String
                if let fallbackWarning = self.ai.lastPolishFallbackWarning {
                    statusMsg = fallbackWarning
                } else if commandMode {
                    statusMsg = pasted ? L10n.t("แก้ข้อความแทนที่แล้ว", "Replaced selected text") : L10n.t("คัดลอกข้อความที่แก้แล้ว", "Copied edited text")
                } else if pasted && rawSubmitCheck.shouldSubmit {
                    statusMsg = L10n.t("พิมพ์และส่งข้อความแล้ว ↵", "Pasted & submitted ↵")
                } else {
                    statusMsg = pasted ? L10n.t("พิมพ์ข้อความลงแอปแล้ว", "Pasted into app") : L10n.t("คัดลอกข้อความลงคลิปบอร์ดแล้ว", "Copied to clipboard")
                }
                WipaSoundService.shared.playSuccess()
                WipaLogger.shared.info("Dictation", "File \(commandMode ? "voice-edit" : "dictation") complete (\(finalPolished.count) chars, provider=\(providerUsed.shortName), pasted=\(pasted))")
                self.store.lastStatusBanner = statusMsg
                self.showHUDTransient(.completed(statusMsg))
            } catch is CancellationError {
                _ = self.preserveFailedAudio(capture.url)
                WipaLogger.shared.info("Dictation", "File dictation processing cancelled (audio backup preserved)")
            } catch {
                if Task.isCancelled {
                    _ = self.preserveFailedAudio(capture.url)
                    return
                }
                let preserved = self.preserveFailedAudio(capture.url)
                WipaLogger.shared.error("Dictation", "Dictation error (saved backup \(preserved.lastPathComponent)): \(error.localizedDescription)")
                self.errorMessage = "\(error.localizedDescription)\n\n(สำรองไฟล์เสียงไว้แล้วที่: \(preserved.path))"
                self.showHUDTransient(.error(L10n.t("ประมวลผลไม่สำเร็จ — ดูรายละเอียด", "Processing failed — see details")))
            }
        }
        activeDictationProcessingTask = fileTask
        await fileTask.value
    }

    private func preserveFailedAudio(_ url: URL) -> URL {
        let failedDir = store.baseDirectory.appendingPathComponent("FailedAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: failedDir, withIntermediateDirectories: true)
        let dest = failedDir.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.moveItem(at: url, to: dest)
        }
        return dest
    }

    private func shouldUseLiveOpenThaiStream() -> Bool {
        store.settings.asrEngine == .openThaiStreaming || store.settings.asrEngine == .auto
    }

    // MARK: - Voice Notes & Meeting Recording Flow

    var isMeetingRecordingActive: Bool {
        (recorder.isRecording && recorder.activeMode == .meeting) || systemCapture.isCapturingSystemAudio
    }

    var isMeetingPaused: Bool {
        if activeMeetingSource == .systemOnly {
            return systemCapture.isPaused
        }
        return recorder.isPaused
    }

    var activeMeetingElapsedTime: TimeInterval {
        if activeMeetingSource == .systemOnly {
            return systemCapture.currentElapsedTime()
        }
        return recorder.elapsedTime
    }

    var activeMeetingWaveform: [Float] {
        if activeMeetingSource == .systemOnly {
            return systemCapture.waveformSamples
        }
        return recorder.waveformSamples
    }

    var activeMeetingHighlightCount: Int {
        if activeMeetingSource == .systemOnly {
            return systemCapture.highlightTimestamps.count
        }
        return recorder.highlightTimestamps.count
    }

    private var isStartingMeetingRecording = false

    func startMeetingRecording(source: MeetingAudioSource = .micAndSystem) async {
        guard !isStartingMeetingRecording && !isMeetingRecordingActive && !recorder.isRecording else {
            WipaLogger.shared.info("Meeting", "Ignored duplicate startMeetingRecording call (starting=\(isStartingMeetingRecording), active=\(isMeetingRecordingActive))")
            return
        }
        isStartingMeetingRecording = true
        defer { isStartingMeetingRecording = false }
        let sessionID = UUID().uuidString
        let micURL = store.audioURL(for: "meeting-\(sessionID)-mic.m4a")
        let sysURL = store.audioURL(for: "meeting-\(sessionID)-sys.m4a")

        activeMeetingSource = source
        isConfirmingCancelMeeting = false
        MeetingDetectionService.shared.dismissPrompt(rememberCooldown: false)
        systemCapture.clearCapturedSlides()
        WipaLogger.shared.info("Meeting", "Starting meeting recording (source=\(source.rawValue))")

        do {
            switch source {
            case .systemOnly:
                try await systemCapture.startSystemAudioCapture(to: sysURL)
            case .micOnly:
                try await recorder.startRecording(to: micURL, purpose: .meeting)
            case .micAndSystem:
                try await recorder.startRecording(to: micURL, purpose: .meeting)
                do {
                    try await systemCapture.startSystemAudioCapture(to: sysURL)
                } catch {
                    recorder.cancelRecording()
                    WipaLogger.shared.error("Meeting", "System audio start failed: \(error.localizedDescription)")
                    errorMessage = error.localizedDescription
                    return
                }
            }
            FloatingMeetingBarController.shared.show(minimizeMainWindow: store.settings.autoMinimizeOnMeetingRecord)
            startSilenceGuardTimer()
            if store.settings.autoCaptureSlidesEnabled {
                startAutoSlideCaptureIfAuthorized()
            }
            if store.settings.meetingLiveMode != .postOnly {
                if store.settings.meetingLiveMode == .liveCopilot {
                    LiveMeetingDigestService.shared.start(settings: store.settings)
                    LiveMeetingTranscriptionService.shared.onSegmentSettled = { segment in
                        LiveMeetingDigestService.shared.handleNewSettledSegment(segment)
                    }
                } else {
                    LiveMeetingDigestService.shared.cancel()
                    LiveMeetingTranscriptionService.shared.onSegmentSettled = nil
                }
                LiveMeetingTranscriptionService.shared.start(
                    source: source,
                    settings: store.settings,
                    elapsedProvider: { [weak self] in self?.activeMeetingElapsedTime ?? 0 }
                )
            } else {
                LiveMeetingTranscriptionService.shared.cancel()
                LiveMeetingDigestService.shared.cancel()
            }
        } catch {
            WipaLogger.shared.error("Meeting", "Meeting recording start failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
        }
    }

    func snoozeSilenceGuard() {
        continuousSilenceSeconds = 0
        isShowingSilenceGuardPrompt = false
    }

    private func startSilenceGuardTimer() {
        stopSilenceGuardTimer()
        silenceGuardTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickSilenceGuard()
            }
        }
    }

    private func stopSilenceGuardTimer() {
        silenceGuardTimer?.invalidate()
        silenceGuardTimer = nil
        continuousSilenceSeconds = 0
        isShowingSilenceGuardPrompt = false
    }

    private func tickSilenceGuard() {
        guard isMeetingRecordingActive, !isMeetingPaused else { return }
        guard store.settings.enableSilenceGuard else {
            if isShowingSilenceGuardPrompt {
                isShowingSilenceGuardPrompt = false
            }
            continuousSilenceSeconds = 0
            return
        }

        let currentLevel: Float
        switch activeMeetingSource {
        case .micOnly:
            currentLevel = recorder.audioLevel
        case .systemOnly:
            currentLevel = systemCapture.audioLevel
        case .micAndSystem:
            currentLevel = max(recorder.audioLevel, systemCapture.audioLevel)
        }

        let silenceThreshold: Float = 0.03
        if currentLevel < silenceThreshold {
            continuousSilenceSeconds += 1
            let thresholdSeconds = max(60, store.settings.silenceGuardMinutes * 60)
            if continuousSilenceSeconds >= thresholdSeconds && !isShowingSilenceGuardPrompt {
                isShowingSilenceGuardPrompt = true
                WipaLogger.shared.info("SilenceGuard", "Sustained silence reached \(continuousSilenceSeconds)s — prompting user on Mini-Bar")
                if store.settings.enableSoundFeedback {
                    WipaSoundService.shared.playStart()
                }
            }
        } else {
            continuousSilenceSeconds = 0
            if isShowingSilenceGuardPrompt {
                isShowingSilenceGuardPrompt = false
            }
        }
    }

    func toggleMeetingPause() {
        if activeMeetingSource == .systemOnly {
            let nextPaused = !systemCapture.isPaused
            systemCapture.setPaused(nextPaused)
            AutoSlideCaptureService.shared.setPaused(nextPaused)
            LiveMeetingTranscriptionService.shared.setPaused(nextPaused)
            return
        }
        if recorder.isPaused {
            recorder.resumeRecording()
            systemCapture.setPaused(false)
            AutoSlideCaptureService.shared.setPaused(false)
            LiveMeetingTranscriptionService.shared.setPaused(false)
        } else {
            recorder.pauseRecording()
            systemCapture.setPaused(true)
            AutoSlideCaptureService.shared.setPaused(true)
            LiveMeetingTranscriptionService.shared.setPaused(true)
        }
    }

    func toggleAutoSlideCaptureDuringMeeting() {
        let next = !store.settings.autoCaptureSlidesEnabled
        store.settings.autoCaptureSlidesEnabled = next
        guard isMeetingRecordingActive else { return }
        if next {
            startAutoSlideCaptureIfAuthorized()
        } else {
            AutoSlideCaptureService.shared.stop()
        }
    }

    private func startAutoSlideCaptureIfAuthorized() {
        systemCapture.refreshPermissionStatus()
        guard systemCapture.isScreenCaptureAuthorized else {
            systemCapture.requestScreenCapturePermission()
            store.lastStatusBanner = L10n.t("กรุณาอนุญาตสิทธิ์ Screen Recording เพื่อเปิดเก็บสไลด์อัตโนมัติ", "Grant Screen Recording permission for Auto Slide")
            return
        }
        AutoSlideCaptureService.shared.start(
            timestampProvider: { [weak self] in self?.activeMeetingElapsedTime ?? 0 },
            store: store,
            systemCapture: systemCapture
        )
        if isMeetingPaused {
            AutoSlideCaptureService.shared.setPaused(true)
        }
    }

    private func recordHighlightTimestampOnly() {
        if activeMeetingSource == .systemOnly {
            systemCapture.addHighlight()
        } else {
            recorder.addHighlight()
        }
    }

    func addMeetingHighlight() {
        guard isMeetingRecordingActive else { return }
        recordHighlightTimestampOnly()
        let captureMode: SlideCaptureMode = {
            let configured = store.settings.slideCaptureMode
            if configured == .cropRegion {
                return systemCapture.selectedWindowID != nil ? .selectedWindow : .fullScreen
            }
            return configured
        }()
        Task {
            await captureMeetingSlide(overrideMode: captureMode, alsoAddHighlight: false)
        }
    }

    func captureMeetingSlide(overrideMode: SlideCaptureMode? = nil, alsoAddHighlight: Bool = true) async {
        guard isMeetingRecordingActive else { return }
        let ts = activeMeetingElapsedTime
        let mode = overrideMode ?? store.settings.slideCaptureMode
        do {
            let captured = try await systemCapture.captureSlideSnapshot(
                timestamp: ts,
                store: store,
                mode: mode,
                windowID: systemCapture.selectedWindowID,
                onBeforeInteractiveCapture: {
                    FloatingMeetingBarController.shared.setTemporarilyHidden(true)
                },
                onAfterInteractiveCapture: {
                    FloatingMeetingBarController.shared.setTemporarilyHidden(false)
                }
            )
            if captured != nil {
                if alsoAddHighlight {
                    recordHighlightTimestampOnly()
                }
                WipaLogger.shared.info("Slide", "Captured slide (mode=\(mode.rawValue), total=\(systemCapture.capturedSlides.count))")
            }
        } catch {
            WipaLogger.shared.error("Slide", "Slide capture failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            showHUDTransient(.error(L10n.t("เก็บสไลด์ไม่สำเร็จ — ตรวจสิทธิ์หน้าจอ", "Slide capture failed — check Screen permission")))
        }
    }

    func cancelMeetingRecording() async {
        guard isMeetingRecordingActive else {
            isConfirmingCancelMeeting = false
            FloatingMeetingBarController.shared.hide(restoreMainWindow: true)
            return
        }

        AutoSlideCaptureService.shared.stop()
        stopSilenceGuardTimer()
        LiveMeetingTranscriptionService.shared.cancel()
        LiveMeetingDigestService.shared.cancel()
        let discardedSlides = systemCapture.capturedSlides
        for slide in discardedSlides {
            try? FileManager.default.removeItem(at: store.slideURL(for: slide.imageFileName))
        }
        systemCapture.clearCapturedSlides()

        if recorder.isRecording && recorder.activeMode == .meeting {
            recorder.cancelRecording()
        }
        if systemCapture.isCapturingSystemAudio {
            await systemCapture.stopSystemAudioCaptureAndDiscard()
        }

        isConfirmingCancelMeeting = false
        FloatingMeetingBarController.shared.hide(restoreMainWindow: true)
        store.selectedSection = .meetings
        store.lastStatusBanner = L10n.t("ยกเลิกการอัดเสียงแล้ว (ไม่ได้บันทึก)", "Recording discarded")
        WipaLogger.shared.info("Meeting", "Cancelled and discarded meeting recording (discardedSlides=\(discardedSlides.count))")
    }

    func finishMeetingRecording(title: String, template: SummaryTemplate) async {
        AutoSlideCaptureService.shared.stop()
        stopSilenceGuardTimer()
        systemCapture.cancelLiveOCRQueue()
        let liveSegments = await LiveMeetingTranscriptionService.shared.flushAndStop()
        let liveDigests = LiveMeetingDigestService.shared.stopAndCollectDigests()
        let slides = systemCapture.capturedSlides
        let timeline = systemCapture.slideTimeline
        let source = activeMeetingSource

        isConfirmingCancelMeeting = false
        FloatingMeetingBarController.shared.hide(restoreMainWindow: true)
        store.selectedSection = .meetings

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "บันทึกการประชุม \(formattedDateNow())"
            : title

        let pending: PendingAccidentalMeetingStop
        if source == .systemOnly {
            guard let sysCapture = await systemCapture.stopSystemAudioCapture() else {
                systemCapture.clearCapturedSlides()
                let msg = "ไม่ได้รับเสียงจากระบบ (System Audio) ระหว่างอัด กรุณาตรวจว่ามีเสียงเล่นอยู่ในเครื่องและเปิดสิทธิ์ Screen & System Audio Recording แล้ว"
                WipaLogger.shared.warning("Meeting", msg)
                errorMessage = msg
                return
            }
            systemCapture.clearCapturedSlides()

            let actualDuration = VoiceIsolationService.shared.audioDuration(of: sysCapture.url)
            let finalDuration = actualDuration > 0 ? actualDuration : sysCapture.duration

            pending = PendingAccidentalMeetingStop(
                title: cleanTitle,
                template: template,
                audioSource: .systemOnly,
                durationSeconds: finalDuration,
                audioFileName: sysCapture.url.lastPathComponent,
                micAudioFileName: nil,
                systemAudioFileName: nil,
                micOnlyURL: nil,
                highlightTimestamps: sysCapture.highlights,
                slides: slides,
                slideTimeline: timeline,
                transcript: liveSegments,
                liveDigests: liveDigests,
                filesToDeleteOnDiscard: [sysCapture.url]
            )
        } else {
            guard let capture = recorder.stopRecording() else { return }
            let systemResult = await systemCapture.stopSystemAudioCapture()
            let systemAudioURL = systemResult?.url
            systemCapture.clearCapturedSlides()

            var playbackFileName = capture.url.lastPathComponent
            var savedMicFileName: String? = nil
            var savedSystemFileName: String? = systemAudioURL?.lastPathComponent
            var filesToDelete: [URL] = [capture.url]
            if let sysURL = systemAudioURL {
                filesToDelete.append(sysURL)
                savedMicFileName = capture.url.lastPathComponent
                let mixFileName = "meeting-\(UUID().uuidString)-mix.m4a"
                let mixURL = store.audioURL(for: mixFileName)
                if let merged = await systemCapture.mergeAudioTracks(micURL: capture.url, systemURL: sysURL, outputURL: mixURL) {
                    playbackFileName = merged.lastPathComponent
                    filesToDelete.append(merged)
                }
            } else {
                savedSystemFileName = nil
            }

            let playbackURL = store.audioURL(for: playbackFileName)
            let actualDuration = VoiceIsolationService.shared.audioDuration(of: playbackURL)
            let finalDuration = actualDuration > 0 ? actualDuration : capture.duration

            pending = PendingAccidentalMeetingStop(
                title: cleanTitle,
                template: template,
                audioSource: systemAudioURL != nil ? .micAndSystem : .micOnly,
                durationSeconds: finalDuration,
                audioFileName: playbackFileName,
                micAudioFileName: savedMicFileName,
                systemAudioFileName: savedSystemFileName,
                micOnlyURL: systemAudioURL != nil ? capture.url : nil,
                highlightTimestamps: capture.highlights,
                slides: slides,
                slideTimeline: timeline,
                transcript: liveSegments,
                liveDigests: liveDigests,
                filesToDeleteOnDiscard: filesToDelete
            )
        }

        let liveWordCount = countWords(in: pending.transcript)
        if pending.durationSeconds < 15 && liveWordCount < 5 && pending.slides.isEmpty {
            pendingAccidentalMeetingStop = pending
            WipaLogger.shared.info("Meeting", "Accidental start guard triggered (duration=\(String(format: "%.1f", pending.durationSeconds))s, words=\(liveWordCount), slides=0)")
            return
        }

        await commitAndProcessMeeting(pending)
    }

    func confirmKeepPendingMeeting() async {
        guard let pending = pendingAccidentalMeetingStop else { return }
        pendingAccidentalMeetingStop = nil
        WipaLogger.shared.info("Meeting", "User chose to keep short meeting (duration=\(String(format: "%.1f", pending.durationSeconds))s)")
        await commitAndProcessMeeting(pending)
    }

    func discardPendingMeeting() {
        guard let pending = pendingAccidentalMeetingStop else { return }
        pendingAccidentalMeetingStop = nil
        for url in pending.filesToDeleteOnDiscard {
            try? FileManager.default.removeItem(at: url)
        }
        store.lastStatusBanner = L10n.t("ยกเลิกการอัดเสียงแล้ว (ไม่ได้บันทึก)", "Recording discarded")
        WipaLogger.shared.info("Meeting", "User discarded accidental meeting recording (duration=\(String(format: "%.1f", pending.durationSeconds))s)")
    }

    private func countWords(in segments: [TranscriptSegment]) -> Int {
        segments
            .map(\.text)
            .joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .count
    }

    private func commitAndProcessMeeting(_ pending: PendingAccidentalMeetingStop) async {
        let meeting = MeetingRecording(
            title: pending.title,
            durationSeconds: pending.durationSeconds,
            audioFileName: pending.audioFileName,
            micAudioFileName: pending.micAudioFileName,
            systemAudioFileName: pending.systemAudioFileName,
            audioSource: pending.audioSource,
            highlightTimestamps: pending.highlightTimestamps,
            slides: pending.slides,
            slideTimeline: pending.slideTimeline,
            transcript: pending.transcript,
            fullTranscriptText: pending.transcript.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n"),
            liveDigests: pending.liveDigests,
            isProcessing: true
        )
        store.meetings.insert(meeting, at: 0)
        store.selectedMeetingID = meeting.id
        WipaLogger.shared.info("Meeting", "Committed meeting recording (source=\(pending.audioSource.rawValue), duration=\(String(format: "%.1f", pending.durationSeconds))s, slides=\(pending.slides.count))")
        await processMeeting(meetingID: meeting.id, template: pending.template, micOnlyURL: pending.micOnlyURL)
    }

    func importMeetingAudio(from sourceURL: URL, template: SummaryTemplate) async {
        let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension
        let fileName = "imported-\(UUID().uuidString).\(ext)"
        let destURL = store.audioURL(for: fileName)
        do {
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            let actualDuration = VoiceIsolationService.shared.audioDuration(of: destURL)
            let baseTitle = sourceURL.deletingPathExtension().lastPathComponent
            let meeting = MeetingRecording(
                title: baseTitle,
                durationSeconds: actualDuration,
                audioFileName: fileName,
                audioSource: .micOnly,
                isProcessing: true
            )
            store.meetings.insert(meeting, at: 0)
            store.selectedMeetingID = meeting.id
            await processMeeting(meetingID: meeting.id, template: template)
        } catch {
            errorMessage = "นำเข้าไฟล์เสียงไม่สำเร็จ: \(error.localizedDescription)"
        }
    }

    func runSlideOCR(meetingID: UUID, forceReprocess: Bool = false) async {
        guard !SlideOCRService.shared.activeOCRMeetingIDs.contains(meetingID) else { return }
        guard let idx = store.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        var slides = store.meetings[idx].slides
        guard !slides.isEmpty else { return }

        let targetIndices = slides.indices.filter { i in
            forceReprocess || slides[i].ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !targetIndices.isEmpty else { return }

        SlideOCRService.shared.activeOCRMeetingIDs.insert(meetingID)
        SlideOCRService.shared.isRunningOCR = true
        SlideOCRService.shared.ocrProgressByMeeting[meetingID] = (completed: 0, total: targetIndices.count)
        let hadExternalProcessing = activeProcessingMeetingIDs.contains(meetingID)
        processingStatusByMeeting[meetingID] = L10n.t(
            "กำลังอ่านข้อความสไลด์ (0/\(targetIndices.count))...",
            "Running Slide OCR (0/\(targetIndices.count))..."
        )
        defer {
            SlideOCRService.shared.activeOCRMeetingIDs.remove(meetingID)
            SlideOCRService.shared.ocrProgressByMeeting.removeValue(forKey: meetingID)
            SlideOCRService.shared.isRunningOCR = !SlideOCRService.shared.activeOCRMeetingIDs.isEmpty
            if !hadExternalProcessing {
                processingStatusByMeeting.removeValue(forKey: meetingID)
            }
        }

        var changed = false
        for (step, i) in targetIndices.enumerated() {
            if Task.isCancelled { break }
            let imgURL = store.slideURL(for: slides[i].imageFileName)
            let result = await AIUsageContext.$current.withValue(AIUsageContext(feature: .slideOCR, meetingID: meetingID)) {
                await SlideOCRService.shared.extractText(from: imgURL, settings: store.settings)
            }
            if Task.isCancelled { break }
            if !result.text.isEmpty || forceReprocess {
                slides[i].ocrText = result.text
                slides[i].ocrEngineUsed = result.engineUsed
                changed = true
                WipaLogger.shared.info("SlideOCR", "Extracted \(result.text.count) chars from \(slides[i].imageFileName) via \(result.engineUsed)")
            }
            let doneCount = step + 1
            SlideOCRService.shared.ocrProgressByMeeting[meetingID] = (completed: doneCount, total: targetIndices.count)
            processingStatusByMeeting[meetingID] = L10n.t(
                "กำลังอ่านข้อความสไลด์ (\(doneCount)/\(targetIndices.count))...",
                "Running Slide OCR (\(doneCount)/\(targetIndices.count))..."
            )
            if changed && (doneCount % 5 == 0 || doneCount == targetIndices.count),
               let updatedIdx = store.meetings.firstIndex(where: { $0.id == meetingID }) {
                store.meetings[updatedIdx].slides = slides
            }
        }

        if changed, let updatedIdx = store.meetings.firstIndex(where: { $0.id == meetingID }) {
            store.meetings[updatedIdx].slides = slides
        }
    }

    func cancelMeetingProcessing(meetingID: UUID) {
        meetingProcessingTasks[meetingID]?.cancel()
        meetingProcessingTasks.removeValue(forKey: meetingID)
        activeProcessingMeetingIDs.remove(meetingID)
        processingStatusByMeeting.removeValue(forKey: meetingID)
        if let idx = store.meetings.firstIndex(where: { $0.id == meetingID }) {
            store.meetings[idx].isProcessing = false
        }
        WipaLogger.shared.info("Meeting", "Cancelled processing for meeting \(meetingID)")
    }

    func processMeeting(
        meetingID: UUID,
        template: SummaryTemplate,
        micOnlyURL: URL? = nil,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool? = nil
    ) async {
        guard let index = store.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        meetingProcessingTasks[meetingID]?.cancel()
        store.meetings[index].isProcessing = true
        activeProcessingMeetingIDs.insert(meetingID)
        processingStatusByMeeting[meetingID] = L10n.t("กำลังเตรียมประมวลผล...", "Preparing meeting processing...")

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.meetingProcessingTasks.removeValue(forKey: meetingID)
                self.activeProcessingMeetingIDs.remove(meetingID)
                self.processingStatusByMeeting.removeValue(forKey: meetingID)
            }

            // Run Slide OCR before summarizing so slide figures, headings, and tables feed into the summary & Ask Wipa!
            await self.runSlideOCR(meetingID: meetingID, forceReprocess: false)
            if Task.isCancelled { return }

            guard let refreshedIdx = self.store.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
            let meeting = self.store.meetings[refreshedIdx]
            let audioURL = self.store.audioURL(for: meeting.audioFileName)
            let resolvedMicURL = micOnlyURL ?? meeting.micAudioFileName.map { self.store.audioURL(for: $0) }
            let systemAudioURL = meeting.systemAudioFileName.map { self.store.audioURL(for: $0) }

            do {
                let measuredPreDuration = VoiceIsolationService.shared.audioDuration(of: audioURL)
                let effectiveDuration = measuredPreDuration > 0 ? measuredPreDuration : meeting.durationSeconds
                let liveWordCount = meeting.transcript
                    .map(\.text)
                    .joined(separator: " ")
                    .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
                    .count

                // Guard against accidental ultra-short recordings (<5s and <6 words, no slides) wasting full AI summary calls
                if effectiveDuration < 5.0 && liveWordCount < 6 && meeting.slides.isEmpty && transcriptionMode == .auto && languageOverride == nil {
                    if let updatedIdx = self.store.meetings.firstIndex(where: { $0.id == meetingID }) {
                        self.store.meetings[updatedIdx].durationSeconds = effectiveDuration
                        self.store.meetings[updatedIdx].summary = MeetingSummary(
                            overview: L10n.t(
                                "บันทึกสั้นเกินไป (\(String(format: "%.1f", effectiveDuration)) วินาที) จึงข้ามการสรุปด้วย AI อัตโนมัติ คุณสามารถกดสรุปใหม่เองได้หากต้องการ",
                                "Recording was too short (\(String(format: "%.1f", effectiveDuration))s), so automatic AI summarization was skipped."
                            ),
                            keyPoints: [],
                            decisions: [],
                            actionItems: [],
                            mindMap: MindMapNode(title: meeting.title, children: []),
                            templateUsed: template
                        )
                        self.store.meetings[updatedIdx].isProcessing = false
                        self.store.lastStatusBanner = L10n.t("บันทึกสั้นเกินไป — ข้ามการสรุปด้วย AI", "Short recording — skipped AI summary")
                        WipaLogger.shared.info("Meeting", "Skipped AI summary for short recording \(meetingID) (duration=\(String(format: "%.1f", effectiveDuration))s, words=\(liveWordCount))")
                    }
                    return
                }

                let canReuseLive = self.store.settings.postMeetingASRReuse == .reuseLiveTranscript
                    && !meeting.transcript.isEmpty
                    && transcriptionMode == .auto
                    && languageOverride == nil
                    && useVoiceIsolation == nil

                let analysis: MeetingAnalysisResult
                if canReuseLive {
                    let alignAudioURL = systemAudioURL ?? (meeting.audioSource == .systemOnly ? audioURL : nil)
                    analysis = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .meetingSummary, meetingID: meetingID)) {
                        try await self.ai.finalizeFromLiveMeeting(
                            liveSegments: meeting.transcript,
                            liveDigests: meeting.liveDigests,
                            slides: meeting.slides,
                            systemAudioURL: alignAudioURL,
                            title: meeting.title,
                            template: template,
                            highlightTimestamps: meeting.highlightTimestamps,
                            settings: self.store.settings,
                            dictionaryContext: self.store.dictionaryPromptContext(),
                            onStatusUpdate: { [weak self] status in
                                self?.processingStatusByMeeting[meetingID] = status
                                self?.store.lastStatusBanner = status
                            },
                            onTranscriptReady: { [weak self] segments, fullText in
                                guard let self,
                                      let updatedIdx = self.store.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
                                self.store.meetings[updatedIdx].transcript = segments
                                self.store.meetings[updatedIdx].fullTranscriptText = self.store.applyDictionary(to: fullText)
                            }
                        )
                    }
                } else {
                    analysis = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .meetingSummary, meetingID: meetingID)) {
                        try await self.ai.analyzeMeetingAudio(
                            audioURL: audioURL,
                            micTrackURL: resolvedMicURL,
                            systemAudioURL: systemAudioURL,
                            slides: meeting.slides,
                            title: meeting.title,
                            template: template,
                            highlightTimestamps: meeting.highlightTimestamps,
                            settings: self.store.settings,
                            dictionaryContext: self.store.dictionaryPromptContext(),
                            transcriptionMode: transcriptionMode,
                            languageOverride: languageOverride,
                            useVoiceIsolation: useVoiceIsolation,
                            onStatusUpdate: { [weak self] status in
                                self?.processingStatusByMeeting[meetingID] = status
                                self?.store.lastStatusBanner = status
                            },
                            onTranscriptReady: { [weak self] segments, fullText in
                                guard let self,
                                      let updatedIdx = self.store.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
                                self.store.meetings[updatedIdx].transcript = segments
                                self.store.meetings[updatedIdx].fullTranscriptText = self.store.applyDictionary(to: fullText)
                                WipaLogger.shared.info("Meeting", "Saved intermediate transcript for \(meetingID): \(segments.count) segments, \(fullText.count) chars")
                            }
                        )
                    }
                }
                if Task.isCancelled { return }

                if let updatedIdx = self.store.meetings.firstIndex(where: { $0.id == meetingID }) {
                    let measuredDuration = VoiceIsolationService.shared.audioDuration(of: audioURL)
                    if measuredDuration > 0 {
                        self.store.meetings[updatedIdx].durationSeconds = measuredDuration
                    }
                    self.store.meetings[updatedIdx].transcript = analysis.segments
                    self.store.meetings[updatedIdx].fullTranscriptText = self.store.applyDictionary(to: analysis.fullText)
                    self.store.meetings[updatedIdx].translationLanguage = nil
                    self.store.meetings[updatedIdx].summary = analysis.summary
                    if let suggested = analysis.suggestedTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !suggested.isEmpty {
                        let currentTitle = self.store.meetings[updatedIdx].title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let isGenericTitle = currentTitle.isEmpty
                            || currentTitle.hasPrefix("บันทึกการประชุม")
                            || currentTitle.hasPrefix("Meeting ")
                            || currentTitle.hasPrefix("Meeting Recording")
                        if isGenericTitle {
                            self.store.meetings[updatedIdx].title = String(suggested.prefix(90))
                        }
                    }
                    self.store.meetings[updatedIdx].isProcessing = false
                    self.store.lastStatusBanner = L10n.t("ถอดเสียงและสรุปการประชุมเรียบร้อยแล้ว", "Meeting transcription & summary completed")
                    WipaLogger.shared.info("Meeting", "Completed processing for \(meetingID): \(analysis.segments.count) segments")

                    // Optional audio retention: discard audio files after successful processing when user opted out
                    if !self.store.settings.saveMeetingAudio && !meeting.audioFileName.isEmpty {
                        try? FileManager.default.removeItem(at: audioURL)
                        if let micName = meeting.micAudioFileName {
                            try? FileManager.default.removeItem(at: self.store.audioURL(for: micName))
                        }
                        if let sysName = meeting.systemAudioFileName {
                            try? FileManager.default.removeItem(at: self.store.audioURL(for: sysName))
                        }
                        self.store.meetings[updatedIdx].audioFileName = ""
                        self.store.meetings[updatedIdx].micAudioFileName = nil
                        self.store.meetings[updatedIdx].systemAudioFileName = nil
                    }
                }
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                let hasSavedTranscript: Bool
                if let updatedIdx = self.store.meetings.firstIndex(where: { $0.id == meetingID }) {
                    self.store.meetings[updatedIdx].isProcessing = false
                    hasSavedTranscript = !self.store.meetings[updatedIdx].fullTranscriptText.isEmpty
                } else {
                    hasSavedTranscript = false
                }
                WipaLogger.shared.error("Meeting", "Processing failed for \(meetingID) (transcriptSaved=\(hasSavedTranscript)): \(error.localizedDescription)")
                if hasSavedTranscript {
                    self.errorMessage = L10n.t(
                        "บันทึกคำถอดเสียงไว้แล้ว แต่สรุปด้วย AI ไม่สำเร็จ: \(error.localizedDescription)",
                        "Transcript saved, but AI summary failed: \(error.localizedDescription)"
                    )
                } else {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
        meetingProcessingTasks[meetingID] = task
        await task.value
    }

    func translateMeetingTranscript(meetingID: UUID, targetLanguageCode: String) async {
        guard let index = store.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
        let segments = store.meetings[index].transcript
        guard !segments.isEmpty else { return }

        translatingMeetingIDs.insert(meetingID)
        defer { translatingMeetingIDs.remove(meetingID) }

        do {
            let translations = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .meetingTranscriptTranslate, meetingID: meetingID)) {
                try await ai.translateTranscriptSegments(
                    segments,
                    targetLanguageCode: targetLanguageCode,
                    settings: store.settings
                )
            }
            guard let updatedIdx = store.meetings.firstIndex(where: { $0.id == meetingID }) else { return }
            var updatedSegments = store.meetings[updatedIdx].transcript
            for i in updatedSegments.indices where i < translations.count {
                updatedSegments[i].translatedText = translations[i]
            }
            store.meetings[updatedIdx].transcript = updatedSegments
            store.meetings[updatedIdx].translationLanguage = targetLanguageCode
            store.lastStatusBanner = targetLanguageCode == "en"
                ? L10n.t("แปลคำถอดเสียงเป็นภาษาอังกฤษแล้ว", "Translated transcript to English")
                : L10n.t("แปลคำถอดเสียงเป็นภาษาไทยแล้ว", "Translated transcript to Thai")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func askWipa(question: String, meetingID: UUID, includeSlideOCR: Bool = true) async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = store.meetings.firstIndex(where: { $0.id == meetingID }) else { return }

        store.meetings[index].askHistory.append(ChatMessage(role: "user", content: trimmed))
        let snapshot = store.meetings[index]

        do {
            let answer = try await ai.askAboutMeeting(
                question: trimmed,
                meeting: snapshot,
                settings: store.settings,
                includeSlideOCR: includeSlideOCR
            )
            if let idx = store.meetings.firstIndex(where: { $0.id == meetingID }) {
                store.meetings[idx].askHistory.append(ChatMessage(role: "assistant", content: answer))
            }
        } catch {
            if let idx = store.meetings.firstIndex(where: { $0.id == meetingID }) {
                store.meetings[idx].askHistory.append(ChatMessage(role: "assistant", content: "เกิดข้อผิดพลาด: \(error.localizedDescription)"))
            }
        }
    }

    func clearAskHistory(meetingID: UUID) {
        if let idx = store.meetings.firstIndex(where: { $0.id == meetingID }) {
            store.meetings[idx].askHistory.removeAll()
        }
    }

    // MARK: - AI Agent Flow (Voice & Text)

    func toggleAgentVoiceRecording() async {
        if openThaiStream.isStreaming {
            if activeStreamingPurpose == .agentCommand {
                await finishAgentVoiceRecording()
            } else if activeStreamingPurpose == .dictation {
                await finishDictationRecording()
            } else {
                await cancelActiveVoiceRecording()
            }
            return
        }

        if recorder.isRecording {
            if recorder.activeMode == .agentCommand {
                await finishAgentVoiceRecording()
            } else if recorder.activeMode == .dictation {
                await finishDictationRecording()
            } else {
                showHUDTransient(.error(L10n.t("กำลังอัดเสียงประชุมอยู่ กรุณาหยุดการประชุมก่อน", "A meeting recording is currently active")))
            }
            return
        }

        if shouldUseLiveOpenThaiStream(), await openThaiStream.pingASRServer(baseURL: store.settings.openThaiASRBaseURL) {
            do {
                activeStreamingPurpose = .agentCommand
                try await openThaiStream.startLiveStreaming(baseURL: store.settings.openThaiASRBaseURL)
                armEscapeCancel()
                setHUD(.recordingAgent)
                return
            } catch {
                activeStreamingPurpose = nil
            }
        }

        let fileName = "agent-\(UUID().uuidString).m4a"
        let url = store.audioURL(for: fileName)
        do {
            try await recorder.startRecording(to: url, purpose: .agentCommand)
            armEscapeCancel()
            setHUD(.recordingAgent)
        } catch {
            errorMessage = error.localizedDescription
            showHUDTransient(.error(error.localizedDescription))
        }
    }

    func finishAgentVoiceRecording() async {
        hotkeys.stopEscapeCancelMonitor()
        if openThaiStream.isStreaming && activeStreamingPurpose == .agentCommand {
            activeStreamingPurpose = nil
            let streamed = await openThaiStream.stopLiveStreaming()
            guard !streamed.text.isEmpty else {
                showHUDTransient(.error(L10n.t("ไม่ได้รับคำสั่งเสียง", "No voice command detected")))
                return
            }
            isBusy = true
            setHUD(.processing(L10n.t("กำลังวิเคราะห์คำสั่งผู้ช่วยวิภา...", "Analyzing Wipa Assistant command...")))
            await runAgentCommand(streamed.text)
            showHUDTransient(.completed(L10n.t("ผู้ช่วยวิภาประมวลผลคำสั่งแล้ว", "Wipa Assistant completed command")))
            isBusy = false
            return
        }

        guard let capture = recorder.stopRecording() else { return }
        defer { try? FileManager.default.removeItem(at: capture.url) }

        isBusy = true
        setHUD(.processing(L10n.t("กำลังวิเคราะห์คำสั่งผู้ช่วยวิภา...", "Analyzing Wipa Assistant command...")))
        do {
            let command = try await ai.transcribeAudioOnly(audioURL: capture.url, settings: store.settings)
            await runAgentCommand(command)
            showHUDTransient(.completed(L10n.t("ผู้ช่วยวิภาประมวลผลคำสั่งแล้ว", "Wipa Assistant completed command")))
        } catch {
            errorMessage = error.localizedDescription
            showHUDTransient(.error(error.localizedDescription))
        }
        isBusy = false
    }

    func runAgentCommand(_ command: String) async {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isBusy = true

        let meetingsContext = store.meetings.prefix(3).map { m in
            "- \(m.title): \(m.summary?.overview ?? String(m.fullTranscriptText.prefix(200)))"
        }.joined(separator: "\n")

        let tasksContext = store.tasks.prefix(8).map { t in
            "- [\(t.isCompleted ? "x" : " ")] \(t.title) (\(t.priority.displayName))"
        }.joined(separator: "\n")

        do {
            let plan = try await ai.planAgentActions(
                command: trimmed,
                meetingsContext: meetingsContext.isEmpty ? "No meetings yet." : meetingsContext,
                tasksContext: tasksContext.isEmpty ? "No tasks yet." : tasksContext,
                settings: store.settings
            )

            var executedActions: [AgentActionPlan] = []
            for var action in plan.actions {
                if !action.requiresConfirmation {
                    let result = await executor.execute(action: action, store: store)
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
            store.agentLogs.insert(log, at: 0)
        } catch {
            errorMessage = error.localizedDescription
        }
        isBusy = false
    }

    func approveAndExecuteAction(logID: UUID, actionID: UUID) async {
        guard runningActionStartTimes[actionID] == nil else { return }
        guard let logIdx = store.agentLogs.firstIndex(where: { $0.id == logID }),
              let actIdx = store.agentLogs[logIdx].actions.firstIndex(where: { $0.id == actionID }) else { return }

        let action = store.agentLogs[logIdx].actions[actIdx]
        guard !action.executed else { return }

        runningActionStartTimes[actionID] = Date()
        defer { runningActionStartTimes.removeValue(forKey: actionID) }

        let result = await executor.execute(action: action, store: store)

        guard let updatedLogIdx = store.agentLogs.firstIndex(where: { $0.id == logID }),
              let updatedActIdx = store.agentLogs[updatedLogIdx].actions.firstIndex(where: { $0.id == actionID }) else { return }
        store.agentLogs[updatedLogIdx].actions[updatedActIdx].executed = true
        store.agentLogs[updatedLogIdx].actions[updatedActIdx].executionResult = result
    }

    // MARK: - HUD Helpers

    func setHUD(_ mode: HUDMode) {
        hudDismissTask?.cancel()
        store.hudMode = mode
    }

    func showHUDTransient(_ mode: HUDMode) {
        hudDismissTask?.cancel()
        store.hudMode = mode
        hudDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled {
                store.hudMode = .idle
            }
        }
    }

    private func formattedDateNow() -> String {
        let df = DateFormatter()
        df.dateFormat = "dd/MM HH:mm"
        return df.string(from: Date())
    }
}
