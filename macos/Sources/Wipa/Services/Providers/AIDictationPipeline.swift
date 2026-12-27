import Foundation

extension AIService {
    // MARK: - 1. Quick Dictate & Text Polishing

    func transcribeAndPolishDictation(
        audioURL: URL,
        settings: AppSettings,
        dictionaryContext: String,
        styleOverride: DictationStyle? = nil,
        extraContext: String = ""
    ) async throws -> DictationResult {
        let routedSettings = settings.settings(for: .quickText)
        try ensureConfigurationValid(settings: routedSettings)
        let resolvedStyle = styleOverride ?? routedSettings.dictationStyle
        WipaLogger.shared.info("AI", "transcribeAndPolishDictation provider=\(routedSettings.provider.shortName), asr=\(routedSettings.asrEngine.rawValue), style=\(resolvedStyle.rawValue)")

        let raw: String
        switch routedSettings.asrEngine {
        case .openThaiStreaming:
            raw = try await OpenThaiStreamingService.shared.transcribeFile(
                audioURL: audioURL,
                baseURL: routedSettings.openThaiASRBaseURL
            )
        case .localWhisper:
            raw = try await OpenThaiStreamingService.shared.transcribeFile(
                audioURL: audioURL,
                baseURL: routedSettings.openThaiASRBaseURL,
                engine: "whisper",
                language: routedSettings.language.rawValue
            )
        case .appleSpeech:
            raw = try await SpeechService.shared.transcribeAudioFile(url: audioURL, language: routedSettings.language)
        case .geminiAudio:
            let prompt = "Transcribe this audio accurately in its original language (Thai, English, or mixed Thai-English). Return ONLY the transcript text."
            raw = try await callGeminiAudio(audioURL: audioURL, prompt: prompt, settings: routedSettings, timeoutSeconds: 30).trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAIWhisper:
            raw = try await callOpenAIWhisper(audioURL: audioURL, language: routedSettings.language, settings: routedSettings)
        case .auto:
            raw = try await transcribeWithOpenThaiOrApple(audioURL: audioURL, settings: routedSettings)
        }

        let polished = try await polishExistingText(
            rawText: raw,
            settings: routedSettings,
            dictionaryContext: dictionaryContext,
            styleOverride: resolvedStyle,
            extraContext: extraContext
        )
        return DictationResult(rawText: raw, polishedText: polished, providerUsed: routedSettings.provider)
    }

    func buildDictationSystemPrompt(
        style: DictationStyle,
        dictionaryContext: String,
        extraContext: String = ""
    ) -> String {
        var parts: [String] = [
            "You are Wipa's intelligent Thai/English voice dictation editor.",
            style.promptInstruction
        ]
        if !extraContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(extraContext)
        }
        if !dictionaryContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(dictionaryContext)
        }
        return parts.joined(separator: "\n\n")
    }

    func canFastLocalPolish(rawText: String, style: DictationStyle) -> Bool {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        // Keep deep LLM rewriting for formal, bullet, or technical styles, and for longer AI prompts
        let maxFastLen: Int
        switch style {
        case .natural, .casual, .autoContext:
            maxFastLen = 48
        case .aiPrompt:
            maxFastLen = 36 // Instant ping-pong replies ("ทำเลย", "เอาข้อ 2"); longer specs get structured
        case .promptEnhancer, .formal, .bulletPoints, .technical:
            return false
        }
        guard trimmed.count <= maxFastLen else { return false }

        let lower = trimmed.lowercased()
        let backtrackCues = [
            "เอ้ย", "เดี๋ยว", "ไม่ใช่", "ไม่เอา", "เปลี่ยนเป็น", "แก้เป็น", "ลบอัน",
            "actually", "wait no", "scratch that", "make that", "sorry i meant",
            "ข้อแรก", "ข้อสอง", "หนึ่ง", "สอง", "สาม"
        ]
        if backtrackCues.contains(where: { lower.contains($0) }) {
            return false
        }

        // Mixed Thai + Latin script often contains ASR phonetic mishearings ("แค้นอยู่ speak ไทย");
        // route those through AI polishing instead of local bypass.
        let hasThai = trimmed.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) }
        let hasLatin = trimmed.unicodeScalars.contains { (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value) }
        if hasThai && hasLatin {
            return false
        }

        return true
    }

    func polishExistingText(
        rawText: String,
        settings: AppSettings,
        dictionaryContext: String,
        styleOverride: DictationStyle? = nil,
        extraContext: String = ""
    ) async throws -> String {
        lastPolishFallbackWarning = nil
        let settings = settings.settings(for: .quickText)
        try ensureConfigurationValid(settings: settings)
        let style = styleOverride ?? settings.dictationStyle

        // Fast Polish Mode: instant sub-100ms local cleanup for short clean utterances
        if settings.dictationPolishSpeed == .fast && canFastLocalPolish(rawText: rawText, style: style) {
            WipaLogger.shared.info("AI", "Fast Polish local bypass (\(rawText.count) chars, style=\(style.rawValue))")
            return cleanDictationLocally(rawText, style: style)
        }

        let system = buildDictationSystemPrompt(style: style, dictionaryContext: dictionaryContext, extraContext: extraContext)
        switch settings.provider {
        case .gemini:
            let prompt = """
            \(system)

            Spoken transcript:
            \(rawText)
            """
            return try await callGeminiText(prompt: prompt, settings: settings, disableThinking: true, timeoutSeconds: 30).trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAI:
            return try await callOpenAIChat(system: system, user: rawText, settings: settings).trimmingCharacters(in: .whitespacesAndNewlines)
        case .claudeAPI:
            return try await callAnthropicMessages(
                baseURL: "https://api.anthropic.com",
                apiKey: settings.claudeAPIKey,
                model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                system: system,
                user: rawText
            ).trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAICompatible:
            return try await callOpenAICompatibleChat(
                baseURL: settings.openAICompatBaseURL,
                apiKey: settings.openAICompatAPIKey,
                model: settings.openAICompatModel,
                system: system,
                user: rawText
            ).trimmingCharacters(in: .whitespacesAndNewlines)
        case .anthropicCompatible:
            return try await callAnthropicMessages(
                baseURL: settings.anthropicCompatBaseURL,
                apiKey: settings.anthropicCompatAPIKey,
                model: settings.anthropicCompatModel,
                system: system,
                user: rawText
            ).trimmingCharacters(in: .whitespacesAndNewlines)
        case .openThai:
            do {
                return try await callOpenThaiLLMChat(system: system, user: rawText, settings: settings, timeoutSeconds: 25).trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                WipaLogger.shared.warning(
                    "AI",
                    "OpenThai/Ollama LLM unreachable at \(settings.openThaiLLMBaseURL) (\(error.localizedDescription)) — falling back to local raw cleanup"
                )
                lastPolishFallbackWarning = L10n.t(
                    "วางข้อความดิบแล้ว (เชื่อมต่อ Ollama ไม่ได้ — ไม่ได้เกลาด้วย AI)",
                    "Pasted raw text (Ollama unreachable — skipped AI polish)"
                )
                return cleanDictationLocally(rawText, style: style)
            }
        case .claudeCLI:
            var effectiveSettings = settings
            if settings.dictationPolishSpeed == .fast && settings.claudeCLIModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                effectiveSettings.claudeCLIModel = "haiku"
            }
            return try await LocalCLIService.shared.runClaude(system: system, user: rawText, settings: effectiveSettings)
        case .codexCLI:
            return try await LocalCLIService.shared.runCodex(system: system, user: rawText, settings: settings)
        case .agyCLI:
            return try await LocalCLIService.shared.runAgy(system: system, user: rawText, settings: settings)
        case .thClawsCLI:
            return try await LocalCLIService.shared.runThClaws(system: system, user: rawText, settings: settings)
        case .onDevice:
            return cleanDictationLocally(rawText, style: style)
        }
    }

    func transformSelectedText(
        selectedText: String,
        instruction: String,
        settings: AppSettings,
        dictionaryContext: String,
        extraContext: String = ""
    ) async throws -> String {
        let settings = settings.settings(for: .quickText)
        try ensureConfigurationValid(settings: settings)
        let system = """
        You are Wipa's in-place voice text editor (Command Mode).
        Apply the user's spoken instruction directly to the selected text (such as translate, make more polite/concise/casual/formal, fix grammar, summarize into bullets, rewrite, or expand).
        - Output ONLY the final replacement text ready to paste over the selection.
        - Do NOT include explanations, preambles, quotes, or markdown fences unless the instruction explicitly asks for code.
        \(extraContext.isEmpty ? "" : "\n\(extraContext)")
        \(dictionaryContext.isEmpty ? "" : "\n\(dictionaryContext)")
        """
        let userPayload = """
        Spoken instruction:
        \(instruction)

        Selected text to edit:
        \"\"\"
        \(selectedText)
        \"\"\"
        """

        switch settings.provider {
        case .gemini:
            return try await callGeminiText(prompt: system + "\n\n" + userPayload, settings: settings, disableThinking: true)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAI:
            return try await callOpenAIChat(system: system, user: userPayload, settings: settings)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .claudeAPI:
            return try await callAnthropicMessages(
                baseURL: "https://api.anthropic.com",
                apiKey: settings.claudeAPIKey,
                model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                system: system,
                user: userPayload
            ).trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAICompatible:
            return try await callOpenAICompatibleChat(
                baseURL: settings.openAICompatBaseURL,
                apiKey: settings.openAICompatAPIKey,
                model: settings.openAICompatModel,
                system: system,
                user: userPayload
            ).trimmingCharacters(in: .whitespacesAndNewlines)
        case .anthropicCompatible:
            return try await callAnthropicMessages(
                baseURL: settings.anthropicCompatBaseURL,
                apiKey: settings.anthropicCompatAPIKey,
                model: settings.anthropicCompatModel,
                system: system,
                user: userPayload
            ).trimmingCharacters(in: .whitespacesAndNewlines)
        case .openThai:
            return try await callOpenThaiLLMChat(system: system, user: userPayload, settings: settings)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .claudeCLI:
            return try await LocalCLIService.shared.runClaude(system: system, user: userPayload, settings: settings)
        case .codexCLI:
            return try await LocalCLIService.shared.runCodex(system: system, user: userPayload, settings: settings)
        case .agyCLI:
            return try await LocalCLIService.shared.runAgy(system: system, user: userPayload, settings: settings)
        case .thClawsCLI:
            return try await LocalCLIService.shared.runThClaws(system: system, user: userPayload, settings: settings)
        case .onDevice:
            throw NSError(
                domain: "Wipa.VoiceCommand",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t(
                    "โหมดสั่งแก้ข้อความ (Voice Edit) ต้องใช้ AI Provider (เช่น Claude CLI, Gemini, OpenAI หรือ OpenThai LLM)",
                    "Voice Edit requires an AI Provider (Claude CLI, Gemini, OpenAI, or OpenThai LLM)."
                )]
            )
        }
    }

    func translateText(_ text: String, settings: AppSettings) async throws -> (translated: String, directionLabel: String) {
        let settings = settings.settings(for: .quickText)
        try ensureConfigurationValid(settings: settings)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", "") }

        let thaiCount = trimmed.unicodeScalars.filter { (0x0E00...0x0E7F).contains($0.value) }.count
        let latinCount = trimmed.unicodeScalars.filter { (0x0041...0x007A).contains($0.value) }.count
        let isMostlyThai = thaiCount >= max(2, latinCount / 2)

        let targetLang = isMostlyThai ? "natural, idiomatic English" : "natural, polite Thai"
        let directionLabel = isMostlyThai ? "TH → EN" : "EN → TH"

        let system = """
        You are Wipa's instant bilingual Thai-English translator.
        Translate the user's text into \(targetLang).
        - Preserve tone, formatting, bullet points, numbers, technical identifiers, and URLs accurately.
        - Output ONLY the translated text without quotes, explanations, or preambles.
        """

        let result: String
        switch settings.provider {
        case .gemini:
            result = try await callGeminiText(prompt: system + "\n\nText to translate:\n" + trimmed, settings: settings)
        case .openAI:
            result = try await callOpenAIChat(system: system, user: trimmed, settings: settings)
        case .claudeAPI:
            result = try await callAnthropicMessages(
                baseURL: "https://api.anthropic.com",
                apiKey: settings.claudeAPIKey,
                model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                system: system,
                user: trimmed
            )
        case .openAICompatible:
            result = try await callOpenAICompatibleChat(
                baseURL: settings.openAICompatBaseURL,
                apiKey: settings.openAICompatAPIKey,
                model: settings.openAICompatModel,
                system: system,
                user: trimmed
            )
        case .anthropicCompatible:
            result = try await callAnthropicMessages(
                baseURL: settings.anthropicCompatBaseURL,
                apiKey: settings.anthropicCompatAPIKey,
                model: settings.anthropicCompatModel,
                system: system,
                user: trimmed
            )
        case .openThai:
            result = try await callOpenThaiLLMChat(system: system, user: trimmed, settings: settings)
        case .claudeCLI:
            result = try await LocalCLIService.shared.runClaude(system: system, user: trimmed, settings: settings)
        case .codexCLI:
            result = try await LocalCLIService.shared.runCodex(system: system, user: trimmed, settings: settings)
        case .agyCLI:
            result = try await LocalCLIService.shared.runAgy(system: system, user: trimmed, settings: settings)
        case .thClawsCLI:
            result = try await LocalCLIService.shared.runThClaws(system: system, user: trimmed, settings: settings)
        case .onDevice:
            throw NSError(
                domain: "Wipa.Translate",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t(
                    "เครื่องมือแปลข้อความต้องเลือก AI Provider (เช่น Claude CLI, Gemini, OpenAI หรือ OpenThai LLM) ในหน้าตั้งค่า",
                    "Quick Translate requires an AI Provider (Claude CLI, Gemini, OpenAI, or OpenThai LLM) in Settings."
                )]
            )
        }
        return (result.trimmingCharacters(in: .whitespacesAndNewlines), directionLabel)
    }
}
