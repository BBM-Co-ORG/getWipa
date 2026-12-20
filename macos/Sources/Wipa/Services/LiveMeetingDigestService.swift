import Foundation

@MainActor
final class LiveMeetingDigestService: ObservableObject {
    static let shared = LiveMeetingDigestService()

    @Published var isActive: Bool = false
    @Published var isGeneratingDigest: Bool = false
    @Published var digests: [LiveMeetingBlockDigest] = []
    @Published var catchUpText: String = ""
    @Published var isGeneratingCatchUp: Bool = false
    @Published var liveAskHistory: [ChatMessage] = []
    @Published var isAskingLive: Bool = false

    private let minCharsForDigest: Int = 750
    private let periodicIntervalSeconds: TimeInterval = 210
    private let minCharsForPeriodicDigest: Int = 200

    private var digestedSegmentIDs: Set<UUID> = []
    private var lastDigestDate: Date = Date()
    private var settingsSnapshot: AppSettings = AppSettings()
    private var digestTask: Task<Void, Never>?

    private init() {}

    func start(settings: AppSettings) {
        cancel()
        self.settingsSnapshot = settings
        self.isActive = true
        self.lastDigestDate = Date()
    }

    func cancel() {
        isActive = false
        digestTask?.cancel()
        digestTask = nil
        isGeneratingDigest = false
        digests = []
        digestedSegmentIDs = []
        catchUpText = ""
        isGeneratingCatchUp = false
        liveAskHistory = []
        isAskingLive = false
    }

    func stopAndCollectDigests() -> [LiveMeetingBlockDigest] {
        isActive = false
        digestTask?.cancel()
        digestTask = nil
        isGeneratingDigest = false
        return digests
    }

    /// Called whenever a new live transcript segment settles.
    func handleNewSettledSegment(_ segment: TranscriptSegment) {
        guard isActive, !isGeneratingDigest, settingsSnapshot.enableLiveMeetingDigest else { return }
        let allSegments = LiveMeetingTranscriptionService.shared.segments
        let undigested = allSegments.filter { !digestedSegmentIDs.contains($0.id) }
        let charCount = undigested.reduce(0) { $0 + $1.text.count }
        let elapsedSinceLast = Date().timeIntervalSince(lastDigestDate)

        let shouldTrigger = charCount >= minCharsForDigest
            || (elapsedSinceLast >= periodicIntervalSeconds && charCount >= minCharsForPeriodicDigest)
        guard shouldTrigger else { return }

        digestTask = Task(priority: .utility) { [weak self] in
            await self?.runBlockDigest(for: undigested)
        }
    }

    private func runBlockDigest(for batch: [TranscriptSegment]) async {
        guard !batch.isEmpty else { return }
        isGeneratingDigest = true
        defer { isGeneratingDigest = false }

        let startT = batch.compactMap(\.startTime).min() ?? 0
        let endT = batch.compactMap(\.endTime).max() ?? startT
        let transcriptBlock = batch
            .map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }
            .joined(separator: "\n")

        let relevantSlides = SystemMeetingCaptureService.shared.capturedSlides.filter { slide in
            slide.timestamp >= max(0, startT - 15) && slide.timestamp <= endT + 15
                && !slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let slideContext = relevantSlides.map { slide in
            "- Slide [\(Self.formatTimestamp(slide.timestamp))]: \(String(slide.ocrText.prefix(500)))"
        }.joined(separator: "\n")

        let dictContext = WipaStore.shared.dictionaryPromptContext()
        let provider = AIService.shared.effectiveProvider(settings: settingsSnapshot)

        if provider == .onDevice {
            let localDigest = buildLocalBlockDigest(batch: batch, startT: startT, endT: endT)
            digests.append(localDigest)
            for seg in batch { digestedSegmentIDs.insert(seg.id) }
            lastDigestDate = Date()
            return
        }

        let system = "You are Wipa's live meeting copilot. Output strict valid JSON without markdown fences."
        let user = """
        Summarize ONLY this recent meeting segment (\(Self.formatTimestamp(startT))–\(Self.formatTimestamp(endT))) concisely in the dominant language (Thai or English).
        Do not invent facts.
        \(dictContext)
        \(slideContext.isEmpty ? "" : "Slide OCR in this window:\n\(slideContext)\n")
        Transcript block:
        \(transcriptBlock)

        Return ONLY valid JSON:
        {
          "topic": "Short 3-8 word topic title",
          "keyPoints": ["Concise point 1", "Concise point 2"],
          "decisions": ["Decision if any"],
          "actionItems": [{ "title": "Action", "owner": "Name or blank", "dueDate": "Date or blank" }]
        }
        """

        do {
            let raw = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .meetingSummary, meetingID: nil)) {
                try await AIService.shared.generateText(system: system, user: user, settings: settingsSnapshot)
            }
            if Task.isCancelled { return }
            if let parsed = parseBlockDigestJSON(raw, startT: startT, endT: endT, sourceIDs: batch.map(\.id)) {
                digests.append(parsed)
                for seg in batch { digestedSegmentIDs.insert(seg.id) }
                lastDigestDate = Date()
                WipaLogger.shared.info("LiveDigest", "Created live block digest '\(parsed.topic)' (\(batch.count) segments)")
            }
        } catch {
            WipaLogger.shared.warning("LiveDigest", "Live block digest skipped: \(error.localizedDescription)")
        }
    }

    // MARK: - Live Catch-Up ("ตามให้ทัน")

    func generateCatchUp(settings: AppSettings) async {
        guard !isGeneratingCatchUp else { return }
        let recent = Array(LiveMeetingTranscriptionService.shared.segments.suffix(12))
        guard !recent.isEmpty else {
            catchUpText = L10n.t("ยังไม่มีข้อความถอดเสียงสดเพียงพอสำหรับสรุปตามให้ทัน", "Not enough live transcript yet to catch up.")
            return
        }

        isGeneratingCatchUp = true
        defer { isGeneratingCatchUp = false }

        let recentText = recent.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
        if AIService.shared.effectiveProvider(settings: settings) == .onDevice {
            catchUpText = recent.suffix(3).map { "• [\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
            return
        }

        let system = "You are Wipa's live meeting copilot. Give a super concise 3-bullet catch-up in Thai (or English if the meeting is English)."
        let user = "Summarize what was just discussed in the last few minutes in 3 short bullet points:\n\n\(recentText)"
        do {
            let answer = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .meetingSummary, meetingID: nil)) {
                try await AIService.shared.generateText(system: system, user: user, settings: settings)
            }
            catchUpText = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            catchUpText = L10n.t("สรุปตามให้ทันไม่สำเร็จ: \(error.localizedDescription)", "Catch-up failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Live Ask Wipa

    func askLive(question: String, settings: AppSettings) async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isAskingLive else { return }

        liveAskHistory.append(ChatMessage(role: "user", content: trimmed))
        isAskingLive = true
        defer { isAskingLive = false }

        let segments = LiveMeetingTranscriptionService.shared.segments
        let recentTranscript = segments.suffix(30).map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
        let digestSummary = digests.map { d in
            "[\(Self.formatTimestamp(d.startTime))–\(Self.formatTimestamp(d.endTime))] \(d.topic): \(d.keyPoints.joined(separator: "; "))"
        }.joined(separator: "\n")
        let slideOCR = SystemMeetingCaptureService.shared.capturedSlides
            .filter { !$0.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .suffix(6)
            .map { "Slide [\(Self.formatTimestamp($0.timestamp))]: \(String($0.ocrText.prefix(500)))" }
            .joined(separator: "\n")

        if AIService.shared.effectiveProvider(settings: settings) == .onDevice {
            let hits = segments.filter { $0.text.localizedCaseInsensitiveContains(trimmed) }.suffix(4)
            let reply = hits.isEmpty
                ? L10n.t("ยังไม่พบคำว่า \"\(trimmed)\" ในข้อความที่ถอดสดจนถึงตอนนี้", "No matches for \"\(trimmed)\" in the live transcript yet.")
                : hits.map { "• [\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
            liveAskHistory.append(ChatMessage(role: "assistant", content: reply))
            return
        }

        let system = "You are Wipa, answering a live question during an ongoing meeting. Be concise, accurate, and cite timestamps when helpful."
        let user = """
        Question: \(trimmed)

        Live Digests so far:
        \(digestSummary.isEmpty ? "None" : digestSummary)

        Recent Live Transcript:
        \(recentTranscript.isEmpty ? "None" : recentTranscript)

        Slide OCR:
        \(slideOCR.isEmpty ? "None" : slideOCR)
        """

        do {
            let reply = try await AIUsageContext.$current.withValue(AIUsageContext(feature: .askWipa, meetingID: nil)) {
                try await AIService.shared.generateText(system: system, user: user, settings: settings)
            }
            liveAskHistory.append(ChatMessage(role: "assistant", content: reply.trimmingCharacters(in: .whitespacesAndNewlines)))
        } catch {
            liveAskHistory.append(ChatMessage(role: "assistant", content: L10n.t("ตอบคำถามไม่สำเร็จ: \(error.localizedDescription)", "Live Ask failed: \(error.localizedDescription)")))
        }
    }

    // MARK: - Helpers

    private func buildLocalBlockDigest(batch: [TranscriptSegment], startT: TimeInterval, endT: TimeInterval) -> LiveMeetingBlockDigest {
        let bullets = batch.prefix(3).map { "[\($0.timestamp)] \($0.speaker): \(String($0.text.prefix(110)))" }
        return LiveMeetingBlockDigest(
            startTime: startT,
            endTime: endT,
            topic: L10n.t("ช่วง \(Self.formatTimestamp(startT))–\(Self.formatTimestamp(endT))", "Window \(Self.formatTimestamp(startT))–\(Self.formatTimestamp(endT))"),
            keyPoints: bullets,
            decisions: [],
            actionItems: [],
            sourceSegmentIDs: batch.map(\.id)
        )
    }

    private func parseBlockDigestJSON(_ raw: String, startT: TimeInterval, endT: TimeInterval, sourceIDs: [UUID]) -> LiveMeetingBlockDigest? {
        let cleaned = raw
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let startIdx = cleaned.firstIndex(of: "{"),
              let endIdx = cleaned.lastIndex(of: "}"),
              let data = String(cleaned[startIdx...endIdx]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let topic = (obj["topic"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let keyPoints = (obj["keyPoints"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let decisions = (obj["decisions"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let rawActions = obj["actionItems"] as? [[String: Any]] ?? []
        let actions: [ActionItem] = rawActions.compactMap { item in
            let title = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            return ActionItem(
                title: title,
                owner: (item["owner"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                dueDate: (item["dueDate"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        return LiveMeetingBlockDigest(
            startTime: startT,
            endTime: endT,
            topic: topic.isEmpty ? L10n.t("ช่วง \(Self.formatTimestamp(startT))", "Window \(Self.formatTimestamp(startT))") : topic,
            keyPoints: keyPoints,
            decisions: decisions,
            actionItems: actions,
            sourceSegmentIDs: sourceIDs
        )
    }

    private static func formatTimestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
