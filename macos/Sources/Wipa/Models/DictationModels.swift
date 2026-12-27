import Foundation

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
