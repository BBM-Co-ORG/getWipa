import Foundation

// MARK: - Canonical AI Usage & Cost Models (matches shared/schemas/usage-event.schema.json)

enum AIFeatureType: String, Codable, CaseIterable, Identifiable, Sendable {
    case quickDictate = "quick_dictate"
    case voiceEdit = "voice_edit"
    case translate = "translate"
    case liveTranslate = "live_translate"
    case meetingSummary = "meeting_summary"
    case meetingTranscriptTranslate = "meeting_transcript_translate"
    case askWipa = "ask_wipa"
    case slideOCR = "slide_ocr"
    case asrTranscription = "asr_transcription"
    case assistant = "assistant"
    case connectionTest = "connection_test"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .quickDictate: return L10n.t("พิมพ์ด้วยเสียง (Dictation)", "Quick Dictate")
        case .voiceEdit: return L10n.t("แก้ไขข้อความด้วยเสียง", "Voice Edit")
        case .translate: return L10n.t("แปลภาษา", "Translate")
        case .liveTranslate: return L10n.t("แปลซับไตเติลสด", "Live Subtitle Translate")
        case .meetingSummary: return L10n.t("สรุปประชุม & Mind Map", "Meeting Summary")
        case .meetingTranscriptTranslate: return L10n.t("แปลเทปประชุม", "Transcript Translate")
        case .askWipa: return L10n.t("ถามวิภา (Ask Wipa)", "Ask Wipa")
        case .slideOCR: return L10n.t("อ่านสไลด์ (Slide OCR)", "Slide OCR")
        case .asrTranscription: return L10n.t("ถอดเสียง (ASR)", "Speech (ASR)")
        case .assistant: return L10n.t("ผู้ช่วยวิภา (Assistant)", "Wipa Assistant")
        case .connectionTest: return L10n.t("ทดสอบการเชื่อมต่อ", "Connection Test")
        }
    }

    var icon: String {
        switch self {
        case .quickDictate: return "mic.fill"
        case .voiceEdit: return "wand.and.stars"
        case .translate, .liveTranslate, .meetingTranscriptTranslate: return "character.book.closed"
        case .meetingSummary: return "doc.text.fill"
        case .askWipa: return "bubble.left.and.bubble.right.fill"
        case .slideOCR: return "rectangle.on.rectangle"
        case .asrTranscription: return "waveform"
        case .assistant: return "sparkles"
        case .connectionTest: return "checkmark.shield"
        }
    }
}

enum AIBillingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case apiMetered = "api_metered"
    case localFree = "local_free"
    case cliSubscription = "cli_subscription"

    var id: String { rawValue }

    var badgeText: String {
        switch self {
        case .apiMetered: return "API"
        case .localFree: return L10n.t("Local ฟรี", "Local Free")
        case .cliSubscription: return L10n.t("แพ็กเกจ CLI", "CLI Plan")
        }
    }

    static func infer(for provider: String) -> AIBillingMode {
        let p = provider.lowercased()
        if p.hasSuffix("_cli") {
            return .cliSubscription
        }
        if p == "openthai"
            || p == "openthai_asr"
            || p == "openthai_ocr"
            || p == "local_whisper"
            || p == "apple_speech"
            || p == "apple_vision"
            || p == "apple_translation"
            || p == "on_device" {
            return .localFree
        }
        return .apiMetered
    }
}

enum AIUsageStatus: String, Codable, Sendable {
    case success
    case failed
}

struct AIUsageEvent: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var platform: String = "macos"
    var feature: AIFeatureType
    var provider: String
    var model: String
    var billingMode: AIBillingMode
    var inputTokens: Int
    var outputTokens: Int
    var cachedInputTokens: Int
    var audioSeconds: Double
    var imageCount: Int
    var estimatedCostUSD: Double
    var estimatedSavingsUSD: Double
    var latencyMs: Int
    var status: AIUsageStatus
    var meetingID: UUID?
    var isEstimated: Bool
    var errorMessage: String?

    var totalTokens: Int {
        inputTokens + outputTokens
    }
}

// MARK: - Pricing Catalog (matches shared/pricing/pricing.json)

struct LocalBaselinePricing: Codable, Equatable, Sendable {
    var llmInputPer1MUSD: Double
    var llmOutputPer1MUSD: Double
    var asrPerMinuteUSD: Double
    var ocrPerImageUSD: Double

    static let fallback = LocalBaselinePricing(
        llmInputPer1MUSD: 0.30,
        llmOutputPer1MUSD: 2.50,
        asrPerMinuteUSD: 0.006,
        ocrPerImageUSD: 0.0015
    )
}

struct ModelPriceEntry: Codable, Equatable, Sendable {
    var provider: String
    var modelPattern: String
    var inputPer1MUSD: Double = 0
    var outputPer1MUSD: Double = 0
    var cachedInputPer1MUSD: Double = 0
    var audioInputPer1MUSD: Double = 0
    var cacheCreationMultiplier: Double = 1.0
    var audioPerMinuteUSD: Double = 0
    var imagePerUnitUSD: Double = 0

    enum CodingKeys: String, CodingKey {
        case provider, modelPattern, inputPer1MUSD, outputPer1MUSD, cachedInputPer1MUSD, audioInputPer1MUSD, cacheCreationMultiplier, audioPerMinuteUSD, imagePerUnitUSD
    }

    init(
        provider: String,
        modelPattern: String,
        inputPer1MUSD: Double = 0,
        outputPer1MUSD: Double = 0,
        cachedInputPer1MUSD: Double = 0,
        audioInputPer1MUSD: Double = 0,
        cacheCreationMultiplier: Double = 1.0,
        audioPerMinuteUSD: Double = 0,
        imagePerUnitUSD: Double = 0
    ) {
        self.provider = provider
        self.modelPattern = modelPattern
        self.inputPer1MUSD = inputPer1MUSD
        self.outputPer1MUSD = outputPer1MUSD
        self.cachedInputPer1MUSD = cachedInputPer1MUSD
        self.audioInputPer1MUSD = audioInputPer1MUSD
        self.cacheCreationMultiplier = cacheCreationMultiplier
        self.audioPerMinuteUSD = audioPerMinuteUSD
        self.imagePerUnitUSD = imagePerUnitUSD
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decode(String.self, forKey: .provider)
        modelPattern = try c.decode(String.self, forKey: .modelPattern)
        inputPer1MUSD = try c.decodeIfPresent(Double.self, forKey: .inputPer1MUSD) ?? 0
        outputPer1MUSD = try c.decodeIfPresent(Double.self, forKey: .outputPer1MUSD) ?? 0
        cachedInputPer1MUSD = try c.decodeIfPresent(Double.self, forKey: .cachedInputPer1MUSD) ?? 0
        audioInputPer1MUSD = try c.decodeIfPresent(Double.self, forKey: .audioInputPer1MUSD) ?? 0
        cacheCreationMultiplier = try c.decodeIfPresent(Double.self, forKey: .cacheCreationMultiplier) ?? 1.0
        audioPerMinuteUSD = try c.decodeIfPresent(Double.self, forKey: .audioPerMinuteUSD) ?? 0
        imagePerUnitUSD = try c.decodeIfPresent(Double.self, forKey: .imagePerUnitUSD) ?? 0
    }
}

struct PricingCatalog: Codable, Equatable, Sendable {
    var version: Int
    var updatedAt: String
    var usdToThb: Double
    var localBaseline: LocalBaselinePricing
    var models: [ModelPriceEntry]

    static let fallback = PricingCatalog(
        version: 1,
        updatedAt: "2026-12-19",
        usdToThb: 34.5,
        localBaseline: .fallback,
        models: [
            ModelPriceEntry(provider: "gemini", modelPattern: "gemini-2.5-flash-lite", inputPer1MUSD: 0.10, outputPer1MUSD: 0.40, cachedInputPer1MUSD: 0.025, audioInputPer1MUSD: 0.30, audioPerMinuteUSD: 0.002),
            ModelPriceEntry(provider: "gemini", modelPattern: "gemini-2.5-flash", inputPer1MUSD: 0.30, outputPer1MUSD: 2.50, cachedInputPer1MUSD: 0.075, audioInputPer1MUSD: 1.00, audioPerMinuteUSD: 0.003),
            ModelPriceEntry(provider: "gemini", modelPattern: "gemini-2.5-pro", inputPer1MUSD: 1.25, outputPer1MUSD: 10.00, cachedInputPer1MUSD: 0.3125, audioInputPer1MUSD: 1.25, audioPerMinuteUSD: 0.006),
            ModelPriceEntry(provider: "gemini", modelPattern: "*", inputPer1MUSD: 0.30, outputPer1MUSD: 2.50, cachedInputPer1MUSD: 0.075, audioInputPer1MUSD: 1.00, audioPerMinuteUSD: 0.003),
            ModelPriceEntry(provider: "claude_api", modelPattern: "claude-opus-4", inputPer1MUSD: 15.0, outputPer1MUSD: 75.0, cachedInputPer1MUSD: 1.5, cacheCreationMultiplier: 1.25),
            ModelPriceEntry(provider: "claude_api", modelPattern: "claude-sonnet-4", inputPer1MUSD: 3.0, outputPer1MUSD: 15.0, cachedInputPer1MUSD: 0.3, cacheCreationMultiplier: 1.25),
            ModelPriceEntry(provider: "claude_api", modelPattern: "claude-haiku", inputPer1MUSD: 0.8, outputPer1MUSD: 4.0, cachedInputPer1MUSD: 0.08, cacheCreationMultiplier: 1.25),
            ModelPriceEntry(provider: "claude_api", modelPattern: "*", inputPer1MUSD: 3.0, outputPer1MUSD: 15.0, cachedInputPer1MUSD: 0.3, cacheCreationMultiplier: 1.25),
            ModelPriceEntry(provider: "openai", modelPattern: "whisper-1", audioPerMinuteUSD: 0.006),
            ModelPriceEntry(provider: "openai", modelPattern: "gpt-4o-mini", inputPer1MUSD: 0.15, outputPer1MUSD: 0.60, cachedInputPer1MUSD: 0.075),
            ModelPriceEntry(provider: "openai", modelPattern: "gpt-4o", inputPer1MUSD: 2.50, outputPer1MUSD: 10.00, cachedInputPer1MUSD: 1.25),
            ModelPriceEntry(provider: "openai", modelPattern: "*", inputPer1MUSD: 0.50, outputPer1MUSD: 2.00, cachedInputPer1MUSD: 0.125, audioPerMinuteUSD: 0.006),
            ModelPriceEntry(provider: "openai_compatible", modelPattern: "*", inputPer1MUSD: 0.50, outputPer1MUSD: 2.00, cachedInputPer1MUSD: 0.125),
            ModelPriceEntry(provider: "anthropic_compatible", modelPattern: "*", inputPer1MUSD: 3.00, outputPer1MUSD: 15.00, cachedInputPer1MUSD: 0.30, cacheCreationMultiplier: 1.25),
            ModelPriceEntry(provider: "openthai", modelPattern: "*", inputPer1MUSD: 0.50, outputPer1MUSD: 2.00, cachedInputPer1MUSD: 0.125),
            ModelPriceEntry(provider: "openthai_ocr", modelPattern: "*", inputPer1MUSD: 0.50, outputPer1MUSD: 2.00, cachedInputPer1MUSD: 0.125, imagePerUnitUSD: 0.0015)
        ]
    )

    /// Finds the most specific pricing entry for (provider, model).
    /// Matches exact name first, then longest prefix/substring match, then wildcard `*`.
    func priceEntry(provider: String, model: String) -> ModelPriceEntry? {
        let p = provider.lowercased()
        let m = model.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = models.filter { $0.provider.lowercased() == p }
        guard !candidates.isEmpty else { return nil }

        if let exact = candidates.first(where: { $0.modelPattern.lowercased() == m }) {
            return exact
        }
        let nonWildcard = candidates
            .filter { $0.modelPattern != "*" }
            .sorted { $0.modelPattern.count > $1.modelPattern.count }
        if let prefixMatch = nonWildcard.first(where: { m.hasPrefix($0.modelPattern.lowercased()) }) {
            return prefixMatch
        }
        if let containsMatch = nonWildcard.first(where: { m.contains($0.modelPattern.lowercased()) }) {
            return containsMatch
        }
        return candidates.first(where: { $0.modelPattern == "*" })
    }

    /// Calculates (estimatedCostUSD, estimatedSavingsUSD) for an event.
    func calculateCostAndSavings(
        provider: String,
        model: String,
        billingMode: AIBillingMode,
        inputTokens: Int,
        outputTokens: Int,
        cachedInputTokens: Int,
        audioSeconds: Double,
        imageCount: Int,
        audioInputTokens: Int = 0,
        cacheCreationInputTokens: Int = 0
    ) -> (costUSD: Double, savingsUSD: Double) {
        let safeInput = max(0, inputTokens)
        let safeOutput = max(0, outputTokens)
        let safeCached = min(max(0, cachedInputTokens), safeInput)
        let safeCacheCreate = min(max(0, cacheCreationInputTokens), max(0, safeInput - safeCached))
        let uncachedInput = max(0, safeInput - safeCached - safeCacheCreate)
        let safeAudioMin = max(0, audioSeconds) / 60.0
        let safeImages = max(0, imageCount)

        switch billingMode {
        case .cliSubscription:
            return (0.0, 0.0)

        case .localFree:
            let tokenSavings = (Double(safeInput) / 1_000_000.0) * localBaseline.llmInputPer1MUSD
                + (Double(safeOutput) / 1_000_000.0) * localBaseline.llmOutputPer1MUSD
            let audioSavings = safeAudioMin * localBaseline.asrPerMinuteUSD
            let ocrSavings = (safeInput == 0 && safeOutput == 0) ? Double(safeImages) * localBaseline.ocrPerImageUSD : 0.0
            return (0.0, max(0.0, tokenSavings + audioSavings + ocrSavings))

        case .apiMetered:
            guard let entry = priceEntry(provider: provider, model: model) else {
                return (0.0, 0.0)
            }
            let inferredAudioTokens = audioInputTokens > 0
                ? audioInputTokens
                : (entry.audioInputPer1MUSD > 0 && audioSeconds > 0 && uncachedInput > 0 ? Int(ceil(audioSeconds * 32.0)) : 0)
            let safeAudioInput = min(max(0, inferredAudioTokens), uncachedInput)
            let textInput = max(0, uncachedInput - safeAudioInput)
            let audioInputRate = entry.audioInputPer1MUSD > 0 ? entry.audioInputPer1MUSD : entry.inputPer1MUSD
            let cacheCreateMult = entry.cacheCreationMultiplier > 0 ? entry.cacheCreationMultiplier : 1.0

            let textInputCost = (Double(textInput) / 1_000_000.0) * entry.inputPer1MUSD
            let audioInputCost = (Double(safeAudioInput) / 1_000_000.0) * audioInputRate
            let cachedCost = (Double(safeCached) / 1_000_000.0) * entry.cachedInputPer1MUSD
            let cacheCreateCost = (Double(safeCacheCreate) / 1_000_000.0) * entry.inputPer1MUSD * cacheCreateMult
            let outputCost = (Double(safeOutput) / 1_000_000.0) * entry.outputPer1MUSD
            // Only charge per-minute audio when token counts aren't already billing the audio (e.g. Whisper)
            let audioCost = (safeInput == 0 && safeOutput == 0) ? safeAudioMin * entry.audioPerMinuteUSD : 0.0
            let imageCost = Double(safeImages) * entry.imagePerUnitUSD
            return (max(0.0, textInputCost + audioInputCost + cachedCost + cacheCreateCost + outputCost + audioCost + imageCost), 0.0)
        }
    }
}

// MARK: - Usage Aggregation & Filter Models

enum UsagePeriodFilter: String, CaseIterable, Identifiable {
    case today = "today"
    case last7Days = "7d"
    case thisMonth = "month"
    case allTime = "all"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return L10n.t("วันนี้", "Today")
        case .last7Days: return L10n.t("7 วัน", "7 Days")
        case .thisMonth: return L10n.t("เดือนนี้", "This Month")
        case .allTime: return L10n.t("ทั้งหมด", "All Time")
        }
    }

    func startDate(relativeTo now: Date = Date(), calendar: Calendar = .current) -> Date? {
        switch self {
        case .today:
            return calendar.startOfDay(for: now)
        case .last7Days:
            return calendar.date(byAdding: .day, value: -7, to: now)
        case .thisMonth:
            let comps = calendar.dateComponents([.year, .month], from: now)
            return calendar.date(from: comps)
        case .allTime:
            return nil
        }
    }
}

struct ProviderUsageRow: Identifiable, Equatable {
    var id: String { "\(provider)|\(model)|\(billingMode.rawValue)" }
    let provider: String
    let model: String
    let billingMode: AIBillingMode
    let calls: Int
    let inputTokens: Int
    let outputTokens: Int
    let audioSeconds: Double
    let imageCount: Int
    let costUSD: Double
    let savingsUSD: Double
}

struct FeatureUsageRow: Identifiable, Equatable {
    var id: String { feature.rawValue }
    let feature: AIFeatureType
    let calls: Int
    let totalTokens: Int
    let audioSeconds: Double
    let costUSD: Double
    let savingsUSD: Double
}

struct AIUsageSummary: Equatable {
    let totalCalls: Int
    let apiCalls: Int
    let localCalls: Int
    let cliCalls: Int
    let failedCalls: Int
    let totalInputTokens: Int
    let totalOutputTokens: Int
    let totalAudioSeconds: Double
    let totalImages: Int
    let totalCostUSD: Double
    let totalSavingsUSD: Double
    let byProvider: [ProviderUsageRow]
    let byFeature: [FeatureUsageRow]

    var totalTokens: Int { totalInputTokens + totalOutputTokens }

    static let empty = AIUsageSummary(
        totalCalls: 0, apiCalls: 0, localCalls: 0, cliCalls: 0, failedCalls: 0,
        totalInputTokens: 0, totalOutputTokens: 0, totalAudioSeconds: 0, totalImages: 0,
        totalCostUSD: 0, totalSavingsUSD: 0, byProvider: [], byFeature: []
    )
}
