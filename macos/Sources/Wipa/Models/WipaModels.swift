import Foundation

// MARK: - App Interface Language

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system = "system"
    case thai = "th"
    case english = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.t("ตามระบบ macOS", "System Default")
        case .thai: return "ภาษาไทย"
        case .english: return "English"
        }
    }
}

// MARK: - AI Provider & Settings

enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case onDevice = "on_device"
    case agyCLI = "agy_cli"
    case claudeCLI = "claude_cli"
    case codexCLI = "codex_cli"
    case thClawsCLI = "thclaws_cli"
    case gemini = "gemini"
    case claudeAPI = "claude_api"
    case openAI = "openai"
    case openAICompatible = "openai_compatible"
    case anthropicCompatible = "anthropic_compatible"
    case openThai = "openthai"

    var id: String { rawValue }

    /// Providers that are actual LLMs (excludes `.onDevice` which is basic local rule-based fallback, not an LLM)
    static var llmProviders: [AIProvider] {
        allCases.filter { $0.isRealLLM }
    }

    var isRealLLM: Bool {
        self != .onDevice
    }

    var displayName: String {
        switch self {
        case .onDevice: return L10n.t("ไม่ใช้ LLM (พื้นฐานบนเครื่องเท่านั้น)", "Off (Local Basic Only — No LLM)")
        case .agyCLI: return L10n.t("Antigravity CLI (agy — ใช้สิทธิ์บัญชี Google บนเครื่อง)", "Antigravity CLI (agy — Local Google Auth)")
        case .claudeCLI: return L10n.t("Claude Code CLI (ใช้สิทธิ์ CLI บนเครื่อง)", "Claude Code CLI (Local CLI Auth)")
        case .codexCLI: return L10n.t("Codex CLI (ใช้สิทธิ์ CLI บนเครื่อง)", "Codex CLI (Local CLI Auth)")
        case .thClawsCLI: return L10n.t("thClaws CLI (ใช้สิทธิ์ CLI บนเครื่อง)", "thClaws CLI (Local CLI Auth)")
        case .gemini: return L10n.t("Google Gemini API (แนะนำสำหรับไทย-อังกฤษ)", "Google Gemini API (Recommended Thai-EN)")
        case .claudeAPI: return L10n.t("Anthropic Claude API (API Key)", "Anthropic Claude API (API Key)")
        case .openAI: return "OpenAI API (GPT)"
        case .openAICompatible: return L10n.t("OpenAI-Compatible API (Custom Base URL)", "OpenAI-Compatible API (Custom Base URL)")
        case .anthropicCompatible: return L10n.t("Anthropic-Compatible API (Custom Base URL)", "Anthropic-Compatible API (Custom Base URL)")
        case .openThai: return L10n.t("OpenThai 2.0 (Local Ollama / vLLM Server)", "OpenThai 2.0 (Local Ollama / vLLM Server)")
        }
    }

    var shortName: String {
        switch self {
        case .onDevice: return L10n.t("ไม่ใช้ LLM", "No LLM")
        case .agyCLI: return "Antigravity CLI"
        case .claudeCLI: return "Claude CLI"
        case .codexCLI: return "Codex CLI"
        case .thClawsCLI: return "thClaws CLI"
        case .gemini: return "Gemini API"
        case .claudeAPI: return "Claude API"
        case .openAI: return "OpenAI API"
        case .openAICompatible: return "OpenAI-Compat"
        case .anthropicCompatible: return "Anthropic-Compat"
        case .openThai: return "OpenThai Local"
        }
    }
}

enum AITaskType: String, Codable, CaseIterable, Identifiable {
    case quickText = "quick_text"
    case meetingSummary = "meeting_summary"
    case agent = "agent"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quickText:
            return L10n.t("งานข้อความเร็ว (Dictation Polish / Voice Edit / Translate)", "Quick Text (Dictation Polish / Voice Edit / Translate)")
        case .meetingSummary:
            return L10n.t("สรุปประชุม & ถามตอบ (Meeting Summary / Ask Wipa)", "Meetings (Summary / Ask Wipa / Transcript Translate)")
        case .agent:
            return L10n.t("ผู้ช่วยวิภา (AI Agent / วางแผนคำสั่ง)", "Wipa Assistant (AI Agent / Planning)")
        }
    }

    var subtitle: String {
        switch self {
        case .quickText:
            return L10n.t("แนะนำโมเดลเร็วและเบา เช่น gemini-2.5-flash, gemini-4-neon-low, claude-haiku", "Best with fast, low-latency models (e.g. gemini-2.5-flash, gemini-4-neon-low, haiku)")
        case .meetingSummary:
            return L10n.t("แนะนำโมเดล context ยาวและสรุปแม่น เช่น agy (gemini-4-neon-medium), claude-sonnet", "Best with strong long-context models (e.g. agy gemini-4-neon-medium, claude-sonnet)")
        case .agent:
            return L10n.t("แนะนำโมเดลที่ออก JSON และวางแผนเครื่องมือแม่น เช่น agy, claude, thClaws", "Best with accurate JSON & tool-planning models (e.g. agy, claude, thClaws)")
        }
    }

    var allowsOff: Bool {
        switch self {
        case .quickText, .meetingSummary: return true
        case .agent: return false
        }
    }

    var allowedProviders: [AIProvider] {
        allowsOff ? [.onDevice] + AIProvider.llmProviders : AIProvider.llmProviders
    }
}

struct TaskAIRoute: Codable, Equatable {
    var useDefault: Bool = true
    var provider: AIProvider = .agyCLI
    var modelOverride: String = ""

    init(useDefault: Bool = true, provider: AIProvider = .agyCLI, modelOverride: String = "") {
        self.useDefault = useDefault
        self.provider = provider
        self.modelOverride = modelOverride
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        useDefault = try c.decodeIfPresent(Bool.self, forKey: .useDefault) ?? true
        provider = try c.decodeIfPresent(AIProvider.self, forKey: .provider) ?? .agyCLI
        modelOverride = try c.decodeIfPresent(String.self, forKey: .modelOverride) ?? ""
    }
}

enum ASREngine: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case openThaiStreaming = "openthai_streaming"
    case localWhisper = "local_whisper"
    case appleSpeech = "apple_speech"
    case geminiAudio = "gemini_audio"
    case openAIWhisper = "openai_whisper"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return L10n.t("อัตโนมัติ (OpenThai ถ้าพร้อม → Apple Speech)", "Auto (OpenThai if ready → Apple Speech)")
        case .openThaiStreaming: return L10n.t("OpenThai 2.0 ASR Streaming (ไทยออฟไลน์ + แยกผู้พูด)", "OpenThai 2.0 ASR Streaming (Offline Thai + Diarization)")
        case .localWhisper: return L10n.t("Local Whisper Multilingual (ไทย+อังกฤษ ออฟไลน์)", "Local Whisper Multilingual (Offline Thai + English)")
        case .appleSpeech: return L10n.t("Apple Speech On-Device (รองรับไฟล์ยาว อังกฤษ/ไทย)", "Apple Speech On-Device (Long files, EN/TH)")
        case .geminiAudio: return L10n.t("Gemini Audio API (ไทยปนอังกฤษ/มีเพลง — ไฟล์ < 15 MB)", "Gemini Audio API (Thai/EN/Music — files < 15 MB)")
        case .openAIWhisper: return L10n.t("OpenAI Whisper API (ไฟล์ < 25 MB)", "OpenAI Whisper API (files < 25 MB)")
        }
    }
}

enum MeetingTranscriptionMode: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case geminiAudio = "gemini_audio"
    case openThaiDiarized = "openthai_diarized"
    case localWhisper = "local_whisper"
    case appleSpeech = "apple_speech"
    case openAIWhisper = "openai_whisper"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return L10n.t("อัตโนมัติ (ตามการตั้งค่า)", "Auto (Use Settings)")
        case .geminiAudio: return L10n.t("Gemini Audio (ไทย/อังกฤษ/มีเพลง)", "Gemini Audio (Thai/EN/Music)")
        case .openThaiDiarized: return L10n.t("OpenThai + แยกผู้พูด (ไทยออฟไลน์)", "OpenThai + Diarization (Offline Thai)")
        case .localWhisper: return L10n.t("Local Whisper Multilingual (ไทย+อังกฤษ ออฟไลน์)", "Local Whisper Multilingual (Offline Thai + English)")
        case .appleSpeech: return "Apple Speech On-Device"
        case .openAIWhisper: return "OpenAI Whisper"
        }
    }
}

enum SlideOCREngine: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case openThaiOCR = "openthai_ocr"
    case appleVision = "apple_vision"
    case geminiVision = "gemini_vision"
    case claudeVision = "claude_vision"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return L10n.t("อัตโนมัติ (OpenThai OCR ถ้าพร้อม → Apple Vision)", "Auto (OpenThai OCR if ready → Apple Vision)")
        case .openThaiOCR: return "OpenThai OCR / Typhoon OCR (Local Ollama / vLLM)"
        case .appleVision: return L10n.t("Apple Vision On-Device (ออฟไลน์ทันที ไม่ต้องลงโมเดล)", "Apple Vision On-Device (Instant Offline)")
        case .geminiVision: return L10n.t("Gemini Vision API (อ่านตาราง/กราฟแม่น — ใช้ Gemini API Key)", "Gemini Vision API (Tables/Charts — uses Gemini API Key)")
        case .claudeVision: return L10n.t("Claude Vision API (อ่านตาราง/กราฟแม่น — ใช้ Claude API Key)", "Claude Vision API (Tables/Charts — uses Claude API Key)")
        }
    }
}

enum OpenThaiLatencyProfile: String, Codable, CaseIterable, Identifiable {
    case ultraFast80 = "80ms"
    case fast320 = "320ms"
    case balanced560 = "560ms"
    case accurate1120 = "1120ms"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ultraFast80: return L10n.t("80 ms (ไวสุด)", "80 ms (Ultra Fast)")
        case .fast320: return L10n.t("320 ms (เร็ว)", "320 ms (Fast)")
        case .balanced560: return L10n.t("560 ms (สมดุล — แนะนำ)", "560 ms (Balanced — Recommended)")
        case .accurate1120: return L10n.t("1,120 ms (แม่นยำสุด)", "1,120 ms (Most Accurate)")
        }
    }
}

enum AppAppearance: String, Codable, CaseIterable, Identifiable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.t("ตามระบบ", "System")
        case .light: return L10n.t("สว่าง", "Light")
        case .dark: return L10n.t("มืด", "Dark")
        }
    }

    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    var next: AppAppearance {
        switch self {
        case .system: return .light
        case .light: return .dark
        case .dark: return .system
        }
    }
}

enum GlassFinish: String, Codable, CaseIterable, Identifiable {
    case quiet = "quiet"
    case liquid = "liquid"
    case prism = "prism"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quiet: return "Quiet Glass"
        case .liquid: return "Liquid Gloss"
        case .prism: return "Prism Crystal"
        }
    }
}

enum DictationHotkeyPreset: String, Codable, CaseIterable, Identifiable {
    case optionD = "opt_d"
    case controlOptionSpace = "ctrl_opt_space"
    case commandShiftD = "cmd_shift_d"
    case optionW = "opt_w"
    case optionSpace = "opt_space"

    var id: String { rawValue }

    var symbolLabel: String {
        switch self {
        case .optionD: return "⌥D"
        case .controlOptionSpace: return "⌃⌥Space"
        case .commandShiftD: return "⌘⇧D"
        case .optionW: return "⌥W"
        case .optionSpace: return "⌥Space"
        }
    }

    var displayName: String {
        switch self {
        case .optionD: return L10n.t("⌥D (แนะนำ — ไม่ชน ChatGPT)", "⌥D (Recommended)")
        case .controlOptionSpace: return "⌃⌥Space"
        case .commandShiftD: return "⌘⇧D"
        case .optionW: return "⌥W"
        case .optionSpace: return L10n.t("⌥Space (อาจชน ChatGPT Desktop)", "⌥Space (May conflict with ChatGPT)")
        }
    }
}

enum AgentHotkeyPreset: String, Codable, CaseIterable, Identifiable {
    case optionA = "opt_a"
    case controlOptionA = "ctrl_opt_a"
    case commandShiftA = "cmd_shift_a"
    case optionShiftSpace = "opt_shift_space"

    var id: String { rawValue }

    var symbolLabel: String {
        switch self {
        case .optionA: return "⌥A"
        case .controlOptionA: return "⌃⌥A"
        case .commandShiftA: return "⌘⇧A"
        case .optionShiftSpace: return "⌥⇧Space"
        }
    }

    var displayName: String {
        switch self {
        case .optionA: return L10n.t("⌥A (แนะนำ)", "⌥A (Recommended)")
        case .controlOptionA: return "⌃⌥A"
        case .commandShiftA: return "⌘⇧A"
        case .optionShiftSpace: return "⌥⇧Space"
        }
    }
}

enum SlideHotkeyPreset: String, Codable, CaseIterable, Identifiable {
    case optionS = "opt_s"
    case controlOptionS = "ctrl_opt_s"
    case commandShiftS = "cmd_shift_s"
    case optionShiftS = "opt_shift_s"

    var id: String { rawValue }

    var symbolLabel: String {
        switch self {
        case .optionS: return "⌥S"
        case .controlOptionS: return "⌃⌥S"
        case .commandShiftS: return "⌘⇧S"
        case .optionShiftS: return "⌥⇧S"
        }
    }

    var displayName: String {
        switch self {
        case .optionS: return L10n.t("⌥S (แนะนำ)", "⌥S (Recommended)")
        case .controlOptionS: return "⌃⌥S"
        case .commandShiftS: return "⌘⇧S"
        case .optionShiftS: return "⌥⇧S"
        }
    }
}

enum HoldToTalkKeyPreset: String, Codable, CaseIterable, Identifiable {
    case rightOption = "right_option"
    case fnGlobe = "fn_globe"
    case rightCommand = "right_command"
    case rightControl = "right_control"
    case disabled = "disabled"

    var id: String { rawValue }

    var symbolLabel: String {
        switch self {
        case .rightOption: return L10n.t("⌥ ขวา", "Right ⌥")
        case .fnGlobe: return "Fn"
        case .rightCommand: return L10n.t("⌘ ขวา", "Right ⌘")
        case .rightControl: return L10n.t("⌃ ขวา", "Right ⌃")
        case .disabled: return L10n.t("ปิด", "Off")
        }
    }

    var displayName: String {
        switch self {
        case .rightOption: return L10n.t("⌥ Option ขวา (แนะนำ — ไม่ชนคีย์ลัด)", "Right ⌥ Option (Recommended)")
        case .fnGlobe: return L10n.t("Fn / Globe (กดค้างพูด)", "Fn / Globe (Hold to Talk)")
        case .rightCommand: return L10n.t("⌘ Command ขวา", "Right ⌘ Command")
        case .rightControl: return L10n.t("⌃ Control ขวา", "Right ⌃ Control")
        case .disabled: return L10n.t("ปิดใช้ (ใช้เฉพาะคีย์ลัดสลับเปิด-ปิด)", "Disabled (Toggle Hotkey Only)")
        }
    }
}

struct AppSettings: Codable, Equatable {
    var appLanguage: AppLanguage = .system
    var appearance: AppAppearance = .system
    var glassFinish: GlassFinish = .liquid
    var dictationHotkey: DictationHotkeyPreset = .optionD
    var agentHotkey: AgentHotkeyPreset = .optionA
    var slideCaptureHotkey: SlideHotkeyPreset = .optionS
    var holdToTalkKey: HoldToTalkKeyPreset = .rightOption
    var enableDoubleTapHandsFree: Bool = true
    var slideCaptureMode: SlideCaptureMode = .fullScreen
    var autoCaptureSlidesEnabled: Bool = false
    var autoSlideIntervalSeconds: Double = 2.0
    var autoSlideSensitivity: AutoSlideSensitivity = .balanced
    var autoMinimizeOnMeetingRecord: Bool = true
    var meetingLiveMode: MeetingLiveMode = .postOnly
    var slideOCRTiming: SlideOCRTiming = .whileRecording
    var postMeetingASRReuse: PostMeetingASRReuseMode = .reuseLiveTranscript
    var showLiveCaptionOnMiniBar: Bool = true
    var provider: AIProvider = .onDevice
    var asrEngine: ASREngine = .auto
    var openThaiASRBaseURL: String = "http://127.0.0.1:18081"
    var openThaiASRLatency: OpenThaiLatencyProfile = .balanced560
    var autoStartLocalASR: Bool = true
    var autoStartLocalOllama: Bool = true
    var enableSpeakerDiarization: Bool = true
    var diarizationExpectedSpeakers: Int = 0 // 0 = auto-detect
    var enableVoiceprintMatching: Bool = true
    var voiceprintMatchThreshold: Double = 0.58
    var voiceIsolationForMeetings: Bool = false
    var saveMeetingAudio: Bool = true
    var openThaiLLMBaseURL: String = "http://127.0.0.1:11434/v1"
    var openThaiLLMModel: String = "openthai2.0"
    var openThaiLLMAPIKey: String = ""
    var slideOCREngine: SlideOCREngine = .auto
    var openThaiOCRBaseURL: String = "http://127.0.0.1:11434/v1"
    var openThaiOCRModel: String = "iapp/openthai2.0-ocr-markdown"
    var openThaiOCRAPIKey: String = ""
    var claudeCLIPath: String = ""
    var claudeCLIModel: String = ""
    var codexCLIPath: String = ""
    var codexCLIModel: String = ""
    var agyCLIPath: String = ""
    var agyCLIModel: String = ""
    var thClawsCLIPath: String = ""
    var thClawsCLIModel: String = "opencode-go/deepseek-v4.1-flash"
    var thClawsWorkspacePath: String = ""
    var geminiAPIKey: String = ""
    var geminiModel: String = "gemini-2.5-flash"
    var claudeAPIKey: String = ""
    var claudeAPIModel: String = "claude-sonnet-4-5"
    var openAIAPIKey: String = ""
    var openAIModel: String = "gpt-4o-mini"
    var openAICompatBaseURL: String = ""
    var openAICompatAPIKey: String = ""
    var openAICompatModel: String = ""
    var anthropicCompatBaseURL: String = ""
    var anthropicCompatAPIKey: String = ""
    var anthropicCompatModel: String = ""
    var quickTextRoute: TaskAIRoute = TaskAIRoute()
    var meetingSummaryRoute: TaskAIRoute = TaskAIRoute()
    var agentRoute: TaskAIRoute = TaskAIRoute()
    var language: SpeechLanguage = .auto
    var dictationStyle: DictationStyle = .autoContext
    var dictationPolishSpeed: DictationPolishSpeed = .fast
    var enableContextAwareness: Bool = true
    var enableVoiceCommandMode: Bool = true
    var autoPasteEnabled: Bool = true
    var preserveClipboardOnAutoPaste: Bool = true
    var enableSoundFeedback: Bool = true
    var enableVoiceAutoSubmit: Bool = true
    var showFloatingHUD: Bool = true
    var webhookURL: String = ""
    var workspaceNotesPath: String = "~/Documents/WipaNotes"
    var defaultShortcutName: String = ""
    var toolboxPinnedToolIDs: [String] = WipaToolboxToolID.defaultPinnedIDs
    var toolboxRecentToolIDs: [String] = []
    var toolboxLibraryIsGrid: Bool = false
    var taskGroups: [String] = []
    var enableAutoMeetingDetection: Bool = true
    var enableSilenceGuard: Bool = true
    var silenceGuardMinutes: Int = 5
    var silenceGuardAutoStop: Bool = true
    var maxRecordingHours: Int = 4
    var skipAutoSummarizeOnUnattendedStop: Bool = true
    var ignoredMeetingApps: [String] = []
    var mcpServerEnabled: Bool = true
    var mcpServerPort: Int = 38490
    var monthlyBudgetUSD: Double = 0.0
    var enforceMonthlyBudgetCap: Bool = true
    var fallbackToLocalOnBudgetCap: Bool = false
    var enableLiveMeetingDigest: Bool = true
    var liveTranslationBackend: LiveTranslationBackend = .aiProvider
    var liveSubtitleASREngine: LiveSubtitleASREngine = .appleStreaming
    var liveTranslateSourceLanguage: LiveSubtitleSourceLanguage = .auto
    var liveTranslateTargetLanguage: LiveSubtitleTargetLanguage = .thai
    var enableLiveMeetingTranslation: Bool = false
    var liveSubtitleFontSize: Double = 16.0
    var liveSubtitleOpacity: Double = 0.88
    var showLiveSubtitleTiming: Bool = true
    var liveSubtitlePauseSeconds: Double = 1.6
    var enableLiveSpeakerDetection: Bool = true
    var usageCurrency: String = "THB"
    var customUsdToThb: Double = 0.0

    enum CodingKeys: String, CodingKey {
        case appLanguage, appearance, glassFinish, dictationHotkey, agentHotkey, slideCaptureHotkey, holdToTalkKey, enableDoubleTapHandsFree
        case slideCaptureMode, autoCaptureSlidesEnabled, autoSlideIntervalSeconds, autoSlideSensitivity, autoMinimizeOnMeetingRecord
        case meetingLiveMode, slideOCRTiming, postMeetingASRReuse, showLiveCaptionOnMiniBar
        case provider, asrEngine, openThaiASRBaseURL, openThaiASRLatency, autoStartLocalASR, autoStartLocalOllama
        case enableSpeakerDiarization, diarizationExpectedSpeakers, enableVoiceprintMatching, voiceprintMatchThreshold, voiceIsolationForMeetings, saveMeetingAudio
        case openThaiLLMBaseURL, openThaiLLMModel, openThaiLLMAPIKey
        case slideOCREngine, openThaiOCRBaseURL, openThaiOCRModel, openThaiOCRAPIKey
        case claudeCLIPath, claudeCLIModel, codexCLIPath, codexCLIModel, agyCLIPath, agyCLIModel, thClawsCLIPath, thClawsCLIModel, thClawsWorkspacePath
        case geminiAPIKey, geminiModel, claudeAPIKey, claudeAPIModel, openAIAPIKey, openAIModel
        case openAICompatBaseURL, openAICompatAPIKey, openAICompatModel
        case anthropicCompatBaseURL, anthropicCompatAPIKey, anthropicCompatModel
        case quickTextRoute, meetingSummaryRoute, agentRoute
        case language, dictationStyle, dictationPolishSpeed, enableContextAwareness, enableVoiceCommandMode, autoPasteEnabled, preserveClipboardOnAutoPaste, enableSoundFeedback, enableVoiceAutoSubmit, showFloatingHUD
        case webhookURL, workspaceNotesPath, defaultShortcutName
        case toolboxPinnedToolIDs, toolboxRecentToolIDs, toolboxLibraryIsGrid, taskGroups
        case enableAutoMeetingDetection, enableSilenceGuard, silenceGuardMinutes, silenceGuardAutoStop, maxRecordingHours, skipAutoSummarizeOnUnattendedStop, ignoredMeetingApps
        case mcpServerEnabled, mcpServerPort
        case monthlyBudgetUSD, enforceMonthlyBudgetCap, fallbackToLocalOnBudgetCap, enableLiveMeetingDigest, usageCurrency, customUsdToThb
        case liveTranslationBackend, liveSubtitleASREngine, liveTranslateSourceLanguage, liveTranslateTargetLanguage, enableLiveMeetingTranslation, liveSubtitleFontSize, liveSubtitleOpacity, showLiveSubtitleTiming, liveSubtitlePauseSeconds, enableLiveSpeakerDetection
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appLanguage = try c.decodeIfPresent(AppLanguage.self, forKey: .appLanguage) ?? .system
        appearance = try c.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .system
        glassFinish = try c.decodeIfPresent(GlassFinish.self, forKey: .glassFinish) ?? .liquid
        dictationHotkey = try c.decodeIfPresent(DictationHotkeyPreset.self, forKey: .dictationHotkey) ?? .optionD
        agentHotkey = try c.decodeIfPresent(AgentHotkeyPreset.self, forKey: .agentHotkey) ?? .optionA
        slideCaptureHotkey = try c.decodeIfPresent(SlideHotkeyPreset.self, forKey: .slideCaptureHotkey) ?? .optionS
        holdToTalkKey = try c.decodeIfPresent(HoldToTalkKeyPreset.self, forKey: .holdToTalkKey) ?? .rightOption
        enableDoubleTapHandsFree = try c.decodeIfPresent(Bool.self, forKey: .enableDoubleTapHandsFree) ?? true
        slideCaptureMode = try c.decodeIfPresent(SlideCaptureMode.self, forKey: .slideCaptureMode) ?? .fullScreen
        autoCaptureSlidesEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoCaptureSlidesEnabled) ?? false
        autoSlideIntervalSeconds = try c.decodeIfPresent(Double.self, forKey: .autoSlideIntervalSeconds) ?? 2.0
        autoSlideSensitivity = try c.decodeIfPresent(AutoSlideSensitivity.self, forKey: .autoSlideSensitivity) ?? .balanced
        autoMinimizeOnMeetingRecord = try c.decodeIfPresent(Bool.self, forKey: .autoMinimizeOnMeetingRecord) ?? true
        meetingLiveMode = try c.decodeIfPresent(MeetingLiveMode.self, forKey: .meetingLiveMode) ?? .postOnly
        slideOCRTiming = try c.decodeIfPresent(SlideOCRTiming.self, forKey: .slideOCRTiming) ?? .whileRecording
        postMeetingASRReuse = try c.decodeIfPresent(PostMeetingASRReuseMode.self, forKey: .postMeetingASRReuse) ?? .reuseLiveTranscript
        showLiveCaptionOnMiniBar = try c.decodeIfPresent(Bool.self, forKey: .showLiveCaptionOnMiniBar) ?? true
        provider = try c.decodeIfPresent(AIProvider.self, forKey: .provider) ?? .onDevice
        asrEngine = try c.decodeIfPresent(ASREngine.self, forKey: .asrEngine) ?? .auto
        openThaiASRBaseURL = try c.decodeIfPresent(String.self, forKey: .openThaiASRBaseURL) ?? "http://127.0.0.1:18081"
        openThaiASRLatency = try c.decodeIfPresent(OpenThaiLatencyProfile.self, forKey: .openThaiASRLatency) ?? .balanced560
        autoStartLocalASR = try c.decodeIfPresent(Bool.self, forKey: .autoStartLocalASR) ?? true
        autoStartLocalOllama = try c.decodeIfPresent(Bool.self, forKey: .autoStartLocalOllama) ?? true
        enableSpeakerDiarization = try c.decodeIfPresent(Bool.self, forKey: .enableSpeakerDiarization) ?? true
        diarizationExpectedSpeakers = try c.decodeIfPresent(Int.self, forKey: .diarizationExpectedSpeakers) ?? 0
        enableVoiceprintMatching = try c.decodeIfPresent(Bool.self, forKey: .enableVoiceprintMatching) ?? true
        voiceprintMatchThreshold = try c.decodeIfPresent(Double.self, forKey: .voiceprintMatchThreshold) ?? 0.58
        voiceIsolationForMeetings = try c.decodeIfPresent(Bool.self, forKey: .voiceIsolationForMeetings) ?? false
        saveMeetingAudio = try c.decodeIfPresent(Bool.self, forKey: .saveMeetingAudio) ?? true
        openThaiLLMBaseURL = try c.decodeIfPresent(String.self, forKey: .openThaiLLMBaseURL) ?? "http://127.0.0.1:11434/v1"
        openThaiLLMModel = try c.decodeIfPresent(String.self, forKey: .openThaiLLMModel) ?? "openthai2.0"
        openThaiLLMAPIKey = try c.decodeIfPresent(String.self, forKey: .openThaiLLMAPIKey) ?? ""
        slideOCREngine = try c.decodeIfPresent(SlideOCREngine.self, forKey: .slideOCREngine) ?? .auto
        openThaiOCRBaseURL = try c.decodeIfPresent(String.self, forKey: .openThaiOCRBaseURL) ?? "http://127.0.0.1:11434/v1"
        openThaiOCRModel = try c.decodeIfPresent(String.self, forKey: .openThaiOCRModel) ?? "iapp/openthai2.0-ocr-markdown"
        openThaiOCRAPIKey = try c.decodeIfPresent(String.self, forKey: .openThaiOCRAPIKey) ?? ""
        claudeCLIPath = try c.decodeIfPresent(String.self, forKey: .claudeCLIPath) ?? ""
        claudeCLIModel = try c.decodeIfPresent(String.self, forKey: .claudeCLIModel) ?? ""
        codexCLIPath = try c.decodeIfPresent(String.self, forKey: .codexCLIPath) ?? ""
        codexCLIModel = try c.decodeIfPresent(String.self, forKey: .codexCLIModel) ?? ""
        agyCLIPath = try c.decodeIfPresent(String.self, forKey: .agyCLIPath) ?? ""
        agyCLIModel = try c.decodeIfPresent(String.self, forKey: .agyCLIModel) ?? ""
        thClawsCLIPath = try c.decodeIfPresent(String.self, forKey: .thClawsCLIPath) ?? ""
        thClawsCLIModel = try c.decodeIfPresent(String.self, forKey: .thClawsCLIModel) ?? "opencode-go/deepseek-v4.1-flash"
        thClawsWorkspacePath = try c.decodeIfPresent(String.self, forKey: .thClawsWorkspacePath) ?? ""
        geminiAPIKey = try c.decodeIfPresent(String.self, forKey: .geminiAPIKey) ?? ""
        geminiModel = try c.decodeIfPresent(String.self, forKey: .geminiModel) ?? "gemini-2.5-flash"
        claudeAPIKey = try c.decodeIfPresent(String.self, forKey: .claudeAPIKey) ?? ""
        claudeAPIModel = try c.decodeIfPresent(String.self, forKey: .claudeAPIModel) ?? "claude-sonnet-4-5"
        openAIAPIKey = try c.decodeIfPresent(String.self, forKey: .openAIAPIKey) ?? ""
        openAIModel = try c.decodeIfPresent(String.self, forKey: .openAIModel) ?? "gpt-4o-mini"
        openAICompatBaseURL = try c.decodeIfPresent(String.self, forKey: .openAICompatBaseURL) ?? ""
        openAICompatAPIKey = try c.decodeIfPresent(String.self, forKey: .openAICompatAPIKey) ?? ""
        openAICompatModel = try c.decodeIfPresent(String.self, forKey: .openAICompatModel) ?? ""
        anthropicCompatBaseURL = try c.decodeIfPresent(String.self, forKey: .anthropicCompatBaseURL) ?? ""
        anthropicCompatAPIKey = try c.decodeIfPresent(String.self, forKey: .anthropicCompatAPIKey) ?? ""
        anthropicCompatModel = try c.decodeIfPresent(String.self, forKey: .anthropicCompatModel) ?? ""
        quickTextRoute = try c.decodeIfPresent(TaskAIRoute.self, forKey: .quickTextRoute) ?? TaskAIRoute()
        meetingSummaryRoute = try c.decodeIfPresent(TaskAIRoute.self, forKey: .meetingSummaryRoute) ?? TaskAIRoute()
        agentRoute = try c.decodeIfPresent(TaskAIRoute.self, forKey: .agentRoute) ?? TaskAIRoute()
        language = try c.decodeIfPresent(SpeechLanguage.self, forKey: .language) ?? .auto
        dictationStyle = try c.decodeIfPresent(DictationStyle.self, forKey: .dictationStyle) ?? .autoContext
        dictationPolishSpeed = try c.decodeIfPresent(DictationPolishSpeed.self, forKey: .dictationPolishSpeed) ?? .fast
        enableContextAwareness = try c.decodeIfPresent(Bool.self, forKey: .enableContextAwareness) ?? true
        enableVoiceCommandMode = try c.decodeIfPresent(Bool.self, forKey: .enableVoiceCommandMode) ?? true
        autoPasteEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoPasteEnabled) ?? true
        preserveClipboardOnAutoPaste = try c.decodeIfPresent(Bool.self, forKey: .preserveClipboardOnAutoPaste) ?? true
        enableSoundFeedback = try c.decodeIfPresent(Bool.self, forKey: .enableSoundFeedback) ?? true
        enableVoiceAutoSubmit = try c.decodeIfPresent(Bool.self, forKey: .enableVoiceAutoSubmit) ?? true
        showFloatingHUD = try c.decodeIfPresent(Bool.self, forKey: .showFloatingHUD) ?? true
        webhookURL = try c.decodeIfPresent(String.self, forKey: .webhookURL) ?? ""
        workspaceNotesPath = try c.decodeIfPresent(String.self, forKey: .workspaceNotesPath) ?? "~/Documents/WipaNotes"
        defaultShortcutName = try c.decodeIfPresent(String.self, forKey: .defaultShortcutName) ?? ""
        toolboxPinnedToolIDs = try c.decodeIfPresent([String].self, forKey: .toolboxPinnedToolIDs) ?? WipaToolboxToolID.defaultPinnedIDs
        toolboxRecentToolIDs = try c.decodeIfPresent([String].self, forKey: .toolboxRecentToolIDs) ?? []
        toolboxLibraryIsGrid = try c.decodeIfPresent(Bool.self, forKey: .toolboxLibraryIsGrid) ?? false
        taskGroups = try c.decodeIfPresent([String].self, forKey: .taskGroups) ?? []
        enableAutoMeetingDetection = try c.decodeIfPresent(Bool.self, forKey: .enableAutoMeetingDetection) ?? true
        enableSilenceGuard = try c.decodeIfPresent(Bool.self, forKey: .enableSilenceGuard) ?? true
        silenceGuardMinutes = max(1, try c.decodeIfPresent(Int.self, forKey: .silenceGuardMinutes) ?? 5)
        silenceGuardAutoStop = try c.decodeIfPresent(Bool.self, forKey: .silenceGuardAutoStop) ?? true
        let rawMaxHours = try c.decodeIfPresent(Int.self, forKey: .maxRecordingHours) ?? 4
        maxRecordingHours = max(0, min(24, rawMaxHours))
        skipAutoSummarizeOnUnattendedStop = try c.decodeIfPresent(Bool.self, forKey: .skipAutoSummarizeOnUnattendedStop) ?? true
        ignoredMeetingApps = try c.decodeIfPresent([String].self, forKey: .ignoredMeetingApps) ?? []
        mcpServerEnabled = try c.decodeIfPresent(Bool.self, forKey: .mcpServerEnabled) ?? true
        let rawMCPPort = try c.decodeIfPresent(Int.self, forKey: .mcpServerPort) ?? 38490
        mcpServerPort = (1024...65535).contains(rawMCPPort) ? rawMCPPort : 38490
        monthlyBudgetUSD = max(0, try c.decodeIfPresent(Double.self, forKey: .monthlyBudgetUSD) ?? 0.0)
        enforceMonthlyBudgetCap = try c.decodeIfPresent(Bool.self, forKey: .enforceMonthlyBudgetCap) ?? true
        fallbackToLocalOnBudgetCap = try c.decodeIfPresent(Bool.self, forKey: .fallbackToLocalOnBudgetCap) ?? false
        enableLiveMeetingDigest = try c.decodeIfPresent(Bool.self, forKey: .enableLiveMeetingDigest) ?? true
        liveTranslationBackend = try c.decodeIfPresent(LiveTranslationBackend.self, forKey: .liveTranslationBackend) ?? .aiProvider
        liveSubtitleASREngine = try c.decodeIfPresent(LiveSubtitleASREngine.self, forKey: .liveSubtitleASREngine) ?? .appleStreaming
        liveTranslateSourceLanguage = try c.decodeIfPresent(LiveSubtitleSourceLanguage.self, forKey: .liveTranslateSourceLanguage) ?? .auto
        liveTranslateTargetLanguage = try c.decodeIfPresent(LiveSubtitleTargetLanguage.self, forKey: .liveTranslateTargetLanguage) ?? .thai
        enableLiveMeetingTranslation = try c.decodeIfPresent(Bool.self, forKey: .enableLiveMeetingTranslation) ?? false
        let rawSubFont = try c.decodeIfPresent(Double.self, forKey: .liveSubtitleFontSize) ?? 16.0
        liveSubtitleFontSize = max(12.0, min(28.0, rawSubFont))
        let rawSubOpacity = try c.decodeIfPresent(Double.self, forKey: .liveSubtitleOpacity) ?? 0.88
        liveSubtitleOpacity = max(0.45, min(1.0, rawSubOpacity))
        showLiveSubtitleTiming = try c.decodeIfPresent(Bool.self, forKey: .showLiveSubtitleTiming) ?? true
        let rawPause = try c.decodeIfPresent(Double.self, forKey: .liveSubtitlePauseSeconds) ?? 1.6
        liveSubtitlePauseSeconds = max(0.5, min(3.5, rawPause))
        enableLiveSpeakerDetection = try c.decodeIfPresent(Bool.self, forKey: .enableLiveSpeakerDetection) ?? true
        let rawCurrency = try c.decodeIfPresent(String.self, forKey: .usageCurrency) ?? "THB"
        usageCurrency = (rawCurrency == "USD" || rawCurrency == "THB") ? rawCurrency : "THB"
        let rawRate = try c.decodeIfPresent(Double.self, forKey: .customUsdToThb) ?? 0.0
        customUsdToThb = (rawRate >= 1 && rawRate <= 200) ? rawRate : 0.0
    }

    func route(for task: AITaskType) -> TaskAIRoute {
        switch task {
        case .quickText: return quickTextRoute
        case .meetingSummary: return meetingSummaryRoute
        case .agent: return agentRoute
        }
    }

    func defaultModel(for targetProvider: AIProvider) -> String {
        switch targetProvider {
        case .onDevice: return ""
        case .agyCLI: return agyCLIModel
        case .claudeCLI: return claudeCLIModel
        case .codexCLI: return codexCLIModel
        case .thClawsCLI: return thClawsCLIModel
        case .gemini: return geminiModel
        case .claudeAPI: return claudeAPIModel
        case .openAI: return openAIModel
        case .openAICompatible: return openAICompatModel
        case .anthropicCompatible: return anthropicCompatModel
        case .openThai: return openThaiLLMModel
        }
    }

    /// Returns a copy of AppSettings resolved for a specific AI task (applying per-task provider & model override when enabled).
    func settings(for task: AITaskType) -> AppSettings {
        let r = route(for: task)
        guard !r.useDefault else { return self }
        var copy = self
        copy.provider = r.provider
        let overrideModel = r.modelOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !overrideModel.isEmpty {
            switch r.provider {
            case .onDevice: break
            case .agyCLI: copy.agyCLIModel = overrideModel
            case .claudeCLI: copy.claudeCLIModel = overrideModel
            case .codexCLI: copy.codexCLIModel = overrideModel
            case .thClawsCLI: copy.thClawsCLIModel = overrideModel
            case .gemini: copy.geminiModel = overrideModel
            case .claudeAPI: copy.claudeAPIModel = overrideModel
            case .openAI: copy.openAIModel = overrideModel
            case .openAICompatible: copy.openAICompatModel = overrideModel
            case .anthropicCompatible: copy.anthropicCompatModel = overrideModel
            case .openThai: copy.openThaiLLMModel = overrideModel
            }
        }
        return copy
    }
}

// MARK: - App Navigation & HUD State

enum SidebarSection: String, CaseIterable, Identifiable {
    case dictation = "dictation"
    case meetings = "meetings"
    case agent = "agent"
    case settings = "settings"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dictation: return L10n.t("พิมพ์เสียง", "Quick Dictate")
        case .meetings: return L10n.t("บันทึก & สรุป", "Voice Notes")
        case .agent: return L10n.t("ผู้ช่วยวิภา", "Wipa Assistant")
        case .settings: return L10n.t("ตั้งค่า", "Settings")
        }
    }

    var subtitle: String {
        switch self {
        case .dictation: return L10n.t("พูดเป็นข้อความ", "Voice-to-Text")
        case .meetings: return L10n.t("ประชุม & สไลด์", "Meetings & Slides")
        case .agent: return L10n.t("สั่งงานอัตโนมัติ", "macOS Automation")
        case .settings: return L10n.t("AI, คลังข้อมูล & ระบบ", "AI, Library & System")
        }
    }

    var icon: String {
        switch self {
        case .dictation: return "waveform.and.mic"
        case .meetings: return "mic.badge.plus"
        case .agent: return "cpu.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "general"
    case aiModels = "ai_models"
    case meetings = "meetings"
    case library = "library"
    case permissionsHotkeys = "permissions_hotkeys"
    case integrations = "integrations"
    case diagnostics = "diagnostics"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L10n.t("ทั่วไป", "General")
        case .aiModels: return L10n.t("AI & โมเดล", "AI & Models")
        case .meetings: return L10n.t("การประชุม", "Meetings")
        case .library: return L10n.t("คลังข้อมูล", "Library")
        case .permissionsHotkeys: return L10n.t("สิทธิ์ & คีย์ลัด", "Permissions & Hotkeys")
        case .integrations: return L10n.t("เชื่อมต่อ", "Integrations")
        case .diagnostics: return L10n.t("บันทึกระบบ", "Diagnostics")
        }
    }

    var icon: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .aiModels: return "sparkles"
        case .meetings: return "waveform.badge.mic"
        case .library: return "books.vertical.fill"
        case .permissionsHotkeys: return "lock.shield.fill"
        case .integrations: return "link"
        case .diagnostics: return "doc.text.magnifyingglass"
        }
    }
}

enum SettingsLibrarySubTab: String, CaseIterable, Identifiable {
    case dictionary = "dictionary"
    case snippets = "snippets"
    case voiceprints = "voiceprints"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dictionary: return L10n.t("คำศัพท์", "Dictionary")
        case .snippets: return "Snippets"
        case .voiceprints: return "Voiceprints"
        }
    }
}

enum SettingsAISubTab: String, CaseIterable, Identifiable {
    case llm = "llm"
    case asr = "asr"
    case ocr = "ocr"
    case usage = "usage"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .llm: return L10n.t("AI (LLM)", "AI (LLM)")
        case .asr: return L10n.t("ถอดเสียง (ASR)", "Speech (ASR)")
        case .ocr: return L10n.t("อ่านสไลด์ (OCR)", "Slide OCR")
        case .usage: return L10n.t("ใช้งาน & ค่าใช้จ่าย", "Usage & Cost")
        }
    }
}

enum HUDMode: Equatable {
    case idle
    case recordingDictation
    case recordingAgent
    case processing(String)
    case completed(String)
    case error(String)
}
