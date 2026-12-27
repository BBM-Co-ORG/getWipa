import Foundation

struct DictationResult {
    let rawText: String
    let polishedText: String
    let providerUsed: AIProvider
}

struct MeetingAnalysisResult {
    let segments: [TranscriptSegment]
    let fullText: String
    let summary: MeetingSummary
    let suggestedTitle: String?

    init(
        segments: [TranscriptSegment],
        fullText: String,
        summary: MeetingSummary,
        suggestedTitle: String? = nil
    ) {
        self.segments = segments
        self.fullText = fullText
        self.summary = summary
        self.suggestedTitle = suggestedTitle
    }
}

struct AgentPlanningResult {
    let reply: String
    let actions: [AgentActionPlan]
}

struct EngineTestResult: Equatable {
    let success: Bool
    let title: String
    let detail: String
    let latencyMs: Int
}

@MainActor
final class AIService {
    static let shared = AIService()
    /// Populated when local LLM polishing (e.g. Ollama / OpenThai) fails and falls back to raw local cleanup.
    var lastPolishFallbackWarning: String?
    private init() {}

    // MARK: - Configuration Validation (Fail Loud & Clear — No Silent Fallbacks)

    func configurationIssue(settings: AppSettings) -> String? {
        switch settings.provider {
        case .openAI:
            if settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t(
                    "คุณเลือกโหมด OpenAI API แต่ยังไม่ได้ใส่ OpenAI API Key กรุณาใส่คีย์หรือสลับโหมด AI ในหน้าตั้งค่า",
                    "OpenAI API is selected, but no OpenAI API Key is set. Enter a key or switch AI Provider in Settings."
                )
            }
        case .claudeAPI:
            if settings.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t(
                    "คุณเลือกโหมด Anthropic Claude API แต่ยังไม่ได้ใส่ Claude API Key กรุณาใส่คีย์ในหน้าตั้งค่า",
                    "Anthropic Claude API is selected, but no Claude API Key is set. Enter a key in Settings."
                )
            }
        case .openAICompatible:
            if settings.openAICompatBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t(
                    "คุณเลือก OpenAI-Compatible API แต่ยังไม่ได้ระบุ Base URL ในหน้าตั้งค่า",
                    "OpenAI-Compatible API is selected, but no Base URL is set in Settings."
                )
            }
            if settings.openAICompatModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t(
                    "คุณเลือก OpenAI-Compatible API แต่ยังไม่ได้ระบุชื่อโมเดลในหน้าตั้งค่า",
                    "OpenAI-Compatible API is selected, but no model name is set in Settings."
                )
            }
        case .anthropicCompatible:
            if settings.anthropicCompatBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t(
                    "คุณเลือก Anthropic-Compatible API แต่ยังไม่ได้ระบุ Base URL ในหน้าตั้งค่า",
                    "Anthropic-Compatible API is selected, but no Base URL is set in Settings."
                )
            }
            if settings.anthropicCompatModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t(
                    "คุณเลือก Anthropic-Compatible API แต่ยังไม่ได้ระบุชื่อโมเดลในหน้าตั้งค่า",
                    "Anthropic-Compatible API is selected, but no model name is set in Settings."
                )
            }
        case .gemini:
            if settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t(
                    "คุณเลือกโหมด Google Gemini API แต่ยังไม่ได้ใส่ Gemini API Key กรุณาใส่คีย์หรือสลับโหมด AI ในหน้าตั้งค่า",
                    "Google Gemini API is selected, but no Gemini API Key is set. Enter a key or switch AI Provider in Settings."
                )
            }
        case .openThai:
            if settings.openThaiLLMBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return L10n.t(
                    "คุณเลือกโหมด OpenThai 2.0 แต่ยังไม่ได้ระบุ URL ของ Ollama / vLLM Server ในหน้าตั้งค่า",
                    "OpenThai 2.0 is selected, but no Ollama / vLLM Base URL is set in Settings."
                )
            }
        case .claudeCLI:
            if LocalCLIService.shared.resolveExecutable(name: "claude", customPath: settings.claudeCLIPath) == nil {
                return L10n.t(
                    "คุณเลือก Claude Code CLI แต่ไม่พบคำสั่ง claude บนเครื่อง กรุณาระบุพาธหรือสลับโหมด AI ในหน้าตั้งค่า",
                    "Claude Code CLI is selected, but the claude command was not found. Set its path or switch AI Provider in Settings."
                )
            }
        case .codexCLI:
            if LocalCLIService.shared.resolveExecutable(name: "codex", customPath: settings.codexCLIPath) == nil {
                return L10n.t(
                    "คุณเลือก Codex CLI แต่ไม่พบคำสั่ง codex บนเครื่อง กรุณาระบุพาธหรือสลับโหมด AI ในหน้าตั้งค่า",
                    "Codex CLI is selected, but the codex command was not found. Set its path or switch AI Provider in Settings."
                )
            }
        case .agyCLI:
            if LocalCLIService.shared.resolveExecutable(name: "agy", customPath: settings.agyCLIPath) == nil {
                return L10n.t(
                    "คุณเลือก Antigravity CLI แต่ไม่พบคำสั่ง agy บนเครื่อง กรุณาติดตั้ง Antigravity CLI หรือระบุพาธในหน้าตั้งค่า",
                    "Antigravity CLI is selected, but the agy command was not found. Install Antigravity CLI or set its path in Settings."
                )
            }
        case .thClawsCLI:
            if LocalCLIService.shared.resolveExecutable(name: "thclaws", customPath: settings.thClawsCLIPath) == nil {
                return L10n.t(
                    "คุณเลือก thClaws CLI แต่ไม่พบคำสั่ง thclaws บนเครื่อง กรุณาระบุพาธหรือสลับโหมด AI ในหน้าตั้งค่า",
                    "thClaws CLI is selected, but the thclaws command was not found. Set its path or switch AI Provider in Settings."
                )
            }
        case .onDevice:
            break
        }
        return nil
    }

    func ensureConfigurationValid(settings: AppSettings) throws {
        if let issue = configurationIssue(settings: settings) {
            WipaLogger.shared.error("Config", issue)
            throw NSError(domain: "Wipa.Config", code: 100, userInfo: [NSLocalizedDescriptionKey: issue])
        }
    }

    func generateText(system: String, user: String, settings: AppSettings) async throws -> String {
        switch effectiveProvider(settings: settings) {
        case .gemini:
            return try await callGeminiText(prompt: system + "\n\n" + user, settings: settings)
        case .openAI:
            return try await callOpenAIChat(system: system, user: user, settings: settings)
        case .claudeAPI:
            return try await callAnthropicMessages(
                baseURL: "https://api.anthropic.com",
                apiKey: settings.claudeAPIKey,
                model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                system: system,
                user: user
            )
        case .openAICompatible:
            return try await callOpenAICompatibleChat(
                baseURL: settings.openAICompatBaseURL,
                apiKey: settings.openAICompatAPIKey,
                model: settings.openAICompatModel,
                system: system,
                user: user
            )
        case .anthropicCompatible:
            return try await callAnthropicMessages(
                baseURL: settings.anthropicCompatBaseURL,
                apiKey: settings.anthropicCompatAPIKey,
                model: settings.anthropicCompatModel,
                system: system,
                user: user
            )
        case .openThai:
            return try await callOpenThaiLLMChat(system: system, user: user, settings: settings)
        case .claudeCLI:
            return try await meteredCLICall(provider: .claudeCLI, model: settings.claudeCLIModel.isEmpty ? "claude-cli" : settings.claudeCLIModel, promptChars: system + user) {
                try await LocalCLIService.shared.runClaude(system: system, user: user, settings: settings)
            }
        case .codexCLI:
            return try await meteredCLICall(provider: .codexCLI, model: settings.codexCLIModel.isEmpty ? "codex-cli" : settings.codexCLIModel, promptChars: system + user) {
                try await LocalCLIService.shared.runCodex(system: system, user: user, settings: settings)
            }
        case .agyCLI:
            return try await meteredCLICall(provider: .agyCLI, model: settings.agyCLIModel.isEmpty ? "agy-cli" : settings.agyCLIModel, promptChars: system + user) {
                try await LocalCLIService.shared.runAgy(system: system, user: user, settings: settings)
            }
        case .thClawsCLI:
            return try await meteredCLICall(provider: .thClawsCLI, model: settings.thClawsCLIModel.isEmpty ? "thclaws-cli" : settings.thClawsCLIModel, promptChars: system + user) {
                try await LocalCLIService.shared.runThClaws(system: system, user: user, settings: settings)
            }
        case .onDevice:
            throw NSError(domain: "Wipa.AI", code: 1, userInfo: [NSLocalizedDescriptionKey: "No AI provider configured"])
        }
    }

    func meteredCLICall(
        provider: AIProvider,
        model: String,
        promptChars: String,
        work: () async throws -> String
    ) async throws -> String {
        let start = Date()
        let inTok = AIUsageTracker.estimateTokens(for: promptChars)
        do {
            let output = try await work()
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            let outTok = AIUsageTracker.estimateTokens(for: output)
            AIUsageTracker.shared.record(
                provider: provider.rawValue,
                model: model,
                billingMode: .cliSubscription,
                inputTokens: inTok,
                outputTokens: outTok,
                latencyMs: latency,
                status: .success,
                isEstimated: true
            )
            return output
        } catch {
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            AIUsageTracker.shared.record(
                provider: provider.rawValue,
                model: model,
                billingMode: .cliSubscription,
                inputTokens: inTok,
                latencyMs: latency,
                status: .failed,
                isEstimated: true,
                errorMessage: error.localizedDescription
            )
            throw error
        }
    }

    func isLocalHostURL(_ rawURL: String) -> Bool {
        let lower = rawURL.lowercased()
        return lower.contains("127.0.0.1") || lower.contains("localhost") || lower.contains("[::1]")
    }

    // MARK: - Provider Helpers

    func shouldUseOpenThaiASR(settings: AppSettings) -> Bool {
        settings.asrEngine == .openThaiStreaming
    }

    nonisolated static func isPaidCloudProvider(_ provider: AIProvider, settings: AppSettings) -> Bool {
        switch provider {
        case .gemini, .claudeAPI, .openAI:
            return true
        case .openThai:
            return !isLocalHostURLStatic(settings.openThaiLLMBaseURL)
        case .openAICompatible:
            return !isLocalHostURLStatic(settings.openAICompatBaseURL)
        case .anthropicCompatible:
            return !isLocalHostURLStatic(settings.anthropicCompatBaseURL)
        case .onDevice, .claudeCLI, .codexCLI, .agyCLI, .thClawsCLI:
            return false
        }
    }

    nonisolated private static func isLocalHostURLStatic(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.contains("127.0.0.1") || lower.contains("localhost") || lower.contains("[::1]")
    }

    nonisolated static func shouldFallbackToLocalForBudget(
        provider: AIProvider,
        settings: AppSettings,
        spentUSD: Double
    ) -> Bool {
        guard settings.fallbackToLocalOnBudgetCap,
              isPaidCloudProvider(provider, settings: settings) else {
            return false
        }
        return isMonthlyBudgetExceeded(spentUSD: spentUSD, budgetUSD: settings.monthlyBudgetUSD, enforce: true)
    }

    func effectiveProvider(settings: AppSettings) -> AIProvider {
        let resolved: AIProvider
        switch settings.provider {
        case .openThai where !settings.openThaiLLMBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            resolved = .openThai
        case .claudeCLI where LocalCLIService.shared.resolveExecutable(name: "claude", customPath: settings.claudeCLIPath) != nil:
            resolved = .claudeCLI
        case .codexCLI where LocalCLIService.shared.resolveExecutable(name: "codex", customPath: settings.codexCLIPath) != nil:
            resolved = .codexCLI
        case .agyCLI where LocalCLIService.shared.resolveExecutable(name: "agy", customPath: settings.agyCLIPath) != nil:
            resolved = .agyCLI
        case .thClawsCLI where LocalCLIService.shared.resolveExecutable(name: "thclaws", customPath: settings.thClawsCLIPath) != nil:
            resolved = .thClawsCLI
        case .gemini where !settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            resolved = .gemini
        case .claudeAPI where !settings.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            resolved = .claudeAPI
        case .openAI where !settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            resolved = .openAI
        case .openAICompatible where !settings.openAICompatBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !settings.openAICompatModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            resolved = .openAICompatible
        case .anthropicCompatible where !settings.anthropicCompatBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !settings.anthropicCompatModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
            resolved = .anthropicCompatible
        default:
            resolved = .onDevice
        }

        if settings.fallbackToLocalOnBudgetCap && settings.monthlyBudgetUSD > 0 {
            let spentUSD = AIUsageTracker.shared.summary(for: .thisMonth).totalCostUSD
            if Self.shouldFallbackToLocalForBudget(provider: resolved, settings: settings, spentUSD: spentUSD) {
                return .onDevice
            }
        }
        return resolved
    }

    func transcribeWithOpenThaiOrApple(audioURL: URL, settings: AppSettings) async throws -> String {
        let start = Date()
        let audioSecs = await AIUsageTracker.audioDurationSeconds(for: audioURL)
        if settings.asrEngine != .appleSpeech {
            let openThaiReady = await OpenThaiStreamingService.shared.pingASRServer(baseURL: settings.openThaiASRBaseURL)
            if settings.language != .thai && OpenThaiStreamingService.shared.whisperReady {
                let text = try await OpenThaiStreamingService.shared.transcribeFile(
                    audioURL: audioURL,
                    baseURL: settings.openThaiASRBaseURL,
                    engine: "whisper",
                    language: settings.language.rawValue
                )
                let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
                AIUsageTracker.shared.record(
                    feature: .asrTranscription,
                    provider: "local_whisper",
                    model: "sherpa-onnx-whisper-turbo",
                    billingMode: .localFree,
                    audioSeconds: audioSecs,
                    latencyMs: latency,
                    status: .success
                )
                return text
            }
            if openThaiReady {
                let text = try await OpenThaiStreamingService.shared.transcribeFile(
                    audioURL: audioURL,
                    baseURL: settings.openThaiASRBaseURL
                )
                let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
                AIUsageTracker.shared.record(
                    feature: .asrTranscription,
                    provider: "openthai_asr",
                    model: "openthai-2.0-asr",
                    billingMode: .localFree,
                    audioSeconds: audioSecs,
                    latencyMs: latency,
                    status: .success
                )
                return text
            }
        }
        let text = try await SpeechService.shared.transcribeAudioFile(url: audioURL, language: settings.language)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        AIUsageTracker.shared.record(
            feature: .asrTranscription,
            provider: "apple_speech",
            model: "apple-speech-on-device",
            billingMode: .localFree,
            audioSeconds: audioSecs,
            latencyMs: latency,
            status: .success
        )
        return text
    }

    /// Returns true if hard monthly budget enforcement should block paid cloud API calls.
    nonisolated static func isMonthlyBudgetExceeded(spentUSD: Double, budgetUSD: Double, enforce: Bool) -> Bool {
        guard enforce, budgetUSD > 0 else { return false }
        return spentUSD >= budgetUSD
    }

    func enforceMonthlyBudgetCapIfNeeded(settings: AppSettings, isLocalEndpoint: Bool = false) throws {
        guard !isLocalEndpoint else { return }
        let spentUSD = AIUsageTracker.shared.summary(for: .thisMonth).totalCostUSD
        if Self.isMonthlyBudgetExceeded(
            spentUSD: spentUSD,
            budgetUSD: settings.monthlyBudgetUSD,
            enforce: settings.enforceMonthlyBudgetCap || settings.fallbackToLocalOnBudgetCap
        ) {
            let spentLabel = AIUsageTracker.shared.formatCurrency(spentUSD)
            let capLabel = AIUsageTracker.shared.formatCurrency(settings.monthlyBudgetUSD)
            WipaLogger.shared.warning("BudgetGuard", "Blocked paid cloud API call: monthly spend \(spentLabel) reached cap \(capLabel)")
            throw NSError(
                domain: "Wipa.Budget",
                code: 402,
                userInfo: [
                    NSLocalizedDescriptionKey: L10n.t(
                        "หยุดการเรียก Paid API อัตโนมัติเนื่องจากยอดใช้จ่ายเดือนนี้ (\(spentLabel)) ถึงงบที่ตั้งไว้ (\(capLabel)) แล้ว สามารถปรับงบหรือปิด Hard Budget Cap ได้ใน Settings → Usage & Cost",
                        "Paid API call blocked: this month's spend (\(spentLabel)) has reached your budget cap (\(capLabel)). Adjust your budget or disable Hard Budget Cap in Settings → Usage & Cost."
                    )
                ]
            )
        }
    }

    nonisolated static let defaultMaxOutputTokens: Int = 8192

    nonisolated static func openAIMaxTokensKey(for model: String) -> String {
        let lower = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4") || lower.hasPrefix("gpt-5") {
            return "max_completion_tokens"
        }
        return "max_tokens"
    }

    func stripJSONFences(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```json") {
            result = String(result.dropFirst(7))
        } else if result.hasPrefix("```") {
            result = String(result.dropFirst(3))
        }
        if result.hasSuffix("```") {
            result = String(result.dropLast(3))
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func mimeTypeForURL(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "ogg": return "audio/ogg"
        case "flac": return "audio/flac"
        case "caf": return "audio/x-caf"
        default: return "audio/mp4"
        }
    }

    func formatTimestamp(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
