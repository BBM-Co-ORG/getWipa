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

enum DictationStyle: String, Codable, CaseIterable, Identifiable {
    case autoContext = "auto_context"
    case aiPrompt = "ai_prompt"
    case promptEnhancer = "prompt_enhancer"
    case natural = "natural"
    case formal = "formal"
    case casual = "casual"
    case bulletPoints = "bullets"
    case technical = "technical"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .autoContext: return L10n.t("อัตโนมัติตามแอป (Smart Tone)", "Auto by App (Smart Tone)")
        case .aiPrompt: return L10n.t("สั่งงาน AI / Prompt (Structured)", "AI Chat / Agent Prompt")
        case .promptEnhancer: return L10n.t("ช่วยเขียน/ปรับปรุง Prompt (Prompt Enhancer)", "Prompt Enhancer / Optimizer")
        case .natural: return L10n.t("ธรรมชาติ (Clean Natural)", "Clean Natural")
        case .formal: return L10n.t("ทางการ / อีเมล (Formal)", "Formal / Email")
        case .casual: return L10n.t("แชทสบายๆ (Casual)", "Casual Chat")
        case .bulletPoints: return L10n.t("สรุปเป็นข้อ (Bullets)", "Bullet Points")
        case .technical: return L10n.t("งานเทคนิค / โค้ด (Technical)", "Technical / Code")
        }
    }

    var shortName: String {
        switch self {
        case .autoContext: return L10n.t("อัตโนมัติ", "Auto")
        case .aiPrompt: return "AI Prompt"
        case .promptEnhancer: return L10n.t("ขยาย Prompt", "Enhance Prompt")
        case .natural: return L10n.t("ธรรมชาติ", "Natural")
        case .formal: return L10n.t("ทางการ", "Formal")
        case .casual: return L10n.t("แชทสบายๆ", "Casual")
        case .bulletPoints: return L10n.t("สรุปเป็นข้อ", "Bullets")
        case .technical: return L10n.t("งานเทคนิค", "Technical")
        }
    }

    var promptInstruction: String {
        let coreRules = """
        Core editing rules (Thai, English, and mixed Thai-English):
        - Remove verbal fillers and stutters (e.g. เอ่อ, อืม, แบบว่า, คือ, นะครับแบบ, um, uh, like, you know).
        - Backtrack & self-correction: if the speaker changes their mind mid-sentence (e.g. "เอ้ย ไม่ใช่", "เดี๋ยว เปลี่ยนเป็น", "ไม่เอา เอาเป็น", "แก้เป็น", "actually no", "wait", "scratch that", "make that"), discard the superseded phrase and output ONLY the speaker's final intended meaning.
        - Auto-formatting: if the speaker enumerates items (e.g. "หนึ่ง... สอง... สาม...", "ข้อแรก... ข้อสอง...", "first... second..."), format cleanly as a concise list or well-spaced paragraphs.
        - Repair Thai/English ASR phonetic mishearings: local Thai speech-to-text often transcribes English words as nonsensical Thai homophones (e.g. "แค้นอยู่ speak ไทย" -> "Can you speak Thai?", "แคนอยู่ speak เอง" -> "Can you speak English?", "ลองโคตรล้วน" -> "ลอง local ล้วน"). When a Thai phrase sounds phonetically like an English word or phrase that clearly fits the surrounding context, restore the intended English words accurately without inventing unrelated content.
        - Preserve exact Thai/English code-switching, proper nouns, numbers, URLs, and dates cleanly.
        - Output ONLY the final text ready to paste — never add quotes, preambles, or explanations.
        """
        switch self {
        case .autoContext, .natural:
            return "\(coreRules)\nTone: Clear, natural, well-paced written prose matching the speaker's language and target app context."
        case .aiPrompt:
            return """
            \(coreRules)
            Tone (Interactive AI Chat / AI Agent Prompt):
            - Write a crisp, actionable prompt directed at an AI assistant or coding agent in the speaker's language (Thai or mixed Thai-English).
            - For short instructions (1-2 sentences), keep it direct, clear, and concise in a single paragraph.
            - For longer multi-part requests with multiple requirements or constraints, organize cleanly into a short goal line followed by concise bullet points (requirements / constraints) WITHOUT inventing any extra requirements the speaker did not say.
            - Preserve exact file names, code identifiers, CLI commands, and technical terms verbatim.
            """
        case .promptEnhancer:
            return """
            \(coreRules)
            Tone (Prompt Enhancer / Prompt Optimizer):
            - Transform the speaker's rough spoken idea or draft prompt into a clear, high-impact, ready-to-paste prompt for an AI assistant or coding agent in the speaker's language (Thai, English, or mixed Thai-English).
            - Clarify the core objective, add a helpful role/context when appropriate, organize requirements/steps/constraints cleanly, and specify a practical output format or edge-case checks where relevant.
            - Keep it concise, actionable, and practical — avoid bloated filler or unnecessary fluff.
            - Preserve exact file names, code identifiers, CLI commands, URLs, numbers, and technical terms verbatim.
            - Output ONLY the final enhanced prompt ready to paste — never add preambles, meta-commentary, or enclosing quotes.
            """
        case .formal:
            return "\(coreRules)\nTone: Polite, well-structured formal business prose suitable for emails, clients, or official documents."
        case .casual:
            return "\(coreRules)\nTone: Friendly, concise, natural chat tone suitable for Slack, LINE, or team messaging."
        case .bulletPoints:
            return "\(coreRules)\nTone: Organize the spoken ideas into crisp bullet points with clear wording."
        case .technical:
            return "\(coreRules)\nTone: Precise technical writing for code, PR reviews, terminals, or engineering threads. Preserve English identifiers, camelCase/snake_case symbols, file paths, and CLI flags verbatim."
        }
    }
}

enum DictationPolishSpeed: String, Codable, CaseIterable, Identifiable {
    case fast = "fast"
    case balanced = "balanced"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fast: return L10n.t("เร็วสุด ⚡ (Fast Polish)", "Fastest ⚡ (Fast Polish)")
        case .balanced: return L10n.t("สมดุล (AI เกลาทุกครั้ง)", "Balanced (Always AI Polish)")
        }
    }

    var shortName: String {
        switch self {
        case .fast: return L10n.t("เร็วสุด ⚡", "Fast ⚡")
        case .balanced: return L10n.t("สมดุล", "Balanced")
        }
    }
}

enum SpeechLanguage: String, Codable, CaseIterable, Identifiable {
    case auto = "auto"
    case thai = "th-TH"
    case english = "en-US"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return L10n.t("อัตโนมัติ (ไทย + อังกฤษ)", "Auto (Thai + English)")
        case .thai: return L10n.t("ภาษาไทย (th-TH)", "Thai (th-TH)")
        case .english: return "English (en-US)"
        }
    }

    var appleLocaleIdentifier: String {
        switch self {
        case .auto, .thai: return "th-TH"
        case .english: return "en-US"
        }
    }
}

enum SummaryTemplate: String, Codable, CaseIterable, Identifiable {
    case meetingNotes = "meeting_notes"
    case executive = "executive"
    case brainstorm = "brainstorm"
    case interview = "interview"
    case standup = "standup"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .meetingNotes: return L10n.t("สรุปการประชุม (Meeting Notes)", "Meeting Notes")
        case .executive: return L10n.t("สรุปผู้บริหาร (Executive Brief)", "Executive Brief")
        case .brainstorm: return L10n.t("ระดมสมอง (Brainstorm)", "Brainstorm")
        case .interview: return L10n.t("บทสัมภาษณ์ (Interview)", "Interview")
        case .standup: return "Daily Standup"
        }
    }

    var icon: String {
        switch self {
        case .meetingNotes: return "doc.text.fill"
        case .executive: return "briefcase.fill"
        case .brainstorm: return "lightbulb.fill"
        case .interview: return "person.2.fill"
        case .standup: return "clock.arrow.circlepath"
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

enum SlideCaptureMode: String, Codable, CaseIterable, Identifiable {
    case fullScreen = "full_screen"
    case selectedWindow = "selected_window"
    case cropRegion = "crop_region"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fullScreen: return L10n.t("ทั้งหน้าจอ (ซ่อน Wipa)", "Full Screen (Hide Wipa)")
        case .selectedWindow: return L10n.t("เฉพาะหน้าต่างที่เลือก", "Selected Window")
        case .cropRegion: return L10n.t("ลากครอบกรอบสไลด์", "Drag to Crop Region")
        }
    }

    var shortName: String {
        switch self {
        case .fullScreen: return L10n.t("ทั้งหน้าจอ", "Full Screen")
        case .selectedWindow: return L10n.t("เฉพาะหน้าต่าง", "Window")
        case .cropRegion: return L10n.t("ลากครอบ", "Crop")
        }
    }

    var icon: String {
        switch self {
        case .fullScreen: return "display"
        case .selectedWindow: return "macwindow"
        case .cropRegion: return "crop"
        }
    }
}

enum AutoSlideSensitivity: String, Codable, CaseIterable, Identifiable {
    case conservative = "conservative"
    case balanced = "balanced"
    case sensitive = "sensitive"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .conservative: return L10n.t("แม่นยำ (เปลี่ยนชัดค่อยเก็บ)", "Conservative (Major changes)")
        case .balanced: return L10n.t("สมดุล (แนะนำ)", "Balanced (Recommended)")
        case .sensitive: return L10n.t("ไว (เก็บแม้เปลี่ยนน้อย)", "Sensitive (Subtle changes)")
        }
    }

    var shortName: String {
        switch self {
        case .conservative: return L10n.t("แม่นยำ", "Conservative")
        case .balanced: return L10n.t("สมดุล", "Balanced")
        case .sensitive: return L10n.t("ไว", "Sensitive")
        }
    }

    /// Fraction of unmasked grid tiles that must change to trigger a candidate slide change.
    var changedTileRatioThreshold: Double {
        switch self {
        case .conservative: return 0.20
        case .balanced: return 0.12
        case .sensitive: return 0.07
        }
    }

    /// Mean absolute grayscale difference (0...255) per tile to mark a tile as changed.
    var tileMADThreshold: Double {
        switch self {
        case .conservative: return 15.0
        case .balanced: return 12.0
        case .sensitive: return 9.0
        }
    }

    /// Fraction of pixels within a tile with strong ink/text contrast delta (>=24 gray levels)
    /// that marks the tile as changed even when tile-wide mean brightness barely shifts (e.g. thin whiteboard strokes).
    var tileStrokePixelRatioThreshold: Double {
        switch self {
        case .conservative: return 0.075
        case .balanced: return 0.045
        case .sensitive: return 0.025
        }
    }

    /// Number of consecutive stable sample ticks before committing a candidate slide.
    var stableTicksRequired: Int {
        switch self {
        case .conservative: return 3
        case .balanced: return 2
        case .sensitive: return 1
        }
    }
}

struct CapturableWindowOption: Identifiable, Equatable {
    let id: UInt32
    let appName: String
    let title: String
    let processID: pid_t
    let bundleIdentifier: String
    let width: Int
    let height: Int

    init(
        id: UInt32,
        appName: String,
        title: String,
        processID: pid_t = 0,
        bundleIdentifier: String = "",
        width: Int = 0,
        height: Int = 0
    ) {
        self.id = id
        self.appName = appName
        self.title = title
        self.processID = processID
        self.bundleIdentifier = bundleIdentifier
        self.width = width
        self.height = height
    }

    var shortTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == appName {
            return ""
        }
        return trimmed.count > 44 ? String(trimmed.prefix(44)) + "…" : trimmed
    }

    var displayLabel: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == appName {
            return appName
        }
        let short = trimmed.count > 40 ? String(trimmed.prefix(40)) + "…" : trimmed
        return "\(appName) — \(short)"
    }

    var sizeLabel: String {
        guard width > 0, height > 0 else { return "" }
        return "\(width)×\(height)"
    }
}

enum MeetingLiveMode: String, Codable, CaseIterable, Identifiable {
    case postOnly = "post_only"
    case liveTranscript = "live_transcript"
    case liveCopilot = "live_copilot"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .postOnly: return L10n.t("หลังจบเท่านั้น (ประหยัดสุด)", "Post-Meeting Only (Lowest Cost)")
        case .liveTranscript: return L10n.t("ถอดเสียงสด (Live Transcript)", "Live Transcript (Near-Realtime)")
        case .liveCopilot: return L10n.t("ผู้ช่วยสดเต็มรูปแบบ (Live + สรุปไหล)", "Live Copilot (Transcript + Rolling Summary)")
        }
    }

    var shortName: String {
        switch self {
        case .postOnly: return L10n.t("หลังจบ", "Post-Only")
        case .liveTranscript: return L10n.t("ถอดสด", "Live")
        case .liveCopilot: return L10n.t("ผู้ช่วยสด", "Copilot")
        }
    }
}

enum SlideOCRTiming: String, Codable, CaseIterable, Identifiable {
    case whileRecording = "while_recording"
    case afterMeeting = "after_meeting"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .whileRecording: return L10n.t("อ่านทันทีระหว่างประชุม (แนะนำ — จบไว)", "While Recording (Recommended — Faster Finish)")
        case .afterMeeting: return L10n.t("อ่านหลังจบประชุม (ประหยัดแบต/GPU)", "After Meeting (Save Battery/GPU)")
        }
    }
}

enum PostMeetingASRReuseMode: String, Codable, CaseIterable, Identifiable {
    case reuseLiveTranscript = "reuse_live_transcript"
    case fullReTranscribe = "full_retranscribe"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .reuseLiveTranscript: return L10n.t("ใช้ข้อความที่ถอดสดต่อ + แยกผู้พูดออฟไลน์ (ไม่จ่ายซ้ำ)", "Reuse Live Transcript + Local Diarization (Zero Double-Billing)")
        case .fullReTranscribe: return L10n.t("ถอดเสียงใหม่เต็มไฟล์หลังจบประชุม", "Full Re-Transcribe After Meeting")
        }
    }
}

enum TranscriptRefinementState: String, Codable, Equatable {
    case draft = "draft"
    case settled = "settled"
    case final = "final"
}

struct LiveMeetingBlockDigest: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var startTime: TimeInterval
    var endTime: TimeInterval
    var topic: String
    var keyPoints: [String] = []
    var decisions: [String] = []
    var actionItems: [ActionItem] = []
    var sourceSegmentIDs: [UUID] = []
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

// MARK: - Quick Dictate Models

struct DictationEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var rawText: String
    var polishedText: String
    var style: DictationStyle
    var language: SpeechLanguage
    var durationSeconds: TimeInterval
    var pastedAutomatically: Bool
    var providerUsed: AIProvider
    var targetAppName: String? = nil
    var isVoiceCommandEdit: Bool = false
    var polishLatencySeconds: TimeInterval? = nil
    var estimatedCostUSD: Double? = nil
    var totalTokens: Int? = nil

    enum CodingKeys: String, CodingKey {
        case id, createdAt, rawText, polishedText, style, language, durationSeconds, pastedAutomatically, providerUsed, targetAppName, isVoiceCommandEdit, polishLatencySeconds, estimatedCostUSD, totalTokens
    }

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        rawText: String,
        polishedText: String,
        style: DictationStyle,
        language: SpeechLanguage,
        durationSeconds: TimeInterval,
        pastedAutomatically: Bool,
        providerUsed: AIProvider,
        targetAppName: String? = nil,
        isVoiceCommandEdit: Bool = false,
        polishLatencySeconds: TimeInterval? = nil,
        estimatedCostUSD: Double? = nil,
        totalTokens: Int? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.rawText = rawText
        self.polishedText = polishedText
        self.style = style
        self.language = language
        self.durationSeconds = durationSeconds
        self.pastedAutomatically = pastedAutomatically
        self.providerUsed = providerUsed
        self.targetAppName = targetAppName
        self.isVoiceCommandEdit = isVoiceCommandEdit
        self.polishLatencySeconds = polishLatencySeconds
        self.estimatedCostUSD = estimatedCostUSD
        self.totalTokens = totalTokens
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        rawText = try c.decode(String.self, forKey: .rawText)
        polishedText = try c.decode(String.self, forKey: .polishedText)
        style = try c.decodeIfPresent(DictationStyle.self, forKey: .style) ?? .natural
        language = try c.decodeIfPresent(SpeechLanguage.self, forKey: .language) ?? .auto
        durationSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .durationSeconds) ?? 0
        pastedAutomatically = try c.decodeIfPresent(Bool.self, forKey: .pastedAutomatically) ?? false
        providerUsed = try c.decodeIfPresent(AIProvider.self, forKey: .providerUsed) ?? .onDevice
        targetAppName = try c.decodeIfPresent(String.self, forKey: .targetAppName)
        isVoiceCommandEdit = try c.decodeIfPresent(Bool.self, forKey: .isVoiceCommandEdit) ?? false
        polishLatencySeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .polishLatencySeconds)
        estimatedCostUSD = try c.decodeIfPresent(Double.self, forKey: .estimatedCostUSD)
        totalTokens = try c.decodeIfPresent(Int.self, forKey: .totalTokens)
    }
}

struct DictionaryEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var spokenTerm: String
    var replacement: String
    var note: String = ""
    var isEnabled: Bool = true
}

struct VoiceSnippet: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var triggerPhrase: String
    var expansion: String
    var note: String = ""
    var isEnabled: Bool = true
}

// MARK: - Voice Notes & Meetings Models

enum MeetingAudioSource: String, Codable, CaseIterable, Identifiable {
    case micAndSystem = "mic_and_system"
    case systemOnly = "system_only"
    case micOnly = "mic_only"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .micAndSystem: return L10n.t("ไมค์ + เสียงในเครื่อง", "Mic + System Audio")
        case .systemOnly: return L10n.t("เสียงในเครื่อง", "System Audio")
        case .micOnly: return L10n.t("ไมค์อย่างเดียว", "Mic Only")
        }
    }

    var shortName: String {
        switch self {
        case .micAndSystem: return L10n.t("ไมค์+ในเครื่อง", "Mic+System")
        case .systemOnly: return L10n.t("เสียงในเครื่อง", "System")
        case .micOnly: return L10n.t("ไมค์", "Mic")
        }
    }
}

struct MeetingSlideSnapshot: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: TimeInterval
    var imageFileName: String
    var caption: String = ""
    var ocrText: String = ""
    var ocrEngineUsed: String = ""
    var isAutoCaptured: Bool = false
    var isStarred: Bool = false
    var perceptualHash: UInt64? = nil

    enum CodingKeys: String, CodingKey {
        case id, timestamp, imageFileName, caption, ocrText, ocrEngineUsed, isAutoCaptured, isStarred, perceptualHash
    }

    init(
        id: UUID = UUID(),
        timestamp: TimeInterval,
        imageFileName: String,
        caption: String = "",
        ocrText: String = "",
        ocrEngineUsed: String = "",
        isAutoCaptured: Bool = false,
        isStarred: Bool = false,
        perceptualHash: UInt64? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.imageFileName = imageFileName
        self.caption = caption
        self.ocrText = ocrText
        self.ocrEngineUsed = ocrEngineUsed
        self.isAutoCaptured = isAutoCaptured
        self.isStarred = isStarred
        self.perceptualHash = perceptualHash
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        timestamp = try c.decode(TimeInterval.self, forKey: .timestamp)
        imageFileName = try c.decode(String.self, forKey: .imageFileName)
        caption = try c.decodeIfPresent(String.self, forKey: .caption) ?? ""
        ocrText = try c.decodeIfPresent(String.self, forKey: .ocrText) ?? ""
        ocrEngineUsed = try c.decodeIfPresent(String.self, forKey: .ocrEngineUsed) ?? ""
        isAutoCaptured = try c.decodeIfPresent(Bool.self, forKey: .isAutoCaptured) ?? false
        isStarred = try c.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
        perceptualHash = try c.decodeIfPresent(UInt64.self, forKey: .perceptualHash)
    }
}

struct SlideTimelineEvent: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var timestamp: TimeInterval
    var slideID: UUID
}

struct VoiceprintProfile: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var sampleCount: Int
    var createdAt: Double
    var updatedAt: Double

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case sampleCount = "sample_count"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct TranscriptSegment: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var speaker: String
    var timestamp: String
    var text: String
    var isHighlighted: Bool = false
    var translatedText: String? = nil
    var startTime: Double? = nil
    var endTime: Double? = nil
    var isVoiceprintMatched: Bool? = nil
    var sourceTrack: String? = nil // "mic" or "system"
    var refinementState: TranscriptRefinementState = .final

    enum CodingKeys: String, CodingKey {
        case id, speaker, timestamp, text, isHighlighted, translatedText, startTime, endTime, isVoiceprintMatched, sourceTrack, refinementState
    }

    init(
        id: UUID = UUID(),
        speaker: String,
        timestamp: String,
        text: String,
        isHighlighted: Bool = false,
        translatedText: String? = nil,
        startTime: Double? = nil,
        endTime: Double? = nil,
        isVoiceprintMatched: Bool? = nil,
        sourceTrack: String? = nil,
        refinementState: TranscriptRefinementState = .final
    ) {
        self.id = id
        self.speaker = speaker
        self.timestamp = timestamp
        self.text = text
        self.isHighlighted = isHighlighted
        self.translatedText = translatedText
        self.startTime = startTime
        self.endTime = endTime
        self.isVoiceprintMatched = isVoiceprintMatched
        self.sourceTrack = sourceTrack
        self.refinementState = refinementState
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        speaker = try c.decode(String.self, forKey: .speaker)
        timestamp = try c.decode(String.self, forKey: .timestamp)
        text = try c.decode(String.self, forKey: .text)
        isHighlighted = try c.decodeIfPresent(Bool.self, forKey: .isHighlighted) ?? false
        translatedText = try c.decodeIfPresent(String.self, forKey: .translatedText)
        startTime = try c.decodeIfPresent(Double.self, forKey: .startTime)
        endTime = try c.decodeIfPresent(Double.self, forKey: .endTime)
        isVoiceprintMatched = try c.decodeIfPresent(Bool.self, forKey: .isVoiceprintMatched)
        sourceTrack = try c.decodeIfPresent(String.self, forKey: .sourceTrack)
        refinementState = try c.decodeIfPresent(TranscriptRefinementState.self, forKey: .refinementState) ?? .final
    }
}

struct ActionItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var owner: String = ""
    var dueDate: String = ""
    var isCompleted: Bool = false
    var sentToAgent: Bool = false
}

struct MindMapNode: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var children: [MindMapNode] = []
}

struct MeetingSummary: Codable, Equatable {
    var overview: String
    var keyPoints: [String]
    var decisions: [String]
    var actionItems: [ActionItem]
    var mindMap: MindMapNode
    var templateUsed: SummaryTemplate
    var generatedAt: Date = Date()
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var role: String // "user" or "assistant"
    var content: String
    var timestamp: Date = Date()
}

struct MeetingRecording: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var createdAt: Date = Date()
    var durationSeconds: TimeInterval
    var audioFileName: String
    var micAudioFileName: String? = nil
    var systemAudioFileName: String? = nil
    var audioSource: MeetingAudioSource = .micOnly
    var highlightTimestamps: [TimeInterval] = []
    var slides: [MeetingSlideSnapshot] = []
    var slideTimeline: [SlideTimelineEvent] = []
    var transcript: [TranscriptSegment] = []
    var fullTranscriptText: String = ""
    var liveDigests: [LiveMeetingBlockDigest] = []
    var translationLanguage: String? = nil
    var summary: MeetingSummary?
    var askHistory: [ChatMessage] = []
    var tags: [String] = []
    var isProcessing: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, title, createdAt, durationSeconds, audioFileName
        case micAudioFileName, systemAudioFileName, audioSource, highlightTimestamps, slides, slideTimeline
        case transcript, fullTranscriptText, liveDigests, translationLanguage, summary, askHistory, tags, isProcessing
    }

    init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        durationSeconds: TimeInterval,
        audioFileName: String,
        micAudioFileName: String? = nil,
        systemAudioFileName: String? = nil,
        audioSource: MeetingAudioSource = .micOnly,
        highlightTimestamps: [TimeInterval] = [],
        slides: [MeetingSlideSnapshot] = [],
        slideTimeline: [SlideTimelineEvent] = [],
        transcript: [TranscriptSegment] = [],
        fullTranscriptText: String = "",
        liveDigests: [LiveMeetingBlockDigest] = [],
        translationLanguage: String? = nil,
        summary: MeetingSummary? = nil,
        askHistory: [ChatMessage] = [],
        tags: [String] = [],
        isProcessing: Bool = false
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.durationSeconds = durationSeconds
        self.audioFileName = audioFileName
        self.micAudioFileName = micAudioFileName
        self.systemAudioFileName = systemAudioFileName
        self.audioSource = audioSource
        self.highlightTimestamps = highlightTimestamps
        self.slides = slides
        self.slideTimeline = slideTimeline
        self.transcript = transcript
        self.fullTranscriptText = fullTranscriptText
        self.liveDigests = liveDigests
        self.translationLanguage = translationLanguage
        self.summary = summary
        self.askHistory = askHistory
        self.tags = tags
        self.isProcessing = isProcessing
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        durationSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .durationSeconds) ?? 0
        audioFileName = try c.decode(String.self, forKey: .audioFileName)
        micAudioFileName = try c.decodeIfPresent(String.self, forKey: .micAudioFileName)
        systemAudioFileName = try c.decodeIfPresent(String.self, forKey: .systemAudioFileName)
        audioSource = try c.decodeIfPresent(MeetingAudioSource.self, forKey: .audioSource) ?? .micOnly
        highlightTimestamps = try c.decodeIfPresent([TimeInterval].self, forKey: .highlightTimestamps) ?? []
        slides = try c.decodeIfPresent([MeetingSlideSnapshot].self, forKey: .slides) ?? []
        slideTimeline = try c.decodeIfPresent([SlideTimelineEvent].self, forKey: .slideTimeline) ?? []
        transcript = try c.decodeIfPresent([TranscriptSegment].self, forKey: .transcript) ?? []
        fullTranscriptText = try c.decodeIfPresent(String.self, forKey: .fullTranscriptText) ?? ""
        liveDigests = try c.decodeIfPresent([LiveMeetingBlockDigest].self, forKey: .liveDigests) ?? []
        translationLanguage = try c.decodeIfPresent(String.self, forKey: .translationLanguage)
        summary = try c.decodeIfPresent(MeetingSummary.self, forKey: .summary)
        askHistory = try c.decodeIfPresent([ChatMessage].self, forKey: .askHistory) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        isProcessing = try c.decodeIfPresent(Bool.self, forKey: .isProcessing) ?? false
    }

    /// Chronological slide appearance timeline (falls back to `slides` for older recordings).
    var effectiveSlideTimeline: [SlideTimelineEvent] {
        let validIDs = Set(slides.map(\.id))
        let filtered = slideTimeline.filter { validIDs.contains($0.slideID) }
        if !filtered.isEmpty {
            return filtered.sorted { $0.timestamp < $1.timestamp }
        }
        return slides
            .sorted { $0.timestamp < $1.timestamp }
            .map { SlideTimelineEvent(id: $0.id, timestamp: $0.timestamp, slideID: $0.id) }
    }

    /// Returns the slide that was active on screen at the given playback timestamp.
    func activeSlide(at time: TimeInterval) -> MeetingSlideSnapshot? {
        let timeline = effectiveSlideTimeline
        guard !timeline.isEmpty else { return nil }
        // Find the latest event at or before `time` (+ small tolerance)
        var matchedID: UUID? = nil
        for event in timeline {
            if event.timestamp <= time + 0.15 {
                matchedID = event.slideID
            } else {
                break
            }
        }
        if let matchedID, let slide = slides.first(where: { $0.id == matchedID }) {
            return slide
        }
        return slides.first(where: { $0.id == timeline[0].slideID }) ?? slides.first
    }

    /// All timestamps when a specific unique slide was shown (including revisits).
    func appearanceTimestamps(for slideID: UUID) -> [TimeInterval] {
        let times = effectiveSlideTimeline
            .filter { $0.slideID == slideID }
            .map(\.timestamp)
        if !times.isEmpty { return times }
        if let slide = slides.first(where: { $0.id == slideID }) {
            return [slide.timestamp]
        }
        return []
    }
}

// MARK: - AI Agent Mode Models

enum AgentToolType: String, Codable, CaseIterable, Identifiable {
    case createTask = "create_task"
    case appleReminder = "apple_reminder"
    case calendarEvent = "calendar_event"
    case draftEmail = "draft_email"
    case saveNote = "save_note"
    case runShortcut = "run_shortcut"
    case openApp = "open_app"
    case runThClaws = "run_thclaws"
    case manageThClawsBot = "manage_thclaws_bot"
    case triggerWebhook = "trigger_webhook"
    case answerOnly = "answer_only"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .createTask: return L10n.t("สร้างงานใน Wipa", "Create Wipa Task")
        case .appleReminder: return L10n.t("เพิ่มใน Apple Reminders", "Add to Apple Reminders")
        case .calendarEvent: return L10n.t("สร้างนัดหมาย Calendar", "Create Calendar Event")
        case .draftEmail: return L10n.t("ร่างอีเมล (Mail)", "Draft Email (Mail)")
        case .saveNote: return L10n.t("บันทึกไฟล์โน้ต Markdown", "Save Markdown Note")
        case .runShortcut: return L10n.t("รัน macOS Shortcut", "Run macOS Shortcut")
        case .openApp: return L10n.t("เปิดแอปบน macOS", "Open macOS App")
        case .runThClaws: return L10n.t("สั่งงาน thClaws Harness", "Run thClaws Harness")
        case .manageThClawsBot: return L10n.t("สร้าง/จัดการ Bot ใน thClaws", "Manage thClaws Bot")
        case .triggerWebhook: return L10n.t("ส่ง Webhook (n8n / Make)", "Trigger Webhook")
        case .answerOnly: return L10n.t("ตอบคำถาม / แนะนำ", "Answer / Advice")
        }
    }

    var icon: String {
        switch self {
        case .createTask: return "checkmark.circle.fill"
        case .appleReminder: return "list.bullet.circle.fill"
        case .calendarEvent: return "calendar.badge.plus"
        case .draftEmail: return "envelope.fill"
        case .saveNote: return "doc.badge.plus"
        case .runShortcut: return "bolt.circle.fill"
        case .openApp: return "app.badge.checkmark"
        case .runThClaws: return "cpu.fill"
        case .manageThClawsBot: return "square.stack.3d.up.fill"
        case .triggerWebhook: return "network"
        case .answerOnly: return "sparkles"
        }
    }
}

enum TaskPriority: String, Codable, CaseIterable, Identifiable {
    case low = "low"
    case medium = "medium"
    case high = "high"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .low: return L10n.t("ต่ำ", "Low")
        case .medium: return L10n.t("ปกติ", "Normal")
        case .high: return L10n.t("ด่วน", "High")
        }
    }
}

struct AgentTask: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var details: String = ""
    var dueDate: String = ""
    var priority: TaskPriority = .medium
    var isCompleted: Bool = false
    var source: String = "Voice Agent"
    var createdAt: Date = Date()
    var tags: [String] = []
    var groupPath: String = ""

    enum CodingKeys: String, CodingKey {
        case id, title, details, dueDate, priority, isCompleted, source, createdAt, tags, groupPath
    }

    init(
        id: UUID = UUID(),
        title: String,
        details: String = "",
        dueDate: String = "",
        priority: TaskPriority = .medium,
        isCompleted: Bool = false,
        source: String = "Voice Agent",
        createdAt: Date = Date(),
        tags: [String] = [],
        groupPath: String = ""
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.dueDate = dueDate
        self.priority = priority
        self.isCompleted = isCompleted
        self.source = source
        self.createdAt = createdAt
        self.tags = Self.normalizedTags(tags)
        self.groupPath = Self.normalizedGroupPath(groupPath)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        details = try c.decodeIfPresent(String.self, forKey: .details) ?? ""
        dueDate = try c.decodeIfPresent(String.self, forKey: .dueDate) ?? ""
        priority = try c.decodeIfPresent(TaskPriority.self, forKey: .priority) ?? .medium
        isCompleted = try c.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "Voice Agent"
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        tags = Self.normalizedTags(try c.decodeIfPresent([String].self, forKey: .tags) ?? [])
        groupPath = Self.normalizedGroupPath(try c.decodeIfPresent(String.self, forKey: .groupPath) ?? "")
    }

    var groupLevels: [String] {
        Self.splitGroupLevels(groupPath)
    }

    static func splitGroupLevels(_ raw: String) -> [String] {
        let parts = raw
            .split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return Array(parts.prefix(3))
    }

    static func normalizedGroupPath(_ raw: String) -> String {
        splitGroupLevels(raw).joined(separator: "/")
    }

    static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            let clean = item
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            let key = clean.lowercased()
            if !clean.isEmpty, !seen.contains(key) {
                seen.insert(key)
                result.append(clean)
            }
        }
        return result
    }
}

struct AgentActionPlan: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var tool: AgentToolType
    var title: String
    var summary: String
    var parameters: [String: String]
    var requiresConfirmation: Bool = false
    var executed: Bool = false
    var executionResult: String?
}

struct AgentRunLog: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var userCommand: String
    var assistantReply: String
    var actions: [AgentActionPlan]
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
