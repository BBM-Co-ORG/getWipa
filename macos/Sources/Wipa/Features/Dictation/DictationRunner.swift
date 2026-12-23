import Foundation
import Combine

/// Independent Command-side runner for Quick Dictate & Voice Command Edit (Phase 1.1).
///
/// Owns its own `isBusy` and `errorMessage` state, acquires exclusive hardware leases
/// via `AudioSessionArbiter`, and writes completed entries one-way to `DictationHistoryStore`.
@MainActor
final class DictationRunner: ObservableObject {
    static let shared = DictationRunner()

    @Published var isBusy: Bool = false
    @Published var errorMessage: String?
    @Published var activeDictationContext: DictationContextSnapshot = .empty
    @Published var activeDictationTriggerIsHold: Bool = false
    @Published var activeDictationIsHandsFreeLocked: Bool = false
    @Published private(set) var isStreamingActive: Bool = false

    private let settingsStore: SettingsStore
    private let libraryStore: LibraryStore
    private let historyStore: DictationHistoryStore
    private let meetingHistory: MeetingHistoryStore
    private let ports: PlatformHardwarePorts
    private let openThaiStream: OpenThaiStreamingService
    private let contextService: ActiveContextService
    private let ai: AIService
    private let hud: HUDStatusController

    private var activeLease: ResourceLease?
    private var oneShotStyleOverride: DictationStyle?
    private var dictationStartTime: Date?
    private var isStartingDictation: Bool = false
    private var pendingHoldToTalkRelease: Bool = false
    private var activeProcessingTask: Task<Void, Never>?

    convenience init() {
        self.init(
            settingsStore: .shared,
            libraryStore: .shared,
            historyStore: .shared,
            meetingHistory: .shared,
            ports: .macOSDefault,
            openThaiStream: .shared,
            contextService: .shared,
            ai: .shared,
            hud: .shared
        )
    }

    init(
        settingsStore: SettingsStore,
        libraryStore: LibraryStore,
        historyStore: DictationHistoryStore,
        meetingHistory: MeetingHistoryStore,
        ports: PlatformHardwarePorts,
        openThaiStream: OpenThaiStreamingService,
        contextService: ActiveContextService,
        ai: AIService,
        hud: HUDStatusController
    ) {
        self.settingsStore = settingsStore
        self.libraryStore = libraryStore
        self.historyStore = historyStore
        self.meetingHistory = meetingHistory
        self.ports = ports
        self.openThaiStream = openThaiStream
        self.contextService = contextService
        self.ai = ai
        self.hud = hud
    }

    var isRecordingActive: Bool {
        (ports.audioCapture.isRecording && AudioRecorderService.shared.activeMode == .dictation)
            || (openThaiStream.isStreaming && isStreamingActive)
    }

    var isVoiceCommandEditActive: Bool {
        settingsStore.settings.enableVoiceCommandMode && activeDictationContext.hasSelectedText
    }

    // MARK: - Hold-to-Talk Release Handling

    func handleHoldToTalkRelease() async {
        if isRecordingActive {
            await finishRecording()
        } else if isStartingDictation {
            pendingHoldToTalkRelease = true
        }
    }

    // MARK: - Recording Lifecycle

    func toggleRecording() async {
        if isRecordingActive {
            await finishRecording()
            return
        }
        await startRecording(isHold: false, isHandsFree: false)
    }

    func startRecording(isHold: Bool, isHandsFree: Bool, styleOverride: DictationStyle? = nil) async {
        guard !isRecordingActive && !isStartingDictation else { return }

        if isBusy {
            let msg = L10n.t("กำลังประมวลผลเสียงรอบก่อนหน้าอยู่ กรุณารอสักครู่", "Still processing previous audio — please wait")
            WipaLogger.shared.warning("Dictation", "Ignored start while busy")
            hud.showTransient(.error(msg))
            HotkeyAndPasteService.shared.resetHoldToTalkState()
            return
        }

        if let issue = ai.configurationIssue(settings: settingsStore.settings) {
            errorMessage = issue
            hud.showTransient(.error(L10n.t("ยังไม่ได้ตั้งค่า AI — ตรวจสอบหน้าตั้งค่า", "AI not configured — check Settings")))
            HotkeyAndPasteService.shared.resetHoldToTalkState()
            return
        }

        // Acquire exclusive microphone lease via AudioSessionArbiter
        let acquireResult = ports.arbiter.acquire([.microphone], owner: .dictation) { [weak self] in
            Task { @MainActor in
                await self?.cancelRecording(silent: true)
            }
        }
        switch acquireResult {
        case .rejected(_, _, let reason):
            WipaLogger.shared.info("Dictation", "Arbiter rejected mic lease: \(reason)")
            hud.showTransient(.error(L10n.t("กำลังอัดเสียงประชุมอยู่ กรุณาหยุดการประชุมก่อน", "A meeting recording is currently active")))
            HotkeyAndPasteService.shared.resetHoldToTalkState()
            return
        case .acquired(let lease), .preemptedAndAcquired(let lease, _):
            activeLease = lease
        }

        isStartingDictation = true
        pendingHoldToTalkRelease = false
        defer { isStartingDictation = false }

        oneShotStyleOverride = styleOverride
        activeDictationTriggerIsHold = isHold
        activeDictationIsHandsFreeLocked = isHandsFree

        activeDictationContext = contextService.captureSnapshot(readScreenText: settingsStore.settings.enableContextAwareness)

        if settingsStore.settings.asrEngine == .openThaiStreaming {
            let ready = await openThaiStream.pingASRServer(baseURL: settingsStore.settings.openThaiASRBaseURL)
            guard ready else {
                releaseLease()
                let msg = "ไม่สามารถเชื่อมต่อ OpenThai 2.0 ASR Streaming ที่ \(settingsStore.settings.openThaiASRBaseURL) ได้ กรุณากด \"เปิด Local ASR\" ในหน้าตั้งค่าหรือตรวจสอบเซิร์ฟเวอร์"
                WipaLogger.shared.error("Dictation", msg)
                errorMessage = msg
                hud.showTransient(.error(L10n.t("OpenThai ASR Server ไม่ตอบสนอง", "OpenThai ASR Server unreachable")))
                return
            }
            do {
                isStreamingActive = true
                try await openThaiStream.startLiveStreaming(baseURL: settingsStore.settings.openThaiASRBaseURL)
                dictationStartTime = Date()
                armEscapeCancel()
                hud.setHUD(.recordingDictation)
                if pendingHoldToTalkRelease {
                    pendingHoldToTalkRelease = false
                    await finishRecording()
                }
                return
            } catch {
                isStreamingActive = false
                releaseLease()
                WipaLogger.shared.error("Dictation", "OpenThai live stream failed: \(error.localizedDescription)")
                errorMessage = L10n.t("เริ่มสตรีม OpenThai ASR ไม่สำเร็จ: \(error.localizedDescription)", "Failed to start OpenThai ASR stream: \(error.localizedDescription)")
                hud.showTransient(.error(L10n.t("เริ่มสตรีม OpenThai ASR ไม่สำเร็จ", "OpenThai ASR stream failed")))
                return
            }
        } else if settingsStore.settings.asrEngine == .auto {
            let openThaiReady = await openThaiStream.pingASRServer(baseURL: settingsStore.settings.openThaiASRBaseURL)
            let preferWhisperForBilingual = settingsStore.settings.language != .thai && openThaiStream.whisperReady
            if openThaiReady && !preferWhisperForBilingual {
                do {
                    isStreamingActive = true
                    try await openThaiStream.startLiveStreaming(baseURL: settingsStore.settings.openThaiASRBaseURL)
                    dictationStartTime = Date()
                    WipaLogger.shared.info("Dictation", "Auto mode connected to live OpenThai 2.0 ASR Streaming")
                    armEscapeCancel()
                    hud.setHUD(.recordingDictation)
                    if pendingHoldToTalkRelease {
                        pendingHoldToTalkRelease = false
                        await finishRecording()
                    }
                    return
                } catch {
                    isStreamingActive = false
                    WipaLogger.shared.warning("Dictation", "Auto OpenThai stream error: \(error.localizedDescription) — falling back to file capture")
                }
            } else if preferWhisperForBilingual {
                WipaLogger.shared.info("Dictation", "Auto mode routing bilingual dictation to Local Whisper Multilingual")
            }
        }

        let fileName = "dictation-\(UUID().uuidString).m4a"
        let url = meetingHistory.audioURL(for: fileName)
        do {
            try await ports.audioCapture.startRecording(to: url, purpose: .dictation)
            dictationStartTime = Date()
            WipaLogger.shared.info("Dictation", "Started file recording -> \(fileName)")
            armEscapeCancel()
            hud.setHUD(.recordingDictation)
            if pendingHoldToTalkRelease {
                pendingHoldToTalkRelease = false
                await finishRecording()
            }
        } catch {
            releaseLease()
            WipaLogger.shared.error("Dictation", "Mic recording failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            hud.showTransient(.error(error.localizedDescription))
        }
    }

    func cancelRecording(silent: Bool = false) async {
        pendingHoldToTalkRelease = false
        HotkeyAndPasteService.shared.stopEscapeCancelMonitor()
        HotkeyAndPasteService.shared.resetHoldToTalkState()
        activeDictationTriggerIsHold = false
        activeDictationIsHandsFreeLocked = false
        dictationStartTime = nil

        var cancelled = false
        if openThaiStream.isStreaming && isStreamingActive {
            isStreamingActive = false
            _ = await openThaiStream.stopLiveStreaming()
            cancelled = true
        }
        if ports.audioCapture.isRecording && AudioRecorderService.shared.activeMode == .dictation {
            ports.audioCapture.cancelRecording()
            cancelled = true
        }
        releaseLease()

        if cancelled && !silent {
            WipaSoundService.shared.playCancel()
            WipaLogger.shared.info("Dictation", "Cancelled active dictation recording via Esc / HUD")
            hud.showTransient(.completed(L10n.t("ยกเลิกการอัดเสียงแล้ว", "Recording cancelled")))
        }
    }

    func cancelActiveProcessing() async {
        HotkeyAndPasteService.shared.stopEscapeCancelMonitor()
        if let task = activeProcessingTask {
            task.cancel()
            activeProcessingTask = nil
            isBusy = false
            WipaSoundService.shared.playCancel()
            WipaLogger.shared.info("Dictation", "Cancelled active dictation processing via Esc / HUD")
            hud.showTransient(.completed(L10n.t("ยกเลิกการประมวลผลแล้ว", "Processing cancelled")))
        } else if isBusy {
            isBusy = false
            WipaSoundService.shared.playCancel()
            hud.showTransient(.completed(L10n.t("ยกเลิกการประมวลผลแล้ว", "Processing cancelled")))
        }
    }

    func finishRecording() async {
        HotkeyAndPasteService.shared.stopEscapeCancelMonitor()
        HotkeyAndPasteService.shared.resetHoldToTalkState()
        activeDictationTriggerIsHold = false
        activeDictationIsHandsFreeLocked = false

        if openThaiStream.isStreaming && isStreamingActive {
            isStreamingActive = false
            let elapsed = dictationStartTime.map { Date().timeIntervalSince($0) }
            dictationStartTime = nil
            let streamed = await openThaiStream.stopLiveStreaming()
            releaseLease()

            let duration = streamed.duration > 0 ? streamed.duration : (elapsed ?? 0)
            let trimmedRaw = streamed.text.trimmingCharacters(in: .whitespacesAndNewlines)

            if duration < 0.5 || trimmedRaw.isEmpty {
                WipaSoundService.shared.playCancel()
                if duration < 0.5 {
                    WipaLogger.shared.info("Dictation", "Short-audio guard cancelled live dictation (duration=\(String(format: "%.2f", duration))s)")
                    hud.showTransient(.completed(L10n.t("กดสั้นเกินไป — ยกเลิกอัตโนมัติ", "Too short — ignored")))
                } else {
                    let msg = "ไม่พบคำพูดจาก OpenThai 2.0 ASR Streaming (ระยะเวลา \(String(format: "%.1f", duration)) วินาที) กรุณาเช็กไมโครโฟน"
                    WipaLogger.shared.warning("Dictation", msg)
                    errorMessage = msg
                    hud.showTransient(.error(L10n.t("ไม่พบคำพูดจากไมโครโฟน", "No speech detected from microphone")))
                }
                return
            }

            let ctx = activeDictationContext
            let styleOverride = oneShotStyleOverride
            oneShotStyleOverride = nil
            let resolvedStyle = styleOverride ?? ctx.effectiveStyle(for: settingsStore.settings.dictationStyle)
            let commandMode = isVoiceCommandEditActive
            let contextBlock = settingsStore.settings.enableContextAwareness
                ? ctx.promptContextBlock(includeScreenText: !commandMode)
                : ""

            let polishStart = Date()
            let submitCheck = commandMode
                ? (cleanedText: streamed.text, shouldSubmit: false)
                : extractVoiceSubmitIntent(from: streamed.text)
            let spokenForProcessing = submitCheck.cleanedText
            let shouldAutoSubmit = submitCheck.shouldSubmit

            if !commandMode, let snippet = libraryStore.exactSnippetMatch(for: spokenForProcessing) {
                let expanded = libraryStore.expandSnippetTemplate(snippet.expansion)
                let pasted = ports.textInjection.copyAndAutoPaste(
                    text: expanded,
                    autoPaste: settingsStore.settings.autoPasteEnabled,
                    preserveClipboard: settingsStore.settings.preserveClipboardOnAutoPaste,
                    pressEnterAfterPaste: shouldAutoSubmit
                )
                let entry = DictationEntry(
                    rawText: streamed.text,
                    polishedText: expanded,
                    style: resolvedStyle,
                    language: settingsStore.settings.language,
                    durationSeconds: streamed.duration,
                    pastedAutomatically: pasted,
                    providerUsed: .onDevice,
                    targetAppName: ctx.appName.isEmpty ? nil : ctx.appName,
                    polishLatencySeconds: Date().timeIntervalSince(polishStart),
                    estimatedCostUSD: 0.0
                )
                historyStore.append(entry)
                let msg = pasted
                    ? (shouldAutoSubmit
                       ? L10n.t("แทรกและส่ง Snippet แล้ว ↵", "Inserted & sent snippet ↵")
                       : L10n.t("แทรก Snippet \"\(snippet.triggerPhrase)\" แล้ว", "Inserted snippet \"\(snippet.triggerPhrase)\""))
                    : L10n.t("คัดลอก Snippet แล้ว", "Copied snippet")
                WipaSoundService.shared.playSuccess()
                WipaLogger.shared.info("Snippet", "Instant snippet match '\(snippet.triggerPhrase)' (\(expanded.count) chars, autoSubmit=\(shouldAutoSubmit))")
                WipaStore.shared.lastStatusBanner = msg
                hud.showTransient(.completed(msg))
                return
            }

            isBusy = true
            armProcessingEscapeCancel()
            hud.setHUD(.processing(commandMode
                                   ? L10n.t("กำลังแก้ข้อความตามคำสั่งเสียง...", "Editing selected text by voice...")
                                   : L10n.t("กำลังเกลาคำ (\(resolvedStyle.shortName))...", "Polishing (\(resolvedStyle.shortName))...")))

            let liveTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    HotkeyAndPasteService.shared.stopEscapeCancelMonitor()
                    self.isBusy = false
                    self.activeProcessingTask = nil
                }
                do {
                    try Task.checkCancellation()
                    let entryID = UUID()
                    let outputRaw: String = try await AIUsageContext.$current.withValue(
                        AIUsageContext(feature: commandMode ? .voiceEdit : .quickDictate, meetingID: entryID)
                    ) {
                        if commandMode {
                            return try await self.ai.transformSelectedText(
                                selectedText: ctx.selectedText,
                                instruction: streamed.text,
                                settings: self.settingsStore.settings,
                                dictionaryContext: self.libraryStore.dictionaryPromptContext(),
                                extraContext: contextBlock
                            )
                        } else {
                            return try await self.ai.polishExistingText(
                                rawText: spokenForProcessing,
                                settings: self.settingsStore.settings,
                                dictionaryContext: self.libraryStore.dictionaryPromptContext(),
                                styleOverride: resolvedStyle,
                                extraContext: contextBlock
                            )
                        }
                    }
                    try Task.checkCancellation()
                    let finalPolished = self.libraryStore.applySnippets(to: self.libraryStore.applyDictionary(to: outputRaw))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !finalPolished.isEmpty else {
                        throw NSError(domain: "Wipa.Dictation", code: 10, userInfo: [NSLocalizedDescriptionKey: "AI ส่งผลลัพธ์ว่างเปล่ากลับมา"])
                    }
                    let pasted = self.ports.textInjection.copyAndAutoPaste(
                        text: finalPolished,
                        autoPaste: self.settingsStore.settings.autoPasteEnabled,
                        preserveClipboard: self.settingsStore.settings.preserveClipboardOnAutoPaste,
                        pressEnterAfterPaste: shouldAutoSubmit
                    )
                    let latency = Date().timeIntervalSince(polishStart)
                    let rawRecord = commandMode
                        ? "คำสั่ง: \(streamed.text)\nต้นฉบับ: \(ctx.selectedText)"
                        : streamed.text
                    let usage = AIUsageTracker.shared.summary(forMeetingID: entryID)

                    let entry = DictationEntry(
                        id: entryID,
                        rawText: rawRecord,
                        polishedText: finalPolished,
                        style: resolvedStyle,
                        language: self.settingsStore.settings.language,
                        durationSeconds: streamed.duration,
                        pastedAutomatically: pasted,
                        providerUsed: self.settingsStore.settings.provider,
                        targetAppName: ctx.appName.isEmpty ? nil : ctx.appName,
                        isVoiceCommandEdit: commandMode,
                        polishLatencySeconds: latency,
                        estimatedCostUSD: usage.totalCalls > 0 ? usage.totalCostUSD : 0.0,
                        totalTokens: usage.totalTokens > 0 ? usage.totalTokens : nil
                    )
                    self.historyStore.append(entry)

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
                    WipaStore.shared.lastStatusBanner = statusMsg
                    self.hud.showTransient(.completed(statusMsg))
                } catch is CancellationError {
                    WipaLogger.shared.info("Dictation", "Live dictation task cancelled")
                } catch {
                    if Task.isCancelled { return }
                    WipaLogger.shared.error("Dictation", "Polish/edit failed (preserving raw transcript): \(error.localizedDescription)")
                    let fallbackText = self.libraryStore.applyDictionary(to: streamed.text)
                    let savedEntry = DictationEntry(
                        rawText: streamed.text,
                        polishedText: fallbackText,
                        style: resolvedStyle,
                        language: self.settingsStore.settings.language,
                        durationSeconds: streamed.duration,
                        pastedAutomatically: false,
                        providerUsed: .onDevice,
                        targetAppName: ctx.appName.isEmpty ? nil : ctx.appName,
                        isVoiceCommandEdit: commandMode
                    )
                    self.historyStore.append(savedEntry)
                    self.errorMessage = "ถอดเสียงสำเร็จ (\(streamed.text.count) ตัวอักษร — เก็บข้อความดิบไว้ในประวัติให้แล้ว) แต่ประมวลผลด้วย \(self.settingsStore.settings.provider.shortName) ไม่สำเร็จ:\n\n\(error.localizedDescription)"
                    self.hud.showTransient(.error(L10n.t("ประมวลผลไม่สำเร็จ — เก็บข้อความดิบไว้แล้ว", "Polish failed — raw text saved")))
                }
            }
            activeProcessingTask = liveTask
            await liveTask.value
            return
        }

        guard let capture = ports.audioCapture.stopRecording() else {
            dictationStartTime = nil
            releaseLease()
            return
        }
        releaseLease()

        let elapsed = dictationStartTime.map { Date().timeIntervalSince($0) }
        dictationStartTime = nil
        let effectiveDuration = capture.duration > 0 ? capture.duration : (elapsed ?? 0)
        WipaLogger.shared.info("Dictation", "Stopped file recording (duration=\(String(format: "%.2f", effectiveDuration))s)")

        if effectiveDuration < 0.5 {
            try? FileManager.default.removeItem(at: capture.url)
            WipaSoundService.shared.playCancel()
            WipaLogger.shared.info("Dictation", "Short-audio guard cancelled file dictation (duration=\(String(format: "%.2f", effectiveDuration))s)")
            hud.showTransient(.completed(L10n.t("กดสั้นเกินไป — ยกเลิกอัตโนมัติ", "Too short — ignored")))
            return
        }

        let ctx = activeDictationContext
        let styleOverride = oneShotStyleOverride
        oneShotStyleOverride = nil
        let resolvedStyle = styleOverride ?? ctx.effectiveStyle(for: settingsStore.settings.dictationStyle)
        let commandMode = isVoiceCommandEditActive
        let contextBlock = settingsStore.settings.enableContextAwareness
            ? ctx.promptContextBlock(includeScreenText: !commandMode)
            : ""

        let filePolishStart = Date()
        isBusy = true
        armProcessingEscapeCancel()
        hud.setHUD(.processing(commandMode
                               ? L10n.t("กำลังแก้ข้อความตามคำสั่งเสียง...", "Editing selected text by voice...")
                               : L10n.t("กำลังถอดเสียงและเกลาคำ (\(resolvedStyle.shortName))...", "Transcribing & polishing (\(resolvedStyle.shortName))...")))

        let fileTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                HotkeyAndPasteService.shared.stopEscapeCancelMonitor()
                self.isBusy = false
                self.activeProcessingTask = nil
            }
            do {
                try Task.checkCancellation()
                let entryID = UUID()
                let (rawText, outputRaw, providerUsed): (String, String, AIProvider) = try await AIUsageContext.$current.withValue(
                    AIUsageContext(feature: commandMode ? .voiceEdit : .quickDictate, meetingID: entryID)
                ) {
                    if commandMode {
                        let instruction = try await self.ai.transcribeAudioOnly(audioURL: capture.url, settings: self.settingsStore.settings)
                        try Task.checkCancellation()
                        guard !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            throw NSError(domain: "Wipa.Dictation", code: 11, userInfo: [NSLocalizedDescriptionKey: "ไม่ได้รับคำสั่งเสียงสำหรับแก้ข้อความ"])
                        }
                        let raw = "คำสั่ง: \(instruction)\nต้นฉบับ: \(ctx.selectedText)"
                        let out = try await self.ai.transformSelectedText(
                            selectedText: ctx.selectedText,
                            instruction: instruction,
                            settings: self.settingsStore.settings,
                            dictionaryContext: self.libraryStore.dictionaryPromptContext(),
                            extraContext: contextBlock
                        )
                        return (raw, out, self.settingsStore.settings.provider)
                    } else {
                        let result = try await self.ai.transcribeAndPolishDictation(
                            audioURL: capture.url,
                            settings: self.settingsStore.settings,
                            dictionaryContext: self.libraryStore.dictionaryPromptContext(),
                            styleOverride: resolvedStyle,
                            extraContext: contextBlock
                        )
                        return (result.rawText, result.polishedText, result.providerUsed)
                    }
                }
                try Task.checkCancellation()

                let rawSubmitCheck = commandMode
                    ? (cleanedText: outputRaw, shouldSubmit: false)
                    : self.extractVoiceSubmitIntent(from: outputRaw)
                let finalPolished = self.libraryStore.applySnippets(to: self.libraryStore.applyDictionary(to: rawSubmitCheck.cleanedText))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !finalPolished.isEmpty else {
                    let preserved = self.preserveFailedAudio(capture.url)
                    let msg = "ถอดเสียงได้ค่าว่าง (อัดไป \(String(format: "%.1f", capture.duration)) วินาที) — เก็บไฟล์เสียงสำรองไว้ให้แล้วที่ \(preserved.lastPathComponent) กรุณาตรวจไมโครโฟนหรือเปิดใช้ OpenThai 2.0 ASR Streaming"
                    WipaLogger.shared.error("Dictation", msg)
                    self.errorMessage = msg
                    self.hud.showTransient(.error(L10n.t("ถอดเสียงได้ค่าว่าง (เก็บไฟล์สำรองไว้แล้ว)", "Empty transcript (audio backup saved)")))
                    return
                }

                try? FileManager.default.removeItem(at: capture.url)
                let pasted = self.ports.textInjection.copyAndAutoPaste(
                    text: finalPolished,
                    autoPaste: self.settingsStore.settings.autoPasteEnabled,
                    preserveClipboard: self.settingsStore.settings.preserveClipboardOnAutoPaste,
                    pressEnterAfterPaste: rawSubmitCheck.shouldSubmit
                )
                let usage = AIUsageTracker.shared.summary(forMeetingID: entryID)

                let entry = DictationEntry(
                    id: entryID,
                    rawText: rawText,
                    polishedText: finalPolished,
                    style: resolvedStyle,
                    language: self.settingsStore.settings.language,
                    durationSeconds: capture.duration,
                    pastedAutomatically: pasted,
                    providerUsed: providerUsed,
                    targetAppName: ctx.appName.isEmpty ? nil : ctx.appName,
                    isVoiceCommandEdit: commandMode,
                    polishLatencySeconds: Date().timeIntervalSince(filePolishStart),
                    estimatedCostUSD: usage.totalCalls > 0 ? usage.totalCostUSD : 0.0,
                    totalTokens: usage.totalTokens > 0 ? usage.totalTokens : nil
                )
                self.historyStore.append(entry)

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
                WipaStore.shared.lastStatusBanner = statusMsg
                self.hud.showTransient(.completed(statusMsg))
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
                self.hud.showTransient(.error(L10n.t("ประมวลผลไม่สำเร็จ — ดูรายละเอียด", "Processing failed — see details")))
            }
        }
        activeProcessingTask = fileTask
        await fileTask.value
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
                await self?.cancelRecording()
            }
        }
    }

    private func armProcessingEscapeCancel() {
        HotkeyAndPasteService.shared.startEscapeCancelMonitor { [weak self] in
            Task { @MainActor in
                await self?.cancelActiveProcessing()
            }
        }
    }

    func extractVoiceSubmitIntent(from text: String) -> (cleanedText: String, shouldSubmit: Bool) {
        guard settingsStore.settings.enableVoiceAutoSubmit else {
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
                if !remaining.isEmpty {
                    return (remaining, true)
                }
            }
        }
        return (text, false)
    }

    private func preserveFailedAudio(_ url: URL) -> URL {
        let failedDir = meetingHistory.baseDirectory.appendingPathComponent("FailedAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: failedDir, withIntermediateDirectories: true)
        let dest = failedDir.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.moveItem(at: url, to: dest)
        }
        return dest
    }
}
