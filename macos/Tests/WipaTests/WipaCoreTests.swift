import XCTest
@testable import Wipa

final class WipaCoreTests: XCTestCase {

    // MARK: - MCP Server Localhost Security

    func testMCPAllowedLocalHosts() {
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("127.0.0.1"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("127.0.0.1:38490"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("localhost"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("localhost:38490"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("[::1]:38490"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalHost("[::1]"))

        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost(""))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("evil.com:38490"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("127.0.0.1.evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("localhost.evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalHost("192.168.1.10:38490"))
    }

    func testMCPAllowedLocalOrigins() {
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalOrigin("http://127.0.0.1:38490"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalOrigin("http://localhost:3000"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalOrigin("https://localhost:8443"))
        XCTAssertTrue(WipaMCPServerService.isAllowedLocalOrigin("http://[::1]:38490"))

        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("https://evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("http://localhost.evil.com"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("null"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("file:///etc/passwd"))
        XCTAssertFalse(WipaMCPServerService.isAllowedLocalOrigin("javascript:alert(1)"))
    }

    // MARK: - Simple Settings Presets & First-Run Defaults

    func testFirstRunDefaultsAreSafe() {
        let defaults = AppSettings()
        XCTAssertEqual(defaults.provider, .onDevice)
        XCTAssertEqual(defaults.asrEngine, .auto)
        XCTAssertEqual(defaults.dictationPolishSpeed, .fast)
        XCTAssertEqual(defaults.holdToTalkKey, .rightOption)
    }

    func testFastestPresetUsesAutoASRFallback() {
        var settings = AppSettings()
        SimpleSettingsPreset.fastest.apply(to: &settings, preferredCloudOrCLIProvider: .gemini)

        XCTAssertEqual(settings.provider, .gemini)
        XCTAssertEqual(settings.asrEngine, .auto)
        XCTAssertEqual(settings.openThaiASRLatency, .ultraFast80)
        XCTAssertEqual(settings.slideOCREngine, .appleVision)
        XCTAssertEqual(settings.dictationPolishSpeed, .fast)
        XCTAssertEqual(SimpleSettingsPreset.matchingPreset(for: settings), .fastest)
    }

    func testBalancedAndLocalPrivatePresetsRoundTrip() {
        var balanced = AppSettings()
        SimpleSettingsPreset.balanced.apply(to: &balanced, preferredCloudOrCLIProvider: .gemini)
        XCTAssertEqual(SimpleSettingsPreset.matchingPreset(for: balanced), .balanced)

        var local = AppSettings()
        SimpleSettingsPreset.localPrivate.apply(to: &local)
        XCTAssertEqual(SimpleSettingsPreset.matchingPreset(for: local), .localPrivate)
        XCTAssertEqual(local.provider, .openThai)
        XCTAssertEqual(local.asrEngine, .auto)

        var bilingual = AppSettings()
        bilingual.geminiAPIKey = "test-key"
        bilingual.geminiModel = "gemini-2.5-flash-lite"
        SimpleSettingsPreset.bilingualCloud.apply(to: &bilingual, preferredCloudOrCLIProvider: .gemini)
        XCTAssertEqual(SimpleSettingsPreset.matchingPreset(for: bilingual), .bilingualCloud)
        XCTAssertEqual(bilingual.provider, .gemini)
        XCTAssertEqual(bilingual.asrEngine, .geminiAudio)
        XCTAssertEqual(bilingual.geminiModel, "gemini-2.5-flash")

        var hybrid = AppSettings()
        SimpleSettingsPreset.hybridBilingual.apply(to: &hybrid, preferredCloudOrCLIProvider: .gemini)
        XCTAssertEqual(SimpleSettingsPreset.matchingPreset(for: hybrid), .hybridBilingual)
        XCTAssertEqual(hybrid.provider, .gemini)
        XCTAssertEqual(hybrid.asrEngine, .localWhisper)
        XCTAssertEqual(hybrid.slideOCREngine, .appleVision)
    }

    // MARK: - Fast Polish Local Bypass

    @MainActor
    func testFastLocalPolishEligibility() {
        let ai = AIService.shared
        XCTAssertTrue(ai.canFastLocalPolish(rawText: "ลองแบบสั้น ๆ", style: .natural))
        XCTAssertTrue(ai.canFastLocalPolish(rawText: "ทำเลย", style: .aiPrompt))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "เอ้ย ไม่ใช่ เปลี่ยนเป็นพรุ่งนี้", style: .natural))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "แค้นอยู่ speak ไทย", style: .natural))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "สวัสดีครับ", style: .formal))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: String(repeating: "ก", count: 80), style: .natural))
    }

    func testPhoneticRepairPromptAndLocalWhisperASREngine() throws {
        XCTAssertTrue(DictationStyle.natural.promptInstruction.contains("phonetic mishearings"))
        let encoded = try JSONEncoder().encode(ASREngine.localWhisper)
        let decoded = try JSONDecoder().decode(ASREngine.self, from: encoded)
        XCTAssertEqual(decoded, .localWhisper)

        XCTAssertEqual(LocalASRModelKind.openThaiStreaming.directoryName, "openthai2.0-asr-streaming")
        XCTAssertEqual(LocalASRModelKind.openThaiStreaming.setupScriptName, "setup-openthai-asr.sh")
        XCTAssertEqual(LocalASRModelKind.whisperMultilingual.directoryName, "whisper-multilingual")
        XCTAssertEqual(LocalASRModelKind.whisperMultilingual.setupScriptName, "setup-local-whisper.sh")
    }

    // MARK: - Phase 1: AI Usage & Cost Metering

    func testPricingCatalogMatchingAndCostCalculation() {
        let catalog = PricingCatalog.fallback

        // Prefix match: gemini-2.5-flash-preview-09 -> gemini-2.5-flash ($0.30/1M in, $2.50/1M out, $0.075/1M cached)
        let gemini = catalog.calculateCostAndSavings(
            provider: "gemini",
            model: "gemini-2.5-flash-preview-09",
            billingMode: .apiMetered,
            inputTokens: 1_000_000,
            outputTokens: 100_000,
            cachedInputTokens: 200_000,
            audioSeconds: 0,
            imageCount: 0
        )
        // 800k uncached * 0.30/1M = 0.24, 200k cached * 0.075/1M = 0.015, 100k out * 2.50/1M = 0.25 => 0.505
        XCTAssertEqual(gemini.costUSD, 0.505, accuracy: 0.0001)
        XCTAssertEqual(gemini.savingsUSD, 0.0, accuracy: 0.0001)

        // OpenAI Whisper billed by audio minute ($0.006/min)
        let whisper = catalog.calculateCostAndSavings(
            provider: "openai",
            model: "whisper-1",
            billingMode: .apiMetered,
            inputTokens: 0,
            outputTokens: 0,
            cachedInputTokens: 0,
            audioSeconds: 120,
            imageCount: 0
        )
        XCTAssertEqual(whisper.costUSD, 0.012, accuracy: 0.0001)

        // Local free ASR: $0 cost, positive estimated savings
        let localASR = catalog.calculateCostAndSavings(
            provider: "local_whisper",
            model: "sherpa-onnx-whisper-turbo",
            billingMode: .localFree,
            inputTokens: 0,
            outputTokens: 0,
            cachedInputTokens: 0,
            audioSeconds: 600,
            imageCount: 0
        )
        XCTAssertEqual(localASR.costUSD, 0.0, accuracy: 0.0001)
        XCTAssertEqual(localASR.savingsUSD, 0.06, accuracy: 0.0001)

        // CLI subscription: $0 API cost
        let cli = catalog.calculateCostAndSavings(
            provider: "claude_cli",
            model: "claude-sonnet-4-5",
            billingMode: .cliSubscription,
            inputTokens: 50_000,
            outputTokens: 5_000,
            cachedInputTokens: 0,
            audioSeconds: 0,
            imageCount: 0
        )
        XCTAssertEqual(cli.costUSD, 0.0, accuracy: 0.0001)
        XCTAssertEqual(cli.savingsUSD, 0.0, accuracy: 0.0001)
    }

    func testProviderUsageJSONExtraction() {
        let geminiJSON: [String: Any] = [
            "usageMetadata": [
                "promptTokenCount": 1200,
                "candidatesTokenCount": 300,
                "thoughtsTokenCount": 50,
                "cachedContentTokenCount": 400
            ]
        ]
        let g = AIUsageTracker.extractGeminiUsage(from: geminiJSON)
        XCTAssertEqual(g?.inputTokens, 1200)
        XCTAssertEqual(g?.outputTokens, 350)
        XCTAssertEqual(g?.cachedInputTokens, 400)
        XCTAssertEqual(g?.isEstimated, false)

        let openAIJSON: [String: Any] = [
            "usage": [
                "prompt_tokens": 800,
                "completion_tokens": 200,
                "prompt_tokens_details": ["cached_tokens": 100]
            ]
        ]
        let o = AIUsageTracker.extractOpenAIUsage(from: openAIJSON)
        XCTAssertEqual(o?.inputTokens, 800)
        XCTAssertEqual(o?.outputTokens, 200)
        XCTAssertEqual(o?.cachedInputTokens, 100)

        let anthropicJSON: [String: Any] = [
            "usage": [
                "input_tokens": 500,
                "output_tokens": 150,
                "cache_read_input_tokens": 300,
                "cache_creation_input_tokens": 100
            ]
        ]
        let a = AIUsageTracker.extractAnthropicUsage(from: anthropicJSON)
        XCTAssertEqual(a?.inputTokens, 900)
        XCTAssertEqual(a?.outputTokens, 150)
        XCTAssertEqual(a?.cachedInputTokens, 300)
    }

    func testUsageAggregationAndCSVExport() {
        let meetingID = UUID()
        let events = [
            AIUsageEvent(
                feature: .meetingSummary,
                provider: "gemini",
                model: "gemini-2.5-flash",
                billingMode: .apiMetered,
                inputTokens: 10_000,
                outputTokens: 2_000,
                cachedInputTokens: 0,
                audioSeconds: 0,
                imageCount: 0,
                estimatedCostUSD: 0.008,
                estimatedSavingsUSD: 0,
                latencyMs: 900,
                status: .success,
                meetingID: meetingID,
                isEstimated: false,
                errorMessage: nil
            ),
            AIUsageEvent(
                feature: .slideOCR,
                provider: "apple_vision",
                model: "apple-vision-accurate",
                billingMode: .localFree,
                inputTokens: 0,
                outputTokens: 0,
                cachedInputTokens: 0,
                audioSeconds: 0,
                imageCount: 1,
                estimatedCostUSD: 0,
                estimatedSavingsUSD: 0.0015,
                latencyMs: 120,
                status: .success,
                meetingID: meetingID,
                isEstimated: false,
                errorMessage: nil
            )
        ]

        let summary = AIUsageTracker.aggregate(events)
        XCTAssertEqual(summary.totalCalls, 2)
        XCTAssertEqual(summary.apiCalls, 1)
        XCTAssertEqual(summary.localCalls, 1)
        XCTAssertEqual(summary.totalTokens, 12_000)
        XCTAssertEqual(summary.totalImages, 1)
        XCTAssertEqual(summary.totalCostUSD, 0.008, accuracy: 0.00001)
        XCTAssertEqual(summary.totalSavingsUSD, 0.0015, accuracy: 0.00001)
        XCTAssertEqual(summary.byProvider.count, 2)
        XCTAssertEqual(summary.byFeature.count, 2)

        let csv = AIUsageTracker.buildCSV(from: events)
        XCTAssertTrue(csv.contains("timestamp,platform,feature,provider,model"))
        XCTAssertTrue(csv.contains("meeting_summary,gemini,\"gemini-2.5-flash\""))
        XCTAssertTrue(csv.contains("slide_ocr,apple_vision,\"apple-vision-accurate\""))
    }

    func testSQLiteUsageStoreInsertQueryAndLegacyMigration() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wipa-sqlite-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let dbURL = tmpDir.appendingPathComponent("usage.db")
        let store = AIUsageSQLiteStore(databaseURL: dbURL)

        let meetingA = UUID()
        let meetingB = UUID()
        let now = Date()
        let older = now.addingTimeInterval(-3600)

        let ev1 = AIUsageEvent(
            timestamp: older,
            feature: .meetingSummary,
            provider: "gemini",
            model: "gemini-2.5-flash",
            billingMode: .apiMetered,
            inputTokens: 5000,
            outputTokens: 1000,
            cachedInputTokens: 500,
            audioSeconds: 0,
            imageCount: 0,
            estimatedCostUSD: 0.004,
            estimatedSavingsUSD: 0,
            latencyMs: 850,
            status: .success,
            meetingID: meetingA,
            isEstimated: false,
            errorMessage: nil
        )
        let ev2 = AIUsageEvent(
            timestamp: now,
            feature: .slideOCR,
            provider: "apple_vision",
            model: "apple-vision-accurate",
            billingMode: .localFree,
            inputTokens: 0,
            outputTokens: 0,
            cachedInputTokens: 0,
            audioSeconds: 0,
            imageCount: 1,
            estimatedCostUSD: 0,
            estimatedSavingsUSD: 0.0015,
            latencyMs: 110,
            status: .success,
            meetingID: meetingB,
            isEstimated: false,
            errorMessage: nil
        )

        store.insert(ev1)
        store.insert(ev2)

        XCTAssertEqual(store.totalCount(), 2)

        // Newest-first ordering & limit
        let recent = store.fetchEvents(limit: 1)
        XCTAssertEqual(recent.count, 1)
        XCTAssertEqual(recent.first?.id, ev2.id)

        // Filter by meetingID
        let meetingAEvents = store.fetchEvents(meetingID: meetingA)
        XCTAssertEqual(meetingAEvents.count, 1)
        XCTAssertEqual(meetingAEvents.first?.inputTokens, 5000)
        XCTAssertEqual(meetingAEvents.first?.cachedInputTokens, 500)

        // Filter by since
        let recentSince = store.fetchEvents(since: now.addingTimeInterval(-60))
        XCTAssertEqual(recentSince.count, 1)
        XCTAssertEqual(recentSince.first?.id, ev2.id)

        // Legacy JSON auto-migration
        let legacyURL = tmpDir.appendingPathComponent("usage_events.json")
        let legacyEvent = AIUsageEvent(
            timestamp: now.addingTimeInterval(-7200),
            feature: .quickDictate,
            provider: "openai",
            model: "gpt-4o-mini",
            billingMode: .apiMetered,
            inputTokens: 100,
            outputTokens: 50,
            cachedInputTokens: 0,
            audioSeconds: 0,
            imageCount: 0,
            estimatedCostUSD: 0.000045,
            estimatedSavingsUSD: 0,
            latencyMs: 320,
            status: .success,
            meetingID: nil,
            isEstimated: false,
            errorMessage: nil
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode([legacyEvent]).write(to: legacyURL)

        AIUsageTracker.migrateLegacyJSONIfNeeded(from: legacyURL, into: store)
        XCTAssertEqual(store.totalCount(), 3)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyURL.appendingPathExtension("migrated").path))

        // Delete all
        store.deleteAll()
        XCTAssertEqual(store.totalCount(), 0)
    }

    // MARK: - Architecture Guardrail Tests (Enforces AGENTS.md & docs/ARCHITECTURE.md)

    private var repoRootURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // WipaTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // macos
            .deletingLastPathComponent() // repo root
    }

    func testBundledPricingCatalogMatchesSharedSourceOfTruth() throws {
        let sharedURL = repoRootURL.appendingPathComponent("shared/pricing/pricing.json")
        let bundledURL = repoRootURL.appendingPathComponent("macos/Sources/Wipa/Resources/pricing.json")

        let sharedData = try Data(contentsOf: sharedURL)
        let bundledData = try Data(contentsOf: bundledURL)

        let decoder = JSONDecoder()
        let sharedCatalog = try decoder.decode(PricingCatalog.self, from: sharedData)
        let bundledCatalog = try decoder.decode(PricingCatalog.self, from: bundledData)

        XCTAssertEqual(
            sharedCatalog,
            bundledCatalog,
            "macos/Sources/Wipa/Resources/pricing.json is out of sync with shared/pricing/pricing.json"
        )

        // Ensure every metered API provider has at least a wildcard fallback entry
        let requiredProviders = ["gemini", "claude_api", "openai", "openai_compatible", "anthropic_compatible"]
        for provider in requiredProviders {
            XCTAssertNotNil(
                sharedCatalog.priceEntry(provider: provider, model: "unknown-model"),
                "Missing wildcard pricing entry for provider '\(provider)' in shared/pricing/pricing.json"
            )
        }
    }

    func testArchitectureGuardrailsNoDirectAIRequestsOutsideWrappers() throws {
        let sourcesRoot = repoRootURL.appendingPathComponent("macos/Sources/Wipa")
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: sourcesRoot, includingPropertiesForKeys: nil) else {
            XCTFail("Failed to enumerate macos/Sources/Wipa")
            return
        }

        let allowedAIWrapperFiles: Set<String> = [
            "AIService.swift",
            "SlideOCRService.swift"
        ]
        let restrictedEndpointFragments = [
            "generativelanguage.googleapis.com",
            "api.openai.com",
            "api.anthropic.com",
            "/chat/completions",
            "/v1/messages"
        ]

        var violations: [String] = []

        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            let relativePath = fileURL.path.replacingOccurrences(of: sourcesRoot.path + "/", with: "")
            let fileName = fileURL.lastPathComponent
            let content = try String(contentsOf: fileURL, encoding: .utf8)

            // Rule 1: Views must never invoke URLSession directly
            if relativePath.hasPrefix("Views/"), content.contains("URLSession.") {
                violations.append("\(relativePath): Views must not call URLSession directly (route through Services/Wrappers).")
            }

            // Rule 2: Direct AI provider HTTP endpoints are restricted to allowed wrapper files or Services/Providers/
            let isAllowedWrapper = allowedAIWrapperFiles.contains(fileName) || relativePath.hasPrefix("Services/Providers/")
            if !isAllowedWrapper {
                for line in content.components(separatedBy: .newlines) {
                    guard line.contains("URL(string:") || line.contains("URLComponents(string:") else { continue }
                    for fragment in restrictedEndpointFragments where line.contains(fragment) {
                        violations.append("\(relativePath): Direct AI endpoint '\(fragment)' outside allowed wrappers. See docs/ARCHITECTURE.md.")
                    }
                }
            }
        }

        XCTAssertTrue(
            violations.isEmpty,
            "Architecture guardrail violations found:\n" + violations.joined(separator: "\n")
        )
    }
}
