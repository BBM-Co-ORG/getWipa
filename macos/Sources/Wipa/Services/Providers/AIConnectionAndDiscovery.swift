import Foundation

extension AIService {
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
}
