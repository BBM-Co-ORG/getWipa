import Foundation

struct ToolReadiness: Equatable {
    enum Kind: Equatable {
        case ready
        case needsConfig
        case needsPermission
        case needsData
    }

    let kind: Kind
    let reason: String?

    var isReady: Bool { kind == .ready }
    var needsSettings: Bool { kind == .needsConfig || kind == .needsPermission }

    static let ready = ToolReadiness(kind: .ready, reason: nil)
}

@MainActor
final class WipaReadinessService {
    static let shared = WipaReadinessService()
    private init() {}

    func refreshAllChecks() {
        let store = WipaStore.shared
        AudioRecorderService.shared.refreshMicrophoneStatus()
        SpeechService.shared.refreshStatus()
        HotkeyAndPasteService.shared.refreshAccessibilityStatus()
        SystemMeetingCaptureService.shared.refreshPermissionStatus()
        LocalCLIService.shared.refreshInstalledCLIs(settings: store.settings)
        Task {
            await OpenThaiStreamingService.shared.checkEndpoints(settings: store.settings)
            if store.settings.slideOCREngine != .appleVision {
                _ = await SlideOCRService.shared.checkServer(settings: store.settings)
            }
        }
    }

    // MARK: - Shared Primitive Checks

    func aiConfigIssue(for task: AITaskType? = nil) -> String? {
        let base = WipaStore.shared.settings
        let resolved = task.map { base.settings(for: $0) } ?? base
        if let issue = AIService.shared.configurationIssue(settings: resolved) {
            return issue
        }
        if resolved.provider == .openThai && !OpenThaiStreamingService.shared.llmReachable {
            return L10n.t(
                "เลือก OpenThai Local (Ollama) แต่เชื่อมต่อ \(resolved.openThaiLLMBaseURL) ไม่ได้ — เปิด Ollama (`ollama serve`) หรือสลับโหมด AI",
                "OpenThai Local (Ollama) is selected, but \(resolved.openThaiLLMBaseURL) is unreachable — start Ollama (`ollama serve`) or switch AI mode."
            )
        }
        return nil
    }

    var aiConfigIssue: String? {
        aiConfigIssue(for: nil)
    }

    private var speechOrASRReadiness: ToolReadiness {
        let settings = WipaStore.shared.settings
        switch settings.asrEngine {
        case .openThaiStreaming:
            if !OpenThaiStreamingService.shared.serverReachable {
                return ToolReadiness(
                    kind: .needsConfig,
                    reason: L10n.t(
                        "เลือก OpenThai 2.0 ASR Streaming แต่เซิร์ฟเวอร์ยังไม่ทำงาน — เปิด Local ASR หรือเปลี่ยนโหมดในหน้าตั้งค่า",
                        "OpenThai 2.0 ASR Streaming is selected, but the server is offline — start Local ASR or switch ASR Engine in Settings."
                    )
                )
            }
        case .localWhisper:
            if !OpenThaiStreamingService.shared.whisperReady {
                return ToolReadiness(
                    kind: .needsConfig,
                    reason: L10n.t(
                        "เลือก Local Whisper Multilingual แต่ยังไม่พร้อม — เปิด Local ASR และรัน scripts/setup-local-whisper.sh",
                        "Local Whisper Multilingual is selected, but not ready — start Local ASR and run scripts/setup-local-whisper.sh."
                    )
                )
            }
        case .appleSpeech:
            if SpeechService.shared.authorizationStatus != .authorized {
                return ToolReadiness(
                    kind: .needsPermission,
                    reason: L10n.t(
                        "ยังไม่ได้อนุญาตสิทธิ์ Apple Speech Recognition ในหน้าตั้งค่า",
                        "Apple Speech Recognition permission is required in Settings."
                    )
                )
            }
        case .geminiAudio:
            if settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ToolReadiness(
                    kind: .needsConfig,
                    reason: L10n.t(
                        "เลือก Gemini Audio API เป็นตัวถอดเสียง แต่ยังไม่ได้ใส่ Gemini API Key ในหน้าตั้งค่า",
                        "Gemini Audio API is selected for ASR, but no Gemini API Key is set in Settings."
                    )
                )
            }
        case .openAIWhisper:
            if settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ToolReadiness(
                    kind: .needsConfig,
                    reason: L10n.t(
                        "เลือก OpenAI Whisper API เป็นตัวถอดเสียง แต่ยังไม่ได้ใส่ OpenAI API Key ในหน้าตั้งค่า",
                        "OpenAI Whisper API is selected for ASR, but no OpenAI API Key is set in Settings."
                    )
                )
            }
        case .auto:
            let openThaiOK = OpenThaiStreamingService.shared.serverReachable
            let appleOK = SpeechService.shared.authorizationStatus == .authorized
            if !openThaiOK && !appleOK {
                return ToolReadiness(
                    kind: .needsPermission,
                    reason: L10n.t(
                        "กรุณาเปิด Local ASR หรืออนุญาตสิทธิ์ Apple Speech Recognition ในหน้าตั้งค่า",
                        "Start Local ASR or grant Apple Speech Recognition permission in Settings."
                    )
                )
            }
        }
        return .ready
    }

    private var microphoneReadiness: ToolReadiness {
        if !AudioRecorderService.shared.microphoneAuthorized {
            return ToolReadiness(
                kind: .needsPermission,
                reason: L10n.t(
                    "ยังไม่ได้อนุญาตสิทธิ์ไมโครโฟน (Microphone) ในหน้าตั้งค่า",
                    "Microphone permission is required in Settings."
                )
            )
        }
        return .ready
    }

    private var screenCaptureReadiness: ToolReadiness {
        if !SystemMeetingCaptureService.shared.isScreenCaptureAuthorized {
            return ToolReadiness(
                kind: .needsPermission,
                reason: L10n.t(
                    "ยังไม่ได้อนุญาตสิทธิ์ Screen & System Audio Recording ในหน้าตั้งค่า",
                    "Screen & System Audio Recording permission is required in Settings."
                )
            )
        }
        return .ready
    }

    private var requiresExternalLLMReadiness: ToolReadiness {
        let resolved = WipaStore.shared.settings.settings(for: .quickText)
        if resolved.provider == .onDevice {
            return ToolReadiness(
                kind: .needsConfig,
                reason: L10n.t(
                    "ฟีเจอร์นี้ต้องเลือก AI Provider (เช่น Antigravity CLI, Claude CLI, Gemini, Claude API หรือ OpenAI) ในหน้าตั้งค่า",
                    "This tool requires an LLM Provider (Antigravity CLI, Claude CLI, Gemini, Claude API, or OpenAI) in Settings."
                )
            )
        }
        if let issue = AIService.shared.configurationIssue(settings: resolved) {
            return ToolReadiness(kind: .needsConfig, reason: issue)
        }
        return .ready
    }

    // MARK: - Main Window Section Readiness

    var dictationReadiness: ToolReadiness {
        if let issue = aiConfigIssue(for: .quickText) {
            return ToolReadiness(kind: .needsConfig, reason: issue)
        }
        let mic = microphoneReadiness
        if !mic.isReady { return mic }
        let asr = speechOrASRReadiness
        if !asr.isReady { return asr }
        return .ready
    }

    func meetingRecordReadiness(for source: MeetingAudioSource) -> ToolReadiness {
        if let issue = aiConfigIssue(for: .meetingSummary) {
            return ToolReadiness(kind: .needsConfig, reason: issue)
        }
        if source != .systemOnly {
            let mic = microphoneReadiness
            if !mic.isReady { return mic }
        }
        if source != .micOnly {
            let screen = screenCaptureReadiness
            if !screen.isReady { return screen }
        }
        return .ready
    }

    var meetingLLMReadiness: ToolReadiness {
        let resolved = WipaStore.shared.settings.settings(for: .meetingSummary)
        if resolved.provider == .onDevice {
            return ToolReadiness(
                kind: .needsConfig,
                reason: L10n.t(
                    "ฟีเจอร์นี้ต้องตั้งค่า LLM สำหรับ Meetings (เช่น Antigravity CLI, Gemini API หรือ Claude API) ในหน้าตั้งค่า > AI & Models",
                    "This feature requires an LLM configured for Meetings (e.g. Antigravity CLI, Gemini API, or Claude API) in Settings > AI & Models."
                )
            )
        }
        if let issue = AIService.shared.configurationIssue(settings: resolved) {
            return ToolReadiness(kind: .needsConfig, reason: issue)
        }
        return .ready
    }

    var agentTextReadiness: ToolReadiness {
        let resolved = WipaStore.shared.settings.settings(for: .agent)
        if resolved.provider == .onDevice {
            return ToolReadiness(
                kind: .needsConfig,
                reason: L10n.t(
                    "ผู้ช่วยวิภา (Wipa Assistant) ต้องตั้งค่า LLM Provider ในหน้าตั้งค่า > AI & Models (ตอนนี้อยู่ในโหมด Off)",
                    "Wipa Assistant requires an LLM Provider in Settings > AI & Models (currently set to Off)."
                )
            )
        }
        if let issue = AIService.shared.configurationIssue(settings: resolved) {
            return ToolReadiness(kind: .needsConfig, reason: issue)
        }
        return .ready
    }

    var agentVoiceReadiness: ToolReadiness {
        let text = agentTextReadiness
        if !text.isReady { return text }
        let mic = microphoneReadiness
        if !mic.isReady { return mic }
        let asr = speechOrASRReadiness
        if !asr.isReady { return asr }
        return .ready
    }

    var settingsHasAttentionItems: Bool {
        aiConfigIssue != nil
            || aiConfigIssue(for: .quickText) != nil
            || aiConfigIssue(for: .meetingSummary) != nil
            || aiConfigIssue(for: .agent) != nil
            || !AudioRecorderService.shared.microphoneAuthorized
            || !SystemMeetingCaptureService.shared.isScreenCaptureAuthorized
            || (WipaStore.shared.settings.asrEngine == .openThaiStreaming && !OpenThaiStreamingService.shared.serverReachable)
            || (WipaStore.shared.settings.asrEngine == .localWhisper && !OpenThaiStreamingService.shared.whisperReady)
    }

    // MARK: - Per-Tool Readiness (All 18 Toolbox / Library Tools)

    func readiness(for tool: WipaToolboxToolID) -> ToolReadiness {
        let store = WipaStore.shared
        let settings = store.settings

        switch tool {
        case .quickDictate:
            return dictationReadiness

        case .aiPromptDictate:
            return dictationReadiness

        case .promptEnhancerDictate:
            let llm = requiresExternalLLMReadiness
            if !llm.isReady { return llm }
            return dictationReadiness

        case .voiceEdit:
            let llm = requiresExternalLLMReadiness
            if !llm.isReady { return llm }
            let mic = microphoneReadiness
            if !mic.isReady { return mic }
            let asr = speechOrASRReadiness
            if !asr.isReady { return asr }
            return .ready

        case .copyLastDictation:
            if store.dictations.isEmpty {
                return ToolReadiness(
                    kind: .needsData,
                    reason: L10n.t("ยังไม่มีประวัติการพิมพ์เสียงให้คัดลอก", "No dictation history to copy yet.")
                )
            }
            return .ready

        case .recordMeeting:
            return meetingRecordReadiness(for: .micAndSystem)

        case .recordSystemAudio:
            return meetingRecordReadiness(for: .systemOnly)

        case .recordVoiceMemo:
            return meetingRecordReadiness(for: .micOnly)

        case .importAudio:
            if let issue = aiConfigIssue {
                return ToolReadiness(kind: .needsConfig, reason: issue)
            }
            return .ready

        case .recognizeTextOCR:
            let screen = screenCaptureReadiness
            if !screen.isReady { return screen }
            if settings.slideOCREngine == .openThaiOCR && !SlideOCRService.shared.isServerReachable {
                return ToolReadiness(
                    kind: .needsConfig,
                    reason: L10n.t(
                        "เลือก OpenThai OCR แต่เซิร์ฟเวอร์ยังไม่พร้อม — เปิด Ollama/vLLM หรือสลับเป็น Auto / Apple Vision ในหน้าตั้งค่า",
                        "OpenThai OCR is selected, but the server is offline — start Ollama/vLLM or switch to Auto / Apple Vision in Settings."
                    )
                )
            }
            if settings.slideOCREngine == .geminiVision && settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ToolReadiness(
                    kind: .needsConfig,
                    reason: L10n.t(
                        "เลือก Gemini Vision OCR แต่ยังไม่ได้ใส่ Gemini API Key ในหน้าตั้งค่า",
                        "Gemini Vision OCR is selected, but no Gemini API Key is set in Settings."
                    )
                )
            }
            if settings.slideOCREngine == .claudeVision && settings.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ToolReadiness(
                    kind: .needsConfig,
                    reason: L10n.t(
                        "เลือก Claude Vision OCR แต่ยังไม่ได้ใส่ Claude API Key ในหน้าตั้งค่า",
                        "Claude Vision OCR is selected, but no Claude API Key is set in Settings."
                    )
                )
            }
            return .ready

        case .captureSlideFull, .captureSlideWindow, .captureSlideArea:
            return screenCaptureReadiness

        case .voiceAssistant:
            return agentVoiceReadiness

        case .quickTranslate:
            return requiresExternalLLMReadiness

        case .liveVideoTranslate:
            return screenCaptureReadiness

        case .copySummaryChat, .draftFollowUpEmail:
            guard let target = targetMeeting(in: store) else {
                return ToolReadiness(
                    kind: .needsData,
                    reason: L10n.t("ยังไม่มีบันทึกการประชุม", "No meeting notes yet.")
                )
            }
            if target.summary == nil && target.fullTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ToolReadiness(
                    kind: .needsData,
                    reason: L10n.t("บันทึกประชุมล่าสุดยังไม่ได้สรุปผล", "Latest meeting has not been summarized yet.")
                )
            }
            return .ready

        case .muteMicrophone, .keepAwake:
            return .ready
        }
    }

    private func targetMeeting(in store: WipaStore) -> MeetingRecording? {
        if let id = store.selectedMeetingID, let found = store.meetings.first(where: { $0.id == id }) {
            return found
        }
        return store.meetings.first
    }
}
