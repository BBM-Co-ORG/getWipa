import Foundation

extension AIService {
    func askAboutMeeting(
        question: String,
        meeting: MeetingRecording,
        settings: AppSettings,
        includeSlideOCR: Bool = true
    ) async throws -> String {
        let settings = settings.settings(for: .meetingSummary)
        let provider = effectiveProvider(settings: settings)
        if provider == .onDevice {
            return answerMeetingLocally(question: question, meeting: meeting)
        }

        // Per-provider realistic prompt budgets (single-pass fits full 1h meeting; longer 2-3h meetings auto-trigger Map-Reduce Ask)
        let maxTotalBudget: Int = {
            switch provider {
            case .agyCLI:
                return 120_000
            case .claudeCLI:
                return 260_000
            case .codexCLI, .thClawsCLI:
                return 180_000
            case .gemini:
                return 400_000
            case .claudeAPI, .openAI, .openAICompatible, .anthropicCompatible:
                return 220_000
            case .openThai:
                return 24_000
            case .onDevice:
                return 16_000
            }
        }()

        // 1. Extract recent prior chat turns (excluding current question at tail & old error/truncation replies)
        var priorTurns = meeting.askHistory
        if let last = priorTurns.last,
           last.role == "user",
           last.content.trimmingCharacters(in: .whitespacesAndNewlines) == question.trimmingCharacters(in: .whitespacesAndNewlines) {
            priorTurns.removeLast()
        }
        let cleanHistory: [ChatMessage] = priorTurns.filter { msg in
            let lower = msg.content.lowercased()
            if msg.role == "assistant" && (
                lower.contains("<truncated") ||
                lower.contains("truncated before the end") ||
                lower.contains("ถูกตัดทอน") ||
                lower.contains("ถูกตัดขาด") ||
                lower.hasPrefix("เกิดข้อผิดพลาด:")
            ) {
                return false
            }
            return !msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let historyText = cleanHistory.suffix(6).map { msg in
            let roleLabel = msg.role == "user" ? "User" : "Ask Wipa"
            let clipped = String(msg.content.trimmingCharacters(in: .whitespacesAndNewlines).prefix(800))
            return "\(roleLabel): \(clipped)"
        }.joined(separator: "\n")

        // 2. Build compact structured summary section
        var summaryLines: [String] = ["Meeting Title: \(meeting.title)"]
        if let summary = meeting.summary {
            if !summary.overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                summaryLines.append("Overview: \(summary.overview)")
            }
            if !summary.keyPoints.isEmpty {
                summaryLines.append("Key Points:\n" + summary.keyPoints.map { "- \($0)" }.joined(separator: "\n"))
            }
            if !summary.decisions.isEmpty {
                summaryLines.append("Decisions:\n" + summary.decisions.map { "- \($0)" }.joined(separator: "\n"))
            }
            if !summary.actionItems.isEmpty {
                summaryLines.append("Action Items:\n" + summary.actionItems.map { item in
                    let owner = item.owner.isEmpty ? "" : " (\(item.owner))"
                    return "- \(item.title)\(owner)"
                }.joined(separator: "\n"))
            }
        }
        let summaryBlock = summaryLines.joined(separator: "\n\n")

        // 3. Clean & deduplicate Slide OCR first (only when user enabled Slide OCR for Ask Wipa)
        let fullTranscript = meeting.fullTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSlidesFull = includeSlideOCR
            ? buildBudgetedSlidesContext(
                slides: meeting.slides,
                query: "",
                maxChars: max(20_000, maxTotalBudget / 2)
            )
            : ""

        let systemPrompt = """
        You are Ask Wipa, a precise meeting Q&A assistant.
        Follow these rules in strict priority order:
        1. STRICT FORMAT & LENGTH OBEDIENCE (HIGHEST PRIORITY): Obey the user's exact requested format, length, and style.
           - If the user asks for "2 short sentences", "3 sentences", "1 paragraph", "3 bullet points", or "short/brief", output EXACTLY that format and count.
           - When a short or specific format is requested, DO NOT add preambles ("Here are...", "สรุปได้ดังนี้ครับ"), headings, bullet lists (unless asked), closing remarks, or [MM:SS] timestamps unless the user asked for them.
        2. LANGUAGE: Respond in the exact same language as the USER QUESTION (English if asked in English, Thai if asked in Thai).
        3. FOLLOW-UPS: If the user asks to shorten, condense, or reformat a previous answer (e.g., "make it 2 short sentences"), directly rewrite/condense the previous answer from RECENT CONVERSATION HISTORY while staying 100% faithful to the meeting facts.
        4. GROUNDING: Base every fact strictly on the provided meeting summary, transcript, and slide OCR. Never fabricate facts. If something wasn't covered, say so concisely.
        """

        let fixedOverhead = question.count + historyText.count + summaryBlock.count + 1_200
        let totalRawContent = fullTranscript.count + cleanSlidesFull.count

        // 4A. Single-pass when full transcript + clean deduplicated slides fit inside provider budget (zero lost data!)
        if fixedOverhead + totalRawContent <= maxTotalBudget {
            let userPayload = assembleAskPayload(
                question: question,
                historyText: historyText,
                summaryBlock: summaryBlock,
                transcriptBlock: fullTranscript,
                slidesBlock: cleanSlidesFull
            )
            return try await dispatchAskPrompt(system: systemPrompt, user: userPayload, provider: provider, meeting: meeting, question: question, settings: settings)
        }

        // 4B. Very long meeting (e.g. 2-3+ hours exceeding provider budget): Map-Reduce Ask across all sections so zero info is dropped!
        WipaLogger.shared.info("AskWipa", "Meeting context (\(fixedOverhead + totalRawContent) chars) exceeds \(provider.rawValue) budget (\(maxTotalBudget)) — running Map-Reduce Ask")
        return try await askAboutLongMeetingMapReduce(
            question: question,
            historyText: historyText,
            summaryBlock: summaryBlock,
            fullTranscript: fullTranscript,
            cleanSlides: cleanSlidesFull,
            provider: provider,
            maxTotalBudget: maxTotalBudget,
            finalSystemPrompt: systemPrompt,
            meeting: meeting,
            settings: settings
        )
    }

    private func assembleAskPayload(
        question: String,
        historyText: String,
        summaryBlock: String,
        transcriptBlock: String,
        slidesBlock: String
    ) -> String {
        var sections: [String] = []
        sections.append("USER QUESTION (strictly obey requested length/format):\n\(question)")
        if !historyText.isEmpty {
            sections.append("RECENT CONVERSATION HISTORY:\n\(historyText)")
        }
        sections.append("MEETING SUMMARY:\n\(summaryBlock)")
        if !transcriptBlock.isEmpty {
            sections.append("MEETING TRANSCRIPT:\n\(transcriptBlock)")
        }
        if !slidesBlock.isEmpty {
            sections.append("CLEANED SLIDE OCR (on-screen content):\n\(slidesBlock)")
        }
        sections.append("REMINDER: Answer the USER QUESTION above directly, obeying any requested sentence count, bullet count, or brevity without extra filler.")
        return sections.joined(separator: "\n\n---\n\n")
    }

    private func askAboutLongMeetingMapReduce(
        question: String,
        historyText: String,
        summaryBlock: String,
        fullTranscript: String,
        cleanSlides: String,
        provider: AIProvider,
        maxTotalBudget: Int,
        finalSystemPrompt: String,
        meeting: MeetingRecording,
        settings: AppSettings
    ) async throws -> String {
        let chunkSize = min(32_000, max(10_000, maxTotalBudget / 3))
        var chunks: [(label: String, text: String)] = []

        if !fullTranscript.isEmpty {
            let tChunks = splitTranscriptIntoChunks(fullTranscript, maxChars: chunkSize)
            for (idx, chunk) in tChunks.enumerated() {
                chunks.append(("Transcript Part \(idx + 1)/\(tChunks.count)", chunk))
            }
        }
        if !cleanSlides.isEmpty {
            let sChunks = splitTranscriptIntoChunks(cleanSlides, maxChars: chunkSize)
            for (idx, chunk) in sChunks.enumerated() {
                chunks.append(("Slides Part \(idx + 1)/\(sChunks.count)", chunk))
            }
        }

        // Map pass: extract only facts relevant to the user's question from every chunk (works cross-lingually too!)
        var extractedEvidence = Array(repeating: "", count: chunks.count)
        let batchConcurrency = 3
        let mapSystem = "You are a precise evidence extractor. Extract ONLY facts, quotes, numbers, or details from the given meeting section that help answer the user's question. If this section contains nothing relevant, reply with exactly: NONE. Keep output concise (under 250 words)."

        for batchStart in stride(from: 0, to: chunks.count, by: batchConcurrency) {
            let batchEnd = min(batchStart + batchConcurrency, chunks.count)
            try await withThrowingTaskGroup(of: (Int, String).self) { group in
                for idx in batchStart..<batchEnd {
                    let item = chunks[idx]
                    group.addTask {
                        let mapUser = """
                        USER QUESTION: \(question)
                        \(historyText.isEmpty ? "" : "RECENT CHAT CONTEXT:\n\(historyText)\n")
                        SECTION (\(item.label)):
                        \(item.text)
                        """
                        let note = try await self.generateText(system: mapSystem, user: mapUser, settings: settings)
                        return (idx, note.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
                for try await (idx, note) in group {
                    let upper = note.uppercased()
                    if !note.isEmpty && upper != "NONE" && !upper.hasPrefix("NONE.") {
                        extractedEvidence[idx] = "[\(chunks[idx].label)]\n\(note)"
                    }
                }
            }
        }

        let combinedEvidence = extractedEvidence.filter { !$0.isEmpty }.joined(separator: "\n\n")
        let reducePayload = assembleAskPayload(
            question: question,
            historyText: historyText,
            summaryBlock: summaryBlock,
            transcriptBlock: combinedEvidence.isEmpty ? "(No additional details found beyond the meeting summary.)" : combinedEvidence,
            slidesBlock: ""
        )
        return try await dispatchAskPrompt(system: finalSystemPrompt, user: reducePayload, provider: provider, meeting: meeting, question: question, settings: settings)
    }

    private func dispatchAskPrompt(
        system: String,
        user: String,
        provider: AIProvider,
        meeting: MeetingRecording,
        question: String,
        settings: AppSettings
    ) async throws -> String {
        try await AIUsageContext.$current.withValue(AIUsageContext(feature: .askWipa, meetingID: meeting.id)) {
            switch provider {
            case .gemini:
                return try await callGeminiText(prompt: system + "\n\n" + user, settings: settings)
            case .openAI:
                return try await callOpenAIChat(system: system, user: user, settings: settings)
            case .claudeAPI:
                return try await callAnthropicMessages(
                    baseURL: "https://api.anthropic.com",
                    apiKey: settings.claudeAPIKey,
                    model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                    system: system,
                    user: user
                )
            case .openAICompatible:
                return try await callOpenAICompatibleChat(
                    baseURL: settings.openAICompatBaseURL,
                    apiKey: settings.openAICompatAPIKey,
                    model: settings.openAICompatModel,
                    system: system,
                    user: user
                )
            case .anthropicCompatible:
                return try await callAnthropicMessages(
                    baseURL: settings.anthropicCompatBaseURL,
                    apiKey: settings.anthropicCompatAPIKey,
                    model: settings.anthropicCompatModel,
                    system: system,
                    user: user
                )
            case .openThai:
                do {
                    return try await callOpenThaiLLMChat(system: system, user: user, settings: settings)
                } catch {
                    return answerMeetingLocally(question: question, meeting: meeting)
                }
            case .claudeCLI:
                return try await meteredCLICall(provider: .claudeCLI, model: settings.claudeCLIModel.isEmpty ? "claude-cli" : settings.claudeCLIModel, promptChars: system + user) {
                    try await LocalCLIService.shared.runClaude(system: system, user: user, settings: settings)
                }
            case .codexCLI:
                return try await meteredCLICall(provider: .codexCLI, model: settings.codexCLIModel.isEmpty ? "codex-cli" : settings.codexCLIModel, promptChars: system + user) {
                    try await LocalCLIService.shared.runCodex(system: system, user: user, settings: settings)
                }
            case .agyCLI:
                return try await meteredCLICall(provider: .agyCLI, model: settings.agyCLIModel.isEmpty ? "agy-cli" : settings.agyCLIModel, promptChars: system + user) {
                    try await LocalCLIService.shared.runAgy(system: system, user: user, settings: settings)
                }
            case .thClawsCLI:
                return try await meteredCLICall(provider: .thClawsCLI, model: settings.thClawsCLIModel.isEmpty ? "thclaws-cli" : settings.thClawsCLIModel, promptChars: system + user) {
                    try await LocalCLIService.shared.runThClaws(system: system, user: user, settings: settings)
                }
            case .onDevice:
                return answerMeetingLocally(question: question, meeting: meeting)
            }
        }
    }

    // MARK: - Smart OCR Noise Stripping & Slide Deduplication

    private func extractQueryTerms(from text: String) -> [String] {
        let stopWords: Set<String> = [
            "the", "and", "for", "that", "this", "with", "from", "have", "what", "when", "where",
            "which", "about", "into", "your", "give", "make", "short", "points", "sentences",
            "key", "takeaway", "takeaways", "summary", "summarize", "meeting", "wipa", "please"
        ]
        let separators = CharacterSet.alphanumerics.inverted
        let raw = text.lowercased().components(separatedBy: separators)
        var seen = Set<String>()
        return raw.filter { token in
            guard token.count >= 2, !stopWords.contains(token), !seen.contains(token) else { return false }
            seen.insert(token)
            return true
        }
    }

    /// Normalizes a line to its lowercase alphanumeric core so minor OCR jitter (`@ core.atlaz` vs `Q core.atlaz`) matches as the same UI chrome.
    private func normalizedChromeKey(_ line: String) -> String {
        let lowered = line.lowercased()
        let cleaned = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(cleaned))
    }

    /// Detects obvious browser chrome, macOS menu bar, Zoom overlay, clock timestamps, and garbled tiny OCR lines.
    private func isOCRNoiseLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 4 { return true }

        // Reject lines with mostly symbols/punctuation (garbled OCR like "• aREC FI,, 2 10" or "t] <- -> q")
        let alnumCount = trimmed.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
        if alnumCount < 3 { return true }
        if Double(alnumCount) / Double(max(1, trimmed.count)) < 0.48 { return true }

        let lower = trimmed.lowercased()
        let noiseSubstrings = [
            "app.zoom.us/wc/", "app.zoom.uslwcl", "you are viewing ", "view options",
            "file edit view", "history bookmarks profiles", "tab window help",
            "voice & meetings", "minutes ago", "m left", "h left",
            "• rec", "arec ", "new chat"
        ]
        for pat in noiseSubstrings where lower.contains(pat) {
            return true
        }

        // macOS menu bar date/time like "Tue 15 Dec 21:52"
        if trimmed.count <= 26,
           trimmed.range(of: #"^(Mon|Tue|Wed|Thu|Fri|Sat|Sun)\s+\d{1,2}\s+[A-Za-z]{3}\s+\d{1,2}:\d{2}"#, options: .regularExpression) != nil {
            return true
        }

        return false
    }

    /// Computes word-level Jaccard similarity between two cleaned slide texts to eliminate scrolling/minor-edit duplicates.
    private func slideTokenSimilarity(_ a: Set<String>, _ b: Set<String>) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        let inter = a.intersection(b).count
        let union = a.union(b).count
        return union > 0 ? Double(inter) / Double(union) : 0
    }

    /// Strips repeated browser/Zoom UI chrome lines across slides, deduplicates near-identical OCR via Jaccard similarity,
    /// and selects the most relevant/representative slides within `maxChars`.
    func buildBudgetedSlidesContext(
        slides: [MeetingSlideSnapshot],
        query: String = "",
        maxChars: Int
    ) -> String {
        let nonEmptySlides = slides.filter { !$0.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmptySlides.isEmpty, maxChars > 200 else { return "" }

        // 1. Count normalized line frequency across slides to identify repeated browser chrome / toolbars / bookmarks
        var keySlideCounts: [String: Int] = [:]
        if nonEmptySlides.count >= 4 {
            for slide in nonEmptySlides {
                var seenKeys = Set<String>()
                for rawLine in slide.ocrText.components(separatedBy: .newlines) {
                    let key = normalizedChromeKey(rawLine)
                    if key.count >= 4 && !seenKeys.contains(key) {
                        seenKeys.insert(key)
                        keySlideCounts[key, default: 0] += 1
                    }
                }
            }
        }
        let chromeThreshold = max(3, Int(Double(nonEmptySlides.count) * 0.25))

        // 2. Clean each slide's OCR and skip near-duplicate consecutive slides (Jaccard >= 0.72)
        var cleanedSlides: [(index: Int, slide: MeetingSlideSnapshot, cleanText: String)] = []
        var prevTokens = Set<String>()
        for (idx, slide) in nonEmptySlides.enumerated() {
            let lines = slide.ocrText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { line in
                    guard !isOCRNoiseLine(line) else { return false }
                    if nonEmptySlides.count >= 4 {
                        let key = normalizedChromeKey(line)
                        if (keySlideCounts[key] ?? 0) >= chromeThreshold {
                            return false
                        }
                    }
                    return true
                }
            let joined = lines.joined(separator: "\n")
            guard joined.count >= 25 else { continue }

            let tokens = Set(joined.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 })
            if !prevTokens.isEmpty && slideTokenSimilarity(tokens, prevTokens) >= 0.72 {
                continue
            }
            prevTokens = tokens
            cleanedSlides.append((idx + 1, slide, String(joined.prefix(1_000))))
        }

        guard !cleanedSlides.isEmpty else { return "" }

        // 3. If everything fits cleanly within maxChars, return ALL unique cleaned slides
        let allFormatted = cleanedSlides.map { item in
            "- Slide #\(item.index) [\(formatTimestamp(item.slide.timestamp))]:\n\(item.cleanText)"
        }.joined(separator: "\n---\n")
        if allFormatted.count <= maxChars {
            return allFormatted
        }

        // 4. Otherwise rank by query relevance (or evenly distribute across the deck)
        let terms = extractQueryTerms(from: query)
        let scored = cleanedSlides.map { item -> (item: (index: Int, slide: MeetingSlideSnapshot, cleanText: String), score: Int) in
            let lower = item.cleanText.lowercased()
            let score = terms.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }
            return (item, score)
        }
        let hasHits = scored.contains { $0.score > 0 }

        var chosen: [(index: Int, slide: MeetingSlideSnapshot, cleanText: String)] = []
        var usedChars = 0

        if hasHits {
            let ranked = scored.sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.item.index < rhs.item.index
            }
            for entry in ranked {
                let formatted = "- Slide #\(entry.item.index) [\(formatTimestamp(entry.item.slide.timestamp))]:\n\(entry.item.cleanText)"
                if usedChars + formatted.count + 6 > maxChars { continue }
                chosen.append(entry.item)
                usedChars += formatted.count + 6
            }
            chosen.sort { $0.index < $1.index }
        } else {
            let approxSlots = max(4, maxChars / 750)
            let step = max(1, cleanedSlides.count / approxSlots)
            for i in stride(from: 0, to: cleanedSlides.count, by: step) {
                let item = cleanedSlides[i]
                let formatted = "- Slide #\(item.index) [\(formatTimestamp(item.slide.timestamp))]:\n\(item.cleanText)"
                if usedChars + formatted.count + 6 > maxChars { break }
                chosen.append(item)
                usedChars += formatted.count + 6
            }
        }

        return chosen.map { item in
            "- Slide #\(item.index) [\(formatTimestamp(item.slide.timestamp))]:\n\(item.cleanText)"
        }.joined(separator: "\n---\n")
    }
}
