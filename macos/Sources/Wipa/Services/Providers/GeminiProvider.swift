import Foundation

extension AIService {
    // MARK: - Gemini REST API

    func geminiDictation(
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

    func callGeminiAudio(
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

    func callGeminiText(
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
}
