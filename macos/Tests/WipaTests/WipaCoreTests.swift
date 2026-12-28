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
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "ช่วยเขียน prompt สรุปข่าว", style: .promptEnhancer))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "เอ้ย ไม่ใช่ เปลี่ยนเป็นพรุ่งนี้", style: .natural))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "แค้นอยู่ speak ไทย", style: .natural))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: "สวัสดีครับ", style: .formal))
        XCTAssertFalse(ai.canFastLocalPolish(rawText: String(repeating: "ก", count: 80), style: .natural))
    }

    func testPhoneticRepairPromptAndLocalWhisperASREngine() throws {
        XCTAssertTrue(DictationStyle.natural.promptInstruction.contains("phonetic mishearings"))
        XCTAssertTrue(DictationStyle.promptEnhancer.promptInstruction.contains("Prompt Enhancer"))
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

    // MARK: - Silence Guard Countdown & Auto-Stop

    func testSilenceGuardAutoStopSettingDefaultsAndRoundTrip() throws {
        let defaults = AppSettings()
        XCTAssertTrue(defaults.enableSilenceGuard)
        XCTAssertEqual(defaults.silenceGuardMinutes, 5)
        XCTAssertTrue(defaults.silenceGuardAutoStop)
        XCTAssertEqual(defaults.maxRecordingHours, 4)
        XCTAssertTrue(defaults.skipAutoSummarizeOnUnattendedStop)
        XCTAssertTrue(defaults.enforceMonthlyBudgetCap)

        // Legacy JSON without new safety keys must decode to safe defaults
        let legacyJSON = Data(#"{"enableSilenceGuard":true,"silenceGuardMinutes":3}"#.utf8)
        let decodedLegacy = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        XCTAssertTrue(decodedLegacy.enableSilenceGuard)
        XCTAssertEqual(decodedLegacy.silenceGuardMinutes, 3)
        XCTAssertTrue(decodedLegacy.silenceGuardAutoStop)
        XCTAssertEqual(decodedLegacy.maxRecordingHours, 4)
        XCTAssertTrue(decodedLegacy.skipAutoSummarizeOnUnattendedStop)
        XCTAssertTrue(decodedLegacy.enforceMonthlyBudgetCap)

        // Round-trip when explicitly toggled off
        var custom = AppSettings()
        custom.silenceGuardAutoStop = false
        custom.maxRecordingHours = 2
        custom.enforceMonthlyBudgetCap = false
        let encoded = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertFalse(decoded.silenceGuardAutoStop)
        XCTAssertEqual(decoded.maxRecordingHours, 2)
        XCTAssertFalse(decoded.enforceMonthlyBudgetCap)
    }

    func testSilenceGuardPromptOnlyWithoutAutoStop() {
        var state = SilenceGuardState()

        // 59s silent -> no prompt yet (1 min threshold = 60s)
        for _ in 1...59 {
            let action = state.tick(audioLevel: 0.0, enabled: true, thresholdMinutes: 1, autoStopEnabled: false)
            XCTAssertEqual(action, .none)
            XCTAssertFalse(state.isShowingPrompt)
            XCTAssertNil(state.countdownSeconds)
        }

        // 60s silent -> shows prompt, no countdown
        let promptAction = state.tick(audioLevel: 0.0, enabled: true, thresholdMinutes: 1, autoStopEnabled: false)
        XCTAssertEqual(promptAction, .showPrompt)
        XCTAssertTrue(state.isShowingPrompt)
        XCTAssertNil(state.countdownSeconds)

        // Additional silence does NOT auto-stop when autoStopEnabled is false
        for _ in 1...20 {
            let action = state.tick(audioLevel: 0.0, enabled: true, thresholdMinutes: 1, autoStopEnabled: false)
            XCTAssertEqual(action, .none)
            XCTAssertTrue(state.isShowingPrompt)
            XCTAssertNil(state.countdownSeconds)
        }
    }

    func testSilenceGuardTenSecondCountdownAndAutoStop() {
        var state = SilenceGuardState()

        for _ in 1...59 {
            _ = state.tick(audioLevel: 0.01, enabled: true, thresholdMinutes: 1, autoStopEnabled: true)
        }

        // 60s -> prompt appears with 10s countdown
        let showAction = state.tick(audioLevel: 0.01, enabled: true, thresholdMinutes: 1, autoStopEnabled: true)
        XCTAssertEqual(showAction, .showPrompt)
        XCTAssertTrue(state.isShowingPrompt)
        XCTAssertEqual(state.countdownSeconds, 10)

        // Next 9 ticks count down 9 -> 1 without stopping
        for expectedRemaining in stride(from: 9, through: 1, by: -1) {
            let action = state.tick(audioLevel: 0.01, enabled: true, thresholdMinutes: 1, autoStopEnabled: true)
            XCTAssertEqual(action, .none)
            XCTAssertEqual(state.countdownSeconds, expectedRemaining)
        }

        // 10th tick after prompt -> triggers auto-stop
        let stopAction = state.tick(audioLevel: 0.01, enabled: true, thresholdMinutes: 1, autoStopEnabled: true)
        XCTAssertEqual(stopAction, .autoStop)
        XCTAssertEqual(state.countdownSeconds, 0)
    }

    func testSilenceGuardCountdownCancelsWhenSoundReturns() {
        var state = SilenceGuardState()

        for _ in 1...60 {
            _ = state.tick(audioLevel: 0.0, enabled: true, thresholdMinutes: 1, autoStopEnabled: true)
        }
        XCTAssertTrue(state.isShowingPrompt)
        XCTAssertEqual(state.countdownSeconds, 10)

        // Tick 4 seconds into countdown -> 6s left
        for _ in 1...4 {
            _ = state.tick(audioLevel: 0.0, enabled: true, thresholdMinutes: 1, autoStopEnabled: true)
        }
        XCTAssertEqual(state.countdownSeconds, 6)

        // Sound resumes above threshold -> cancels prompt & countdown
        let resumeAction = state.tick(audioLevel: 0.15, enabled: true, thresholdMinutes: 1, autoStopEnabled: true)
        XCTAssertEqual(resumeAction, .none)
        XCTAssertFalse(state.isShowingPrompt)
        XCTAssertNil(state.countdownSeconds)
        XCTAssertEqual(state.continuousSilenceSeconds, 0)
    }

    func testSilenceGuardSuppressedDuringSystemAudioRecovery() {
        var state = SilenceGuardState()

        // While system audio stream is recovering, silence ticks must not accumulate or trigger prompt/auto-stop
        for _ in 1...120 {
            let action = state.tick(
                audioLevel: 0.0,
                enabled: true,
                thresholdMinutes: 1,
                autoStopEnabled: true,
                elapsedSeconds: 100,
                maxRecordingHours: 4,
                suppressSilence: true
            )
            XCTAssertEqual(action, .none)
            XCTAssertEqual(state.continuousSilenceSeconds, 0)
            XCTAssertFalse(state.isShowingPrompt)
        }

        // Max recording hours safety cap still triggers even if silence is suppressed
        let capAction = state.tick(
            audioLevel: 0.0,
            enabled: true,
            thresholdMinutes: 1,
            autoStopEnabled: true,
            elapsedSeconds: 4 * 3600,
            maxRecordingHours: 4,
            suppressSilence: true
        )
        XCTAssertEqual(capAction, .maxDurationStop)
    }

    func testSystemAudioStreamHealthStallAndRecoveryBudget() {
        var health = SystemAudioStreamHealth()

        // Never received a buffer yet -> no stall recovery
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 30, isPaused: false), .none)
        XCTAssertFalse(health.shouldSuppressSilenceGuard)

        // Receive a buffer -> below threshold or paused -> no recovery
        health.recordBufferReceived()
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 14.9, isPaused: false), .none)
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 30.0, isPaused: true), .none)

        // Stall >= 15s -> triggers attempt 1 and suppresses SilenceGuard while recovering
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 15.0, isPaused: false), .recoverFromStall(attempt: 1))
        XCTAssertTrue(health.shouldSuppressSilenceGuard)
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 20.0, isPaused: false), .none)

        // Finish attempt 1 -> SilenceGuard unsuppressed until next stall
        health.finishRecoveryAttempt(succeeded: true, wasErrorRecovery: false)
        XCTAssertFalse(health.shouldSuppressSilenceGuard)

        // Second stall -> triggers attempt 2
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 15.0, isPaused: false), .recoverFromStall(attempt: 2))
        health.finishRecoveryAttempt(succeeded: true, wasErrorRecovery: false)

        // Budget exhausted -> no further stall recoveries so real idle silence can still trigger SilenceGuard
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 30.0, isPaused: false), .none)
        XCTAssertFalse(health.shouldSuppressSilenceGuard)

        // Once a buffer arrives again, recovery budget resets
        health.recordBufferReceived()
        XCTAssertEqual(health.stallRecoveryAttempts, 0)
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 15.0, isPaused: false), .recoverFromStall(attempt: 1))
    }

    func testSystemAudioStreamHealthErrorRecoveryExhaustion() {
        var health = SystemAudioStreamHealth()

        for expected in 1...SystemAudioStreamHealth.maxErrorRecoveryAttempts {
            XCTAssertEqual(health.beginErrorRecovery(), expected)
            XCTAssertTrue(health.shouldSuppressSilenceGuard)
            health.finishRecoveryAttempt(succeeded: false, wasErrorRecovery: true)
        }

        // Exhausted -> permanent stream error keeps SilenceGuard suppressed
        XCTAssertTrue(health.hasPermanentStreamError)
        XCTAssertTrue(health.shouldSuppressSilenceGuard)
        XCTAssertNil(health.beginErrorRecovery())
    }

    // MARK: - Transcript Range Re-Transcribe Helpers

    func testTranscriptRangeTimestampParsingAndFormatting() {
        XCTAssertEqual(TranscriptRangeHelper.parseTimestamp("03:14"), 194)
        XCTAssertEqual(TranscriptRangeHelper.parseTimestamp("152:06"), 9126)
        XCTAssertEqual(TranscriptRangeHelper.parseTimestamp("1:02:05"), 3725)
        XCTAssertEqual(TranscriptRangeHelper.parseTimestamp("45"), 45)
        XCTAssertNil(TranscriptRangeHelper.parseTimestamp(""))
        XCTAssertNil(TranscriptRangeHelper.parseTimestamp("03:75"))
        XCTAssertNil(TranscriptRangeHelper.parseTimestamp("abc"))

        XCTAssertEqual(TranscriptRangeHelper.formatTimestamp(194), "03:14")
        XCTAssertEqual(TranscriptRangeHelper.formatTimestamp(9126), "152:06")
    }

    func testTranscriptRangeSingleSegmentReplacementPreservesMetadata() {
        let seg1 = TranscriptSegment(speaker: "Participant", timestamp: "02:54", text: "first", startTime: 174, endTime: 179)
        let seg2 = TranscriptSegment(speaker: "Participant", timestamp: "03:14", text: "GPT-6 Astra", isHighlighted: true, translatedText: "old translation", startTime: 194, endTime: 204, sourceTrack: "system")
        let seg3 = TranscriptSegment(speaker: "Participant", timestamp: "03:24", text: "third", startTime: 204, endTime: 215)

        let updated = TranscriptRangeHelper.replacingRange(
            in: [seg1, seg2, seg3],
            targetSegmentID: seg2.id,
            startTime: 194,
            endTime: 204,
            replacementText: "GPT-4o Astrid",
            diarizedSegments: nil
        )

        XCTAssertEqual(updated.count, 3)
        XCTAssertEqual(updated[1].id, seg2.id)
        XCTAssertEqual(updated[1].speaker, "Participant")
        XCTAssertEqual(updated[1].text, "GPT-4o Astrid")
        XCTAssertTrue(updated[1].isHighlighted)
        XCTAssertNil(updated[1].translatedText)
        XCTAssertEqual(updated[1].sourceTrack, "system")
    }

    func testTranscriptRangeMultiSegmentReplacementAndOrdering() {
        let seg1 = TranscriptSegment(speaker: "Alice", timestamp: "00:00", text: "intro", startTime: 0, endTime: 60)
        let seg2 = TranscriptSegment(speaker: "Bob", timestamp: "01:00", text: "garbled 1", startTime: 60, endTime: 90)
        let seg3 = TranscriptSegment(speaker: "Bob", timestamp: "01:30", text: "garbled 2", isHighlighted: true, startTime: 90, endTime: 120)
        let seg4 = TranscriptSegment(speaker: "Alice", timestamp: "02:05", text: "outro", startTime: 125, endTime: 150)

        let updated = TranscriptRangeHelper.replacingRange(
            in: [seg1, seg2, seg3, seg4],
            targetSegmentID: nil,
            startTime: 60,
            endTime: 120,
            replacementText: "clean replacement for minute 1 to 2",
            diarizedSegments: nil
        )

        XCTAssertEqual(updated.count, 3)
        XCTAssertEqual(updated[0].text, "intro")
        XCTAssertEqual(updated[1].speaker, "Bob")
        XCTAssertEqual(updated[1].timestamp, "01:00")
        XCTAssertEqual(updated[1].text, "clean replacement for minute 1 to 2")
        XCTAssertTrue(updated[1].isHighlighted)
        XCTAssertEqual(updated[2].text, "outro")
    }

    func testTranscriptRangeRemovingSegmentsAndContiguousRuns() {
        let s1 = TranscriptSegment(speaker: "A", timestamp: "00:00", text: "keep 1", startTime: 0, endTime: 10)
        let s2 = TranscriptSegment(speaker: "A", timestamp: "00:10", text: "so", startTime: 10, endTime: 20)
        let s3 = TranscriptSegment(speaker: "A", timestamp: "00:20", text: "so", startTime: 20, endTime: 30)
        let s4 = TranscriptSegment(speaker: "A", timestamp: "00:30", text: "keep 2", startTime: 30, endTime: 40)
        let s5 = TranscriptSegment(speaker: "A", timestamp: "00:40", text: "so", startTime: 40, endTime: 50)
        let all = [s1, s2, s3, s4, s5]

        let selected: Set<UUID> = [s2.id, s3.id, s5.id]
        let runs = TranscriptRangeHelper.contiguousRuns(for: selected, in: all)
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(runs[0].map(\.id), [s2.id, s3.id])
        XCTAssertEqual(runs[1].map(\.id), [s5.id])

        let remaining = TranscriptRangeHelper.removingSegments(in: all, ids: selected)
        XCTAssertEqual(remaining.map(\.id), [s1.id, s4.id])

        // Shift+Click expand and shrink around fixed anchor
        var sel: Set<UUID> = []
        var anchor: UUID? = nil
        var base: Set<UUID> = []

        // Click s2 -> selects [s2], anchor = s2
        TranscriptRangeHelper.applySelection(clickedID: s2.id, isShiftPressed: false, in: all, selectedIDs: &sel, anchorID: &anchor, baseSelection: &base)
        XCTAssertEqual(sel, [s2.id])
        XCTAssertEqual(anchor, s2.id)

        // Shift+Click s5 -> expands to [s2, s3, s4, s5], anchor stays s2
        TranscriptRangeHelper.applySelection(clickedID: s5.id, isShiftPressed: true, in: all, selectedIDs: &sel, anchorID: &anchor, baseSelection: &base)
        XCTAssertEqual(sel, [s2.id, s3.id, s4.id, s5.id])
        XCTAssertEqual(anchor, s2.id)

        // Shift+Click s3 -> shrinks back to [s2, s3]!
        TranscriptRangeHelper.applySelection(clickedID: s3.id, isShiftPressed: true, in: all, selectedIDs: &sel, anchorID: &anchor, baseSelection: &base)
        XCTAssertEqual(sel, [s2.id, s3.id])
    }

    // MARK: - Cost-Safety Guardrails (Hallucination Loop, Max Duration, Hard Budget Cap)

    func testSilenceHallucinationLoopTriggersAutoStopEvenWithBackgroundHum() {
        XCTAssertTrue(SilenceGuardState.isLikelySilenceHallucination("so"))
        XCTAssertTrue(SilenceGuardState.isLikelySilenceHallucination("... ... ..."))
        XCTAssertTrue(SilenceGuardState.isLikelySilenceHallucination("Thank you."))
        XCTAssertTrue(SilenceGuardState.isLikelySilenceHallucination("このように、私は、私のお気に入りのために、私は、私のお気に入りのために、私は、私のお気に入りのために"))
        XCTAssertFalse(SilenceGuardState.isLikelySilenceHallucination("We should ship the new onboarding flow next Tuesday."))

        var state = SilenceGuardState()
        for _ in 1...SilenceGuardState.hallucinationTriggerCount {
            state.recordLiveSegment(text: "so")
        }

        // Even with faint hum (audioLevel 0.08 >= 0.03), hallucination loop triggers prompt & 10s countdown
        let promptAction = state.tick(audioLevel: 0.08, enabled: true, thresholdMinutes: 5, autoStopEnabled: true)
        XCTAssertEqual(promptAction, .showPrompt)
        XCTAssertEqual(state.countdownSeconds, 10)

        for _ in 1...9 {
            XCTAssertEqual(state.tick(audioLevel: 0.08, enabled: true, thresholdMinutes: 5, autoStopEnabled: true), .none)
        }
        XCTAssertEqual(state.tick(audioLevel: 0.08, enabled: true, thresholdMinutes: 5, autoStopEnabled: true), .autoStop)
    }

    func testMaxRecordingDurationSafetyCapTriggersStop() {
        var state = SilenceGuardState()
        // Under 4h cap -> no stop
        XCTAssertEqual(
            state.tick(audioLevel: 0.5, enabled: true, thresholdMinutes: 5, autoStopEnabled: true, elapsedSeconds: 3 * 3600, maxRecordingHours: 4),
            .none
        )
        // At 4h cap -> triggers maxDurationStop even while audio is present
        XCTAssertEqual(
            state.tick(audioLevel: 0.5, enabled: true, thresholdMinutes: 5, autoStopEnabled: true, elapsedSeconds: 4 * 3600, maxRecordingHours: 4),
            .maxDurationStop
        )
    }

    func testHardMonthlyBudgetCapEnforcement() {
        XCTAssertFalse(AIService.isMonthlyBudgetExceeded(spentUSD: 10.0, budgetUSD: 0.0, enforce: true))
        XCTAssertFalse(AIService.isMonthlyBudgetExceeded(spentUSD: 4.99, budgetUSD: 5.0, enforce: true))
        XCTAssertTrue(AIService.isMonthlyBudgetExceeded(spentUSD: 5.0, budgetUSD: 5.0, enforce: true))
        XCTAssertTrue(AIService.isMonthlyBudgetExceeded(spentUSD: 7.25, budgetUSD: 5.0, enforce: true))
        XCTAssertFalse(AIService.isMonthlyBudgetExceeded(spentUSD: 7.25, budgetUSD: 5.0, enforce: false))
    }

    func testRemoteOpenThaiPricingIsMeteredWhileLocalRemainsFree() {
        let catalog = PricingCatalog.fallback
        let remoteLLM = catalog.calculateCostAndSavings(
            provider: "openthai",
            model: "typhoon-v2.5-30b-a3b-instruct",
            billingMode: .apiMetered,
            inputTokens: 1_000_000,
            outputTokens: 500_000,
            cachedInputTokens: 0,
            audioSeconds: 0,
            imageCount: 0
        )
        XCTAssertEqual(remoteLLM.costUSD, 1.50, accuracy: 0.0001)
        XCTAssertEqual(remoteLLM.savingsUSD, 0.0, accuracy: 0.0001)

        let remoteOCR = catalog.calculateCostAndSavings(
            provider: "openthai_ocr",
            model: "typhoon-ocr-preview",
            billingMode: .apiMetered,
            inputTokens: 0,
            outputTokens: 0,
            cachedInputTokens: 0,
            audioSeconds: 0,
            imageCount: 2
        )
        XCTAssertEqual(remoteOCR.costUSD, 0.003, accuracy: 0.0001)

        let localLLM = catalog.calculateCostAndSavings(
            provider: "openthai",
            model: "openthai2.0",
            billingMode: .localFree,
            inputTokens: 1_000_000,
            outputTokens: 500_000,
            cachedInputTokens: 0,
            audioSeconds: 0,
            imageCount: 0
        )
        XCTAssertEqual(localLLM.costUSD, 0.0, accuracy: 0.0001)
        XCTAssertGreaterThan(localLLM.savingsUSD, 0.0)
    }

    func testGeminiAudioInputAndAnthropicCacheCreationPricingAccuracy() {
        let catalog = PricingCatalog.fallback

        // Gemini 2.5 Flash: 1M audio input ($1.00) + 1M text input ($0.30) + 1M output ($2.50) = $3.80
        let geminiAudioJSON: [String: Any] = [
            "usageMetadata": [
                "promptTokenCount": 2_000_000,
                "candidatesTokenCount": 1_000_000,
                "promptTokensDetails": [
                    ["modality": "TEXT", "tokenCount": 1_000_000],
                    ["modality": "AUDIO", "tokenCount": 1_000_000]
                ]
            ]
        ]
        let gUsage = AIUsageTracker.extractGeminiUsage(from: geminiAudioJSON)
        XCTAssertEqual(gUsage?.audioInputTokens, 1_000_000)
        let gCost = catalog.calculateCostAndSavings(
            provider: "gemini",
            model: "gemini-2.5-flash",
            billingMode: .apiMetered,
            inputTokens: gUsage?.inputTokens ?? 0,
            outputTokens: gUsage?.outputTokens ?? 0,
            cachedInputTokens: gUsage?.cachedInputTokens ?? 0,
            audioSeconds: 60,
            imageCount: 0,
            audioInputTokens: gUsage?.audioInputTokens ?? 0
        )
        XCTAssertEqual(gCost.costUSD, 3.80, accuracy: 0.0001)

        // Anthropic Sonnet 4: 1M regular input ($3.00) + 1M cache_creation (1.25x = $3.75) + 1M cache_read ($0.30) = $7.05
        let anthropicJSON: [String: Any] = [
            "usage": [
                "input_tokens": 1_000_000,
                "cache_creation_input_tokens": 1_000_000,
                "cache_read_input_tokens": 1_000_000,
                "output_tokens": 0
            ]
        ]
        let aUsage = AIUsageTracker.extractAnthropicUsage(from: anthropicJSON)
        XCTAssertEqual(aUsage?.cacheCreationInputTokens, 1_000_000)
        let aCost = catalog.calculateCostAndSavings(
            provider: "claude_api",
            model: "claude-sonnet-4-5",
            billingMode: .apiMetered,
            inputTokens: aUsage?.inputTokens ?? 0,
            outputTokens: aUsage?.outputTokens ?? 0,
            cachedInputTokens: aUsage?.cachedInputTokens ?? 0,
            audioSeconds: 0,
            imageCount: 0,
            cacheCreationInputTokens: aUsage?.cacheCreationInputTokens ?? 0
        )
        XCTAssertEqual(aCost.costUSD, 7.05, accuracy: 0.0001)
    }

    func testProactiveBudgetThresholdEvaluation() {
        // Off when budget is 0
        XCTAssertNil(AIUsageTracker.evaluateBudgetThresholdCrossed(spentUSD: 10.0, budgetUSD: 0.0, lastAlertedThreshold: 0))
        // Under 80% -> no alert
        XCTAssertNil(AIUsageTracker.evaluateBudgetThresholdCrossed(spentUSD: 7.99, budgetUSD: 10.0, lastAlertedThreshold: 0))
        // Crosses 80% -> warning80 once
        XCTAssertEqual(AIUsageTracker.evaluateBudgetThresholdCrossed(spentUSD: 8.0, budgetUSD: 10.0, lastAlertedThreshold: 0), .warning80)
        XCTAssertNil(AIUsageTracker.evaluateBudgetThresholdCrossed(spentUSD: 9.5, budgetUSD: 10.0, lastAlertedThreshold: 80))
        // Crosses 100% -> exceeded100 once
        XCTAssertEqual(AIUsageTracker.evaluateBudgetThresholdCrossed(spentUSD: 10.0, budgetUSD: 10.0, lastAlertedThreshold: 80), .exceeded100)
        XCTAssertNil(AIUsageTracker.evaluateBudgetThresholdCrossed(spentUSD: 12.0, budgetUSD: 10.0, lastAlertedThreshold: 100))
    }

    func testAutoFallbackToLocalOnBudgetCap() {
        var settings = AppSettings()
        settings.monthlyBudgetUSD = 5.0
        settings.fallbackToLocalOnBudgetCap = true
        settings.openThaiLLMBaseURL = "http://127.0.0.1:8000/v1"

        // Paid cloud provider falls back when spent >= budget
        XCTAssertTrue(AIService.shouldFallbackToLocalForBudget(provider: .gemini, settings: settings, spentUSD: 5.0))
        XCTAssertTrue(AIService.shouldFallbackToLocalForBudget(provider: .claudeAPI, settings: settings, spentUSD: 6.0))
        XCTAssertFalse(AIService.shouldFallbackToLocalForBudget(provider: .gemini, settings: settings, spentUSD: 4.99))

        // Local & CLI providers never trigger paid fallback
        XCTAssertFalse(AIService.shouldFallbackToLocalForBudget(provider: .onDevice, settings: settings, spentUSD: 10.0))
        XCTAssertFalse(AIService.shouldFallbackToLocalForBudget(provider: .openThai, settings: settings, spentUSD: 10.0))
        XCTAssertFalse(AIService.shouldFallbackToLocalForBudget(provider: .claudeCLI, settings: settings, spentUSD: 10.0))

        // Disabled setting does not fallback
        settings.fallbackToLocalOnBudgetCap = false
        XCTAssertFalse(AIService.shouldFallbackToLocalForBudget(provider: .gemini, settings: settings, spentUSD: 10.0))
    }

    func testOutputTokenCapKeyAndLiveDigestSettingDefault() {
        XCTAssertEqual(AIService.defaultMaxOutputTokens, 8192)
        XCTAssertEqual(AIService.openAIMaxTokensKey(for: "gpt-4o-mini"), "max_tokens")
        XCTAssertEqual(AIService.openAIMaxTokensKey(for: "gpt-4.1"), "max_tokens")
        XCTAssertEqual(AIService.openAIMaxTokensKey(for: "o3-mini"), "max_completion_tokens")
        XCTAssertEqual(AIService.openAIMaxTokensKey(for: "gpt-5-mini"), "max_completion_tokens")

        let defaults = AppSettings()
        XCTAssertTrue(defaults.enableLiveMeetingDigest)
    }

    func testPreflightCostEstimation() {
        let catalog = PricingCatalog.fallback
        // 30,000 chars ~= 10,000 input tokens ($0.003) + 1,500 output tokens ($0.00375) = $0.00675 on Gemini 2.5 Flash
        let usd = AIUsageTracker.estimateTextCallCostUSD(
            catalog: catalog,
            provider: "gemini",
            model: "gemini-2.5-flash",
            billingMode: .apiMetered,
            inputChars: 30_000,
            estimatedOutputTokens: 1_500
        )
        XCTAssertEqual(usd, 0.00675, accuracy: 0.0001)

        // Local free always estimates $0
        let localUsd = AIUsageTracker.estimateTextCallCostUSD(
            catalog: catalog,
            provider: "on_device",
            model: "",
            billingMode: .localFree,
            inputChars: 30_000,
            estimatedOutputTokens: 1_500
        )
        XCTAssertEqual(localUsd, 0.0, accuracy: 0.0001)
    }

    // MARK: - Meeting Auto-Detection False Positive Prevention

    func testMeetingDetectionIgnoresBackgroundChatAppsWhenAnotherAppUsesMic() {
        // Repro: User uses Voice Mode in Antigravity while LINE, Slack, and Discord are open in background.
        let windows = [
            MeetingWindowSnapshot(bundleID: "com.google.antigravity", title: "Antigravity"),
            MeetingWindowSnapshot(bundleID: "jp.naver.line.mac", title: "LINE"),
            MeetingWindowSnapshot(bundleID: "com.tinyspeck.slackmacgap", title: "Slack - Wipa Workspace"),
            MeetingWindowSnapshot(bundleID: "com.hnc.Discord", title: "#general - Discord")
        ]
        let running: Set<String> = [
            "com.google.antigravity",
            "jp.naver.line.mac",
            "com.tinyspeck.slackmacgap",
            "com.hnc.Discord"
        ]

        let result = MeetingDetectionService.matchConferencingApp(
            visibleWindows: windows,
            runningBundleIDs: running,
            frontmostBundleID: "com.google.antigravity",
            ignoredIDs: []
        )
        XCTAssertNil(result)

        // Even with no visible windows (minimized LINE in background), never fall back to LINE.
        let minimizedResult = MeetingDetectionService.matchConferencingApp(
            visibleWindows: [],
            runningBundleIDs: running,
            frontmostBundleID: "com.google.antigravity",
            ignoredIDs: []
        )
        XCTAssertNil(minimizedResult)
    }

    func testMeetingDetectionDetectsActiveCallOnChatAppsAndDedicatedApps() {
        // Explicit LINE Call window (English or Thai) should still trigger.
        let lineCall = MeetingDetectionService.matchConferencingApp(
            visibleWindows: [
                MeetingWindowSnapshot(bundleID: "com.google.antigravity", title: "Antigravity"),
                MeetingWindowSnapshot(bundleID: "jp.naver.line.mac", title: "Voice Call")
            ],
            runningBundleIDs: ["com.google.antigravity", "jp.naver.line.mac"],
            frontmostBundleID: "com.google.antigravity",
            ignoredIDs: []
        )
        XCTAssertEqual(lineCall?.appName, "LINE Call")
        XCTAssertEqual(lineCall?.identifier, "jp.naver.line.mac")

        let thaiLineCall = MeetingDetectionService.matchConferencingApp(
            visibleWindows: [
                MeetingWindowSnapshot(bundleID: "jp.naver.line.mac", title: "โทรด้วยเสียง")
            ],
            runningBundleIDs: ["jp.naver.line.mac"],
            frontmostBundleID: "com.google.Chrome",
            ignoredIDs: []
        )
        XCTAssertEqual(thaiLineCall?.appName, "LINE Call")

        // Slack Huddle window should trigger.
        let slackHuddle = MeetingDetectionService.matchConferencingApp(
            visibleWindows: [
                MeetingWindowSnapshot(bundleID: "com.tinyspeck.slackmacgap", title: "Huddle - #eng")
            ],
            runningBundleIDs: ["com.tinyspeck.slackmacgap"],
            frontmostBundleID: "com.google.antigravity",
            ignoredIDs: []
        )
        XCTAssertEqual(slackHuddle?.appName, "Slack Huddle")

        // Idle Zoom background window should NOT trigger when Antigravity is frontmost.
        let idleZoom = MeetingDetectionService.matchConferencingApp(
            visibleWindows: [
                MeetingWindowSnapshot(bundleID: "com.google.antigravity", title: "Antigravity"),
                MeetingWindowSnapshot(bundleID: "us.zoom.xos", title: "Zoom Workplace")
            ],
            runningBundleIDs: ["com.google.antigravity", "us.zoom.xos"],
            frontmostBundleID: "com.google.antigravity",
            ignoredIDs: []
        )
        XCTAssertNil(idleZoom)

        // Active Zoom Meeting window behind another app SHOULD trigger.
        let activeZoom = MeetingDetectionService.matchConferencingApp(
            visibleWindows: [
                MeetingWindowSnapshot(bundleID: "com.google.antigravity", title: "Antigravity"),
                MeetingWindowSnapshot(bundleID: "us.zoom.xos", title: "Zoom Meeting")
            ],
            runningBundleIDs: ["com.google.antigravity", "us.zoom.xos"],
            frontmostBundleID: "com.google.antigravity",
            ignoredIDs: []
        )
        XCTAssertEqual(activeZoom?.appName, "Zoom")

        // Frontmost Zoom even without window title (no Screen Recording permission) SHOULD trigger.
        let frontmostZoom = MeetingDetectionService.matchConferencingApp(
            visibleWindows: [
                MeetingWindowSnapshot(bundleID: "us.zoom.xos", title: "")
            ],
            runningBundleIDs: ["us.zoom.xos"],
            frontmostBundleID: "us.zoom.xos",
            ignoredIDs: []
        )
        XCTAssertEqual(frontmostZoom?.appName, "Zoom")

        // Google Meet in Chrome behind Antigravity SHOULD trigger.
        let googleMeet = MeetingDetectionService.matchConferencingApp(
            visibleWindows: [
                MeetingWindowSnapshot(bundleID: "com.google.antigravity", title: "Antigravity"),
                MeetingWindowSnapshot(bundleID: "com.google.Chrome", title: "Meet - abc-defg-hij - Google Chrome")
            ],
            runningBundleIDs: ["com.google.antigravity", "com.google.Chrome"],
            frontmostBundleID: "com.google.antigravity",
            ignoredIDs: []
        )
        XCTAssertEqual(googleMeet?.appName, "Google Meet")
        XCTAssertEqual(googleMeet?.identifier, "web.google_meet")
    }

    func testLiveTranscriptOverlapDeduplication() {
        let deduped = LiveMeetingTranscriptionService.deduplicateOverlapPrefix(
            previousText: "the closer you can get to",
            newText: "can get to the edit you're imagining."
        )
        XCTAssertEqual(deduped, "the edit you're imagining.")

        // No overlap -> unchanged
        let unchanged = LiveMeetingTranscriptionService.deduplicateOverlapPrefix(
            previousText: "The difference is in the details.",
            newText: "In a reel, I might spend"
        )
        XCTAssertEqual(unchanged, "In a reel, I might spend")
    }

    func testLiveTranscriptWhisperLanguageLock() {
        // Explicit settings always respected
        XCTAssertEqual(
            LiveMeetingTranscriptionService.preferredWhisperLanguage(configured: .thai, recentTrackTexts: []),
            "th"
        )
        XCTAssertEqual(
            LiveMeetingTranscriptionService.preferredWhisperLanguage(configured: .english, recentTrackTexts: ["สวัสดีครับ", "ทดสอบภาษาไทย"]),
            "en"
        )

        // Auto mode with English segments stays "auto"
        XCTAssertEqual(
            LiveMeetingTranscriptionService.preferredWhisperLanguage(
                configured: .auto,
                recentTrackTexts: ["GPT 6.3 Astra did.", "And that's only day one."]
            ),
            "auto"
        )

        // Auto mode with >= 2 Thai-dominant segments locks to "th" (even with English tech terms)
        XCTAssertEqual(
            LiveMeetingTranscriptionService.preferredWhisperLanguage(
                configured: .auto,
                recentTrackTexts: ["ผมว่ามันไปไกลละ หลายๆ คนบอกว่า", "AI มันก็ทำงานได้ปกติ"]
            ),
            "th"
        )
    }

    func testAutoSlideRevisitThresholdsNeverExceedChangeTrigger() {
        for sensitivity in AutoSlideSensitivity.allCases {
            let t = SlideFrameFingerprint.revisitThresholds(for: sensitivity)
            XCTAssertLessThan(t.nearIdentical, t.strict, "nearIdentical must be < strict for \(sensitivity)")
            XCTAssertLessThan(t.strict, t.strongHash, "strict must be < strongHash for \(sensitivity)")
            XCTAssertLessThan(
                t.strongHash,
                sensitivity.changedTileRatioThreshold,
                "strongHash revisit ratio must stay strictly below changedTileRatioThreshold for \(sensitivity) so real slide changes are never swallowed"
            )
            // A slide that crossed the trigger threshold must NOT be treated as a revisit even with hamming=0
            XCTAssertFalse(
                SlideFrameFingerprint.isRevisitMatch(
                    hamming: 0,
                    changedRatio: sensitivity.changedTileRatioThreshold,
                    sensitivity: sensitivity
                ),
                "Triggered slide change should not be swallowed as revisit for \(sensitivity)"
            )
            // A tiny noise delta (e.g. 1.5% cursor/scrubber flicker) SHOULD match as a revisit
            XCTAssertTrue(
                SlideFrameFingerprint.isRevisitMatch(
                    hamming: 0,
                    changedRatio: 0.015,
                    sensitivity: sensitivity
                ),
                "Near-identical frame should match as revisit for \(sensitivity)"
            )
        }
    }

    func testAutoSlideFindBestRevisitMatchDistinguishesTemplateSlideFromRevisit() {
        let count = SlideFrameFingerprint.width * SlideFrameFingerprint.height
        let basePixels = [UInt8](repeating: 240, count: count)
        let slideA = SlideFrameFingerprint(pixels: basePixels, dHash: 0x0F0F_0F0F_0F0F_0F0F)

        // Slide B shares the exact same dHash (e.g., same white template) but changes ~15% of inner tiles
        var slideBPixels = basePixels
        for y in 40..<100 {
            for x in 40..<180 {
                slideBPixels[y * SlideFrameFingerprint.width + x] = 30
            }
        }
        let slideB = SlideFrameFingerprint(pixels: slideBPixels, dHash: slideA.dHash)

        let idA = UUID()
        let emptyMask = [Bool](repeating: false, count: SlideFrameFingerprint.tileCount)

        // Slide B changed >12% of tiles -> must NOT be falsely deduplicated against Slide A on Balanced or Sensitive
        XCTAssertNil(
            SlideFrameFingerprint.findBestRevisitMatch(
                fingerprint: slideB,
                committed: [(slideID: idA, fingerprint: slideA)],
                mask: emptyMask,
                sensitivity: .balanced
            )
        )
        XCTAssertNil(
            SlideFrameFingerprint.findBestRevisitMatch(
                fingerprint: slideB,
                committed: [(slideID: idA, fingerprint: slideA)],
                mask: emptyMask,
                sensitivity: .sensitive
            )
        )

        // Returning to Slide A SHOULD match idA
        let revisit = SlideFrameFingerprint.findBestRevisitMatch(
            fingerprint: slideA,
            committed: [(slideID: idA, fingerprint: slideA), (slideID: UUID(), fingerprint: slideB)],
            mask: emptyMask,
            sensitivity: .balanced
        )
        XCTAssertEqual(revisit?.slideID, idA)
    }

    func testAutoSlideBlankOrBlackCanvasDetectsOccludedBrowserVideoWithChrome() {
        let w = SlideFrameFingerprint.width
        let h = SlideFrameFingerprint.height
        let count = w * h

        // 1. Pure solid black frame -> blank
        let pureBlack = SlideFrameFingerprint(pixels: [UInt8](repeating: 8, count: count), dHash: 0)
        XCTAssertTrue(pureBlack.isBlankOrBlackCanvas())

        // 2. Occluded Zoom/browser window: bright top toolbar + 2 tiny bottom-right reaction icons,
        //    while the inner video/slide canvas is solid black (exact Slide #73 scenario).
        var occludedZoom = [UInt8](repeating: 10, count: count)
        // Bright top chrome bar (y: 0..<24)
        for y in 0..<24 {
            for x in 0..<w {
                occludedZoom[y * w + x] = (x % 6 == 0) ? 235 : 42
            }
        }
        // Two tiny bright reaction icons in bottom-right corner (inside 1-2 tiles)
        for y in 146..<154 {
            for x in 272..<280 {
                occludedZoom[y * w + x] = 190
            }
        }
        let occludedFP = SlideFrameFingerprint(pixels: occludedZoom, dHash: 0)
        XCTAssertFalse(occludedFP.isMostlyUniform(), "Top chrome should make full-frame stdDev non-uniform")
        XCTAssertTrue(occludedFP.isBlankOrBlackCanvas(), "Occluded black video canvas with chrome must be detected as blank")

        // 3. Legitimate dark-mode title slide (white centered heading across 6+ core tiles) -> NOT blank
        var darkTitleSlide = [UInt8](repeating: 12, count: count)
        for y in 74..<96 {
            for x in 80..<240 {
                darkTitleSlide[y * w + x] = ((x + y) % 3 == 0) ? 245 : 12
            }
        }
        let darkTitleFP = SlideFrameFingerprint(pixels: darkTitleSlide, dHash: 0)
        XCTAssertFalse(darkTitleFP.isBlankOrBlackCanvas(), "Dark-mode slide with centered title must NOT be treated as blank")

        // 4. Legitimate minimalist light slide (white background + small dark heading) -> NOT blank
        var lightMinimalSlide = [UInt8](repeating: 248, count: count)
        for y in 82..<92 {
            for x in 110..<210 {
                lightMinimalSlide[y * w + x] = (x % 2 == 0) ? 25 : 248
            }
        }
        let lightMinimalFP = SlideFrameFingerprint(pixels: lightMinimalSlide, dHash: 0)
        XCTAssertFalse(lightMinimalFP.isBlankOrBlackCanvas(), "Minimalist light slide must NOT be treated as blank")
    }

    func testWindowVisibilityEvaluationDetectsOccludedAndOffScreenWindows() {
        let ownPID: pid_t = 100
        let zoomID: CGWindowID = 500
        let zoomRect = CGRect(x: 100, y: 100, width: 1000, height: 700)

        // 1. Not in on-screen window list -> offScreen (another Space or minimized)
        XCTAssertEqual(
            SystemMeetingCaptureService.evaluateWindowVisibility(
                targetWindowID: zoomID,
                windowEntries: [
                    (windowID: 600, layer: 0, alpha: 1.0, ownerPID: 200, bounds: CGRect(x: 0, y: 0, width: 1440, height: 900))
                ],
                ownPID: ownPID
            ),
            .offScreen
        )

        // 2. Covered only by Wipa's own floating panel -> visible
        XCTAssertEqual(
            SystemMeetingCaptureService.evaluateWindowVisibility(
                targetWindowID: zoomID,
                windowEntries: [
                    (windowID: 101, layer: 0, alpha: 1.0, ownerPID: ownPID, bounds: CGRect(x: 0, y: 0, width: 1440, height: 900)),
                    (windowID: zoomID, layer: 0, alpha: 1.0, ownerPID: 300, bounds: zoomRect)
                ],
                ownPID: ownPID
            ),
            .visible
        )

        // 3. Covered by maximized app window in front -> occluded
        XCTAssertEqual(
            SystemMeetingCaptureService.evaluateWindowVisibility(
                targetWindowID: zoomID,
                windowEntries: [
                    (windowID: 600, layer: 0, alpha: 1.0, ownerPID: 200, bounds: CGRect(x: 0, y: 0, width: 1440, height: 900)),
                    (windowID: zoomID, layer: 0, alpha: 1.0, ownerPID: 300, bounds: zoomRect)
                ],
                ownPID: ownPID
            ),
            .occluded
        )

        // 4. Covered by two side-by-side app windows in front -> occluded
        XCTAssertEqual(
            SystemMeetingCaptureService.evaluateWindowVisibility(
                targetWindowID: zoomID,
                windowEntries: [
                    (windowID: 601, layer: 0, alpha: 1.0, ownerPID: 201, bounds: CGRect(x: 0, y: 0, width: 600, height: 900)),
                    (windowID: 602, layer: 0, alpha: 1.0, ownerPID: 202, bounds: CGRect(x: 600, y: 0, width: 840, height: 900)),
                    (windowID: zoomID, layer: 0, alpha: 1.0, ownerPID: 300, bounds: zoomRect)
                ],
                ownPID: ownPID
            ),
            .occluded
        )

        // 5. Front window is on a different monitor (non-overlapping) -> visible
        XCTAssertEqual(
            SystemMeetingCaptureService.evaluateWindowVisibility(
                targetWindowID: zoomID,
                windowEntries: [
                    (windowID: 600, layer: 0, alpha: 1.0, ownerPID: 200, bounds: CGRect(x: 1500, y: 0, width: 1440, height: 900)),
                    (windowID: zoomID, layer: 0, alpha: 1.0, ownerPID: 300, bounds: zoomRect)
                ],
                ownPID: ownPID
            ),
            .visible
        )
    }

    func testSafeWindowRebindNeverHijacksUnrelatedBrowserWindow() {
        let githubWindow = CapturableWindowOption(
            id: 101,
            appName: "Google Chrome",
            title: "Pull Requests — GitHub",
            processID: 200,
            bundleIdentifier: "com.google.Chrome",
            width: 1440,
            height: 900
        )
        let zoomWebWindow = CapturableWindowOption(
            id: 102,
            appName: "Google Chrome",
            title: "Zoom Meeting — app.zoom.us",
            processID: 200,
            bundleIdentifier: "com.google.Chrome",
            width: 960,
            height: 640
        )
        let nativeZoomMeeting = CapturableWindowOption(
            id: 201,
            appName: "zoom.us",
            title: "Zoom Meeting",
            processID: 300,
            bundleIdentifier: "us.zoom.xos",
            width: 1280,
            height: 800
        )

        // 1. Browser meeting window closed and only unrelated GitHub window remains -> MUST return nil (no hijack)
        XCTAssertNil(
            SystemMeetingCaptureService.selectSafeRebindCandidate(
                previousAppName: "Google Chrome",
                previousBundleID: "com.google.Chrome",
                previousTitle: "Zoom Meeting — app.zoom.us",
                candidates: [githubWindow]
            )
        )

        // 2. Browser recreated Zoom window alongside a LARGER GitHub window -> MUST match Zoom by title, not size
        let reboundBrowser = SystemMeetingCaptureService.selectSafeRebindCandidate(
            previousAppName: "Google Chrome",
            previousBundleID: "com.google.Chrome",
            previousTitle: "Q4 Planning — app.zoom.us",
            candidates: [githubWindow, zoomWebWindow]
        )
        XCTAssertEqual(reboundBrowser?.id, zoomWebWindow.id)

        // 3. Dedicated native meeting app recreated its single window (e.g. lobby -> meeting) -> safely re-binds
        let reboundNative = SystemMeetingCaptureService.selectSafeRebindCandidate(
            previousAppName: "zoom.us",
            previousBundleID: "us.zoom.xos",
            previousTitle: "Zoom Workplace",
            candidates: [nativeZoomMeeting]
        )
        XCTAssertEqual(reboundNative?.id, nativeZoomMeeting.id)
    }

    func testSelectiveFramingAndNormalizedCropRectMath() {
        // 1. Convert dragged screen selection inside a Zoom window into window-relative [0,1] coords
        let zoomWindowRect = CGRect(x: 100, y: 50, width: 1000, height: 800)
        let draggedSlideArea = CGRect(x: 200, y: 150, width: 700, height: 500)
        let norm = NormalizedCropRect.fromScreenRect(draggedSlideArea, inside: zoomWindowRect)
        XCTAssertNotNil(norm)
        XCTAssertEqual(norm!.x, 0.10, accuracy: 0.001)
        XCTAssertEqual(norm!.y, 0.125, accuracy: 0.001)
        XCTAssertEqual(norm!.width, 0.70, accuracy: 0.001)
        XCTAssertEqual(norm!.height, 0.625, accuracy: 0.001)

        // When window is resized to 2000x1600 pixels, the normalized rect tracks proportionally
        let px = norm!.pixelRect(in: 2000, imageHeight: 1600)
        XCTAssertEqual(px.origin.x, 200, accuracy: 1.0)
        XCTAssertEqual(px.origin.y, 200, accuracy: 1.0)
        XCTAssertEqual(px.size.width, 1400, accuracy: 1.0)
        XCTAssertEqual(px.size.height, 1000, accuracy: 1.0)

        // 2. hideBrowserChrome trims top 12% only for browsers, not native apps
        let chromeCrop = SystemMeetingCaptureService.effectiveCropRect(
            framing: .hideBrowserChrome,
            lockedCropRect: nil,
            isBrowser: true
        )
        XCTAssertEqual(chromeCrop?.y, 0.12)
        XCTAssertEqual(chromeCrop?.height, 0.88)

        XCTAssertNil(
            SystemMeetingCaptureService.effectiveCropRect(
                framing: .hideBrowserChrome,
                lockedCropRect: nil,
                isBrowser: false
            )
        )

        // 3. lockedRegion returns the user's clamped custom viewport
        let locked = SystemMeetingCaptureService.effectiveCropRect(
            framing: .lockedRegion,
            lockedCropRect: norm,
            isBrowser: false
        )
        XCTAssertEqual(locked, norm)
    }

    func testFastMajorSlideFlipCommitsInOneSettledTickWithoutCatchingMidAnimation() {
        // Rock-steady major slide flip on Balanced/Conservative commits in 1 tick so fast slides aren't missed
        XCTAssertEqual(
            SlideFrameFingerprint.requiredStableTicks(for: .balanced, isMajorSlideFlip: true, frameMotionRatio: 0.02),
            1
        )
        XCTAssertEqual(
            SlideFrameFingerprint.requiredStableTicks(for: .conservative, isMajorSlideFlip: true, frameMotionRatio: 0.03),
            1
        )
        // Still animating (frameMotionRatio >= 0.06) -> keeps full stability wait
        XCTAssertEqual(
            SlideFrameFingerprint.requiredStableTicks(for: .balanced, isMajorSlideFlip: true, frameMotionRatio: 0.09),
            AutoSlideSensitivity.balanced.stableTicksRequired
        )
        // Minor change -> keeps full stability wait
        XCTAssertEqual(
            SlideFrameFingerprint.requiredStableTicks(for: .balanced, isMajorSlideFlip: false, frameMotionRatio: 0.01),
            AutoSlideSensitivity.balanced.stableTicksRequired
        )
    }

    func testMeetingSlideSnapshotIsStarredDefaultsFalseAndRoundTrips() throws {
        // Legacy JSON without isStarred decodes safely as false
        let legacyJSON = #"{"timestamp": 12.5, "imageFileName": "slide-1.png"}"#.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(MeetingSlideSnapshot.self, from: legacyJSON)
        XCTAssertFalse(decodedLegacy.isStarred)
        XCTAssertFalse(decodedLegacy.isAutoCaptured)

        // New manual snapshot defaults to not starred
        let manual = MeetingSlideSnapshot(timestamp: 30.0, imageFileName: "slide-2.png")
        XCTAssertFalse(manual.isStarred)

        // Starred snapshot round-trips cleanly
        var starred = manual
        starred.isStarred = true
        let encoded = try JSONEncoder().encode(starred)
        let decoded = try JSONDecoder().decode(MeetingSlideSnapshot.self, from: encoded)
        XCTAssertTrue(decoded.isStarred)
    }

    // MARK: - Termination Guard & Display-Sleep SCStream Recovery

    func testTerminationGuardBlocksBackgroundQuitDuringActiveRecording() {
        // Idle app can always quit cleanly (Cmd+Q, Dock Quit, or system)
        XCTAssertEqual(
            WipaTerminationGuard.evaluate(hasActiveRecording: false, isAppActive: false, quitReasonCode: nil),
            .allow
        )
        XCTAssertEqual(
            WipaTerminationGuard.evaluate(hasActiveRecording: false, isAppActive: true, quitReasonCode: nil),
            .allow
        )

        // Background daemon Quit AppleEvent (e.g. macOS linkd AppIntents idle grace timer) while recording
        // must be cancelled silently without losing the active recording.
        XCTAssertEqual(
            WipaTerminationGuard.evaluate(hasActiveRecording: true, isAppActive: false, quitReasonCode: nil),
            .cancelSilently
        )

        // Foreground Cmd+Q / Quit menu while recording prompts user to Keep Recording vs Save & Quit
        XCTAssertEqual(
            WipaTerminationGuard.evaluate(hasActiveRecording: true, isAppActive: true, quitReasonCode: nil),
            .confirmWithUser
        )

        // macOS logout / restart / shutdown during active recording saves first and quits cleanly
        XCTAssertEqual(
            WipaTerminationGuard.evaluate(hasActiveRecording: true, isAppActive: false, quitReasonCode: 0x6C6F676F), // 'logo'
            .saveAndQuit
        )
        XCTAssertEqual(
            WipaTerminationGuard.evaluate(hasActiveRecording: true, isAppActive: false, quitReasonCode: 0x7273646E), // 'rsdn'
            .saveAndQuit
        )
    }

    func testSystemAudioStreamHealthDisplayWakeLifecycle() {
        var health = SystemAudioStreamHealth()
        health.recordBufferReceived()

        // Exhaust normal error retries while display is asleep -> enter waitingForDisplayWake
        for expected in 1...SystemAudioStreamHealth.maxErrorRecoveryAttempts {
            XCTAssertEqual(health.beginErrorRecovery(), expected)
            health.finishRecoveryAttempt(succeeded: false, wasErrorRecovery: true)
        }
        XCTAssertNil(health.beginErrorRecovery())
        XCTAssertTrue(health.hasPermanentStreamError)

        // Transition into display-wake wait clears permanent failure and suppresses SilenceGuard & stall checks
        health.enterWaitingForDisplayWake()
        XCTAssertTrue(health.isWaitingForDisplayWake)
        XCTAssertFalse(health.hasPermanentStreamError)
        XCTAssertTrue(health.shouldSuppressSilenceGuard)
        XCTAssertEqual(health.evaluateStall(secondsSinceLastActivity: 120, isPaused: false), .none)

        // Display wakes -> resumes recovery cleanly starting at attempt 1
        let wakeAttempt = health.resumeFromDisplayWake()
        XCTAssertEqual(wakeAttempt, 1)
        XCTAssertFalse(health.isWaitingForDisplayWake)
        XCTAssertTrue(health.isRecovering)
        XCTAssertFalse(health.hasPermanentStreamError)

        // Once audio buffers arrive again, all recovery flags reset
        health.recordBufferReceived()
        XCTAssertFalse(health.isRecovering)
        XCTAssertFalse(health.isWaitingForDisplayWake)
        XCTAssertFalse(health.shouldSuppressSilenceGuard)
    }

    func testDisplayUnavailableErrorDetection() {
        let noPrimaryDisplay = NSError(
            domain: "Wipa.ScreenCapture",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "No primary display found for system audio capture."]
        )
        XCTAssertTrue(SystemMeetingCaptureService.isDisplayUnavailableError(noPrimaryDisplay))

        let scStreamNoDisplays = NSError(
            domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain",
            code: -3807,
            userInfo: [NSLocalizedDescriptionKey: "Failed to find any displays or windows to capture"]
        )
        XCTAssertTrue(SystemMeetingCaptureService.isDisplayUnavailableError(scStreamNoDisplays))

        let unrelatedError = NSError(
            domain: "Wipa.Test",
            code: 99,
            userInfo: [NSLocalizedDescriptionKey: "Audio encoder failed"]
        )
        XCTAssertFalse(SystemMeetingCaptureService.isDisplayUnavailableError(unrelatedError))
    }

    func testRustWipaCoreFFIBridge() {
        // Verify live C-ABI linkage to shared/core/target/release/libwipa_core_ffi.a
        XCTAssertFalse(WipaCoreBridge.coreVersion.isEmpty)
        XCTAssertNotEqual(WipaCoreBridge.coreVersion, "unknown")

        // 64-bit dHash on strictly increasing 9x8 gradient -> all 64 bits set
        var grad = [UInt8](repeating: 0, count: 72)
        for row in 0..<8 {
            for col in 0..<9 {
                grad[row * 9 + col] = UInt8(col * 25)
            }
        }
        XCTAssertEqual(WipaCoreBridge.computeDHash64(luma9x8: grad), UInt64.max)

        // Silence hallucination detection via Rust FFI
        XCTAssertTrue(WipaCoreBridge.isLikelySilenceHallucination("... ..."))
        XCTAssertTrue(WipaCoreBridge.isLikelySilenceHallucination("Thank you."))
        XCTAssertFalse(WipaCoreBridge.isLikelySilenceHallucination("Let's review Q4 revenue targets."))

        // Dictation local cleanup via Rust FFI
        let cleaned = WipaCoreBridge.cleanDictationLocally(rawText: "  hello   world  ", style: .natural)
        XCTAssertEqual(cleaned, "hello world")

        // Pricing calculation via Rust FFI (embedded shared/pricing/pricing.json)
        let cost = WipaCoreBridge.calculateCost(
            provider: "gemini",
            model: "gemini-2.5-flash",
            billingMode: "api_metered",
            inputTokens: 1_000_000,
            outputTokens: 1_000_000
        )
        XCTAssertNotNil(cost)
        XCTAssertGreaterThan(cost?.costUSD ?? 0, 0)
    }
}
