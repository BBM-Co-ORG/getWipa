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

    // MARK: - Live Connection & Model Tester (Tests Unsaved Draft Settings)

    func testProviderConnection(settings: AppSettings) async -> EngineTestResult {
        let start = Date()
        func elapsedMs() -> Int { max(1, Int(Date().timeIntervalSince(start) * 1000)) }

        if let issue = configurationIssue(settings: settings) {
            return EngineTestResult(
                success: false,
                title: L10n.t("การตั้งค่ายังไม่ครบ", "Incomplete Configuration"),
                detail: issue,
                latencyMs: elapsedMs()
            )
        }

        switch settings.provider {
        case .onDevice:
            let speechOK = SpeechService.shared.authorizationStatus == .authorized
            let micOK = AudioRecorderService.shared.microphoneAuthorized
            if speechOK && micOK {
                return EngineTestResult(
                    success: true,
                    title: L10n.t("On-Device (Apple Speech) พร้อมใช้งาน", "On-Device (Apple Speech) Ready"),
                    detail: L10n.t("ได้รับสิทธิ์ไมโครโฟนและ Apple Speech แล้ว — ทำงานออฟไลน์บนเครื่องโดยไม่ต้องใช้ API Key", "Microphone & Apple Speech authorized — ready offline with no API key."),
                    latencyMs: elapsedMs()
                )
            } else {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ยังไม่ได้รับสิทธิ์ครบสำหรับโหมด On-Device", "Missing Permissions for On-Device Mode"),
                    detail: L10n.t("กรุณาอนุญาตสิทธิ์ไมโครโฟนและ Apple Speech Recognition ในส่วนสิทธิ์ระบบด้านล่าง", "Please grant Microphone and Apple Speech Recognition permissions below."),
                    latencyMs: elapsedMs()
                )
            }

        case .openThai:
            let (reachable, models) = await OpenThaiStreamingService.shared.fetchOpenAICompatibleModels(
                baseURL: settings.openThaiLLMBaseURL,
                apiKey: settings.openThaiLLMAPIKey
            )
            OpenThaiStreamingService.shared.llmReachable = reachable
            OpenThaiStreamingService.shared.availableLLMModels = models

            guard reachable else {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("เชื่อมต่อ OpenThai / Ollama Server ไม่ได้", "Cannot Reach OpenThai / Ollama Server"),
                    detail: L10n.t("ไม่พบเซิร์ฟเวอร์ที่ \(settings.openThaiLLMBaseURL) กรุณาตรวจว่าเปิด Ollama/vLLM อยู่และ URL ถูกต้อง", "No server responding at \(settings.openThaiLLMBaseURL). Check that Ollama/vLLM is running and URL is correct."),
                    latencyMs: elapsedMs()
                )
            }

            let modelName = settings.openThaiLLMModel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !modelName.isEmpty else {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ยังไม่ได้ระบุชื่อโมเดล", "Model Name Required"),
                    detail: L10n.t("เชื่อมต่อ Server สำเร็จ (\(models.count) โมเดล) กรุณาระบุชื่อโมเดลก่อนทดสอบ", "Server reachable (\(models.count) models). Enter or pick a model name to test."),
                    latencyMs: elapsedMs()
                )
            }

            do {
                let reply = try await callOpenThaiLLMChat(
                    system: "Reply briefly with OK only.",
                    user: "Ping",
                    settings: settings
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                return EngineTestResult(
                    success: true,
                    title: L10n.t("ทดสอบโมเดล \(modelName) สำเร็จ", "Model \(modelName) Responded"),
                    detail: L10n.t("คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("เรียกโมเดล \(modelName) ไม่สำเร็จ", "Model \(modelName) Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .gemini:
            let modelName = settings.geminiModel.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                let reply = try await callGeminiText(
                    prompt: "Reply with OK only.",
                    settings: settings
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                return EngineTestResult(
                    success: true,
                    title: L10n.t("เชื่อมต่อ Gemini (\(modelName)) สำเร็จ", "Gemini (\(modelName)) Connected"),
                    detail: L10n.t("API Key และโมเดลใช้งานได้ • คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "API key & model verified • Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ Gemini API ไม่สำเร็จ", "Gemini API Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .openAI:
            let modelName = settings.openAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                let reply = try await callOpenAIChat(
                    system: "Reply with OK only.",
                    user: "Ping",
                    settings: settings
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                return EngineTestResult(
                    success: true,
                    title: L10n.t("เชื่อมต่อ OpenAI (\(modelName)) สำเร็จ", "OpenAI (\(modelName)) Connected"),
                    detail: L10n.t("API Key และโมเดลใช้งานได้ • คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "API key & model verified • Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ OpenAI API ไม่สำเร็จ", "OpenAI API Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .claudeAPI:
            let modelName = settings.claudeAPIModel.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                let reply = try await callAnthropicMessages(
                    baseURL: "https://api.anthropic.com",
                    apiKey: settings.claudeAPIKey,
                    model: modelName.isEmpty ? "claude-sonnet-4-5" : modelName,
                    system: "Reply with OK only.",
                    user: "Ping"
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                return EngineTestResult(
                    success: true,
                    title: L10n.t("เชื่อมต่อ Claude API (\(modelName)) สำเร็จ", "Claude API (\(modelName)) Connected"),
                    detail: L10n.t("API Key และโมเดลใช้งานได้ • คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "API key & model verified • Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ Claude API ไม่สำเร็จ", "Claude API Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .openAICompatible:
            let modelName = settings.openAICompatModel.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                let reply = try await callOpenAICompatibleChat(
                    baseURL: settings.openAICompatBaseURL,
                    apiKey: settings.openAICompatAPIKey,
                    model: modelName,
                    system: "Reply with OK only.",
                    user: "Ping"
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                return EngineTestResult(
                    success: true,
                    title: L10n.t("เชื่อมต่อ OpenAI-Compatible (\(modelName)) สำเร็จ", "OpenAI-Compatible (\(modelName)) Connected"),
                    detail: L10n.t("Endpoint และโมเดลใช้งานได้ • คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "Endpoint & model verified • Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ OpenAI-Compatible ไม่สำเร็จ", "OpenAI-Compatible Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .anthropicCompatible:
            let modelName = settings.anthropicCompatModel.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                let reply = try await callAnthropicMessages(
                    baseURL: settings.anthropicCompatBaseURL,
                    apiKey: settings.anthropicCompatAPIKey,
                    model: modelName,
                    system: "Reply with OK only.",
                    user: "Ping"
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                return EngineTestResult(
                    success: true,
                    title: L10n.t("เชื่อมต่อ Anthropic-Compatible (\(modelName)) สำเร็จ", "Anthropic-Compatible (\(modelName)) Connected"),
                    detail: L10n.t("Endpoint และโมเดลใช้งานได้ • คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "Endpoint & model verified • Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ Anthropic-Compatible ไม่สำเร็จ", "Anthropic-Compatible Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .claudeCLI:
            do {
                let reply = try await LocalCLIService.shared.runClaude(
                    system: "Reply with OK only.",
                    user: "Ping",
                    settings: settings
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                let modelLabel = settings.claudeCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)
                return EngineTestResult(
                    success: true,
                    title: L10n.t("Claude Code CLI พร้อมใช้งาน\(modelLabel.isEmpty ? "" : " (\(modelLabel))")", "Claude Code CLI Ready\(modelLabel.isEmpty ? "" : " (\(modelLabel))")"),
                    detail: L10n.t("คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ Claude Code CLI ไม่สำเร็จ", "Claude Code CLI Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .codexCLI:
            do {
                let reply = try await LocalCLIService.shared.runCodex(
                    system: "Reply with OK only.",
                    user: "Ping",
                    settings: settings
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                let modelLabel = settings.codexCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)
                return EngineTestResult(
                    success: true,
                    title: L10n.t("Codex CLI พร้อมใช้งาน\(modelLabel.isEmpty ? "" : " (\(modelLabel))")", "Codex CLI Ready\(modelLabel.isEmpty ? "" : " (\(modelLabel))")"),
                    detail: L10n.t("คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ Codex CLI ไม่สำเร็จ", "Codex CLI Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .agyCLI:
            do {
                let reply = try await LocalCLIService.shared.runAgy(
                    system: "Reply with OK only.",
                    user: "Ping",
                    settings: settings
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                let modelLabel = settings.agyCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)
                return EngineTestResult(
                    success: true,
                    title: L10n.t("Antigravity CLI พร้อมใช้งาน\(modelLabel.isEmpty ? "" : " (\(modelLabel))")", "Antigravity CLI Ready\(modelLabel.isEmpty ? "" : " (\(modelLabel))")"),
                    detail: L10n.t("คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ Antigravity CLI ไม่สำเร็จ", "Antigravity CLI Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }

        case .thClawsCLI:
            do {
                let reply = try await LocalCLIService.shared.runThClaws(
                    system: "Reply with OK only.",
                    user: "Ping",
                    settings: settings
                )
                let clean = String(reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                let modelLabel = settings.thClawsCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)
                return EngineTestResult(
                    success: true,
                    title: L10n.t("thClaws CLI พร้อมใช้งาน\(modelLabel.isEmpty ? "" : " (\(modelLabel))")", "thClaws CLI Ready\(modelLabel.isEmpty ? "" : " (\(modelLabel))")"),
                    detail: L10n.t("คำตอบ: \"\(clean.isEmpty ? "OK" : clean)\"", "Reply: \"\(clean.isEmpty ? "OK" : clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ thClaws CLI ไม่สำเร็จ", "thClaws CLI Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }
        }
    }

    // MARK: - Live Model Discovery (Gemini & OpenAI)

    func fetchGeminiModels(apiKey: String) async -> (ok: Bool, models: [String], error: String?) {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return (false, [], L10n.t("กรุณากรอก Gemini API Key ก่อน", "Enter your Gemini API Key first."))
        }
        guard var comps = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models") else {
            return (false, [], "Invalid Gemini endpoint")
        }
        comps.queryItems = [URLQueryItem(name: "key", value: key)]
        guard let url = comps.url else {
            return (false, [], "Invalid Gemini URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let body = String(data: data, encoding: .utf8) ?? ""
                return (false, [], "HTTP \(http.statusCode): \(String(body.prefix(160)))")
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawModels = json["models"] as? [[String: Any]] else {
                return (false, [], L10n.t("รูปแบบคำตอบจาก Gemini API ไม่ถูกต้อง", "Unexpected Gemini API response."))
            }

            var names: [String] = []
            for item in rawModels {
                let methods = item["supportedGenerationMethods"] as? [String] ?? []
                if !methods.isEmpty && !methods.contains("generateContent") {
                    continue
                }
                guard let fullName = item["name"] as? String else { continue }
                let shortName = fullName.hasPrefix("models/") ? String(fullName.dropFirst("models/".count)) : fullName
                let lower = shortName.lowercased()
                if lower.contains("embedding") || lower.contains("aqa") || lower.contains("imagen") || lower.contains("veo") || lower.contains("tts") {
                    continue
                }
                if !shortName.isEmpty && !names.contains(shortName) {
                    names.append(shortName)
                }
            }

            names.sort { lhs, rhs in
                let lg = lhs.hasPrefix("gemini-")
                let rg = rhs.hasPrefix("gemini-")
                if lg != rg { return lg }
                return lhs.localizedStandardCompare(rhs) == .orderedDescending
            }
            return (true, names, nil)
        } catch {
            return (false, [], error.localizedDescription)
        }
    }

    func fetchOpenAIModels(apiKey: String) async -> (ok: Bool, models: [String], error: String?) {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return (false, [], L10n.t("กรุณากรอก OpenAI API Key ก่อน", "Enter your OpenAI API Key first."))
        }
        guard let url = URL(string: "https://api.openai.com/v1/models") else {
            return (false, [], "Invalid OpenAI URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let body = String(data: data, encoding: .utf8) ?? ""
                return (false, [], "HTTP \(http.statusCode): \(String(body.prefix(160)))")
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawModels = json["data"] as? [[String: Any]] else {
                return (false, [], L10n.t("รูปแบบคำตอบจาก OpenAI API ไม่ถูกต้อง", "Unexpected OpenAI API response."))
            }

            let excludedKeywords = ["whisper", "tts", "dall-e", "embedding", "moderation", "realtime", "transcribe", "image", "audio", "search-api", "babbage", "davinci"]
            var names: [String] = []
            for item in rawModels {
                guard let id = item["id"] as? String else { continue }
                let lower = id.lowercased()
                let isChatModel = lower.hasPrefix("gpt-") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4") || lower.hasPrefix("chatgpt-")
                guard isChatModel else { continue }
                if excludedKeywords.contains(where: { lower.contains($0) }) { continue }
                if !names.contains(id) {
                    names.append(id)
                }
            }

            names.sort { lhs, rhs in
                lhs.localizedStandardCompare(rhs) == .orderedDescending
            }
            return (true, names, nil)
        } catch {
            return (false, [], error.localizedDescription)
        }
    }

    func fetchAnthropicModels(baseURL: String = "https://api.anthropic.com", apiKey: String) async -> (ok: Bool, models: [String], error: String?) {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            return (false, [], L10n.t("กรุณากรอก API Key ก่อน", "Enter your API Key first."))
        }
        var trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmedBase.hasSuffix("/") { trimmedBase.removeLast() }
        if trimmedBase.hasSuffix("/v1/messages") {
            trimmedBase = String(trimmedBase.dropLast("/v1/messages".count))
        } else if trimmedBase.hasSuffix("/v1") {
            trimmedBase = String(trimmedBase.dropLast("/v1".count))
        }
        guard let url = URL(string: "\(trimmedBase)/v1/models") else {
            return (false, [], "Invalid Anthropic Base URL")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let body = String(data: data, encoding: .utf8) ?? ""
                return (false, [], "HTTP \(http.statusCode): \(String(body.prefix(160)))")
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawModels = json["data"] as? [[String: Any]] else {
                return (false, [], L10n.t("รูปแบบคำตอบจาก Anthropic API ไม่ถูกต้อง", "Unexpected Anthropic API response."))
            }
            var names: [String] = []
            for item in rawModels {
                if let id = item["id"] as? String, !id.isEmpty, !names.contains(id) {
                    names.append(id)
                }
            }
            return (true, names, nil)
        } catch {
            return (false, [], error.localizedDescription)
        }
    }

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

    // MARK: - 2. Voice Notes & Meeting Intelligence

    func analyzeMeetingAudio(
        audioURL: URL,
        micTrackURL: URL? = nil,
        systemAudioURL: URL? = nil,
        slides: [MeetingSlideSnapshot] = [],
        title: String,
        template: SummaryTemplate,
        highlightTimestamps: [TimeInterval],
        settings: AppSettings,
        dictionaryContext: String,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool? = nil,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil,
        onTranscriptReady: (@MainActor ([TranscriptSegment], String) -> Void)? = nil
    ) async throws -> MeetingAnalysisResult {
        var effectiveSettings = settings
        if let languageOverride {
            effectiveSettings.language = languageOverride
        }

        let shouldIsolate = useVoiceIsolation ?? settings.voiceIsolationForMeetings
        var tempIsolatedFiles: [URL] = []
        defer {
            for url in tempIsolatedFiles {
                try? FileManager.default.removeItem(at: url)
            }
        }

        var workingAudioURL = audioURL
        var workingSystemURL = systemAudioURL
        if shouldIsolate {
            if let isolatedMain = await VoiceIsolationService.shared.isolateSpeech(from: audioURL) {
                workingAudioURL = isolatedMain
                tempIsolatedFiles.append(isolatedMain)
            }
            if let sysURL = systemAudioURL, sysURL != audioURL,
               let isolatedSys = await VoiceIsolationService.shared.isolateSpeech(from: sysURL) {
                workingSystemURL = isolatedSys
                tempIsolatedFiles.append(isolatedSys)
            }
        }

        let highlightNote = highlightTimestamps.isEmpty
            ? "None"
            : highlightTimestamps.map { formatTimestamp($0) }.joined(separator: ", ")
        let slideNote: String = {
            guard !slides.isEmpty else { return "None" }
            let budgeted = buildBudgetedSlidesContext(slides: slides, maxChars: 14_000)
            if !budgeted.isEmpty { return budgeted }
            return slides.prefix(20).map { "[\(formatTimestamp($0.timestamp))] \($0.caption)" }.joined(separator: "\n")
        }()

        let languageInstruction: String = {
            switch effectiveSettings.language {
            case .english:
                return "The spoken audio is in English. Transcribe all segments verbatim in English with accurate MM:SS timestamps and distinct speaker labels."
            case .thai:
                return "The spoken audio is primarily in Thai. Transcribe verbatim in Thai (keeping English technical terms in English)."
            case .auto:
                return "Preserve the primary language spoken (Thai, English, or mixed Thai-English)."
            }
        }()

        let schemaInstruction = """
        Analyze this audio recording titled "\(title)" using the template "\(template.displayName)".
        User-bookmarked highlight timestamps: \(highlightNote).
        Captured slide snapshots & extracted OCR text (incorporate exact figures, titles, and decisions shown on slides into the summary when relevant):
        \(slideNote)
        \(dictionaryContext)
        \(languageInstruction)
        Transcribe the audio thoroughly into timestamped speaker segments in "segments" without skipping sections.
        CRITICAL SPEAKER DIARIZATION RULE: Start a NEW segment every single time the voice or speaker changes — even for quick 1–2 second voiceover cuts, narrator switches, or rapid back-and-forth exchanges. Never merge two different voices into one segment; assign distinct labels (e.g. "Voiceover 1", "Voiceover 2", or "Speaker 1", "Speaker 2").
        Return ONLY valid JSON (no markdown fences) matching this exact structure:
        {
          "suggestedTitle": "Concise descriptive meeting title (4-10 words) in the meeting's language",
          "segments": [
            { "speaker": "Speaker 1", "timestamp": "00:00", "text": "...", "isHighlighted": false }
          ],
          "overview": "Concise executive summary paragraph",
          "keyPoints": ["Point 1", "Point 2"],
          "decisions": ["Decision 1"],
          "actionItems": [
            { "title": "Action description", "owner": "Person or blank", "dueDate": "Date or blank" }
          ],
          "mindMap": {
            "title": "Core Meeting / Session Theme",
            "children": [
              {
                "title": "Major Theme / Section (4–7 branches)",
                "children": [
                  {
                    "title": "Sub-topic or Workflow",
                    "children": [
                      { "title": "Concrete takeaway, tool, metric, or decision (why it matters)", "children": [] }
                    ]
                  }
                ]
              }
            ]
          }
        }
        MIND MAP QUALITY RULES:
        - Build a 3-level hierarchy (Root → 4–7 major themes → sub-topics/workflows → concrete takeaways, tools, or decisions).
        - Every node must be self-contained and informative (avoid vague 1–2 word stubs like "Skills" or "Overview"; include the key insight, e.g., "C2R2 Framework: Capture → Critique → Redesign → Rebuild").
        """

        let summaryOnlySchemaInstruction = """
        Summarize the following meeting transcript titled "\(title)" using the template "\(template.displayName)".
        User-bookmarked highlight timestamps: \(highlightNote).
        Captured slide snapshots & extracted OCR text (incorporate exact figures, titles, and decisions shown on slides into the summary when relevant):
        \(slideNote)
        \(dictionaryContext)
        \(languageInstruction)
        IMPORTANT: Do NOT repeat or echo the full transcript or a "segments" array. Return ONLY the structured summary JSON (no markdown fences) matching this exact structure:
        {
          "suggestedTitle": "Concise descriptive meeting title (4-10 words) in the meeting's language",
          "speakerNames": { "Speaker 1": "Single person's name ONLY if that label clearly belongs to one person; omit if multiple people share the label" },
          "overview": "Concise executive summary paragraph",
          "keyPoints": ["Point 1", "Point 2"],
          "decisions": ["Decision 1"],
          "actionItems": [
            { "title": "Action description", "owner": "Person or blank", "dueDate": "Date or blank" }
          ],
          "mindMap": {
            "title": "Core Meeting / Session Theme",
            "children": [
              {
                "title": "Major Theme / Section (4–7 branches)",
                "children": [
                  {
                    "title": "Sub-topic or Workflow",
                    "children": [
                      { "title": "Concrete takeaway, tool, metric, or decision (why it matters)", "children": [] }
                    ]
                  }
                ]
              }
            ]
          }
        }
        MIND MAP QUALITY RULES:
        - Build a 3-level hierarchy (Root → 4–7 major themes → sub-topics/workflows → concrete takeaways, tools, or decisions).
        - Every node must be self-contained and informative (avoid vague 1–2 word stubs like "Skills" or "Overview"; include the key insight, e.g., "C2R2 Framework: Capture → Critique → Redesign → Rebuild").
        """

        let summarySettings = effectiveSettings.settings(for: .meetingSummary)
        let resolvedMode: MeetingTranscriptionMode = {
            if transcriptionMode != .auto { return transcriptionMode }
            switch effectiveSettings.asrEngine {
            case .geminiAudio: return .geminiAudio
            case .openAIWhisper: return .openAIWhisper
            case .appleSpeech: return .appleSpeech
            case .openThaiStreaming:
                // Avoid sending English-only audio into the Thai-focused OpenThai streaming model
                return effectiveSettings.language == .english ? .appleSpeech : .openThaiDiarized
            case .localWhisper:
                return .localWhisper
            case .auto:
                if effectiveSettings.language == .english {
                    return .appleSpeech
                }
                return .openThaiDiarized
            }
        }()

        let prepared: (text: String, segments: [TranscriptSegment])
        switch resolvedMode {
        case .geminiAudio:
            guard !effectiveSettings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NSError(domain: "Wipa.Gemini", code: 4, userInfo: [NSLocalizedDescriptionKey: L10n.t("กรุณาตั้งค่า Gemini API Key ในหน้าตั้งค่าก่อนใช้ Gemini Audio", "Please configure your Gemini API Key in Settings to use Gemini Audio")])
            }
            onStatusUpdate?(L10n.t("กำลังส่งเสียงให้ Gemini ถอดเสียงและสรุป...", "Sending audio to Gemini for transcription & summary..."))
            let jsonText = try await callGeminiAudio(audioURL: workingAudioURL, prompt: schemaInstruction, settings: effectiveSettings)
            return parseMeetingJSON(jsonText, fallbackTranscript: "", template: template, title: title)

        case .openAIWhisper:
            guard !effectiveSettings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NSError(domain: "Wipa.OpenAI", code: 4, userInfo: [NSLocalizedDescriptionKey: L10n.t("กรุณาตั้งค่า OpenAI API Key ในหน้าตั้งค่าก่อนใช้ Whisper", "Please configure your OpenAI API Key in Settings to use Whisper")])
            }
            onStatusUpdate?(L10n.t("กำลังถอดเสียงด้วย OpenAI Whisper...", "Transcribing with OpenAI Whisper..."))
            let raw = try await callOpenAIWhisper(audioURL: workingAudioURL, language: effectiveSettings.language, settings: effectiveSettings)
            prepared = (raw, [])

        case .localWhisper:
            onStatusUpdate?(L10n.t("กำลังถอดเสียงด้วย Local Whisper Multilingual...", "Transcribing with Local Whisper Multilingual..."))
            let raw = try await OpenThaiStreamingService.shared.transcribeFile(
                audioURL: workingAudioURL,
                baseURL: effectiveSettings.openThaiASRBaseURL,
                engine: "whisper",
                language: effectiveSettings.language.rawValue
            )
            prepared = (raw, [])

        case .appleSpeech:
            onStatusUpdate?(L10n.t("กำลังเตรียมและถอดเสียงด้วย Apple Speech...", "Preparing & transcribing with Apple Speech..."))
            let raw = try await SpeechService.shared.transcribeAudioFile(
                url: workingAudioURL,
                language: effectiveSettings.language,
                onProgress: { current, total in
                    if total > 1 {
                        onStatusUpdate?(L10n.t("กำลังถอดเสียงด้วย Apple Speech (\(current)/\(total))...", "Transcribing with Apple Speech (\(current)/\(total))..."))
                    }
                }
            )
            prepared = (raw, [])

        case .openThaiDiarized, .auto:
            var diarizationSettings = effectiveSettings
            if transcriptionMode == .openThaiDiarized {
                diarizationSettings.enableSpeakerDiarization = true
                diarizationSettings.asrEngine = .openThaiStreaming
            }
            prepared = try await transcribeMeetingWithOptionalDiarization(
                audioURL: workingAudioURL,
                micTrackURL: micTrackURL,
                systemAudioURL: workingSystemURL,
                settings: diarizationSettings,
                onStatusUpdate: onStatusUpdate
            )
        }

        // Normalize segments locally and persist transcript immediately BEFORE calling LLM summarization
        // so even if the AI provider times out or fails, the user never loses their transcript.
        let normalizedSegments = prepared.segments.isEmpty
            ? buildSegmentsFromPlainTranscript(prepared.text, highlights: highlightTimestamps)
            : prepared.segments
        let normalizedText = prepared.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? normalizedSegments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
            : prepared.text

        onTranscriptReady?(normalizedSegments, normalizedText)

        return try await summarizePreparedTranscript(
            prepared: (normalizedText, normalizedSegments),
            summarySchemaInstruction: summaryOnlySchemaInstruction,
            title: title,
            template: template,
            highlightTimestamps: highlightTimestamps,
            settings: summarySettings,
            onStatusUpdate: onStatusUpdate
        )
    }

    // MARK: - Live Meeting Finalize (Reuse Live Transcript + Local Diarization Alignment + Map-Reduce Merge)

    func alignLiveSegmentsWithLocalDiarization(
        segments: [TranscriptSegment],
        systemAudioURL: URL?,
        settings: AppSettings,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil
    ) async -> [TranscriptSegment] {
        var aligned = segments.map { seg -> TranscriptSegment in
            var copy = seg
            copy.refinementState = .final
            return copy
        }

        guard settings.enableSpeakerDiarization,
              let sysURL = systemAudioURL,
              FileManager.default.fileExists(atPath: sysURL.path) else {
            return aligned
        }

        let openThai = OpenThaiStreamingService.shared
        let reachable = await openThai.pingASRServer(baseURL: settings.openThaiASRBaseURL)
        guard reachable, openThai.diarizationReady else {
            WipaLogger.shared.warning(
                "LiveMeetingASR",
                "Speaker diarization skipped: local sidecar at \(settings.openThaiASRBaseURL) is unavailable or diarization not ready (reachable=\(reachable), diarizationReady=\(openThai.diarizationReady))"
            )
            onStatusUpdate?(L10n.t(
                "ข้ามการแยกผู้พูด (Local Diarization ไม่พร้อม) — กำลังสรุปการประชุม...",
                "Speaker diarization skipped (local sidecar unavailable) — summarizing..."
            ))
            return aligned
        }

        onStatusUpdate?(L10n.t(
            "กำลังแยกผู้พูดออฟไลน์ (Pyannote/TitaNet) และจับคู่กับข้อความที่ถอดสด...",
            "Aligning local speaker diarization (Pyannote/TitaNet) onto live transcript..."
        ))

        do {
            let prefix = settings.language == .english ? "Speaker" : "ผู้พูด"
            let spans = try await openThai.diarizeOnly(
                audioURL: sysURL,
                baseURL: settings.openThaiASRBaseURL,
                expectedSpeakers: settings.diarizationExpectedSpeakers,
                speakerPrefix: prefix,
                matchVoiceprints: settings.enableVoiceprintMatching,
                voiceprintThreshold: settings.voiceprintMatchThreshold
            )
            guard !spans.isEmpty else { return aligned }

            let hasMicSegments = aligned.contains { $0.sourceTrack == "mic" }
            for i in aligned.indices {
                // Keep Mic track labeled as "ฉัน" when dual-channel was recorded
                if hasMicSegments && aligned[i].sourceTrack == "mic" {
                    continue
                }
                guard let segStart = aligned[i].startTime else { continue }
                let segEnd = max(segStart + 0.5, aligned[i].endTime ?? (segStart + 4.0))

                var bestSpan: OpenThaiStreamingService.DiarizedSpan? = nil
                var bestOverlap: Double = 0
                for span in spans {
                    let overlap = min(segEnd, span.end) - max(segStart, span.start)
                    if overlap > bestOverlap {
                        bestOverlap = overlap
                        bestSpan = span
                    }
                }
                if let matched = bestSpan, bestOverlap > 0.1 {
                    aligned[i].speaker = matched.speaker
                    aligned[i].isVoiceprintMatched = matched.voiceprintMatched
                }
            }
            WipaLogger.shared.info("LiveMeetingASR", "Aligned \(spans.count) local diarization spans onto \(aligned.count) live segments")
        } catch {
            WipaLogger.shared.warning("LiveMeetingASR", "Local diarize_only alignment skipped: \(error.localizedDescription)")
        }

        return aligned
    }

    func finalizeFromLiveMeeting(
        liveSegments: [TranscriptSegment],
        liveDigests: [LiveMeetingBlockDigest],
        slides: [MeetingSlideSnapshot],
        systemAudioURL: URL?,
        title: String,
        template: SummaryTemplate,
        highlightTimestamps: [TimeInterval],
        settings: AppSettings,
        dictionaryContext: String,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil,
        onTranscriptReady: (@MainActor ([TranscriptSegment], String) -> Void)? = nil
    ) async throws -> MeetingAnalysisResult {
        let settings = settings.settings(for: .meetingSummary)
        try ensureConfigurationValid(settings: settings)

        let alignedSegments = await alignLiveSegmentsWithLocalDiarization(
            segments: liveSegments,
            systemAudioURL: systemAudioURL,
            settings: settings,
            onStatusUpdate: onStatusUpdate
        )
        try Task.checkCancellation()

        // Apply highlight proximity flags
        let finalSegments: [TranscriptSegment] = alignedSegments.map { seg in
            var copy = seg
            if let st = seg.startTime {
                copy.isHighlighted = highlightTimestamps.contains { abs($0 - st) <= 15.0 }
            }
            return copy
        }

        let fullTranscriptText = finalSegments
            .map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }
            .joined(separator: "\n")

        onTranscriptReady?(finalSegments, fullTranscriptText)

        let highlightNote = highlightTimestamps.isEmpty
            ? "None"
            : highlightTimestamps.map { formatTimestamp($0) }.joined(separator: ", ")

        let slideNote: String = {
            guard !slides.isEmpty else { return "None" }
            let budgeted = buildBudgetedSlidesContext(slides: slides, maxChars: 14_000)
            if !budgeted.isEmpty { return budgeted }
            return slides.prefix(20).enumerated().map { idx, slide in
                "- Slide #\(idx + 1) [\(formatTimestamp(slide.timestamp))]: \(slide.caption)"
            }.joined(separator: "\n")
        }()

        let languageInstruction: String = {
            switch settings.language {
            case .thai: return "Write the summary, key points, decisions, action items, and mind map in natural Thai."
            case .english: return "Write the summary, key points, decisions, action items, and mind map in clear English."
            case .auto: return "Match the dominant language of the meeting (Thai if Thai or Thai-English mixed, English if English)."
            }
        }()

        let summaryOnlySchemaInstruction = """
        Summarize the following meeting titled "\(title)" using the template "\(template.displayName)".
        User-bookmarked highlight timestamps: \(highlightNote).
        Captured slide snapshots & extracted OCR text (incorporate exact figures, titles, and decisions shown on slides into the summary when relevant):
        \(slideNote)
        \(dictionaryContext)
        \(languageInstruction)
        IMPORTANT: Do NOT repeat or echo the full transcript or a "segments" array. Return ONLY the structured summary JSON (no markdown fences) matching this exact structure:
        {
          "suggestedTitle": "Concise descriptive meeting title (4-10 words) in the meeting's language",
          "speakerNames": { "Speaker 1": "Single person's name ONLY if that label clearly belongs to one person; omit if multiple people share the label" },
          "overview": "Concise executive summary paragraph",
          "keyPoints": ["Point 1", "Point 2"],
          "decisions": ["Decision 1"],
          "actionItems": [
            { "title": "Action description", "owner": "Person or blank", "dueDate": "Date or blank" }
          ],
          "mindMap": {
            "title": "Core Meeting / Session Theme",
            "children": [
              {
                "title": "Major Theme / Section (4–7 branches)",
                "children": [
                  {
                    "title": "Sub-topic or Workflow",
                    "children": [
                      { "title": "Concrete takeaway, tool, metric, or decision (why it matters)", "children": [] }
                    ]
                  }
                ]
              }
            ]
          }
        }
        MIND MAP QUALITY RULES:
        - Build a 3-level hierarchy (Root → 4–7 major themes → sub-topics/workflows → concrete takeaways, tools, or decisions).
        - Every node must be self-contained and informative (avoid vague 1–2 word stubs like "Skills" or "Overview"; include the key insight, e.g., "C2R2 Framework: Capture → Critique → Redesign → Rebuild").
        """

        // If Phase 3 Rolling Block Digests exist, merge them directly (Map-Reduce reuse = ~70-80% fewer input tokens!)
        let digestedIDs = Set(liveDigests.flatMap(\.sourceSegmentIDs))
        let trailingSegments = finalSegments.filter { !digestedIDs.contains($0.id) }

        let inputForSummary: String
        if !liveDigests.isEmpty {
            onStatusUpdate?(L10n.t(
                "กำลังร้อยเรียงสรุปสุดท้ายจาก \(liveDigests.count) บล็อกที่ย่อยไว้ระหว่างประชุม...",
                "Merging final summary from \(liveDigests.count) live digests..."
            ))
            let digestBlocksText = liveDigests.enumerated().map { idx, d in
                var lines = ["### Block \(idx + 1) [\(formatTimestamp(d.startTime))–\(formatTimestamp(d.endTime))]: \(d.topic)"]
                if !d.keyPoints.isEmpty {
                    lines.append("Key Points:\n" + d.keyPoints.map { "- \($0)" }.joined(separator: "\n"))
                }
                if !d.decisions.isEmpty {
                    lines.append("Decisions:\n" + d.decisions.map { "- \($0)" }.joined(separator: "\n"))
                }
                if !d.actionItems.isEmpty {
                    lines.append("Action Items:\n" + d.actionItems.map { "- \($0.title)\($0.owner.isEmpty ? "" : " (\($0.owner))")" }.joined(separator: "\n"))
                }
                return lines.joined(separator: "\n")
            }.joined(separator: "\n\n")

            let trailingText = trailingSegments
                .map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }
                .joined(separator: "\n")

            inputForSummary = trailingText.isEmpty
                ? digestBlocksText
                : digestBlocksText + "\n\n### Trailing Transcript:\n" + trailingText
        } else {
            onStatusUpdate?(L10n.t("กำลังสรุปการประชุมจากข้อความที่ถอดสด...", "Summarizing from live transcript..."))
            inputForSummary = fullTranscriptText
        }

        let summaryResult = try await summarizePreparedTranscript(
            prepared: (text: inputForSummary, segments: finalSegments),
            summarySchemaInstruction: summaryOnlySchemaInstruction,
            title: title,
            template: template,
            highlightTimestamps: highlightTimestamps,
            settings: settings,
            onStatusUpdate: onStatusUpdate
        )

        return MeetingAnalysisResult(
            segments: summaryResult.segments.isEmpty ? finalSegments : summaryResult.segments,
            fullText: fullTranscriptText,
            summary: summaryResult.summary,
            suggestedTitle: summaryResult.suggestedTitle
        )
    }

    private func summarizePreparedTranscript(
        prepared: (text: String, segments: [TranscriptSegment]),
        summarySchemaInstruction: String,
        title: String,
        template: SummaryTemplate,
        highlightTimestamps: [TimeInterval],
        settings: AppSettings,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil
    ) async throws -> MeetingAnalysisResult {
        let provider = effectiveProvider(settings: settings)
        if provider == .onDevice {
            return buildLocalMeetingAnalysis(transcript: prepared.text, existingSegments: prepared.segments, title: title, template: template, highlights: highlightTimestamps)
        }

        let systemPrompt = "You are Wipa's meeting intelligence assistant. Always output strict valid JSON without markdown code fences. Do not repeat the full transcript."
        let mapReduceThreshold = 24_000
        let rawTranscript = prepared.text

        let finalUserPrompt: String
        if rawTranscript.count > mapReduceThreshold {
            let chunks = splitTranscriptIntoChunks(rawTranscript, maxChars: 15_000)
            WipaLogger.shared.info("MeetingAI", "Transcript length \(rawTranscript.count) chars exceeds \(mapReduceThreshold) — running Map-Reduce across \(chunks.count) chunks via \(provider.rawValue)")

            var chunkSummaries = Array(repeating: "", count: chunks.count)
            let batchConcurrency = 3
            var completedChunks = 0

            for batchStart in stride(from: 0, to: chunks.count, by: batchConcurrency) {
                try Task.checkCancellation()
                let batchEnd = min(batchStart + batchConcurrency, chunks.count)
                onStatusUpdate?(L10n.t(
                    "กำลังสรุปเนื้อหาประชุมแบบแบ่งช่วง (\(batchStart + 1)–\(batchEnd)/\(chunks.count))...",
                    "Summarizing meeting sections (\(batchStart + 1)–\(batchEnd)/\(chunks.count))..."
                ))

                try await withThrowingTaskGroup(of: (Int, String).self) { group in
                    for idx in batchStart..<batchEnd {
                        let chunkText = chunks[idx]
                        let chunkNum = idx + 1
                        let totalChunks = chunks.count
                        group.addTask {
                            let mapSystem = "You are a concise meeting note extractor. Summarize the given meeting section in the same language as the transcript without inventing facts, preserving named frameworks, tools, workflows, and concrete takeaways."
                            let mapUser = """
                            Meeting title: "\(title)" (Part \(chunkNum) of \(totalChunks)).
                            Extract concise structured notes covering:
                            - Key topics & main points
                            - Decisions made (if any)
                            - Action items with owners/deadlines (if any)
                            - Any speaker names identified (e.g., Speaker 1 = Name)
                            Keep it concise and factual (bullet points, under 350 words).

                            Transcript Part \(chunkNum)/\(totalChunks):
                            \(chunkText)
                            """
                            let partial = try await self.generateText(system: mapSystem, user: mapUser, settings: settings)
                            return (idx, partial.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                    }

                    for try await (idx, partial) in group {
                        chunkSummaries[idx] = partial
                        completedChunks += 1
                        WipaLogger.shared.info("MeetingAI", "Map chunk \(idx + 1)/\(chunks.count) done (\(partial.count) chars)")
                    }
                }
            }

            let combinedPartials = chunkSummaries.enumerated()
                .map { "### Part \($0.offset + 1)/\(chunks.count)\n\($0.element)" }
                .joined(separator: "\n\n")

            try Task.checkCancellation()
            onStatusUpdate?(L10n.t("กำลังรวมสรุปภาพรวมการประชุม...", "Synthesizing final meeting summary..."))
            WipaLogger.shared.info("MeetingAI", "Running Reduce pass on \(combinedPartials.count) chars of section summaries")
            finalUserPrompt = summarySchemaInstruction + "\n\nSection-by-section meeting notes (covering the entire recording):\n" + combinedPartials
        } else {
            onStatusUpdate?(L10n.t("กำลังสรุปการประชุมด้วย AI...", "Summarizing meeting with AI..."))
            WipaLogger.shared.info("MeetingAI", "Summarizing transcript (\(rawTranscript.count) chars) in single summary-only pass via \(provider.rawValue)")
            finalUserPrompt = summarySchemaInstruction + "\n\nTranscript:\n" + rawTranscript
        }

        switch provider {
        case .gemini:
            let jsonText = try await callGeminiText(prompt: systemPrompt + "\n\n" + finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .openAI:
            let jsonText = try await callOpenAIChat(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .claudeAPI:
            let jsonText = try await callAnthropicMessages(
                baseURL: "https://api.anthropic.com",
                apiKey: settings.claudeAPIKey,
                model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                system: systemPrompt,
                user: finalUserPrompt
            )
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .openAICompatible:
            let jsonText = try await callOpenAICompatibleChat(
                baseURL: settings.openAICompatBaseURL,
                apiKey: settings.openAICompatAPIKey,
                model: settings.openAICompatModel,
                system: systemPrompt,
                user: finalUserPrompt
            )
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .anthropicCompatible:
            let jsonText = try await callAnthropicMessages(
                baseURL: settings.anthropicCompatBaseURL,
                apiKey: settings.anthropicCompatAPIKey,
                model: settings.anthropicCompatModel,
                system: systemPrompt,
                user: finalUserPrompt
            )
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .openThai:
            do {
                let jsonText = try await callOpenThaiLLMChat(system: systemPrompt, user: finalUserPrompt, settings: settings)
                return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
            } catch {
                WipaLogger.shared.warning("MeetingAI", "OpenThai LLM summary failed (\(error.localizedDescription)) — falling back to local summary")
                return buildLocalMeetingAnalysis(transcript: prepared.text, existingSegments: prepared.segments, title: title, template: template, highlights: highlightTimestamps)
            }
        case .claudeCLI:
            let jsonText = try await LocalCLIService.shared.runClaude(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .codexCLI:
            let jsonText = try await LocalCLIService.shared.runCodex(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .agyCLI:
            let jsonText = try await LocalCLIService.shared.runAgy(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .thClawsCLI:
            let jsonText = try await LocalCLIService.shared.runThClaws(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .onDevice:
            return buildLocalMeetingAnalysis(transcript: prepared.text, existingSegments: prepared.segments, title: title, template: template, highlights: highlightTimestamps)
        }
    }

    private func splitTranscriptIntoChunks(_ text: String, maxChars: Int) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxChars else { return [trimmed] }

        var chunks: [String] = []
        let lines = trimmed.components(separatedBy: .newlines)
        var current = ""

        func flush() {
            let c = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !c.isEmpty { chunks.append(c) }
            current = ""
        }

        for line in lines {
            if line.count > maxChars {
                flush()
                // Split very long single-line transcripts (e.g. Apple Speech) by whitespace or fixed slices
                var startIdx = line.startIndex
                while startIdx < line.endIndex {
                    let endIdx = line.index(startIdx, offsetBy: maxChars, limitedBy: line.endIndex) ?? line.endIndex
                    var splitIdx = endIdx
                    if endIdx < line.endIndex,
                       let spaceRange = line.range(of: " ", options: .backwards, range: startIdx..<endIdx) {
                        splitIdx = spaceRange.upperBound
                    }
                    let slice = String(line[startIdx..<splitIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !slice.isEmpty { chunks.append(slice) }
                    startIdx = splitIdx
                }
                continue
            }

            if !current.isEmpty && (current.count + line.count + 1) > maxChars {
                flush()
            }
            if current.isEmpty {
                current = line
            } else {
                current += "\n" + line
            }
        }
        flush()
        return chunks.isEmpty ? [trimmed] : chunks
    }

    private func buildSegmentsFromPlainTranscript(_ transcript: String, highlights: [TimeInterval]) -> [TranscriptSegment] {
        let cleaned = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }

        let lines = cleaned
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if lines.count > 1 {
            return lines.enumerated().map { idx, line in
                TranscriptSegment(
                    speaker: "Speaker 1",
                    timestamp: formatTimestamp(TimeInterval(idx * 20)),
                    text: line,
                    isHighlighted: !highlights.isEmpty && idx == 0
                )
            }
        }

        // Single long block (e.g. Apple Speech): chunk into readable ~400-char segments
        let pieces = splitTranscriptIntoChunks(cleaned, maxChars: 420)
        return pieces.enumerated().map { idx, piece in
            TranscriptSegment(
                speaker: "Speaker 1",
                timestamp: formatTimestamp(TimeInterval(idx * 45)),
                text: piece,
                isHighlighted: !highlights.isEmpty && idx == 0
            )
        }
    }

    func translateTranscriptSegments(
        _ segments: [TranscriptSegment],
        targetLanguageCode: String,
        settings: AppSettings
    ) async throws -> [String] {
        guard !segments.isEmpty else { return [] }
        let settings = settings.settings(for: .meetingSummary)
        let active = effectiveProvider(settings: settings)
        guard active != .onDevice else {
            throw NSError(
                domain: "Wipa.Translate",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("กรุณาเชื่อมต่อ AI Provider (Gemini / OpenAI / OpenThai LLM / Claude CLI / Codex CLI) ในหน้าตั้งค่าก่อนแปลภาษา", "Please configure an AI provider in Settings before translating transcripts.")]
            )
        }

        let targetName = targetLanguageCode == "en" ? "natural English" : "natural Thai (keeping well-known technical terms in English when appropriate)"
        let systemPrompt = "You are a precise transcript translator. Return ONLY valid JSON without markdown code fences."
        var translatedAll: [String] = []
        let batchSize = 35

        for start in stride(from: 0, to: segments.count, by: batchSize) {
            let end = min(start + batchSize, segments.count)
            let batch = Array(segments[start..<end])
            let inputItems = batch.enumerated().map { idx, seg in
                ["index": idx, "text": seg.text] as [String: Any]
            }
            let inputData = try JSONSerialization.data(withJSONObject: inputItems, options: [])
            let inputJSON = String(data: inputData, encoding: .utf8) ?? "[]"

            let userPrompt = """
            Translate every item's "text" into \(targetName).
            Keep the exact same number of items and order (\(batch.count) items).
            Return ONLY valid JSON:
            { "translations": ["translated text 0", "translated text 1", ...] }

            Input:
            \(inputJSON)
            """

            let raw = try await generateText(system: systemPrompt, user: userPrompt, settings: settings)
            let cleaned = stripJSONFences(raw)
            if let data = cleaned.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = obj["translations"] as? [String],
               list.count == batch.count {
                translatedAll.append(contentsOf: list)
            } else {
                // Fallback: translate individually or map non-empty lines if array count mismatches
                let lines = cleaned
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && $0 != "{" && $0 != "}" && !$0.hasPrefix("\"translations\"") }
                if lines.count == batch.count {
                    translatedAll.append(contentsOf: lines)
                } else {
                    for seg in batch {
                        let single = try await generateText(
                            system: "Translate the following transcript line into \(targetName). Return ONLY the translated text.",
                            user: seg.text,
                            settings: settings
                        )
                        translatedAll.append(single.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
            }
        }
        return translatedAll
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

    private func meteredCLICall(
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

    private func isLocalHostURL(_ rawURL: String) -> Bool {
        let lower = rawURL.lowercased()
        return lower.contains("127.0.0.1") || lower.contains("localhost") || lower.contains("[::1]")
    }

    private func transcribeMeetingWithOptionalDiarization(
        audioURL: URL,
        micTrackURL: URL?,
        systemAudioURL: URL?,
        settings: AppSettings,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil
    ) async throws -> (text: String, segments: [TranscriptSegment]) {
        let openThai = OpenThaiStreamingService.shared
        let serverOK = (settings.enableSpeakerDiarization && settings.asrEngine != .appleSpeech)
            ? await openThai.pingASRServer(baseURL: settings.openThaiASRBaseURL)
            : false
        let canUseDiarization = serverOK && openThai.diarizationReady

        if canUseDiarization {
            // Case A: Dual-track (Mic = คุณ + System = Voiceprint-diarized ผู้ร่วมประชุม 1, 2, 3...)
            if let sysURL = systemAudioURL, FileManager.default.fileExists(atPath: sysURL.path) {
                var allSegments: [TranscriptSegment] = []

                let micSource = (micTrackURL != nil && FileManager.default.fileExists(atPath: micTrackURL!.path)) ? micTrackURL! : audioURL
                do {
                    let micRes = try await openThai.transcribeFileDiarized(
                        audioURL: micSource,
                        baseURL: settings.openThaiASRBaseURL,
                        numSpeakers: 1,
                        speakerPrefix: "คุณ",
                        matchVoiceprints: false,
                        onProgress: onStatusUpdate
                    )
                    allSegments.append(contentsOf: micRes.segments.map {
                        TranscriptSegment(
                            speaker: "คุณ (ไมค์)",
                            timestamp: $0.timestamp,
                            text: $0.text,
                            isHighlighted: $0.isHighlighted,
                            startTime: $0.startTime,
                            endTime: $0.endTime,
                            isVoiceprintMatched: false
                        )
                    })
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    WipaLogger.shared.warning("Diarization", "Mic track diarization failed: \(error.localizedDescription)")
                }

                do {
                    let sysRes = try await openThai.transcribeFileDiarized(
                        audioURL: sysURL,
                        baseURL: settings.openThaiASRBaseURL,
                        numSpeakers: settings.diarizationExpectedSpeakers,
                        speakerPrefix: "ผู้ร่วมประชุม",
                        matchVoiceprints: settings.enableVoiceprintMatching,
                        voiceprintThreshold: settings.voiceprintMatchThreshold,
                        onProgress: onStatusUpdate
                    )
                    allSegments.append(contentsOf: sysRes.segments)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    WipaLogger.shared.warning("Diarization", "System track diarization failed: \(error.localizedDescription)")
                }

                if !allSegments.isEmpty {
                    allSegments.sort { $0.timestamp < $1.timestamp }
                    let fullText = allSegments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
                    return (fullText, allSegments)
                }
            }

            // Case B: Single-track (Mic-Only or System-Only) -> True Voiceprint Speaker Diarization!
            do {
                let diarized = try await openThai.transcribeFileDiarized(
                    audioURL: audioURL,
                    baseURL: settings.openThaiASRBaseURL,
                    numSpeakers: settings.diarizationExpectedSpeakers,
                    speakerPrefix: "Speaker",
                    matchVoiceprints: settings.enableVoiceprintMatching,
                    voiceprintThreshold: settings.voiceprintMatchThreshold,
                    onProgress: onStatusUpdate
                )
                if !diarized.segments.isEmpty {
                    return (diarized.fullText, diarized.segments)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                WipaLogger.shared.warning("Diarization", "Single-track diarization failed (\(error.localizedDescription)) — falling back to standard ASR")
            }
        }

        // Fallback to standard transcription
        onStatusUpdate?(L10n.t("กำลังถอดเสียงการประชุม...", "Transcribing meeting audio..."))
        let text = try await transcribeDualChannelIfAvailable(
            audioURL: audioURL,
            micTrackURL: micTrackURL,
            systemAudioURL: systemAudioURL,
            settings: settings
        )
        return (text, [])
    }

    private func transcribeDualChannelIfAvailable(
        audioURL: URL,
        micTrackURL: URL?,
        systemAudioURL: URL?,
        settings: AppSettings
    ) async throws -> String {
        // When bot-free dual-track capture recorded both Mic and System Audio, transcribe each channel cleanly
        if let sysURL = systemAudioURL, FileManager.default.fileExists(atPath: sysURL.path) {
            let micSource = (micTrackURL != nil && FileManager.default.fileExists(atPath: micTrackURL!.path)) ? micTrackURL! : audioURL
            let micText = (try? await transcribeWithOpenThaiOrApple(audioURL: micSource, settings: settings))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sysText = (try? await transcribeWithOpenThaiOrApple(audioURL: sysURL, settings: settings))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var blocks: [String] = []
            if !micText.isEmpty {
                blocks.append("[คุณ (ไมโครโฟน)]: \(micText)")
            }
            if !sysText.isEmpty {
                blocks.append("[ผู้ร่วมประชุม (เสียงระบบ)]: \(sysText)")
            }
            if !blocks.isEmpty {
                return blocks.joined(separator: "\n\n")
            }
        }
        return try await transcribeWithOpenThaiOrApple(audioURL: audioURL, settings: settings)
    }

    func askAboutMeeting(
        question: String,
        meeting: MeetingRecording,
        settings: AppSettings,
        includeSlideOCR: Bool = true
    ) async throws -> String {
        let settings = settings.settings(for: .meetingSummary)
        let provider = effectiveProvider(settings: settings)
        if provider == .onDevice {
            return answerMeetingLocally(question: question, meeting: meeting)
        }

        // Per-provider realistic prompt budgets (single-pass fits full 1h meeting; longer 2-3h meetings auto-trigger Map-Reduce Ask)
        let maxTotalBudget: Int = {
            switch provider {
            case .agyCLI:
                return 120_000
            case .claudeCLI:
                return 260_000
            case .codexCLI, .thClawsCLI:
                return 180_000
            case .gemini:
                return 400_000
            case .claudeAPI, .openAI, .openAICompatible, .anthropicCompatible:
                return 220_000
            case .openThai:
                return 24_000
            case .onDevice:
                return 16_000
            }
        }()

        // 1. Extract recent prior chat turns (excluding current question at tail & old error/truncation replies)
        var priorTurns = meeting.askHistory
        if let last = priorTurns.last,
           last.role == "user",
           last.content.trimmingCharacters(in: .whitespacesAndNewlines) == question.trimmingCharacters(in: .whitespacesAndNewlines) {
            priorTurns.removeLast()
        }
        let cleanHistory: [ChatMessage] = priorTurns.filter { msg in
            let lower = msg.content.lowercased()
            if msg.role == "assistant" && (
                lower.contains("<truncated") ||
                lower.contains("truncated before the end") ||
                lower.contains("ถูกตัดทอน") ||
                lower.contains("ถูกตัดขาด") ||
                lower.hasPrefix("เกิดข้อผิดพลาด:")
            ) {
                return false
            }
            return !msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let historyText = cleanHistory.suffix(6).map { msg in
            let roleLabel = msg.role == "user" ? "User" : "Ask Wipa"
            let clipped = String(msg.content.trimmingCharacters(in: .whitespacesAndNewlines).prefix(800))
            return "\(roleLabel): \(clipped)"
        }.joined(separator: "\n")

        // 2. Build compact structured summary section
        var summaryLines: [String] = ["Meeting Title: \(meeting.title)"]
        if let summary = meeting.summary {
            if !summary.overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                summaryLines.append("Overview: \(summary.overview)")
            }
            if !summary.keyPoints.isEmpty {
                summaryLines.append("Key Points:\n" + summary.keyPoints.map { "- \($0)" }.joined(separator: "\n"))
            }
            if !summary.decisions.isEmpty {
                summaryLines.append("Decisions:\n" + summary.decisions.map { "- \($0)" }.joined(separator: "\n"))
            }
            if !summary.actionItems.isEmpty {
                summaryLines.append("Action Items:\n" + summary.actionItems.map { item in
                    let owner = item.owner.isEmpty ? "" : " (\(item.owner))"
                    return "- \(item.title)\(owner)"
                }.joined(separator: "\n"))
            }
        }
        let summaryBlock = summaryLines.joined(separator: "\n\n")

        // 3. Clean & deduplicate Slide OCR first (only when user enabled Slide OCR for Ask Wipa)
        let fullTranscript = meeting.fullTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSlidesFull = includeSlideOCR
            ? buildBudgetedSlidesContext(
                slides: meeting.slides,
                query: "",
                maxChars: max(20_000, maxTotalBudget / 2)
            )
            : ""

        let systemPrompt = """
        You are Ask Wipa, a precise meeting Q&A assistant.
        Follow these rules in strict priority order:
        1. STRICT FORMAT & LENGTH OBEDIENCE (HIGHEST PRIORITY): Obey the user's exact requested format, length, and style.
           - If the user asks for "2 short sentences", "3 sentences", "1 paragraph", "3 bullet points", or "short/brief", output EXACTLY that format and count.
           - When a short or specific format is requested, DO NOT add preambles ("Here are...", "สรุปได้ดังนี้ครับ"), headings, bullet lists (unless asked), closing remarks, or [MM:SS] timestamps unless the user asked for them.
        2. LANGUAGE: Respond in the exact same language as the USER QUESTION (English if asked in English, Thai if asked in Thai).
        3. FOLLOW-UPS: If the user asks to shorten, condense, or reformat a previous answer (e.g., "make it 2 short sentences"), directly rewrite/condense the previous answer from RECENT CONVERSATION HISTORY while staying 100% faithful to the meeting facts.
        4. GROUNDING: Base every fact strictly on the provided meeting summary, transcript, and slide OCR. Never fabricate facts. If something wasn't covered, say so concisely.
        """

        let fixedOverhead = question.count + historyText.count + summaryBlock.count + 1_200
        let totalRawContent = fullTranscript.count + cleanSlidesFull.count

        // 4A. Single-pass when full transcript + clean deduplicated slides fit inside provider budget (zero lost data!)
        if fixedOverhead + totalRawContent <= maxTotalBudget {
            let userPayload = assembleAskPayload(
                question: question,
                historyText: historyText,
                summaryBlock: summaryBlock,
                transcriptBlock: fullTranscript,
                slidesBlock: cleanSlidesFull
            )
            return try await dispatchAskPrompt(system: systemPrompt, user: userPayload, provider: provider, meeting: meeting, question: question, settings: settings)
        }

        // 4B. Very long meeting (e.g. 2-3+ hours exceeding provider budget): Map-Reduce Ask across all sections so zero info is dropped!
        WipaLogger.shared.info("AskWipa", "Meeting context (\(fixedOverhead + totalRawContent) chars) exceeds \(provider.rawValue) budget (\(maxTotalBudget)) — running Map-Reduce Ask")
        return try await askAboutLongMeetingMapReduce(
            question: question,
            historyText: historyText,
            summaryBlock: summaryBlock,
            fullTranscript: fullTranscript,
            cleanSlides: cleanSlidesFull,
            provider: provider,
            maxTotalBudget: maxTotalBudget,
            finalSystemPrompt: systemPrompt,
            meeting: meeting,
            settings: settings
        )
    }

    private func assembleAskPayload(
        question: String,
        historyText: String,
        summaryBlock: String,
        transcriptBlock: String,
        slidesBlock: String
    ) -> String {
        var sections: [String] = []
        sections.append("USER QUESTION (strictly obey requested length/format):\n\(question)")
        if !historyText.isEmpty {
            sections.append("RECENT CONVERSATION HISTORY:\n\(historyText)")
        }
        sections.append("MEETING SUMMARY:\n\(summaryBlock)")
        if !transcriptBlock.isEmpty {
            sections.append("MEETING TRANSCRIPT:\n\(transcriptBlock)")
        }
        if !slidesBlock.isEmpty {
            sections.append("CLEANED SLIDE OCR (on-screen content):\n\(slidesBlock)")
        }
        sections.append("REMINDER: Answer the USER QUESTION above directly, obeying any requested sentence count, bullet count, or brevity without extra filler.")
        return sections.joined(separator: "\n\n---\n\n")
    }

    private func askAboutLongMeetingMapReduce(
        question: String,
        historyText: String,
        summaryBlock: String,
        fullTranscript: String,
        cleanSlides: String,
        provider: AIProvider,
        maxTotalBudget: Int,
        finalSystemPrompt: String,
        meeting: MeetingRecording,
        settings: AppSettings
    ) async throws -> String {
        let chunkSize = min(32_000, max(10_000, maxTotalBudget / 3))
        var chunks: [(label: String, text: String)] = []

        if !fullTranscript.isEmpty {
            let tChunks = splitTranscriptIntoChunks(fullTranscript, maxChars: chunkSize)
            for (idx, chunk) in tChunks.enumerated() {
                chunks.append(("Transcript Part \(idx + 1)/\(tChunks.count)", chunk))
            }
        }
        if !cleanSlides.isEmpty {
            let sChunks = splitTranscriptIntoChunks(cleanSlides, maxChars: chunkSize)
            for (idx, chunk) in sChunks.enumerated() {
                chunks.append(("Slides Part \(idx + 1)/\(sChunks.count)", chunk))
            }
        }

        // Map pass: extract only facts relevant to the user's question from every chunk (works cross-lingually too!)
        var extractedEvidence = Array(repeating: "", count: chunks.count)
        let batchConcurrency = 3
        let mapSystem = "You are a precise evidence extractor. Extract ONLY facts, quotes, numbers, or details from the given meeting section that help answer the user's question. If this section contains nothing relevant, reply with exactly: NONE. Keep output concise (under 250 words)."

        for batchStart in stride(from: 0, to: chunks.count, by: batchConcurrency) {
            let batchEnd = min(batchStart + batchConcurrency, chunks.count)
            try await withThrowingTaskGroup(of: (Int, String).self) { group in
                for idx in batchStart..<batchEnd {
                    let item = chunks[idx]
                    group.addTask {
                        let mapUser = """
                        USER QUESTION: \(question)
                        \(historyText.isEmpty ? "" : "RECENT CHAT CONTEXT:\n\(historyText)\n")
                        SECTION (\(item.label)):
                        \(item.text)
                        """
                        let note = try await self.generateText(system: mapSystem, user: mapUser, settings: settings)
                        return (idx, note.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
                for try await (idx, note) in group {
                    let upper = note.uppercased()
                    if !note.isEmpty && upper != "NONE" && !upper.hasPrefix("NONE.") {
                        extractedEvidence[idx] = "[\(chunks[idx].label)]\n\(note)"
                    }
                }
            }
        }

        let combinedEvidence = extractedEvidence.filter { !$0.isEmpty }.joined(separator: "\n\n")
        let reducePayload = assembleAskPayload(
            question: question,
            historyText: historyText,
            summaryBlock: summaryBlock,
            transcriptBlock: combinedEvidence.isEmpty ? "(No additional details found beyond the meeting summary.)" : combinedEvidence,
            slidesBlock: ""
        )
        return try await dispatchAskPrompt(system: finalSystemPrompt, user: reducePayload, provider: provider, meeting: meeting, question: question, settings: settings)
    }

    private func dispatchAskPrompt(
        system: String,
        user: String,
        provider: AIProvider,
        meeting: MeetingRecording,
        question: String,
        settings: AppSettings
    ) async throws -> String {
        try await AIUsageContext.$current.withValue(AIUsageContext(feature: .askWipa, meetingID: meeting.id)) {
            switch provider {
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
                do {
                    return try await callOpenThaiLLMChat(system: system, user: user, settings: settings)
                } catch {
                    return answerMeetingLocally(question: question, meeting: meeting)
                }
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
                return answerMeetingLocally(question: question, meeting: meeting)
            }
        }
    }

    // MARK: - Smart OCR Noise Stripping & Slide Deduplication

    private func extractQueryTerms(from text: String) -> [String] {
        let stopWords: Set<String> = [
            "the", "and", "for", "that", "this", "with", "from", "have", "what", "when", "where",
            "which", "about", "into", "your", "give", "make", "short", "points", "sentences",
            "key", "takeaway", "takeaways", "summary", "summarize", "meeting", "wipa", "please"
        ]
        let separators = CharacterSet.alphanumerics.inverted
        let raw = text.lowercased().components(separatedBy: separators)
        var seen = Set<String>()
        return raw.filter { token in
            guard token.count >= 2, !stopWords.contains(token), !seen.contains(token) else { return false }
            seen.insert(token)
            return true
        }
    }

    /// Normalizes a line to its lowercase alphanumeric core so minor OCR jitter (`@ core.atlaz` vs `Q core.atlaz`) matches as the same UI chrome.
    private func normalizedChromeKey(_ line: String) -> String {
        let lowered = line.lowercased()
        let cleaned = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(cleaned))
    }

    /// Detects obvious browser chrome, macOS menu bar, Zoom overlay, clock timestamps, and garbled tiny OCR lines.
    private func isOCRNoiseLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 4 { return true }

        // Reject lines with mostly symbols/punctuation (garbled OCR like "• aREC FI,, 2 10" or "t] <- -> q")
        let alnumCount = trimmed.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
        if alnumCount < 3 { return true }
        if Double(alnumCount) / Double(max(1, trimmed.count)) < 0.48 { return true }

        let lower = trimmed.lowercased()
        let noiseSubstrings = [
            "app.zoom.us/wc/", "app.zoom.uslwcl", "you are viewing ", "view options",
            "file edit view", "history bookmarks profiles", "tab window help",
            "voice & meetings", "minutes ago", "m left", "h left",
            "• rec", "arec ", "new chat"
        ]
        for pat in noiseSubstrings where lower.contains(pat) {
            return true
        }

        // macOS menu bar date/time like "Tue 15 Dec 21:52"
        if trimmed.count <= 26,
           trimmed.range(of: #"^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\s+\d{1,2}\s+[A-Za-z]{3}\s+\d{1,2}:\d{2}"#, options: .regularExpression) != nil {
            return true
        }

        return false
    }

    /// Computes word-level Jaccard similarity between two cleaned slide texts to eliminate scrolling/minor-edit duplicates.
    private func slideTokenSimilarity(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let inter = a.intersection(b).count
        let union = a.union(b).count
        return union > 0 ? Double(inter) / Double(union) : 0
    }

    /// Strips repeated browser/Zoom UI chrome lines across slides, deduplicates near-identical OCR via Jaccard similarity,
    /// and selects the most relevant/representative slides within `maxChars`.
    private func buildBudgetedSlidesContext(
        slides: [MeetingSlideSnapshot],
        query: String = "",
        maxChars: Int
    ) -> String {
        let nonEmptySlides = slides.filter { !$0.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmptySlides.isEmpty, maxChars > 200 else { return "" }

        // 1. Count normalized line frequency across slides to identify repeated browser chrome / toolbars / bookmarks
        var keySlideCounts: [String: Int] = [:]
        if nonEmptySlides.count >= 4 {
            for slide in nonEmptySlides {
                var seenKeys = Set<String>()
                for rawLine in slide.ocrText.components(separatedBy: .newlines) {
                    let key = normalizedChromeKey(rawLine)
                    if key.count >= 4 && !seenKeys.contains(key) {
                        seenKeys.insert(key)
                        keySlideCounts[key, default: 0] += 1
                    }
                }
            }
        }
        let chromeThreshold = max(3, Int(Double(nonEmptySlides.count) * 0.25))

        // 2. Clean each slide's OCR and skip near-duplicate consecutive slides (Jaccard >= 0.72)
        var cleanedSlides: [(index: Int, slide: MeetingSlideSnapshot, cleanText: String)] = []
        var prevTokens = Set<String>()
        for (idx, slide) in nonEmptySlides.enumerated() {
            let lines = slide.ocrText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { line in
                    guard !isOCRNoiseLine(line) else { return false }
                    if nonEmptySlides.count >= 4 {
                        let key = normalizedChromeKey(line)
                        if (keySlideCounts[key] ?? 0) >= chromeThreshold {
                            return false
                        }
                    }
                    return true
                }
            let joined = lines.joined(separator: "\n")
            guard joined.count >= 25 else { continue }

            let tokens = Set(joined.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 })
            if !prevTokens.isEmpty && slideTokenSimilarity(tokens, prevTokens) >= 0.72 {
                continue
            }
            prevTokens = tokens
            cleanedSlides.append((idx + 1, slide, String(joined.prefix(1_000))))
        }

        guard !cleanedSlides.isEmpty else { return "" }

        // 3. If everything fits cleanly within maxChars, return ALL unique cleaned slides
        let allFormatted = cleanedSlides.map { item in
            "- Slide #\(item.index) [\(formatTimestamp(item.slide.timestamp))]:\n\(item.cleanText)"
        }.joined(separator: "\n---\n")
        if allFormatted.count <= maxChars {
            return allFormatted
        }

        // 4. Otherwise rank by query relevance (or evenly distribute across the deck)
        let terms = extractQueryTerms(from: query)
        let scored = cleanedSlides.map { item -> (item: (index: Int, slide: MeetingSlideSnapshot, cleanText: String), score: Int) in
            let lower = item.cleanText.lowercased()
            let score = terms.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }
            return (item, score)
        }
        let hasHits = scored.contains { $0.score > 0 }

        var chosen: [(index: Int, slide: MeetingSlideSnapshot, cleanText: String)] = []
        var usedChars = 0

        if hasHits {
            let ranked = scored.sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.item.index < rhs.item.index
            }
            for entry in ranked {
                let formatted = "- Slide #\(entry.item.index) [\(formatTimestamp(entry.item.slide.timestamp))]:\n\(entry.item.cleanText)"
                if usedChars + formatted.count + 6 > maxChars { continue }
                chosen.append(entry.item)
                usedChars += formatted.count + 6
            }
            chosen.sort { $0.index < $1.index }
        } else {
            let approxSlots = max(4, maxChars / 750)
            let step = max(1, cleanedSlides.count / approxSlots)
            for i in stride(from: 0, to: cleanedSlides.count, by: step) {
                let item = cleanedSlides[i]
                let formatted = "- Slide #\(item.index) [\(formatTimestamp(item.slide.timestamp))]:\n\(item.cleanText)"
                if usedChars + formatted.count + 6 > maxChars { break }
                chosen.append(item)
                usedChars += formatted.count + 6
            }
        }

        return chosen.map { item in
            "- Slide #\(item.index) [\(formatTimestamp(item.slide.timestamp))]:\n\(item.cleanText)"
        }.joined(separator: "\n---\n")
    }

    // MARK: - 3. AI Agent: Intent Planning & Tool Selection

    func planAgentActions(
        command: String,
        meetingsContext: String,
        tasksContext: String,
        settings: AppSettings
    ) async throws -> AgentPlanningResult {
        let settings = settings.settings(for: .agent)
        let prompt = """
        You are Wipa Assistant — a helpful macOS personal work assistant.
        Understand the user's request (Thai or English) and produce a helpful reply plus concrete executable actions from the allowed tools:
        - "create_task": params { "title", "details", "dueDate", "priority" ("low"|"medium"|"high") }
        - "apple_reminder": params { "title", "notes" }
        - "calendar_event": params { "title", "dateOffsetDays" (integer string e.g. "0" today, "1" tomorrow), "hour" (0-23), "minute" (0-59), "durationMinutes" (e.g. "60"), "notes" }
        - "draft_email": params { "to", "subject", "body" }
        - "save_note": params { "filename", "content" }
        - "open_app": params { "appName" } (launch an installed macOS app directly, e.g. "Notes", "Calendar", "Reminders", "Mail", "Safari", "Finder", "System Settings")
        - "run_thclaws": params { "prompt", "botSlug", "workingDirectory", "newSession" ("true"|"false") } (delegate coding, file inspection, Word/PDF/Excel/PowerPoint creation, web search, or multi-step workspace agent tasks to thClaws CLI harness; set botSlug when the user asks to run a specific bot by name, e.g. "meeting-helper"; set newSession="true" only if user asks to start a fresh conversation; workingDirectory is optional)
        - "manage_thclaws_bot": params { "action" ("create"|"add_template"|"list"|"validate"|"run_workflow"), "slug", "workspacePath", "pattern" ("static-pipeline"|"batch-fanout"|"dynamic"), "args" } (create a new thClaws bot, add a bot from a cloud template, list bots in workspace, validate a bot, or run a bot's workflow)
        - "run_shortcut": params { "shortcutName", "input" }
        - "trigger_webhook": params { "event", "payload" }
        - "answer_only": params {}

        Context of recent meetings:
        \(meetingsContext)

        Context of current Wipa tasks:
        \(tasksContext)

        User command:
        \(command)

        Return ONLY valid JSON (no markdown fences):
        {
          "reply": "Short helpful response in the user's language",
          "actions": [
            {
              "tool": "create_task",
              "title": "Human readable action title",
              "summary": "What this action will do",
              "requiresConfirmation": false,
              "parameters": { "title": "...", "details": "...", "dueDate": "", "priority": "medium" }
            }
          ]
        }
        Set requiresConfirmation to true for external/system side effects like calendar_event, draft_email, run_shortcut, run_thclaws, manage_thclaws_bot, trigger_webhook.
        """

        return try await AIUsageContext.$current.withValue(AIUsageContext(feature: .assistant, meetingID: nil)) {
            switch effectiveProvider(settings: settings) {
            case .gemini:
                let jsonText = try await callGeminiText(prompt: prompt, settings: settings)
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .openAI:
                let jsonText = try await callOpenAIChat(
                    system: "You are Wipa AI Agent on macOS. Output strict valid JSON only.",
                    user: prompt,
                    settings: settings
                )
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .claudeAPI:
                let jsonText = try await callAnthropicMessages(
                    baseURL: "https://api.anthropic.com",
                    apiKey: settings.claudeAPIKey,
                    model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                    system: "You are Wipa AI Agent on macOS. Output strict valid JSON only without markdown fences.",
                    user: prompt
                )
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .openAICompatible:
                let jsonText = try await callOpenAICompatibleChat(
                    baseURL: settings.openAICompatBaseURL,
                    apiKey: settings.openAICompatAPIKey,
                    model: settings.openAICompatModel,
                    system: "You are Wipa AI Agent on macOS. Output strict valid JSON only without markdown fences.",
                    user: prompt
                )
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .anthropicCompatible:
                let jsonText = try await callAnthropicMessages(
                    baseURL: settings.anthropicCompatBaseURL,
                    apiKey: settings.anthropicCompatAPIKey,
                    model: settings.anthropicCompatModel,
                    system: "You are Wipa AI Agent on macOS. Output strict valid JSON only without markdown fences.",
                    user: prompt
                )
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .openThai:
                do {
                    let jsonText = try await callOpenThaiLLMChat(
                        system: "You are Wipa AI Agent on macOS. Output strict valid JSON only.",
                        user: prompt,
                        settings: settings
                    )
                    return parseAgentJSON(jsonText, fallbackCommand: command)
                } catch {
                    return planAgentLocally(command: command)
                }
            case .claudeCLI:
                let jsonText = try await meteredCLICall(provider: .claudeCLI, model: settings.claudeCLIModel.isEmpty ? "claude-cli" : settings.claudeCLIModel, promptChars: prompt) {
                    try await LocalCLIService.shared.runClaude(
                        system: "You are Wipa Assistant on macOS. Output strict valid JSON only without markdown fences.",
                        user: prompt,
                        settings: settings
                    )
                }
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .codexCLI:
                let jsonText = try await meteredCLICall(provider: .codexCLI, model: settings.codexCLIModel.isEmpty ? "codex-cli" : settings.codexCLIModel, promptChars: prompt) {
                    try await LocalCLIService.shared.runCodex(
                        system: "You are Wipa Assistant on macOS. Output strict valid JSON only without markdown fences.",
                        user: prompt,
                        settings: settings
                    )
                }
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .agyCLI:
                let jsonText = try await meteredCLICall(provider: .agyCLI, model: settings.agyCLIModel.isEmpty ? "agy-cli" : settings.agyCLIModel, promptChars: prompt) {
                    try await LocalCLIService.shared.runAgy(
                        system: "You are Wipa Assistant on macOS. Output strict valid JSON only without markdown fences.",
                        user: prompt,
                        settings: settings
                    )
                }
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .thClawsCLI:
                let jsonText = try await meteredCLICall(provider: .thClawsCLI, model: settings.thClawsCLIModel.isEmpty ? "thclaws-cli" : settings.thClawsCLIModel, promptChars: prompt) {
                    try await LocalCLIService.shared.runThClaws(
                        system: "You are Wipa Assistant on macOS. Output strict valid JSON only without markdown fences.",
                        user: prompt,
                        settings: settings
                    )
                }
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .onDevice:
                return planAgentLocally(command: command)
            }
        }
    }

    func transcribeAudioOnly(audioURL: URL, settings: AppSettings) async throws -> String {
        switch settings.asrEngine {
        case .openThaiStreaming:
            return try await OpenThaiStreamingService.shared.transcribeFile(audioURL: audioURL, baseURL: settings.openThaiASRBaseURL)
        case .localWhisper:
            return try await OpenThaiStreamingService.shared.transcribeFile(
                audioURL: audioURL,
                baseURL: settings.openThaiASRBaseURL,
                engine: "whisper",
                language: settings.language.rawValue
            )
        case .appleSpeech:
            return try await SpeechService.shared.transcribeAudioFile(url: audioURL, language: settings.language)
        case .geminiAudio:
            let prompt = "Transcribe this audio accurately in its original language (Thai, English, or mixed Thai-English). Return ONLY the transcript text."
            return try await callGeminiAudio(audioURL: audioURL, prompt: prompt, settings: settings, timeoutSeconds: 30).trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAIWhisper:
            return try await callOpenAIWhisper(audioURL: audioURL, language: settings.language, settings: settings)
        case .auto:
            return try await transcribeWithOpenThaiOrApple(audioURL: audioURL, settings: settings)
        }
    }

    /// Transcribes a sliced meeting audio clip `[startTime, endTime]` using the selected engine, language, and optional Voice Isolation.
    /// Every provider branch records usage via `AIUsageTracker` (respecting `@TaskLocal AIUsageContext.current`).
    func transcribeMeetingAudioRange(
        clipURL: URL,
        startTime: TimeInterval,
        endTime: TimeInterval,
        transcriptionMode: MeetingTranscriptionMode,
        languageOverride: SpeechLanguage?,
        useVoiceIsolation: Bool,
        dictionaryContext: String,
        settings: AppSettings
    ) async throws -> (text: String, diarizedSegments: [TranscriptSegment]?) {
        var workingURL = clipURL
        var isolatedTempURL: URL? = nil
        defer {
            if let isolatedTempURL {
                try? FileManager.default.removeItem(at: isolatedTempURL)
            }
        }

        if useVoiceIsolation, let isolated = await VoiceIsolationService.shared.isolateSpeech(from: clipURL) {
            workingURL = isolated
            isolatedTempURL = isolated
        }

        var effectiveSettings = settings
        if let languageOverride {
            effectiveSettings.language = languageOverride
        }

        let resolvedMode: MeetingTranscriptionMode = {
            if transcriptionMode != .auto { return transcriptionMode }
            switch effectiveSettings.asrEngine {
            case .geminiAudio: return .geminiAudio
            case .openAIWhisper: return .openAIWhisper
            case .localWhisper: return .localWhisper
            case .appleSpeech: return .appleSpeech
            case .openThaiStreaming: return .openThaiDiarized
            case .auto: return .auto
            }
        }()

        let start = Date()
        let audioSecs = await AIUsageTracker.audioDurationSeconds(for: workingURL)

        switch resolvedMode {
        case .geminiAudio:
            let langHint: String
            switch effectiveSettings.language {
            case .thai: langHint = "The audio is primarily in Thai."
            case .english: langHint = "The audio is primarily in English."
            case .auto: langHint = "Transcribe in the original spoken language (Thai, English, or mixed Thai-English)."
            }
            let dictHint = dictionaryContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? ""
                : "\nDomain vocabulary / proper nouns to spell accurately:\n\(dictionaryContext)"
            let prompt = """
            Transcribe this meeting audio clip accurately and verbatim without adding commentary or markdown.
            \(langHint)\(dictHint)
            Return ONLY the clean transcript text.
            """
            let text = try await callGeminiAudio(
                audioURL: workingURL,
                prompt: prompt,
                settings: effectiveSettings,
                timeoutSeconds: 120
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, nil)

        case .openAIWhisper:
            let text = try await callOpenAIWhisper(
                audioURL: workingURL,
                language: effectiveSettings.language,
                settings: effectiveSettings
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, nil)

        case .localWhisper:
            let text = try await OpenThaiStreamingService.shared.transcribeFile(
                audioURL: workingURL,
                baseURL: effectiveSettings.openThaiASRBaseURL,
                engine: "whisper",
                language: effectiveSettings.language.rawValue
            ).trimmingCharacters(in: .whitespacesAndNewlines)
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
            return (text, nil)

        case .appleSpeech:
            let text = try await SpeechService.shared.transcribeAudioFile(
                url: workingURL,
                language: effectiveSettings.language
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            AIUsageTracker.shared.record(
                feature: .asrTranscription,
                provider: "apple_speech",
                model: "on-device",
                billingMode: .localFree,
                audioSeconds: audioSecs,
                latencyMs: latency,
                status: .success
            )
            return (text, nil)

        case .openThaiDiarized:
            let openThai = OpenThaiStreamingService.shared
            let serverOK = await openThai.pingASRServer(baseURL: effectiveSettings.openThaiASRBaseURL)
            if serverOK && openThai.diarizationReady && (endTime - startTime) >= 12.0 {
                let diarized = try await openThai.transcribeFileDiarized(
                    audioURL: workingURL,
                    baseURL: effectiveSettings.openThaiASRBaseURL,
                    numSpeakers: effectiveSettings.diarizationExpectedSpeakers,
                    speakerPrefix: "Speaker",
                    matchVoiceprints: effectiveSettings.enableVoiceprintMatching,
                    voiceprintThreshold: effectiveSettings.voiceprintMatchThreshold
                )
                let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
                AIUsageTracker.shared.record(
                    feature: .asrTranscription,
                    provider: "openthai_asr",
                    model: "openthai-diarized",
                    billingMode: .localFree,
                    audioSeconds: audioSecs,
                    latencyMs: latency,
                    status: .success
                )
                let offsetSegments = diarized.segments.map { seg -> TranscriptSegment in
                    let absStart = startTime + (seg.startTime ?? 0)
                    let absEnd = seg.endTime.map { startTime + $0 }
                    return TranscriptSegment(
                        speaker: seg.speaker,
                        timestamp: TranscriptRangeHelper.formatTimestamp(absStart),
                        text: seg.text,
                        isHighlighted: seg.isHighlighted,
                        startTime: absStart,
                        endTime: absEnd,
                        isVoiceprintMatched: seg.isVoiceprintMatched,
                        sourceTrack: seg.sourceTrack,
                        refinementState: .final
                    )
                }
                return (diarized.fullText.trimmingCharacters(in: .whitespacesAndNewlines), offsetSegments.isEmpty ? nil : offsetSegments)
            }
            let text = try await openThai.transcribeFile(
                audioURL: workingURL,
                baseURL: effectiveSettings.openThaiASRBaseURL
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            AIUsageTracker.shared.record(
                feature: .asrTranscription,
                provider: "openthai_asr",
                model: "openthai-streaming",
                billingMode: .localFree,
                audioSeconds: audioSecs,
                latencyMs: latency,
                status: .success
            )
            return (text, nil)

        case .auto:
            let text = try await transcribeWithOpenThaiOrApple(
                audioURL: workingURL,
                settings: effectiveSettings
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, nil)
        }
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

    private func transcribeWithOpenThaiOrApple(audioURL: URL, settings: AppSettings) async throws -> String {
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

    // MARK: - OpenThai 2.0 OpenAI-Compatible LLM API (Ollama / vLLM / Custom Server)

    private func callOpenThaiLLMChat(
        system: String,
        user: String,
        settings: AppSettings,
        timeoutSeconds: TimeInterval = 120
    ) async throws -> String {
        let base = settings.openThaiLLMBaseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + "/chat/completions") else {
            throw NSError(domain: "Wipa.OpenThaiLLM", code: 1, userInfo: [NSLocalizedDescriptionKey: "URL ของ OpenThai LLM ไม่ถูกต้อง"])
        }
        try enforceMonthlyBudgetCapIfNeeded(settings: settings, isLocalEndpoint: isLocalHostURL(base))

        let model = settings.openThaiLLMModel.trimmingCharacters(in: .whitespacesAndNewlines)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !settings.openThaiLLMAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            request.setValue("Bearer \(settings.openThaiLLMAPIKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = timeoutSeconds

        let start = Date()
        let resolvedModel = model.isEmpty ? "openthai2.0" : model
        let body: [String: Any] = [
            "model": resolvedModel,
            "temperature": 0.2,
            "max_tokens": Self.defaultMaxOutputTokens,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        let billing: AIBillingMode = isLocalHostURL(base) ? .localFree : .apiMetered
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            AIUsageTracker.shared.record(provider: "openthai", model: resolvedModel, billingMode: billing, latencyMs: latency, status: .failed, errorMessage: String(errBody.prefix(200)))
            throw NSError(domain: "Wipa.OpenThaiLLM", code: 2, userInfo: [NSLocalizedDescriptionKey: "OpenThai LLM error: \(errBody)"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw NSError(domain: "Wipa.OpenThaiLLM", code: 3, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก OpenThai LLM ได้"])
        }

        let extracted = AIUsageTracker.extractOpenAIUsage(from: json)
        let inTok = extracted?.inputTokens ?? AIUsageTracker.estimateTokens(for: system + user)
        let outTok = extracted?.outputTokens ?? AIUsageTracker.estimateTokens(for: content)
        AIUsageTracker.shared.record(
            provider: "openthai",
            model: resolvedModel,
            billingMode: billing,
            inputTokens: inTok,
            outputTokens: outTok,
            cachedInputTokens: extracted?.cachedInputTokens ?? 0,
            latencyMs: latency,
            status: .success,
            isEstimated: extracted == nil
        )

        return content
    }

    // MARK: - Gemini REST API

    private func geminiDictation(
        audioURL: URL,
        settings: AppSettings,
        dictionaryContext: String,
        styleOverride: DictationStyle? = nil,
        extraContext: String = ""
    ) async throws -> DictationResult {
        let style = styleOverride ?? settings.dictationStyle
        let prompt = """
        Listen to this dictation audio.
        1. Produce an accurate verbatim raw transcript ("rawText").
        2. Produce a polished version ("polishedText") following these instructions:
        \(buildDictationSystemPrompt(style: style, dictionaryContext: dictionaryContext, extraContext: extraContext))
        Return ONLY valid JSON (no markdown fences):
        { "rawText": "...", "polishedText": "..." }
        """
        let response = try await callGeminiAudio(audioURL: audioURL, prompt: prompt, settings: settings)
        let cleaned = stripJSONFences(response)
        if let data = cleaned.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let raw = obj["rawText"] as? String,
           let polished = obj["polishedText"] as? String {
            return DictationResult(rawText: raw, polishedText: polished, providerUsed: .gemini)
        }
        let fallback = response.trimmingCharacters(in: .whitespacesAndNewlines)
        return DictationResult(rawText: fallback, polishedText: fallback, providerUsed: .gemini)
    }

    private func callGeminiAudio(
        audioURL: URL,
        prompt: String,
        settings: AppSettings,
        timeoutSeconds: TimeInterval = 180
    ) async throws -> String {
        let audioData = try Data(contentsOf: audioURL)
        let base64 = audioData.base64EncodedString()
        let mimeType = mimeTypeForURL(audioURL)

        var generationConfig: [String: Any] = [
            "temperature": 0.2
        ]
        let model = (settings.geminiModel.isEmpty ? "gemini-2.5-flash" : settings.geminiModel).lowercased()
        if timeoutSeconds <= 45 && !model.contains("pro") {
            if model.contains("gemini-3") {
                generationConfig["thinkingConfig"] = ["thinkingLevel": "minimal"]
            } else if model.contains("2.5") || model == "gemini-flash-latest" {
                generationConfig["thinkingConfig"] = ["thinkingBudget": 0]
            }
        }

        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        [
                            "inlineData": [
                                "mimeType": mimeType,
                                "data": base64
                            ]
                        ],
                        [
                            "text": prompt
                        ]
                    ]
                ]
            ],
            "generationConfig": generationConfig
        ]

        let audioSecs = await AIUsageTracker.audioDurationSeconds(for: audioURL)
        return try await executeGeminiRequest(body: body, settings: settings, timeoutSeconds: timeoutSeconds, audioSeconds: audioSecs)
    }

    private func callGeminiText(
        prompt: String,
        settings: AppSettings,
        disableThinking: Bool = false,
        timeoutSeconds: TimeInterval = 180
    ) async throws -> String {
        var generationConfig: [String: Any] = [
            "temperature": 0.2
        ]
        if disableThinking {
            let model = (settings.geminiModel.isEmpty ? "gemini-2.5-flash" : settings.geminiModel).lowercased()
            if !model.contains("pro") {
                if model.contains("gemini-3") {
                    generationConfig["thinkingConfig"] = ["thinkingLevel": "minimal"]
                } else if model.contains("2.5") || model == "gemini-flash-latest" {
                    generationConfig["thinkingConfig"] = ["thinkingBudget": 0]
                }
            }
        }
        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt]
                    ]
                ]
            ],
            "generationConfig": generationConfig
        ]
        return try await executeGeminiRequest(body: body, settings: settings, timeoutSeconds: timeoutSeconds)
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

    private func executeGeminiRequest(
        body: [String: Any],
        settings: AppSettings,
        timeoutSeconds: TimeInterval = 180,
        audioSeconds: Double = 0
    ) async throws -> String {
        try enforceMonthlyBudgetCapIfNeeded(settings: settings)
        let apiKey = settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = settings.geminiModel.isEmpty ? "gemini-2.5-flash" : settings.geminiModel
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)") else {
            throw NSError(domain: "Wipa.Gemini", code: 1, userInfo: [NSLocalizedDescriptionKey: "URL ของ Gemini API ไม่ถูกต้อง"])
        }

        var guardedBody = body
        var genConfig = (guardedBody["generationConfig"] as? [String: Any]) ?? [:]
        if genConfig["maxOutputTokens"] == nil {
            genConfig["maxOutputTokens"] = Self.defaultMaxOutputTokens
        }
        guardedBody["generationConfig"] = genConfig

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = timeoutSeconds
        request.httpBody = try JSONSerialization.data(withJSONObject: guardedBody)

        let start = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            AIUsageTracker.shared.record(provider: "gemini", model: model, billingMode: .apiMetered, audioSeconds: audioSeconds, latencyMs: latency, status: .failed, errorMessage: String(errBody.prefix(200)))
            throw NSError(domain: "Wipa.Gemini", code: 2, userInfo: [NSLocalizedDescriptionKey: "Gemini API error: \(errBody)"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw NSError(domain: "Wipa.Gemini", code: 3, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก Gemini API ได้"])
        }

        let text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
        let extracted = AIUsageTracker.extractGeminiUsage(from: json)
        AIUsageTracker.shared.record(
            provider: "gemini",
            model: model,
            billingMode: .apiMetered,
            inputTokens: extracted?.inputTokens ?? 0,
            outputTokens: extracted?.outputTokens ?? AIUsageTracker.estimateTokens(for: text),
            cachedInputTokens: extracted?.cachedInputTokens ?? 0,
            audioInputTokens: extracted?.audioInputTokens ?? 0,
            audioSeconds: audioSeconds,
            latencyMs: latency,
            status: .success,
            isEstimated: extracted == nil
        )
        return text
    }

    // MARK: - OpenAI REST API

    private func openAIDictation(
        audioURL: URL,
        settings: AppSettings,
        dictionaryContext: String
    ) async throws -> DictationResult {
        let raw = try await callOpenAIWhisper(audioURL: audioURL, language: settings.language, settings: settings)
        let system = "You are Wipa's voice dictation editor. \(settings.dictationStyle.promptInstruction) \(dictionaryContext) Return ONLY the polished text."
        let polished = try await callOpenAIChat(system: system, user: raw, settings: settings).trimmingCharacters(in: .whitespacesAndNewlines)
        return DictationResult(rawText: raw, polishedText: polished, providerUsed: .openAI)
    }

    private func callOpenAIWhisper(audioURL: URL, language: SpeechLanguage, settings: AppSettings) async throws -> String {
        try enforceMonthlyBudgetCapIfNeeded(settings: settings)
        let apiKey = settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "https://api.openai.com/v1/audio/transcriptions") else {
            throw NSError(domain: "Wipa.OpenAI", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid OpenAI URL"])
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 120

        let audioData = try Data(contentsOf: audioURL)
        var data = Data()

        func appendField(name: String, value: String) {
            data.append("--\(boundary)\r\n".data(using: .utf8)!)
            data.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            data.append("\(value)\r\n".data(using: .utf8)!)
        }

        appendField(name: "model", value: "whisper-1")
        if language == .thai { appendField(name: "language", value: "th") }
        if language == .english { appendField(name: "language", value: "en") }

        data.append("--\(boundary)\r\n".data(using: .utf8)!)
        data.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        data.append("Content-Type: \(mimeTypeForURL(audioURL))\r\n\r\n".data(using: .utf8)!)
        data.append(audioData)
        data.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = data

        let start = Date()
        let audioSecs = await AIUsageTracker.audioDurationSeconds(for: audioURL)
        let (respData, response) = try await URLSession.shared.data(for: request)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errBody = String(data: respData, encoding: .utf8) ?? "Unknown error"
            AIUsageTracker.shared.record(feature: .asrTranscription, provider: "openai", model: "whisper-1", billingMode: .apiMetered, audioSeconds: audioSecs, latencyMs: latency, status: .failed, errorMessage: String(errBody.prefix(200)))
            throw NSError(domain: "Wipa.OpenAI", code: 2, userInfo: [NSLocalizedDescriptionKey: "OpenAI Whisper error: \(errBody)"])
        }

        if let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
           let text = obj["text"] as? String {
            AIUsageTracker.shared.record(feature: .asrTranscription, provider: "openai", model: "whisper-1", billingMode: .apiMetered, audioSeconds: audioSecs, latencyMs: latency, status: .success)
            return text
        }
        throw NSError(domain: "Wipa.OpenAI", code: 3, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก Whisper ได้"])
    }

    private func callOpenAIChat(system: String, user: String, settings: AppSettings) async throws -> String {
        try enforceMonthlyBudgetCapIfNeeded(settings: settings)
        let apiKey = settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = settings.openAIModel.isEmpty ? "gpt-4o-mini" : settings.openAIModel
        guard let url = URL(string: "https://api.openai.com/v1/chat/completions") else {
            throw NSError(domain: "Wipa.OpenAI", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid OpenAI URL"])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 120

        let maxTokensKey = Self.openAIMaxTokensKey(for: model)
        var body: [String: Any] = [
            "model": model,
            maxTokensKey: Self.defaultMaxOutputTokens,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ]
        ]
        if maxTokensKey == "max_tokens" {
            body["temperature"] = 0.2
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let start = Date()
        let (data, response) = try await URLSession.shared.data(for: request)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            AIUsageTracker.shared.record(provider: "openai", model: model, billingMode: .apiMetered, latencyMs: latency, status: .failed, errorMessage: String(errBody.prefix(200)))
            throw NSError(domain: "Wipa.OpenAI", code: 2, userInfo: [NSLocalizedDescriptionKey: "OpenAI Chat error: \(errBody)"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw NSError(domain: "Wipa.OpenAI", code: 3, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก OpenAI ได้"])
        }

        let extracted = AIUsageTracker.extractOpenAIUsage(from: json)
        AIUsageTracker.shared.record(
            provider: "openai",
            model: model,
            billingMode: .apiMetered,
            inputTokens: extracted?.inputTokens ?? AIUsageTracker.estimateTokens(for: system + user),
            outputTokens: extracted?.outputTokens ?? AIUsageTracker.estimateTokens(for: content),
            cachedInputTokens: extracted?.cachedInputTokens ?? 0,
            latencyMs: latency,
            status: .success,
            isEstimated: extracted == nil
        )

        return content
    }

    // MARK: - OpenAI-Compatible REST API (Custom Base URL)

    private func callOpenAICompatibleChat(
        baseURL: String,
        apiKey: String,
        model: String,
        system: String,
        user: String
    ) async throws -> String {
        var cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleanBase.hasSuffix("/") { cleanBase.removeLast() }
        let endpoint: String
        if cleanBase.hasSuffix("/chat/completions") {
            endpoint = cleanBase
        } else if cleanBase.hasSuffix("/v1") {
            endpoint = "\(cleanBase)/chat/completions"
        } else {
            endpoint = "\(cleanBase)/v1/chat/completions"
        }

        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "Wipa.OpenAICompat", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid OpenAI-Compatible Base URL: \(baseURL)"])
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 180

        let body: [String: Any] = [
            "model": model.trimmingCharacters(in: .whitespacesAndNewlines),
            "temperature": 0.2,
            "max_tokens": Self.defaultMaxOutputTokens,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let start = Date()
        let resolvedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let billing: AIBillingMode = isLocalHostURL(cleanBase) ? .localFree : .apiMetered
        try enforceMonthlyBudgetCapIfNeeded(settings: WipaStore.shared.settings, isLocalEndpoint: billing == .localFree)
        let (data, response) = try await URLSession.shared.data(for: request)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            AIUsageTracker.shared.record(provider: "openai_compatible", model: resolvedModel, billingMode: billing, latencyMs: latency, status: .failed, errorMessage: String(errBody.prefix(200)))
            throw NSError(domain: "Wipa.OpenAICompat", code: 2, userInfo: [NSLocalizedDescriptionKey: "OpenAI-Compatible API error: \(String(errBody.prefix(400)))"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw NSError(domain: "Wipa.OpenAICompat", code: 3, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก OpenAI-Compatible API ได้"])
        }

        let extracted = AIUsageTracker.extractOpenAIUsage(from: json)
        AIUsageTracker.shared.record(
            provider: "openai_compatible",
            model: resolvedModel,
            billingMode: billing,
            inputTokens: extracted?.inputTokens ?? AIUsageTracker.estimateTokens(for: system + user),
            outputTokens: extracted?.outputTokens ?? AIUsageTracker.estimateTokens(for: content),
            cachedInputTokens: extracted?.cachedInputTokens ?? 0,
            latencyMs: latency,
            status: .success,
            isEstimated: extracted == nil
        )

        return content
    }

    // MARK: - Anthropic / Anthropic-Compatible Messages API

    private func callAnthropicMessages(
        baseURL: String,
        apiKey: String,
        model: String,
        system: String,
        user: String
    ) async throws -> String {
        var cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleanBase.hasSuffix("/") { cleanBase.removeLast() }
        let endpoint: String
        if cleanBase.hasSuffix("/v1/messages") || cleanBase.hasSuffix("/messages") {
            endpoint = cleanBase
        } else if cleanBase.hasSuffix("/v1") {
            endpoint = "\(cleanBase)/messages"
        } else {
            endpoint = "\(cleanBase)/v1/messages"
        }

        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "Wipa.Anthropic", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid Anthropic Base URL: \(baseURL)"])
        }
        try enforceMonthlyBudgetCapIfNeeded(settings: WipaStore.shared.settings, isLocalEndpoint: isLocalHostURL(cleanBase))

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            request.setValue(trimmedKey, forHTTPHeaderField: "x-api-key")
        }
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 180

        var body: [String: Any] = [
            "model": model.trimmingCharacters(in: .whitespacesAndNewlines),
            "max_tokens": 8192,
            "temperature": 0.2,
            "messages": [
                ["role": "user", "content": user]
            ]
        ]
        if !system.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["system"] = system
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let start = Date()
        let resolvedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let providerKey = cleanBase.lowercased().contains("anthropic.com") ? "claude_api" : "anthropic_compatible"
        let billing: AIBillingMode = isLocalHostURL(cleanBase) ? .localFree : .apiMetered
        let (data, response) = try await URLSession.shared.data(for: request)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            AIUsageTracker.shared.record(provider: providerKey, model: resolvedModel, billingMode: billing, latencyMs: latency, status: .failed, errorMessage: String(errBody.prefix(200)))
            throw NSError(domain: "Wipa.Anthropic", code: 2, userInfo: [NSLocalizedDescriptionKey: "Anthropic API error: \(String(errBody.prefix(400)))"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let contentBlocks = json["content"] as? [[String: Any]] else {
            throw NSError(domain: "Wipa.Anthropic", code: 3, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก Anthropic API ได้"])
        }

        let text = contentBlocks.compactMap { block -> String? in
            if (block["type"] as? String) == "text" {
                return block["text"] as? String
            }
            return nil
        }.joined(separator: "\n")

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "Wipa.Anthropic", code: 4, userInfo: [NSLocalizedDescriptionKey: "Anthropic API ไม่ได้ส่งข้อความตอบกลับ"])
        }

        let extracted = AIUsageTracker.extractAnthropicUsage(from: json)
        AIUsageTracker.shared.record(
            provider: providerKey,
            model: resolvedModel,
            billingMode: billing,
            inputTokens: extracted?.inputTokens ?? AIUsageTracker.estimateTokens(for: system + user),
            outputTokens: extracted?.outputTokens ?? AIUsageTracker.estimateTokens(for: text),
            cachedInputTokens: extracted?.cachedInputTokens ?? 0,
            cacheCreationInputTokens: extracted?.cacheCreationInputTokens ?? 0,
            latencyMs: latency,
            status: .success,
            isEstimated: extracted == nil
        )
        return text
    }

    // MARK: - Local / Deterministic Fallback Engines

    func cleanDictationLocally(_ raw: String, style: DictationStyle) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let fillers = ["เอ่อ ", "อ่า ", "อืม ", "แบบว่า ", "คือว่า ", "เอ่อ", "อ่า", "um ", "uh ", "uhh ", "umm "]
        for filler in fillers {
            text = text.replacingOccurrences(of: filler, with: "", options: [.caseInsensitive])
        }
        while text.contains("  ") {
            text = text.replacingOccurrences(of: "  ", with: " ")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if style == .bulletPoints {
            let parts = text
                .components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if parts.count > 1 {
                return parts.map { "• \($0)" }.joined(separator: "\n")
            }
        }
        return text
    }

    private func buildLocalMeetingAnalysis(
        transcript: String,
        existingSegments: [TranscriptSegment] = [],
        title: String,
        template: SummaryTemplate,
        highlights: [TimeInterval]
    ) -> MeetingAnalysisResult {
        let sentences = transcript
            .components(separatedBy: CharacterSet(charactersIn: "\n.!?"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let segments: [TranscriptSegment]
        if !existingSegments.isEmpty {
            segments = existingSegments
        } else {
            segments = sentences.isEmpty
                ? [TranscriptSegment(speaker: "Speaker 1", timestamp: "00:00", text: transcript)]
                : sentences.enumerated().map { idx, line in
                    TranscriptSegment(
                        speaker: "Speaker 1",
                        timestamp: formatTimestamp(TimeInterval(idx * 10)),
                        text: line,
                        isHighlighted: !highlights.isEmpty && idx == 0
                    )
                }
        }

        let actionKeywords = ["ต้อง", "จะทำ", "ส่ง", "นัด", "ติดตาม", "todo", "action", "follow up", "deadline", "สร้าง", "เช็ค"]
        let actionItems = sentences
            .filter { line in actionKeywords.contains(where: { line.localizedCaseInsensitiveContains($0) }) }
            .prefix(6)
            .map { ActionItem(title: $0) }

        let keyPoints = Array(sentences.prefix(5))
        let overview = sentences.prefix(3).joined(separator: " ")

        let mindMap = MindMapNode(
            title: title,
            children: [
                MindMapNode(title: "ประเด็นหลัก", children: keyPoints.prefix(3).map { MindMapNode(title: String($0.prefix(48))) }),
                MindMapNode(title: "Action Items", children: actionItems.isEmpty
                    ? [MindMapNode(title: "ยังไม่มีงานที่ระบุชัดเจน")]
                    : actionItems.prefix(3).map { MindMapNode(title: String($0.title.prefix(48))) })
            ]
        )

        let summary = MeetingSummary(
            overview: overview.isEmpty ? "ถอดเสียงเรียบร้อย (โหมด Local — เพิ่ม Gemini หรือ OpenAI API Key ในหน้าตั้งค่าเพื่อสรุปเชิงลึกและแยกผู้พูดอัตโนมัติ)" : overview,
            keyPoints: keyPoints.isEmpty ? [transcript] : keyPoints,
            decisions: [],
            actionItems: Array(actionItems),
            mindMap: mindMap,
            templateUsed: template
        )

        return MeetingAnalysisResult(segments: segments, fullText: transcript, summary: summary)
    }

    private func answerMeetingLocally(question: String, meeting: MeetingRecording) -> String {
        let tokens = question
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }

        let matches = meeting.transcript.filter { seg in
            tokens.contains { seg.text.lowercased().contains($0) }
        }

        if !matches.isEmpty {
            let excerpts = matches.prefix(3).map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
            return "พบช่วงที่เกี่ยวข้องในบันทึกการประชุมนี้:\n\(excerpts)"
        }

        if let overview = meeting.summary?.overview, !overview.isEmpty {
            return "สรุปภาพรวมของประชุม \"\(meeting.title)\":\n\(overview)\n\n(เคล็ดลับ: เพิ่ม Gemini API Key ในหน้าตั้งค่าเพื่อถาม-ตอบเชิงลึกแบบ AI เต็มรูปแบบ)"
        }
        return "ยังไม่พบคำที่ตรงกันในบันทึกการประชุมนี้ครับ"
    }

    private func planAgentLocally(command: String) -> AgentPlanningResult {
        let lower = command.lowercased()
        var actions: [AgentActionPlan] = []

        if lower.contains("นัด") || lower.contains("ประชุม") || lower.contains("calendar") || lower.contains("meeting") {
            let offset = lower.contains("พรุ่งนี้") || lower.contains("tomorrow") ? "1" : "0"
            actions.append(
                AgentActionPlan(
                    tool: .calendarEvent,
                    title: "สร้างนัดหมายใน Apple Calendar",
                    summary: "สร้างนัดหมาย: \(command)",
                    parameters: [
                        "title": command,
                        "dateOffsetDays": offset,
                        "hour": "10",
                        "minute": "0",
                        "durationMinutes": "60",
                        "notes": "สร้างโดย Wipa AI Agent"
                    ],
                    requiresConfirmation: true
                )
            )
        }

        if lower.contains("อีเมล") || lower.contains("เมล") || lower.contains("email") || lower.contains("mail") {
            actions.append(
                AgentActionPlan(
                    tool: .draftEmail,
                    title: "เปิดร่างอีเมลใน Apple Mail",
                    summary: "สร้างร่างอีเมลจากคำสั่งเสียง",
                    parameters: [
                        "to": "",
                        "subject": "Draft from Wipa",
                        "body": command
                    ],
                    requiresConfirmation: true
                )
            )
        }

        if lower.contains("โน้ต") || lower.contains("บันทึกไฟล์") || lower.contains("note") || lower.contains("markdown") {
            actions.append(
                AgentActionPlan(
                    tool: .saveNote,
                    title: "บันทึกไฟล์โน้ต Markdown",
                    summary: "บันทึกข้อความลงโฟลเดอร์ WipaNotes",
                    parameters: [
                        "filename": "note-\(Int(Date().timeIntervalSince1970)).md",
                        "content": "# Wipa Note\n\n\(command)\n"
                    ],
                    requiresConfirmation: false
                )
            )
        }

        if lower.contains("เตือน") || lower.contains("reminder") {
            actions.append(
                AgentActionPlan(
                    tool: .appleReminder,
                    title: "เพิ่มใน Apple Reminders",
                    summary: "สร้างรายการเตือนความจำ: \(command)",
                    parameters: [
                        "title": command,
                        "notes": "สร้างจาก Wipa AI Agent"
                    ],
                    requiresConfirmation: false
                )
            )
        }

        if lower.contains("webhook") || lower.contains("n8n") || lower.contains("ส่งต่อ") {
            actions.append(
                AgentActionPlan(
                    tool: .triggerWebhook,
                    title: "ส่งข้อมูลไปยัง Webhook",
                    summary: "ยิง Webhook พร้อมคำสั่งของคุณ",
                    parameters: [
                        "event": "wipa_voice_command",
                        "payload": command
                    ],
                    requiresConfirmation: true
                )
            )
        }

        if actions.isEmpty {
            actions.append(
                AgentActionPlan(
                    tool: .createTask,
                    title: "สร้างงานใหม่ใน Wipa",
                    summary: "บันทึกงาน: \(command)",
                    parameters: [
                        "title": command,
                        "details": "สร้างจากคำสั่งเสียง (Local Mode)",
                        "dueDate": "",
                        "priority": lower.contains("ด่วน") || lower.contains("urgent") ? "high" : "medium"
                    ],
                    requiresConfirmation: false
                )
            )
        }

        let reply = "เตรียมแผนงานจากคำสั่งของคุณเรียบร้อยแล้ว (\(actions.count) รายการ) — หากต้องการให้ AI คิดแผนหลายขั้นตอนและร่างเนื้อหาอัตโนมัติ แนะนำเชื่อม Gemini API ในหน้าตั้งค่าครับ"
        return AgentPlanningResult(reply: reply, actions: actions)
    }

    // MARK: - JSON Parsers

    private func parseMeetingJSON(
        _ rawJSON: String,
        fallbackTranscript: String,
        fallbackSegments: [TranscriptSegment] = [],
        template: SummaryTemplate,
        title: String
    ) -> MeetingAnalysisResult {
        let cleaned = stripJSONFences(rawJSON)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return buildLocalMeetingAnalysis(
                transcript: fallbackTranscript.isEmpty ? rawJSON : fallbackTranscript,
                existingSegments: fallbackSegments,
                title: title,
                template: template,
                highlights: []
            )
        }

        let rawSegments = obj["segments"] as? [[String: Any]] ?? []
        let parsedSegments: [TranscriptSegment] = rawSegments.map { item in
            TranscriptSegment(
                speaker: item["speaker"] as? String ?? "Speaker",
                timestamp: item["timestamp"] as? String ?? "00:00",
                text: item["text"] as? String ?? "",
                isHighlighted: item["isHighlighted"] as? Bool ?? false
            )
        }.filter { !$0.text.isEmpty }

        let speakerNames = obj["speakerNames"] as? [String: String] ?? [:]
        let baseSegments = parsedSegments.isEmpty ? fallbackSegments : parsedSegments
        let segments: [TranscriptSegment] = speakerNames.isEmpty ? baseSegments : baseSegments.map { seg in
            guard let mapped = speakerNames[seg.speaker]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !mapped.isEmpty,
                  mapped.count <= 48,
                  !mapped.contains(", "),
                  !mapped.localizedCaseInsensitiveContains(" and "),
                  !mapped.contains(" & "),
                  !mapped.contains(" และ "),
                  mapped != seg.speaker,
                  !seg.speaker.contains(mapped) else {
                return seg
            }
            return TranscriptSegment(
                id: seg.id,
                speaker: "\(seg.speaker) (\(mapped))",
                timestamp: seg.timestamp,
                text: seg.text,
                isHighlighted: seg.isHighlighted,
                translatedText: seg.translatedText
            )
        }

        let fullText = segments.isEmpty
            ? fallbackTranscript
            : segments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")

        let rawActions = obj["actionItems"] as? [[String: Any]] ?? []
        let actionItems: [ActionItem] = rawActions.map { item in
            ActionItem(
                title: item["title"] as? String ?? "",
                owner: item["owner"] as? String ?? "",
                dueDate: item["dueDate"] as? String ?? ""
            )
        }.filter { !$0.title.isEmpty }

        let mindMapObj = obj["mindMap"] as? [String: Any]
        let mindMap = parseMindMapNode(mindMapObj) ?? MindMapNode(title: title, children: [])

        let summary = MeetingSummary(
            overview: obj["overview"] as? String ?? "",
            keyPoints: obj["keyPoints"] as? [String] ?? [],
            decisions: obj["decisions"] as? [String] ?? [],
            actionItems: actionItems,
            mindMap: mindMap,
            templateUsed: template
        )

        let rawSuggestedTitle = (obj["suggestedTitle"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackMindMapTitle: String? = {
            let mt = mindMap.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !mt.isEmpty, mt != title, mt.lowercased() != "main topic", mt.count >= 4 else { return nil }
            return mt
        }()
        let resolvedSuggestedTitle = (rawSuggestedTitle?.isEmpty == false ? rawSuggestedTitle : fallbackMindMapTitle)

        return MeetingAnalysisResult(
            segments: segments,
            fullText: fullText,
            summary: summary,
            suggestedTitle: resolvedSuggestedTitle
        )
    }

    private func parseMindMapNode(_ dict: [String: Any]?) -> MindMapNode? {
        guard let dict, let title = dict["title"] as? String else { return nil }
        let rawChildren = dict["children"] as? [[String: Any]] ?? []
        let children = rawChildren.compactMap { parseMindMapNode($0) }
        return MindMapNode(title: title, children: children)
    }

    private func parseAgentJSON(_ rawJSON: String, fallbackCommand: String) -> AgentPlanningResult {
        let cleaned = stripJSONFences(rawJSON)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return AgentPlanningResult(reply: rawJSON, actions: [])
        }

        let reply = obj["reply"] as? String ?? "ดำเนินการวางแผนเรียบร้อยครับ"
        let rawActions = obj["actions"] as? [[String: Any]] ?? []
        let actions: [AgentActionPlan] = rawActions.compactMap { item in
            guard let toolRaw = item["tool"] as? String,
                  let tool = AgentToolType(rawValue: toolRaw) else { return nil }
            let rawParams = item["parameters"] as? [String: Any] ?? [:]
            var stringParams: [String: String] = [:]
            for (k, v) in rawParams {
                stringParams[k] = "\(v)"
            }
            return AgentActionPlan(
                tool: tool,
                title: item["title"] as? String ?? tool.displayName,
                summary: item["summary"] as? String ?? fallbackCommand,
                parameters: stringParams,
                requiresConfirmation: item["requiresConfirmation"] as? Bool ?? false
            )
        }

        return AgentPlanningResult(reply: reply, actions: actions)
    }

    private func stripJSONFences(_ text: String) -> String {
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

    private func mimeTypeForURL(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "ogg": return "audio/ogg"
        case "flac": return "audio/flac"
        case "caf": return "audio/x-caf"
        default: return "audio/mp4"
        }
    }

    private func formatTimestamp(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
