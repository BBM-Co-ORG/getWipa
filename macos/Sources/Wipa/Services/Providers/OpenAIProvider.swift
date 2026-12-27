import Foundation

extension AIService {
    // MARK: - OpenThai 2.0 OpenAI-Compatible LLM API (Ollama / vLLM / Custom Server)

    func callOpenThaiLLMChat(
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


    // MARK: - OpenAI REST API

    func openAIDictation(
        audioURL: URL,
        settings: AppSettings,
        dictionaryContext: String
    ) async throws -> DictationResult {
        let raw = try await callOpenAIWhisper(audioURL: audioURL, language: settings.language, settings: settings)
        let system = "You are Wipa's voice dictation editor. \(settings.dictationStyle.promptInstruction) \(dictionaryContext) Return ONLY the polished text."
        let polished = try await callOpenAIChat(system: system, user: raw, settings: settings).trimmingCharacters(in: .whitespacesAndNewlines)
        return DictationResult(rawText: raw, polishedText: polished, providerUsed: .openAI)
    }

    func callOpenAIWhisper(audioURL: URL, language: SpeechLanguage, settings: AppSettings) async throws -> String {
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

    func callOpenAIChat(system: String, user: String, settings: AppSettings) async throws -> String {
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

    func callOpenAICompatibleChat(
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
}
