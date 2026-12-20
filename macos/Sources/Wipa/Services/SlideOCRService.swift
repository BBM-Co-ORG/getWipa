import Foundation
import AppKit
import Vision

@MainActor
final class SlideOCRService: ObservableObject {
    static let shared = SlideOCRService()

    @Published var isServerReachable: Bool = false
    @Published var availableOCRModels: [String] = []
    @Published var isRunningOCR: Bool = false
    @Published var activeOCRMeetingIDs: Set<UUID> = []
    @Published var ocrProgressByMeeting: [UUID: (completed: Int, total: Int)] = [:]
    @Published var lastStatusNote: String = ""

    func isRunningOCR(for meetingID: UUID) -> Bool {
        activeOCRMeetingIDs.contains(meetingID)
    }

    private init() {}

    // MARK: - Server Health Check (Ollama / llama-server / vLLM OpenAI-Compatible)

    func checkServer(settings: AppSettings) async -> Bool {
        let base = settings.openThaiOCRBaseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + "/models") else {
            isServerReachable = false
            availableOCRModels = []
            return false
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 1.8
        let apiKey = settings.openThaiOCRAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                isServerReachable = false
                availableOCRModels = []
                return false
            }
            var models: [String] = []
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = json["data"] as? [[String: Any]] {
                models = list.compactMap { $0["id"] as? String }
            }
            availableOCRModels = models
            isServerReachable = true
            let wanted = settings.openThaiOCRModel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let hasModel = !models.isEmpty && (wanted.isEmpty || models.contains(where: { $0.lowercased().contains(wanted) || wanted.contains($0.lowercased()) }))
            if models.isEmpty {
                lastStatusNote = L10n.t(
                    "เชื่อมต่อ Server ได้ แต่ยังไม่ได้ติดตั้งโมเดล OCR (ใช้ Apple Vision On-Device แทนอัตโนมัติ)",
                    "Server reachable, but no OCR models pulled yet (using Apple Vision On-Device automatically)"
                )
            } else if hasModel {
                lastStatusNote = L10n.t(
                    "พร้อมใช้งาน OpenThai / Vision OCR (\(models.count) โมเดล)",
                    "OpenThai / Vision OCR ready (\(models.count) models)"
                )
            } else {
                lastStatusNote = L10n.t(
                    "เชื่อมต่อ Server ได้ แต่ยังไม่พบโมเดล \(settings.openThaiOCRModel) (ใช้ Apple Vision แทนอัตโนมัติ)",
                    "Server reachable, but model \(settings.openThaiOCRModel) not found (using Apple Vision automatically)"
                )
            }
            return hasModel
        } catch {
            isServerReachable = false
            availableOCRModels = []
            lastStatusNote = L10n.t(
                "ไม่พบ OpenThai OCR Server ที่ \(base) — ใช้ Apple Vision On-Device แทน",
                "OpenThai OCR server not reachable at \(base) — using Apple Vision On-Device"
            )
            return false
        }
    }

    // MARK: - Live End-to-End OCR Engine Tester (Tests Unsaved Draft Settings)

    func testOCREngine(settings: AppSettings) async -> EngineTestResult {
        let start = Date()
        func elapsedMs() -> Int { max(1, Int(Date().timeIntervalSince(start) * 1000)) }

        guard let testURL = createTestSampleImage() else {
            return EngineTestResult(
                success: false,
                title: L10n.t("ไม่สามารถสร้างภาพตัวอย่างสำหรับทดสอบ OCR ได้", "Failed to create sample OCR test image"),
                detail: "",
                latencyMs: elapsedMs()
            )
        }
        defer { try? FileManager.default.removeItem(at: testURL) }

        if settings.slideOCREngine == .openThaiOCR {
            let serverHasModel = await checkServer(settings: settings)
            if !serverHasModel {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ไม่พบโมเดล \(settings.openThaiOCRModel) บน OCR Server", "Model \(settings.openThaiOCRModel) Not Ready on OCR Server"),
                    detail: lastStatusNote,
                    latencyMs: elapsedMs()
                )
            }
            do {
                let text = try await callOpenThaiVisionOCR(imageURL: testURL, settings: settings)
                let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90))
                let badge = openThaiEngineBadge(for: settings)
                return EngineTestResult(
                    success: !clean.isEmpty,
                    title: L10n.t("ทดสอบ \(badge) สำเร็จ", "\(badge) Test Passed"),
                    detail: L10n.t("ข้อความที่อ่านได้: \"\(clean)\"", "Recognized: \"\(clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ OpenThai / Typhoon OCR ไม่สำเร็จ", "OpenThai / Typhoon OCR Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }
        }

        if settings.slideOCREngine == .geminiVision {
            let key = settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ยังไม่ได้ใส่ Gemini API Key", "Gemini API Key Required"),
                    detail: L10n.t("กรุณากรอก Gemini API Key ในแท็บ LLM Connections ก่อนใช้งาน Gemini Vision OCR", "Enter your Gemini API Key in LLM Connections before using Gemini Vision OCR."),
                    latencyMs: elapsedMs()
                )
            }
            do {
                let text = try await callGeminiVisionOCR(imageURL: testURL, settings: settings)
                let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ").prefix(90))
                return EngineTestResult(
                    success: !clean.isEmpty,
                    title: L10n.t("ทดสอบ Gemini Vision OCR สำเร็จ", "Gemini Vision OCR Test Passed"),
                    detail: L10n.t("ข้อความที่อ่านได้: \"\(clean)\"", "Recognized: \"\(clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ Gemini Vision OCR ไม่สำเร็จ", "Gemini Vision OCR Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }
        }

        if settings.slideOCREngine == .claudeVision {
            let key = settings.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ยังไม่ได้ใส่ Claude API Key", "Claude API Key Required"),
                    detail: L10n.t("กรุณากรอก Anthropic Claude API Key ในแท็บ LLM Connections ก่อนใช้งาน Claude Vision OCR", "Enter your Anthropic Claude API Key in LLM Connections before using Claude Vision OCR."),
                    latencyMs: elapsedMs()
                )
            }
            do {
                let text = try await callClaudeVisionOCR(imageURL: testURL, settings: settings)
                let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ").prefix(90))
                return EngineTestResult(
                    success: !clean.isEmpty,
                    title: L10n.t("ทดสอบ Claude Vision OCR สำเร็จ", "Claude Vision OCR Test Passed"),
                    detail: L10n.t("ข้อความที่อ่านได้: \"\(clean)\"", "Recognized: \"\(clean)\""),
                    latencyMs: elapsedMs()
                )
            } catch {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ทดสอบ Claude Vision OCR ไม่สำเร็จ", "Claude Vision OCR Test Failed"),
                    detail: error.localizedDescription,
                    latencyMs: elapsedMs()
                )
            }
        }

        let result = await extractText(from: testURL, settings: settings)
        let clean = String(result.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ").prefix(90))
        if clean.isEmpty {
            return EngineTestResult(
                success: false,
                title: L10n.t("ทดสอบ OCR ไม่พบข้อความ (\(result.engineUsed))", "OCR Test Returned Empty (\(result.engineUsed))"),
                detail: lastStatusNote,
                latencyMs: elapsedMs()
            )
        }
        return EngineTestResult(
            success: true,
            title: L10n.t("ทดสอบ OCR สำเร็จ (\(result.engineUsed))", "OCR Test Passed (\(result.engineUsed))"),
            detail: L10n.t("อ่านภาพตัวอย่างได้: \"\(clean)\"", "Recognized sample: \"\(clean)\""),
            latencyMs: elapsedMs()
        )
    }

    private func createTestSampleImage() -> URL? {
        let size = NSSize(width: 520, height: 120)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 28, weight: .bold),
            .foregroundColor: NSColor.black
        ]
        let sample = NSString(string: "Wipa OCR ทดสอบ 2026")
        sample.draw(at: NSPoint(x: 34, y: 42), withAttributes: attrs)
        image.unlockFocus()

        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return nil
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wipa-ocr-test-\(UUID().uuidString).png")
        do {
            try png.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Pluggable Slide OCR Execution

    func extractText(from imageURL: URL, settings: AppSettings) async -> (text: String, engineUsed: String) {
        guard FileManager.default.fileExists(atPath: imageURL.path) else {
            return ("", "")
        }

        switch settings.slideOCREngine {
        case .appleVision:
            let start = Date()
            let res = await recognizeWithAppleVision(imageURL: imageURL)
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            AIUsageTracker.shared.record(
                feature: .slideOCR,
                provider: "apple_vision",
                model: res.usedFastFallback ? "apple-vision-fast" : "apple-vision-accurate",
                billingMode: .localFree,
                imageCount: 1,
                latencyMs: latency,
                status: .success
            )
            return (res.text, res.usedFastFallback ? "Apple Vision (Fast)" : "Apple Vision")

        case .openThaiOCR:
            if let text = try? await callOpenThaiVisionOCR(imageURL: imageURL, settings: settings),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (text, openThaiEngineBadge(for: settings))
            }
            WipaLogger.shared.warning("SlideOCR", "OpenThai OCR endpoint failed — falling back to Apple Vision On-Device")
            let fallback = await recognizeWithAppleVision(imageURL: imageURL)
            return (fallback.text, fallback.usedFastFallback ? "Apple Vision (Fast Fallback)" : "Apple Vision (Fallback)")

        case .geminiVision:
            if let text = try? await callGeminiVisionOCR(imageURL: imageURL, settings: settings),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (text, "Gemini Vision")
            }
            WipaLogger.shared.warning("SlideOCR", "Gemini Vision OCR failed — falling back to Apple Vision On-Device")
            let fallback = await recognizeWithAppleVision(imageURL: imageURL)
            return (fallback.text, fallback.usedFastFallback ? "Apple Vision (Fast Fallback)" : "Apple Vision (Fallback)")

        case .claudeVision:
            if let text = try? await callClaudeVisionOCR(imageURL: imageURL, settings: settings),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (text, "Claude Vision")
            }
            WipaLogger.shared.warning("SlideOCR", "Claude Vision OCR failed — falling back to Apple Vision On-Device")
            let fallback = await recognizeWithAppleVision(imageURL: imageURL)
            return (fallback.text, fallback.usedFastFallback ? "Apple Vision (Fast Fallback)" : "Apple Vision (Fallback)")

        case .auto:
            let serverHasModel = await checkServer(settings: settings)
            if serverHasModel,
               let text = try? await callOpenThaiVisionOCR(imageURL: imageURL, settings: settings),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (text, openThaiEngineBadge(for: settings))
            }
            let res = await recognizeWithAppleVision(imageURL: imageURL)
            return (res.text, res.usedFastFallback ? "Apple Vision (Fast)" : "Apple Vision")
        }
    }

    private func openThaiEngineBadge(for settings: AppSettings) -> String {
        let model = settings.openThaiOCRModel.lowercased()
        if model.contains("typhoon") {
            return "Typhoon OCR"
        }
        return "OpenThai OCR"
    }

    // MARK: - Engine 1: OpenThai OCR / Typhoon OCR (OpenAI-Compatible Vision API)

    private func callOpenThaiVisionOCR(imageURL: URL, settings: AppSettings) async throws -> String {
        let base = settings.openThaiOCRBaseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + "/chat/completions") else {
            throw NSError(domain: "Wipa.SlideOCR", code: 1, userInfo: [NSLocalizedDescriptionKey: "URL ของ OpenThai OCR ไม่ถูกต้อง"])
        }
        let isLocal = base.lowercased().contains("127.0.0.1") || base.lowercased().contains("localhost") || base.lowercased().contains("[::1]")
        try AIService.shared.enforceMonthlyBudgetCapIfNeeded(settings: settings, isLocalEndpoint: isLocal)

        guard let jpegData = prepareVisionJPEG(from: imageURL, maxDimension: 1600) else {
            throw NSError(domain: "Wipa.SlideOCR", code: 2, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถเตรียมไฟล์ภาพสไลด์สำหรับ OCR ได้"])
        }

        let dataURL = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
        let model = settings.openThaiOCRModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = """
        Extract all text, headings, bullet points, numbers, charts, and tables from this presentation slide accurately in clean Markdown.
        Preserve Thai and English wording, numbers, currency, and technical terms verbatim.
        Return ONLY the extracted slide content with no extra commentary.
        """

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let apiKey = settings.openThaiOCRAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        req.timeoutInterval = 45

        let start = Date()
        let resolvedModel = model.isEmpty ? "iapp/openthai2.0-ocr-markdown" : model
        let body: [String: Any] = [
            "model": resolvedModel,
            "temperature": 0.0,
            "max_tokens": 1200,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        ["type": "text", "text": prompt],
                        ["type": "image_url", "image_url": ["url": dataURL]]
                    ]
                ]
            ]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        let billing: AIBillingMode = isLocal ? .localFree : .apiMetered
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
            AIUsageTracker.shared.record(feature: .slideOCR, provider: "openthai_ocr", model: resolvedModel, billingMode: billing, imageCount: 1, latencyMs: latency, status: .failed, errorMessage: String(errText.prefix(200)))
            throw NSError(domain: "Wipa.SlideOCR", code: 3, userInfo: [NSLocalizedDescriptionKey: "OpenThai OCR error: \(errText)"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw NSError(domain: "Wipa.SlideOCR", code: 4, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก OpenThai OCR ได้"])
        }

        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let extracted = AIUsageTracker.extractOpenAIUsage(from: json)
        AIUsageTracker.shared.record(
            feature: .slideOCR,
            provider: "openthai_ocr",
            model: resolvedModel,
            billingMode: billing,
            inputTokens: extracted?.inputTokens ?? 0,
            outputTokens: extracted?.outputTokens ?? AIUsageTracker.estimateTokens(for: trimmed),
            cachedInputTokens: extracted?.cachedInputTokens ?? 0,
            imageCount: 1,
            latencyMs: latency,
            status: .success,
            isEstimated: extracted == nil
        )
        return trimmed
    }

    // MARK: - Engine 2: Gemini Vision API

    private func callGeminiVisionOCR(imageURL: URL, settings: AppSettings) async throws -> String {
        try AIService.shared.enforceMonthlyBudgetCapIfNeeded(settings: settings)
        let apiKey = settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            throw NSError(domain: "Wipa.SlideOCR", code: 10, userInfo: [NSLocalizedDescriptionKey: "ยังไม่ได้ใส่ Gemini API Key"])
        }
        guard let jpegData = prepareVisionJPEG(from: imageURL, maxDimension: 1600) else {
            throw NSError(domain: "Wipa.SlideOCR", code: 2, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถเตรียมไฟล์ภาพสไลด์สำหรับ OCR ได้"])
        }

        let model = settings.geminiModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "gemini-2.5-flash"
            : settings.geminiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)") else {
            throw NSError(domain: "Wipa.SlideOCR", code: 11, userInfo: [NSLocalizedDescriptionKey: "URL ของ Gemini API ไม่ถูกต้อง"])
        }

        let prompt = """
        Extract all text, headings, bullet points, numbers, charts, and tables from this presentation slide accurately in clean Markdown.
        Preserve Thai and English wording, numbers, currency, and technical terms verbatim.
        Return ONLY the extracted slide content with no extra commentary.
        """

        let body: [String: Any] = [
            "contents": [
                [
                    "parts": [
                        ["text": prompt],
                        [
                            "inlineData": [
                                "mimeType": "image/jpeg",
                                "data": jpegData.base64EncodedString()
                            ]
                        ]
                    ]
                ]
            ],
            "generationConfig": [
                "temperature": 0.0
            ]
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 45
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let start = Date()
        let (data, response) = try await URLSession.shared.data(for: req)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
            AIUsageTracker.shared.record(feature: .slideOCR, provider: "gemini", model: model, billingMode: .apiMetered, imageCount: 1, latencyMs: latency, status: .failed, errorMessage: String(errText.prefix(200)))
            throw NSError(domain: "Wipa.SlideOCR", code: 12, userInfo: [NSLocalizedDescriptionKey: "Gemini Vision OCR error: \(String(errText.prefix(300)))"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw NSError(domain: "Wipa.SlideOCR", code: 13, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก Gemini Vision OCR ได้"])
        }
        let text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let extracted = AIUsageTracker.extractGeminiUsage(from: json)
        AIUsageTracker.shared.record(
            feature: .slideOCR,
            provider: "gemini",
            model: model,
            billingMode: .apiMetered,
            inputTokens: extracted?.inputTokens ?? 0,
            outputTokens: extracted?.outputTokens ?? AIUsageTracker.estimateTokens(for: text),
            cachedInputTokens: extracted?.cachedInputTokens ?? 0,
            imageCount: 1,
            latencyMs: latency,
            status: .success,
            isEstimated: extracted == nil
        )
        return text
    }

    // MARK: - Engine 3: Anthropic Claude Vision API

    private func callClaudeVisionOCR(imageURL: URL, settings: AppSettings) async throws -> String {
        try AIService.shared.enforceMonthlyBudgetCapIfNeeded(settings: settings)
        let apiKey = settings.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            throw NSError(domain: "Wipa.SlideOCR", code: 20, userInfo: [NSLocalizedDescriptionKey: "ยังไม่ได้ใส่ Claude API Key"])
        }
        guard let jpegData = prepareVisionJPEG(from: imageURL, maxDimension: 1600) else {
            throw NSError(domain: "Wipa.SlideOCR", code: 2, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถเตรียมไฟล์ภาพสไลด์สำหรับ OCR ได้"])
        }

        let model = settings.claudeAPIModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "claude-sonnet-4-5"
            : settings.claudeAPIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else {
            throw NSError(domain: "Wipa.SlideOCR", code: 21, userInfo: [NSLocalizedDescriptionKey: "URL ของ Claude API ไม่ถูกต้อง"])
        }

        let prompt = """
        Extract all text, headings, bullet points, numbers, charts, and tables from this presentation slide accurately in clean Markdown.
        Preserve Thai and English wording, numbers, currency, and technical terms verbatim.
        Return ONLY the extracted slide content with no extra commentary.
        """

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 2048,
            "temperature": 0.0,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "image",
                            "source": [
                                "type": "base64",
                                "media_type": "image/jpeg",
                                "data": jpegData.base64EncodedString()
                            ]
                        ],
                        ["type": "text", "text": prompt]
                    ]
                ]
            ]
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 45
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let start = Date()
        let (data, response) = try await URLSession.shared.data(for: req)
        let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
            AIUsageTracker.shared.record(feature: .slideOCR, provider: "claude_api", model: model, billingMode: .apiMetered, imageCount: 1, latencyMs: latency, status: .failed, errorMessage: String(errText.prefix(200)))
            throw NSError(domain: "Wipa.SlideOCR", code: 22, userInfo: [NSLocalizedDescriptionKey: "Claude Vision OCR error: \(String(errText.prefix(300)))"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let contentBlocks = json["content"] as? [[String: Any]] else {
            throw NSError(domain: "Wipa.SlideOCR", code: 23, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านผลลัพธ์จาก Claude Vision OCR ได้"])
        }
        let text = contentBlocks.compactMap { ($0["type"] as? String) == "text" ? ($0["text"] as? String) : nil }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let extracted = AIUsageTracker.extractAnthropicUsage(from: json)
        AIUsageTracker.shared.record(
            feature: .slideOCR,
            provider: "claude_api",
            model: model,
            billingMode: .apiMetered,
            inputTokens: extracted?.inputTokens ?? 0,
            outputTokens: extracted?.outputTokens ?? AIUsageTracker.estimateTokens(for: text),
            cachedInputTokens: extracted?.cachedInputTokens ?? 0,
            cacheCreationInputTokens: extracted?.cacheCreationInputTokens ?? 0,
            imageCount: 1,
            latencyMs: latency,
            status: .success,
            isEstimated: extracted == nil
        )
        return text
    }

    private func prepareVisionJPEG(from imageURL: URL, maxDimension: CGFloat) -> Data? {
        guard let nsImage = NSImage(contentsOf: imageURL) else { return nil }
        var rect = NSRect(origin: .zero, size: nsImage.size)
        guard let cgImg = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }

        let origW = CGFloat(cgImg.width)
        let origH = CGFloat(cgImg.height)
        let scale = min(1.0, maxDimension / max(origW, origH))
        let targetW = max(1, Int(origW * scale))
        let targetH = max(1, Int(origH * scale))

        let rep: NSBitmapImageRep
        if scale < 0.99,
           let ctx = CGContext(
               data: nil,
               width: targetW,
               height: targetH,
               bitsPerComponent: 8,
               bytesPerRow: 0,
               space: CGColorSpaceCreateDeviceRGB(),
               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
           ) {
            ctx.interpolationQuality = .high
            ctx.draw(cgImg, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            guard let scaledCG = ctx.makeImage() else { return nil }
            rep = NSBitmapImageRep(cgImage: scaledCG)
        } else {
            rep = NSBitmapImageRep(cgImage: cgImg)
        }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    // MARK: - Engine 2: Apple Vision On-Device OCR (Thai + English, Offline, Zero Dependencies)

    private func recognizeWithAppleVision(imageURL: URL) async -> (text: String, usedFastFallback: Bool) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                /// Normalizes wide-gamut / oversized slide captures into a clean 8-bit sRGB CGImage (max 1920px)
                /// to prevent Apple Vision `.accurate` from throwing `CRImageReaderError error 1`.
                func loadNormalizedCGImage(from url: URL, maxDimension: CGFloat = 1920) -> CGImage? {
                    guard let img = NSImage(contentsOf: url),
                          let cgImg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                        return nil
                    }
                    let origW = CGFloat(cgImg.width)
                    let origH = CGFloat(cgImg.height)
                    guard origW > 0, origH > 0 else { return nil }
                    let scale = min(1.0, maxDimension / max(origW, origH))
                    let targetW = max(1, Int((origW * scale).rounded()))
                    let targetH = max(1, Int((origH * scale).rounded()))

                    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
                    guard let ctx = CGContext(
                        data: nil,
                        width: targetW,
                        height: targetH,
                        bitsPerComponent: 8,
                        bytesPerRow: 0,
                        space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                    ) else {
                        return cgImg
                    }
                    ctx.interpolationQuality = .high
                    ctx.draw(cgImg, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
                    return ctx.makeImage() ?? cgImg
                }

                let normalizedImage = loadNormalizedCGImage(from: imageURL)

                struct OCRBox {
                    let text: String
                    let confidence: Float
                    let rect: CGRect // Vision normalized: origin bottom-left (y=1 top, y=0 bottom)
                }

                func isGarbageOCRLine(_ line: String) -> Bool {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.count < 3 { return true }
                    let alnum = trimmed.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
                    if alnum < 2 { return true }
                    if Double(alnum) / Double(max(1, trimmed.count)) < 0.45 { return true }

                    let lower = trimmed.lowercased()
                    let noisePatterns = [
                        "app.zoom.us/wc/", "app.zoom.uslwcl", "you are viewing ", "view options",
                        "file edit view", "history bookmarks profiles", "tab window help",
                        "voice & meetings", "minutes ago", "m left", "h left",
                        "• rec", "arec "
                    ]
                    if noisePatterns.contains(where: { lower.contains($0) }) { return true }
                    if trimmed.count <= 26,
                       trimmed.range(of: #"^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\s+\d{1,2}\s+[A-Za-z]{3}\s+\d{1,2}:\d{2}"#, options: .regularExpression) != nil {
                        return true
                    }
                    return false
                }

                /// Reconstructs Vision observations into clean, human-readable lines & paragraphs:
                /// 1) Filters low-confidence icon/symbol artifacts
                /// 2) Strips thin top browser/Zoom toolbar & bottom control bar when body content exists
                /// 3) Clusters same-row fragments left-to-right (preserving columns/tables) and adds paragraph breaks
                func formatObservationsIntoReadableText(_ observations: [VNRecognizedTextObservation]) -> String {
                    let rawBoxes: [OCRBox] = observations.compactMap { obs in
                        guard let cand = obs.topCandidates(1).first else { return nil }
                        let text = cand.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return nil }
                        // Keep Thai text slightly more leniently; filter low-confidence symbol/icon noise
                        let hasThai = text.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) }
                        let minConf: Float = hasThai ? 0.30 : 0.42
                        guard cand.confidence >= minConf else { return nil }
                        return OCRBox(text: text, confidence: cand.confidence, rect: obs.boundingBox)
                    }
                    guard !rawBoxes.isEmpty else { return "" }

                    // Detect if main content body exists (0.06 <= midY <= 0.90) so we can safely strip thin browser/Zoom chrome strips
                    let bodyBoxes = rawBoxes.filter { $0.rect.midY >= 0.06 && $0.rect.midY <= 0.90 }
                    let hasSubstantialBody = bodyBoxes.reduce(0) { $0 + $1.text.count } >= 40

                    let filteredBoxes: [OCRBox] = rawBoxes.filter { box in
                        if hasSubstantialBody {
                            // Thin top strip (macOS menubar, Chrome tabs, address/bookmarks bar, Zoom top bar)
                            if box.rect.midY > 0.90 && box.rect.height < 0.035 { return false }
                            // Thin bottom strip (Zoom bottom controls: Mute, Chat, Share, Leave)
                            if box.rect.midY < 0.06 && box.rect.height < 0.030 { return false }
                        }
                        return !isGarbageOCRLine(box.text)
                    }
                    guard !filteredBoxes.isEmpty else { return "" }

                    // Sort top-to-bottom (higher midY first in Vision coords), then left-to-right
                    let sorted = filteredBoxes.sorted { lhs, rhs in
                        if abs(lhs.rect.midY - rhs.rect.midY) > 0.008 {
                            return lhs.rect.midY > rhs.rect.midY
                        }
                        return lhs.rect.minX < rhs.rect.minX
                    }

                    // Cluster boxes into visual rows
                    var rows: [[OCRBox]] = []
                    for box in sorted {
                        if var lastRow = rows.last {
                            let rowMidY = lastRow.map(\.rect.midY).reduce(0, +) / CGFloat(lastRow.count)
                            let rowAvgH = max(0.012, lastRow.map(\.rect.height).reduce(0, +) / CGFloat(lastRow.count))
                            if abs(box.rect.midY - rowMidY) <= rowAvgH * 0.62 {
                                lastRow.append(box)
                                rows[rows.count - 1] = lastRow
                                continue
                            }
                        }
                        rows.append([box])
                    }

                    // Assemble readable lines with smart spacing and paragraph breaks
                    var outputLines: [String] = []
                    var prevRowBottomY: CGFloat? = nil
                    var prevRowHeight: CGFloat = 0.02

                    for row in rows {
                        let orderedRow = row.sorted { $0.rect.minX < $1.rect.minX }
                        var lineParts: [String] = []
                        var prevMaxX: CGFloat? = nil
                        for box in orderedRow {
                            if let prevX = prevMaxX {
                                let gap = box.rect.minX - prevX
                                if gap > 0.09 {
                                    lineParts.append(" | " + box.text)
                                } else {
                                    lineParts.append(" " + box.text)
                                }
                            } else {
                                lineParts.append(box.text)
                            }
                            prevMaxX = max(prevMaxX ?? 0, box.rect.maxX)
                        }
                        let mergedLine = lineParts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !mergedLine.isEmpty, !isGarbageOCRLine(mergedLine) else { continue }

                        let rowTopY = orderedRow.map(\.rect.maxY).max() ?? 0
                        let rowBottomY = orderedRow.map(\.rect.minY).min() ?? 0
                        let rowH = max(0.014, orderedRow.map(\.rect.height).reduce(0, +) / CGFloat(orderedRow.count))

                        if let prevBottom = prevRowBottomY {
                            let verticalGap = prevBottom - rowTopY
                            if verticalGap > max(prevRowHeight, rowH) * 1.65 {
                                outputLines.append("") // Paragraph / section break
                            }
                        }
                        outputLines.append(mergedLine)
                        prevRowBottomY = rowBottomY
                        prevRowHeight = rowH
                    }

                    return outputLines.joined(separator: "\n")
                }

                func runVision(
                    level: VNRequestTextRecognitionLevel,
                    autoDetectLanguage: Bool = true,
                    useNormalizedImage: Bool = true,
                    preferCPU: Bool = false
                ) throws -> String {
                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = level
                    let desiredLanguages = ["th-TH", "en-US"]
                    if let supported = try? request.supportedRecognitionLanguages() {
                        let filtered = desiredLanguages.filter { supported.contains($0) }
                        if !filtered.isEmpty {
                            request.recognitionLanguages = filtered
                        }
                    } else {
                        request.recognitionLanguages = desiredLanguages
                    }
                    request.automaticallyDetectsLanguage = autoDetectLanguage
                    request.usesLanguageCorrection = true

                    if preferCPU, #available(macOS 14.0, *) {
                        if let cpu = (try? request.supportedComputeStageDevices)?[.main]?.first(where: {
                            if case .cpu = $0 { return true }
                            return false
                        }) {
                            request.setComputeDevice(cpu, for: .main)
                        }
                    }

                    let handler: VNImageRequestHandler
                    if useNormalizedImage, let cg = normalizedImage {
                        handler = VNImageRequestHandler(cgImage: cg, options: [:])
                    } else {
                        handler = VNImageRequestHandler(url: imageURL, options: [:])
                    }
                    try handler.perform([request])
                    let observations = request.results ?? []
                    return formatObservationsIntoReadableText(observations)
                }

                let fileName = imageURL.lastPathComponent
                do {
                    let text = try runVision(level: .accurate, autoDetectLanguage: true, useNormalizedImage: true, preferCPU: false)
                    continuation.resume(returning: (text, false))
                } catch {
                    let firstErr = error.localizedDescription
                    let isCRImageReaderError = firstErr.contains("CRImageReaderError")
                    if !isCRImageReaderError {
                        Task { @MainActor in
                            WipaLogger.shared.warning("SlideOCR", "Apple Vision (.accurate) failed for \(fileName) (\(firstErr)) — retrying (.accurate CPU/explicit-lang)")
                        }
                        if let recoveredText = try? runVision(level: .accurate, autoDetectLanguage: false, useNormalizedImage: false, preferCPU: true) {
                            continuation.resume(returning: (recoveredText, false))
                            return
                        }
                    }
                    do {
                        let fallbackText = try runVision(level: .fast, autoDetectLanguage: false, useNormalizedImage: true, preferCPU: false)
                        Task { @MainActor in
                            WipaLogger.shared.info("SlideOCR", "Apple Vision (.accurate) unavailable for \(fileName) (\(firstErr)) — used (.fast + langCorrection) fallback")
                        }
                        continuation.resume(returning: (fallbackText, true))
                    } catch {
                        let thirdErr = error.localizedDescription
                        Task { @MainActor in
                            WipaLogger.shared.warning("SlideOCR", "Apple Vision (.fast) also failed for \(fileName): \(thirdErr)")
                        }
                        continuation.resume(returning: ("", true))
                    }
                }
            }
        }
    }
}
