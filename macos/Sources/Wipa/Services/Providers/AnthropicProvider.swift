import Foundation

extension AIService {
    // MARK: - Anthropic / Anthropic-Compatible Messages API

    func callAnthropicMessages(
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
}
