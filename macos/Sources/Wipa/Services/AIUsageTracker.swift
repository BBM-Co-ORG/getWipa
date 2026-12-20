import Foundation
import AVFoundation
@preconcurrency import UserNotifications

// MARK: - Task-Local Context for Zero-Boilerplate Metering Propagation

struct AIUsageContext: Sendable {
    var feature: AIFeatureType
    var meetingID: UUID?

    @TaskLocal static var current = AIUsageContext(feature: .quickDictate, meetingID: nil)
}

// MARK: - Extracted Token Usage from Provider Responses

struct ExtractedTokenUsage: Equatable, Sendable {
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cachedInputTokens: Int = 0
    var audioInputTokens: Int = 0
    var cacheCreationInputTokens: Int = 0
    var isEstimated: Bool = false
}

enum BudgetAlertLevel: Int, Equatable, Sendable {
    case warning80 = 80
    case exceeded100 = 100
}

struct BudgetAlertNotice: Equatable, Sendable {
    let level: BudgetAlertLevel
    let spentUSD: Double
    let budgetUSD: Double
    let percent: Int
}

// MARK: - Central Metering Wrapper & Usage Ledger

@MainActor
final class AIUsageTracker: ObservableObject {
    static let shared = AIUsageTracker()

    @Published private(set) var totalEventCount: Int = 0
    @Published private(set) var revision: Int = 0
    @Published private(set) var pricing: PricingCatalog = .fallback
    @Published var activeBudgetAlert: BudgetAlertNotice? = nil

    var hasEvents: Bool { totalEventCount > 0 }

    private let dbStore: AIUsageSQLiteStore
    private let pricingOverrideURL: URL

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let baseDir = appSupport.appendingPathComponent("Wipa", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)

        let dbURL = baseDir.appendingPathComponent("usage.db")
        let legacyJSONURL = baseDir.appendingPathComponent("usage_events.json")
        self.pricingOverrideURL = baseDir.appendingPathComponent("pricing_override.json")

        self.pricing = Self.loadPricingCatalog(overrideURL: pricingOverrideURL)
        self.dbStore = AIUsageSQLiteStore(databaseURL: dbURL)

        Self.migrateLegacyJSONIfNeeded(from: legacyJSONURL, into: dbStore)
        self.totalEventCount = dbStore.totalCount()
    }

    // MARK: - Static Parsers & Estimators (Pure & Testable)

    nonisolated static func extractGeminiUsage(from json: [String: Any]) -> ExtractedTokenUsage? {
        guard let meta = json["usageMetadata"] as? [String: Any] else { return nil }
        let prompt = meta["promptTokenCount"] as? Int ?? 0
        let candidates = meta["candidatesTokenCount"] as? Int ?? 0
        let thoughts = meta["thoughtsTokenCount"] as? Int ?? 0
        let cached = meta["cachedContentTokenCount"] as? Int ?? 0
        var audioTokens = 0
        if let details = meta["promptTokensDetails"] as? [[String: Any]] {
            for item in details {
                if let modality = item["modality"] as? String, modality.uppercased() == "AUDIO",
                   let count = item["tokenCount"] as? Int {
                    audioTokens += max(0, count)
                }
            }
        }
        guard prompt > 0 || candidates > 0 || thoughts > 0 else { return nil }
        return ExtractedTokenUsage(
            inputTokens: prompt,
            outputTokens: candidates + thoughts,
            cachedInputTokens: cached,
            audioInputTokens: audioTokens,
            isEstimated: false
        )
    }

    nonisolated static func extractOpenAIUsage(from json: [String: Any]) -> ExtractedTokenUsage? {
        guard let usage = json["usage"] as? [String: Any] else { return nil }
        let prompt = usage["prompt_tokens"] as? Int ?? 0
        let completion = usage["completion_tokens"] as? Int ?? 0
        var cached = 0
        if let details = usage["prompt_tokens_details"] as? [String: Any] {
            cached = details["cached_tokens"] as? Int ?? 0
        }
        guard prompt > 0 || completion > 0 else { return nil }
        return ExtractedTokenUsage(
            inputTokens: prompt,
            outputTokens: completion,
            cachedInputTokens: cached,
            isEstimated: false
        )
    }

    nonisolated static func extractAnthropicUsage(from json: [String: Any]) -> ExtractedTokenUsage? {
        guard let usage = json["usage"] as? [String: Any] else { return nil }
        let input = usage["input_tokens"] as? Int ?? 0
        let output = usage["output_tokens"] as? Int ?? 0
        let cacheRead = usage["cache_read_input_tokens"] as? Int ?? 0
        let cacheCreate = usage["cache_creation_input_tokens"] as? Int ?? 0
        guard input > 0 || output > 0 || cacheRead > 0 else { return nil }
        return ExtractedTokenUsage(
            inputTokens: input + cacheRead + cacheCreate,
            outputTokens: output,
            cachedInputTokens: cacheRead,
            cacheCreationInputTokens: cacheCreate,
            isEstimated: false
        )
    }

    /// Rough Thai/English token estimator (~3 chars per token for mixed Thai-EN text).
    nonisolated static func estimateTokens(for text: String) -> Int {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        guard count > 0 else { return 0 }
        return max(1, Int(ceil(Double(count) / 3.0)))
    }

    nonisolated static func estimateTextCallCostUSD(
        catalog: PricingCatalog,
        provider: String,
        model: String,
        billingMode: AIBillingMode,
        inputChars: Int,
        estimatedOutputTokens: Int
    ) -> Double {
        let inTok = max(0, Int(ceil(Double(max(0, inputChars)) / 3.0)))
        let outTok = max(0, estimatedOutputTokens)
        return catalog.calculateCostAndSavings(
            provider: provider,
            model: model,
            billingMode: billingMode,
            inputTokens: inTok,
            outputTokens: outTok,
            cachedInputTokens: 0,
            audioSeconds: 0,
            imageCount: 0
        ).costUSD
    }

    func estimateMeetingActionCostLabel(
        inputChars: Int,
        estimatedOutputTokens: Int = 1500,
        settings: AppSettings? = nil
    ) -> String {
        let resolvedSettings = settings ?? WipaStore.shared.settings
        let provider = AIService.shared.effectiveProvider(settings: resolvedSettings)
        let billingMode: AIBillingMode = {
            switch provider {
            case .onDevice:
                return .localFree
            case .claudeCLI, .codexCLI, .agyCLI, .thClawsCLI:
                return .cliSubscription
            default:
                return AIService.isPaidCloudProvider(provider, settings: resolvedSettings) ? .apiMetered : .localFree
            }
        }()

        switch billingMode {
        case .localFree:
            return L10n.t("Local ฟรี", "Local Free")
        case .cliSubscription:
            return L10n.t("แพ็กเกจ CLI", "CLI Plan")
        case .apiMetered:
            let model = resolvedSettings.defaultModel(for: provider)
            let usd = Self.estimateTextCallCostUSD(
                catalog: pricing,
                provider: provider.rawValue,
                model: model,
                billingMode: .apiMetered,
                inputChars: inputChars,
                estimatedOutputTokens: estimatedOutputTokens
            )
            return "~\(formatCurrency(usd))"
        }
    }

    nonisolated static func audioDurationSeconds(for url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        if let duration = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(duration)
            if secs.isFinite && secs > 0 {
                return secs
            }
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber {
            // Rough fallback (~16 KB/sec for compressed m4a/mp3)
            return max(1.0, size.doubleValue / 16_000.0)
        }
        return 0
    }

    // MARK: - Record Usage

    func record(
        feature: AIFeatureType? = nil,
        meetingID: UUID? = nil,
        provider: String,
        model: String,
        billingMode: AIBillingMode? = nil,
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        cachedInputTokens: Int = 0,
        audioInputTokens: Int = 0,
        cacheCreationInputTokens: Int = 0,
        audioSeconds: Double = 0,
        imageCount: Int = 0,
        latencyMs: Int = 0,
        status: AIUsageStatus = .success,
        isEstimated: Bool = false,
        errorMessage: String? = nil
    ) {
        let ctx = AIUsageContext.current
        let resolvedFeature = feature ?? ctx.feature
        let resolvedMeetingID = meetingID ?? ctx.meetingID
        let resolvedBilling = billingMode ?? AIBillingMode.infer(for: provider)

        let calc = pricing.calculateCostAndSavings(
            provider: provider,
            model: model,
            billingMode: resolvedBilling,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            cachedInputTokens: cachedInputTokens,
            audioSeconds: audioSeconds,
            imageCount: imageCount,
            audioInputTokens: audioInputTokens,
            cacheCreationInputTokens: cacheCreationInputTokens
        )

        let event = AIUsageEvent(
            id: UUID(),
            timestamp: Date(),
            platform: "macos",
            feature: resolvedFeature,
            provider: provider,
            model: model.isEmpty ? provider : model,
            billingMode: resolvedBilling,
            inputTokens: max(0, inputTokens),
            outputTokens: max(0, outputTokens),
            cachedInputTokens: max(0, cachedInputTokens),
            audioSeconds: max(0, audioSeconds),
            imageCount: max(0, imageCount),
            estimatedCostUSD: status == .success ? calc.costUSD : 0,
            estimatedSavingsUSD: status == .success ? calc.savingsUSD : 0,
            latencyMs: max(0, latencyMs),
            status: status,
            meetingID: resolvedMeetingID,
            isEstimated: isEstimated,
            errorMessage: errorMessage
        )

        dbStore.insert(event)
        totalEventCount += 1
        revision &+= 1

        if status == .success && resolvedBilling == .apiMetered && calc.costUSD > 0 {
            checkMonthlyBudgetAlertsIfNeeded()
        }
    }

    // MARK: - Proactive Monthly Budget Alerts (80% / 100%)

    nonisolated static func evaluateBudgetThresholdCrossed(
        spentUSD: Double,
        budgetUSD: Double,
        lastAlertedThreshold: Int
    ) -> BudgetAlertLevel? {
        guard budgetUSD > 0 else { return nil }
        let ratio = spentUSD / budgetUSD
        if ratio >= 1.0 && lastAlertedThreshold < BudgetAlertLevel.exceeded100.rawValue {
            return .exceeded100
        }
        if ratio >= 0.8 && lastAlertedThreshold < BudgetAlertLevel.warning80.rawValue {
            return .warning80
        }
        return nil
    }

    func dismissBudgetAlert() {
        activeBudgetAlert = nil
    }

    private func checkMonthlyBudgetAlertsIfNeeded(now: Date = Date()) {
        let budgetUSD = WipaStore.shared.settings.monthlyBudgetUSD
        guard budgetUSD > 0 else { return }

        let spentUSD = summary(for: .thisMonth, now: now).totalCostUSD
        let comps = Calendar.current.dateComponents([.year, .month], from: now)
        let monthKey = String(format: "%04d-%02d", comps.year ?? 0, comps.month ?? 0)
        let defaultsKey = "wipa.budgetAlert.lastThreshold.\(monthKey)"
        let lastThreshold = UserDefaults.standard.integer(forKey: defaultsKey)

        guard let crossed = Self.evaluateBudgetThresholdCrossed(
            spentUSD: spentUSD,
            budgetUSD: budgetUSD,
            lastAlertedThreshold: lastThreshold
        ) else { return }

        UserDefaults.standard.set(crossed.rawValue, forKey: defaultsKey)
        let pct = Int(((spentUSD / budgetUSD) * 100.0).rounded())
        activeBudgetAlert = BudgetAlertNotice(
            level: crossed,
            spentUSD: spentUSD,
            budgetUSD: budgetUSD,
            percent: pct
        )

        let spentLabel = formatCurrency(spentUSD)
        let budgetLabel = formatCurrency(budgetUSD)
        let title = crossed == .exceeded100
            ? L10n.t("งบประมาณ API รายเดือนเต็มแล้ว (100%)", "Monthly API Budget Reached (100%)")
            : L10n.t("งบประมาณ API รายเดือนใกล้เต็ม (\(pct)%)", "Monthly API Budget Warning (\(pct)%)")
        let body = L10n.t(
            "ใช้ไปเดือนนี้ \(spentLabel) จากงบ \(budgetLabel)",
            "Spent \(spentLabel) of \(budgetLabel) this month"
        )
        WipaLogger.shared.warning("BudgetGuard", "\(title) — \(body)")
        postLocalBudgetNotification(title: title, body: body, identifier: "wipa.budget.\(monthKey).\(crossed.rawValue)")
    }

    private func postLocalBudgetNotification(title: String, body: String, identifier: String) {
        // Guard against swift test / non-bundled CLI runs where UNUserNotificationCenter crashes
        guard Bundle.main.bundleIdentifier != nil,
              Bundle.main.bundleURL.pathExtension == "app" else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            center.add(request)
        }
    }

    // MARK: - Aggregation & Queries

    func summary(for period: UsagePeriodFilter, now: Date = Date()) -> AIUsageSummary {
        let filtered = dbStore.fetchEvents(since: period.startDate(relativeTo: now))
        return Self.aggregate(filtered)
    }

    func summary(forMeetingID meetingID: UUID) -> AIUsageSummary {
        let filtered = dbStore.fetchEvents(meetingID: meetingID)
        return Self.aggregate(filtered)
    }

    func recentEvents(for period: UsagePeriodFilter, limit: Int = 25, now: Date = Date()) -> [AIUsageEvent] {
        dbStore.fetchEvents(since: period.startDate(relativeTo: now), limit: limit)
    }

    nonisolated static func aggregate(_ events: [AIUsageEvent]) -> AIUsageSummary {
        guard !events.isEmpty else { return .empty }

        var apiCalls = 0
        var localCalls = 0
        var cliCalls = 0
        var failedCalls = 0
        var totalIn = 0
        var totalOut = 0
        var totalAudio = 0.0
        var totalImages = 0
        var totalCost = 0.0
        var totalSavings = 0.0

        var providerMap: [String: (provider: String, model: String, billing: AIBillingMode, calls: Int, inTok: Int, outTok: Int, audio: Double, images: Int, cost: Double, savings: Double)] = [:]
        var featureMap: [AIFeatureType: (calls: Int, tokens: Int, audio: Double, cost: Double, savings: Double)] = [:]

        for e in events {
            switch e.billingMode {
            case .apiMetered: apiCalls += 1
            case .localFree: localCalls += 1
            case .cliSubscription: cliCalls += 1
            }
            if e.status == .failed { failedCalls += 1 }

            totalIn += e.inputTokens
            totalOut += e.outputTokens
            totalAudio += e.audioSeconds
            totalImages += e.imageCount
            totalCost += e.estimatedCostUSD
            totalSavings += e.estimatedSavingsUSD

            let pKey = "\(e.provider)|\(e.model)|\(e.billingMode.rawValue)"
            var p = providerMap[pKey] ?? (e.provider, e.model, e.billingMode, 0, 0, 0, 0, 0, 0, 0)
            p.calls += 1
            p.inTok += e.inputTokens
            p.outTok += e.outputTokens
            p.audio += e.audioSeconds
            p.images += e.imageCount
            p.cost += e.estimatedCostUSD
            p.savings += e.estimatedSavingsUSD
            providerMap[pKey] = p

            var f = featureMap[e.feature] ?? (0, 0, 0, 0, 0)
            f.calls += 1
            f.tokens += e.totalTokens
            f.audio += e.audioSeconds
            f.cost += e.estimatedCostUSD
            f.savings += e.estimatedSavingsUSD
            featureMap[e.feature] = f
        }

        let byProvider = providerMap.values.map {
            ProviderUsageRow(
                provider: $0.provider,
                model: $0.model,
                billingMode: $0.billing,
                calls: $0.calls,
                inputTokens: $0.inTok,
                outputTokens: $0.outTok,
                audioSeconds: $0.audio,
                imageCount: $0.images,
                costUSD: $0.cost,
                savingsUSD: $0.savings
            )
        }.sorted { lhs, rhs in
            if lhs.costUSD != rhs.costUSD { return lhs.costUSD > rhs.costUSD }
            if lhs.calls != rhs.calls { return lhs.calls > rhs.calls }
            return lhs.model < rhs.model
        }

        let byFeature = featureMap.map { key, val in
            FeatureUsageRow(
                feature: key,
                calls: val.calls,
                totalTokens: val.tokens,
                audioSeconds: val.audio,
                costUSD: val.cost,
                savingsUSD: val.savings
            )
        }.sorted { lhs, rhs in
            if lhs.costUSD != rhs.costUSD { return lhs.costUSD > rhs.costUSD }
            return lhs.calls > rhs.calls
        }

        return AIUsageSummary(
            totalCalls: events.count,
            apiCalls: apiCalls,
            localCalls: localCalls,
            cliCalls: cliCalls,
            failedCalls: failedCalls,
            totalInputTokens: totalIn,
            totalOutputTokens: totalOut,
            totalAudioSeconds: totalAudio,
            totalImages: totalImages,
            totalCostUSD: totalCost,
            totalSavingsUSD: totalSavings,
            byProvider: byProvider,
            byFeature: byFeature
        )
    }

    // MARK: - Formatting Helpers

    var effectiveUsdToThb: Double {
        let custom = WipaStore.shared.settings.customUsdToThb
        if custom >= 1 { return custom }
        return pricing.usdToThb >= 1 ? pricing.usdToThb : 34.5
    }

    func formatCurrency(_ usd: Double, currency: String? = nil) -> String {
        let code = currency ?? WipaStore.shared.settings.usageCurrency
        if code == "THB" {
            let thb = usd * effectiveUsdToThb
            if thb == 0 { return "฿0.00" }
            if thb < 0.01 { return String(format: "฿%.4f", thb) }
            return String(format: "฿%.2f", thb)
        } else {
            if usd == 0 { return "$0.00" }
            if usd < 0.01 { return String(format: "$%.4f", usd) }
            return String(format: "$%.2f", usd)
        }
    }

    nonisolated static func formatTokenCount(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.2fM", Double(count) / 1_000_000.0)
        } else if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    nonisolated static func providerDisplayName(_ provider: String) -> String {
        if let p = AIProvider(rawValue: provider) {
            return p.shortName
        }
        switch provider {
        case "openthai_asr": return "OpenThai ASR"
        case "local_whisper": return "Local Whisper"
        case "apple_speech": return "Apple Speech"
        case "openthai_ocr": return "OpenThai / Typhoon OCR"
        case "apple_vision": return "Apple Vision"
        default: return provider
        }
    }

    // MARK: - Export & Clear

    nonisolated static func buildCSV(from events: [AIUsageEvent]) -> String {
        let iso = ISO8601DateFormatter()
        var lines: [String] = [
            "timestamp,platform,feature,provider,model,billing_mode,input_tokens,output_tokens,cached_input_tokens,audio_seconds,image_count,estimated_cost_usd,estimated_savings_usd,latency_ms,status,is_estimated,meeting_id"
        ]
        for e in events {
            let row = [
                iso.string(from: e.timestamp),
                e.platform,
                e.feature.rawValue,
                e.provider,
                "\"\(e.model.replacingOccurrences(of: "\"", with: "\"\""))\"",
                e.billingMode.rawValue,
                "\(e.inputTokens)",
                "\(e.outputTokens)",
                "\(e.cachedInputTokens)",
                String(format: "%.1f", e.audioSeconds),
                "\(e.imageCount)",
                String(format: "%.6f", e.estimatedCostUSD),
                String(format: "%.6f", e.estimatedSavingsUSD),
                "\(e.latencyMs)",
                e.status.rawValue,
                e.isEstimated ? "true" : "false",
                e.meetingID?.uuidString ?? ""
            ].joined(separator: ",")
            lines.append(row)
        }
        return lines.joined(separator: "\n")
    }

    func exportCSVString(for period: UsagePeriodFilter) -> String {
        let filtered = dbStore.fetchEvents(since: period.startDate()).reversed()
        return Self.buildCSV(from: Array(filtered))
    }

    func clearHistory() {
        dbStore.deleteAll()
        totalEventCount = 0
        revision &+= 1
    }

    func reloadPricing() {
        pricing = Self.loadPricingCatalog(overrideURL: pricingOverrideURL)
    }

    // MARK: - Persistence & Migration

    private static func loadPricingCatalog(overrideURL: URL) -> PricingCatalog {
        let decoder = JSONDecoder()
        if let overrideData = try? Data(contentsOf: overrideURL),
           let custom = try? decoder.decode(PricingCatalog.self, from: overrideData) {
            return custom
        }
        if let bundledURL = Bundle.module.url(forResource: "pricing", withExtension: "json"),
           let data = try? Data(contentsOf: bundledURL),
           let catalog = try? decoder.decode(PricingCatalog.self, from: data) {
            return catalog
        }
        return .fallback
    }

    nonisolated static func migrateLegacyJSONIfNeeded(from legacyURL: URL, into store: AIUsageSQLiteStore) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacyURL.path),
              let data = try? Data(contentsOf: legacyURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let legacyEvents = try? decoder.decode([AIUsageEvent].self, from: data), !legacyEvents.isEmpty {
            store.insertBatch(legacyEvents)
        }
        let migratedURL = legacyURL.appendingPathExtension("migrated")
        try? fm.removeItem(at: migratedURL)
        try? fm.moveItem(at: legacyURL, to: migratedURL)
    }
}
