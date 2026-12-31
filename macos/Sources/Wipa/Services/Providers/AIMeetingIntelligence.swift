import Foundation

extension AIService {
    // MARK: - 2. Voice Notes & Meeting Intelligence

    func analyzeMeetingAudio(
        audioURL: URL,
        micTrackURL: URL? = nil,
        systemAudioURL: URL? = nil,
        slides: [MeetingSlideSnapshot] = [],
        title: String,
        template: SummaryTemplate,
        highlightTimestamps: [TimeInterval],
        settings: AppSettings,
        dictionaryContext: String,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool? = nil,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil,
        onTranscriptReady: (@MainActor ([TranscriptSegment], String) -> Void)? = nil
    ) async throws -> MeetingAnalysisResult {
        var effectiveSettings = settings
        if let languageOverride {
            effectiveSettings.language = languageOverride
        }

        let shouldIsolate = useVoiceIsolation ?? settings.voiceIsolationForMeetings
        var tempIsolatedFiles: [URL] = []
        defer {
            for url in tempIsolatedFiles {
                try? FileManager.default.removeItem(at: url)
            }
        }

        var workingAudioURL = audioURL
        var workingSystemURL = systemAudioURL
        if shouldIsolate {
            if let isolatedMain = await VoiceIsolationService.shared.isolateSpeech(from: audioURL) {
                workingAudioURL = isolatedMain
                tempIsolatedFiles.append(isolatedMain)
            }
            if let sysURL = systemAudioURL, sysURL != audioURL,
               let isolatedSys = await VoiceIsolationService.shared.isolateSpeech(from: sysURL) {
                workingSystemURL = isolatedSys
                tempIsolatedFiles.append(isolatedSys)
            }
        }

        let highlightNote = highlightTimestamps.isEmpty
            ? "None"
            : highlightTimestamps.map { formatTimestamp($0) }.joined(separator: ", ")
        let slideNote: String = {
            guard !slides.isEmpty else { return "None" }
            let budgeted = buildBudgetedSlidesContext(slides: slides, maxChars: 14_000)
            if !budgeted.isEmpty { return budgeted }
            return slides.prefix(20).map { "[\(formatTimestamp($0.timestamp))] \($0.caption)" }.joined(separator: "\n")
        }()

        let languageInstruction: String = {
            switch effectiveSettings.language {
            case .english:
                return "The spoken audio is in English. Transcribe all segments verbatim in English with accurate MM:SS timestamps and distinct speaker labels."
            case .thai:
                return "The spoken audio is primarily in Thai. Transcribe verbatim in Thai (keeping English technical terms in English)."
            case .auto:
                return "Preserve the primary language spoken (Thai, English, or mixed Thai-English)."
            }
        }()

        let schemaInstruction = """
        Analyze this audio recording titled "\(title)" using the template "\(template.displayName)".
        User-bookmarked highlight timestamps: \(highlightNote).
        Captured slide snapshots & extracted OCR text (incorporate exact figures, titles, and decisions shown on slides into the summary when relevant):
        \(slideNote)
        \(dictionaryContext)
        \(languageInstruction)
        Transcribe the audio thoroughly into timestamped speaker segments in "segments" without skipping sections.
        CRITICAL SPEAKER DIARIZATION RULE: Start a NEW segment every single time the voice or speaker changes — even for quick 1–2 second voiceover cuts, narrator switches, or rapid back-and-forth exchanges. Never merge two different voices into one segment; assign distinct labels (e.g. "Voiceover 1", "Voiceover 2", or "Speaker 1", "Speaker 2").
        Return ONLY valid JSON (no markdown fences) matching this exact structure:
        {
          "suggestedTitle": "Concise descriptive meeting title (4-10 words) in the meeting's language",
          "segments": [
            { "speaker": "Speaker 1", "timestamp": "00:00", "text": "...", "isHighlighted": false }
          ],
          "overview": "Concise executive summary paragraph",
          "keyPoints": ["Point 1", "Point 2"],
          "decisions": ["Decision 1"],
          "actionItems": [
            { "title": "Action description", "owner": "Person or blank", "dueDate": "Date or blank" }
          ],
          "mindMap": {
            "title": "Core Meeting / Session Theme",
            "children": [
              {
                "title": "Major Theme / Section (4–7 branches)",
                "children": [
                  {
                    "title": "Sub-topic or Workflow",
                    "children": [
                      { "title": "Concrete takeaway, tool, metric, or decision (why it matters)", "children": [] }
                    ]
                  }
                ]
              }
            ]
          }
        }
        MIND MAP QUALITY RULES:
        - Build a 3-level hierarchy (Root → 4–7 major themes → sub-topics/workflows → concrete takeaways, tools, or decisions).
        - Every node must be self-contained and informative (avoid vague 1–2 word stubs like "Skills" or "Overview"; include the key insight, e.g., "C2R2 Framework: Capture → Critique → Redesign → Rebuild").
        """

        let summaryOnlySchemaInstruction = """
        Summarize the following meeting transcript titled "\(title)" using the template "\(template.displayName)".
        User-bookmarked highlight timestamps: \(highlightNote).
        Captured slide snapshots & extracted OCR text (incorporate exact figures, titles, and decisions shown on slides into the summary when relevant):
        \(slideNote)
        \(dictionaryContext)
        \(languageInstruction)
        IMPORTANT: Do NOT repeat or echo the full transcript or a "segments" array. Return ONLY the structured summary JSON (no markdown fences) matching this exact structure:
        {
          "suggestedTitle": "Concise descriptive meeting title (4-10 words) in the meeting's language",
          "speakerNames": { "Speaker 1": "Single person's name ONLY if that label clearly belongs to one person; omit if multiple people share the label" },
          "overview": "Concise executive summary paragraph",
          "keyPoints": ["Point 1", "Point 2"],
          "decisions": ["Decision 1"],
          "actionItems": [
            { "title": "Action description", "owner": "Person or blank", "dueDate": "Date or blank" }
          ],
          "mindMap": {
            "title": "Core Meeting / Session Theme",
            "children": [
              {
                "title": "Major Theme / Section (4–7 branches)",
                "children": [
                  {
                    "title": "Sub-topic or Workflow",
                    "children": [
                      { "title": "Concrete takeaway, tool, metric, or decision (why it matters)", "children": [] }
                    ]
                  }
                ]
              }
            ]
          }
        }
        MIND MAP QUALITY RULES:
        - Build a 3-level hierarchy (Root → 4–7 major themes → sub-topics/workflows → concrete takeaways, tools, or decisions).
        - Every node must be self-contained and informative (avoid vague 1–2 word stubs like "Skills" or "Overview"; include the key insight, e.g., "C2R2 Framework: Capture → Critique → Redesign → Rebuild").
        """

        let summarySettings = effectiveSettings.settings(for: .meetingSummary)
        let resolvedMode: MeetingTranscriptionMode = {
            if transcriptionMode != .auto { return transcriptionMode }
            switch effectiveSettings.asrEngine {
            case .geminiAudio: return .geminiAudio
            case .openAIWhisper: return .openAIWhisper
            case .appleSpeech: return .appleSpeech
            case .openThaiStreaming:
                // Avoid sending English-only audio into the Thai-focused OpenThai streaming model
                return effectiveSettings.language == .english ? .appleSpeech : .openThaiDiarized
            case .localWhisper:
                return .localWhisper
            case .auto:
                if effectiveSettings.language == .english {
                    return .appleSpeech
                }
                return .openThaiDiarized
            }
        }()

        let prepared: (text: String, segments: [TranscriptSegment])
        switch resolvedMode {
        case .geminiAudio:
            guard !effectiveSettings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NSError(domain: "Wipa.Gemini", code: 4, userInfo: [NSLocalizedDescriptionKey: L10n.t("กรุณาตั้งค่า Gemini API Key ในหน้าตั้งค่าก่อนใช้ Gemini Audio", "Please configure your Gemini API Key in Settings to use Gemini Audio")])
            }
            onStatusUpdate?(L10n.t("กำลังส่งเสียงให้ Gemini ถอดเสียงและสรุป...", "Sending audio to Gemini for transcription & summary..."))
            let jsonText = try await callGeminiAudio(audioURL: workingAudioURL, prompt: schemaInstruction, settings: effectiveSettings)
            return parseMeetingJSON(jsonText, fallbackTranscript: "", template: template, title: title)

        case .openAIWhisper:
            guard !effectiveSettings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NSError(domain: "Wipa.OpenAI", code: 4, userInfo: [NSLocalizedDescriptionKey: L10n.t("กรุณาตั้งค่า OpenAI API Key ในหน้าตั้งค่าก่อนใช้ Whisper", "Please configure your OpenAI API Key in Settings to use Whisper")])
            }
            onStatusUpdate?(L10n.t("กำลังถอดเสียงด้วย OpenAI Whisper...", "Transcribing with OpenAI Whisper..."))
            let raw = try await callOpenAIWhisper(audioURL: workingAudioURL, language: effectiveSettings.language, settings: effectiveSettings)
            prepared = (raw, [])

        case .localWhisper:
            onStatusUpdate?(L10n.t("กำลังถอดเสียงด้วย Local Whisper Multilingual...", "Transcribing with Local Whisper Multilingual..."))
            let raw = try await OpenThaiStreamingService.shared.transcribeFile(
                audioURL: workingAudioURL,
                baseURL: effectiveSettings.openThaiASRBaseURL,
                engine: "whisper",
                language: effectiveSettings.language.rawValue
            )
            prepared = (raw, [])

        case .appleSpeech:
            onStatusUpdate?(L10n.t("กำลังเตรียมและถอดเสียงด้วย Apple Speech...", "Preparing & transcribing with Apple Speech..."))
            let raw = try await SpeechService.shared.transcribeAudioFile(
                url: workingAudioURL,
                language: effectiveSettings.language,
                onProgress: { current, total in
                    if total > 1 {
                        onStatusUpdate?(L10n.t("กำลังถอดเสียงด้วย Apple Speech (\(current)/\(total))...", "Transcribing with Apple Speech (\(current)/\(total))..."))
                    }
                }
            )
            prepared = (raw, [])

        case .openThaiDiarized, .auto:
            var diarizationSettings = effectiveSettings
            if transcriptionMode == .openThaiDiarized {
                diarizationSettings.enableSpeakerDiarization = true
                diarizationSettings.asrEngine = .openThaiStreaming
            }
            prepared = try await transcribeMeetingWithOptionalDiarization(
                audioURL: workingAudioURL,
                micTrackURL: micTrackURL,
                systemAudioURL: workingSystemURL,
                settings: diarizationSettings,
                onStatusUpdate: onStatusUpdate
            )
        }

        // Normalize segments locally and persist transcript immediately BEFORE calling LLM summarization
        // so even if the AI provider times out or fails, the user never loses their transcript.
        let normalizedSegments = prepared.segments.isEmpty
            ? buildSegmentsFromPlainTranscript(prepared.text, highlights: highlightTimestamps)
            : prepared.segments
        let normalizedText = prepared.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? normalizedSegments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
            : prepared.text

        onTranscriptReady?(normalizedSegments, normalizedText)

        return try await summarizePreparedTranscript(
            prepared: (normalizedText, normalizedSegments),
            summarySchemaInstruction: summaryOnlySchemaInstruction,
            title: title,
            template: template,
            highlightTimestamps: highlightTimestamps,
            settings: summarySettings,
            onStatusUpdate: onStatusUpdate
        )
    }

    // MARK: - Live Meeting Finalize (Reuse Live Transcript + Local Diarization Alignment + Map-Reduce Merge)

    func alignLiveSegmentsWithLocalDiarization(
        segments: [TranscriptSegment],
        systemAudioURL: URL?,
        settings: AppSettings,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil
    ) async -> [TranscriptSegment] {
        var aligned = segments.map { seg -> TranscriptSegment in
            var copy = seg
            copy.refinementState = .final
            return copy
        }

        guard settings.enableSpeakerDiarization,
              let sysURL = systemAudioURL,
              FileManager.default.fileExists(atPath: sysURL.path) else {
            return aligned
        }

        let openThai = OpenThaiStreamingService.shared
        let reachable = await openThai.pingASRServer(baseURL: settings.openThaiASRBaseURL)
        guard reachable, openThai.diarizationReady else {
            WipaLogger.shared.warning(
                "LiveMeetingASR",
                "Speaker diarization skipped: local sidecar at \(settings.openThaiASRBaseURL) is unavailable or diarization not ready (reachable=\(reachable), diarizationReady=\(openThai.diarizationReady))"
            )
            onStatusUpdate?(L10n.t(
                "ข้ามการแยกผู้พูด (Local Diarization ไม่พร้อม) — กำลังสรุปการประชุม...",
                "Speaker diarization skipped (local sidecar unavailable) — summarizing..."
            ))
            return aligned
        }

        onStatusUpdate?(L10n.t(
            "กำลังแยกผู้พูดออฟไลน์ (Pyannote/TitaNet) และจับคู่กับข้อความที่ถอดสด...",
            "Aligning local speaker diarization (Pyannote/TitaNet) onto live transcript..."
        ))

        do {
            let prefix = settings.language == .english ? "Speaker" : "ผู้พูด"
            let spans = try await openThai.diarizeOnly(
                audioURL: sysURL,
                baseURL: settings.openThaiASRBaseURL,
                expectedSpeakers: settings.diarizationExpectedSpeakers,
                speakerPrefix: prefix,
                matchVoiceprints: settings.enableVoiceprintMatching,
                voiceprintThreshold: settings.voiceprintMatchThreshold
            )
            guard !spans.isEmpty else { return aligned }

            let hasMicSegments = aligned.contains { $0.sourceTrack == "mic" }
            for i in aligned.indices {
                // Keep Mic track labeled as "ฉัน" when dual-channel was recorded
                if hasMicSegments && aligned[i].sourceTrack == "mic" {
                    continue
                }
                guard let segStart = aligned[i].startTime else { continue }
                let segEnd = max(segStart + 0.5, aligned[i].endTime ?? (segStart + 4.0))

                var bestSpan: OpenThaiStreamingService.DiarizedSpan? = nil
                var bestOverlap: Double = 0
                for span in spans {
                    let overlap = min(segEnd, span.end) - max(segStart, span.start)
                    if overlap > bestOverlap {
                        bestOverlap = overlap
                        bestSpan = span
                    }
                }
                if let matched = bestSpan, bestOverlap > 0.1 {
                    aligned[i].speaker = matched.speaker
                    aligned[i].isVoiceprintMatched = matched.voiceprintMatched
                }
            }
            WipaLogger.shared.info("LiveMeetingASR", "Aligned \(spans.count) local diarization spans onto \(aligned.count) live segments")
        } catch {
            WipaLogger.shared.warning("LiveMeetingASR", "Local diarize_only alignment skipped: \(error.localizedDescription)")
        }

        return aligned
    }

    func finalizeFromLiveMeeting(
        liveSegments: [TranscriptSegment],
        liveDigests: [LiveMeetingBlockDigest],
        slides: [MeetingSlideSnapshot],
        systemAudioURL: URL?,
        title: String,
        template: SummaryTemplate,
        highlightTimestamps: [TimeInterval],
        settings: AppSettings,
        dictionaryContext: String,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil,
        onTranscriptReady: (@MainActor ([TranscriptSegment], String) -> Void)? = nil
    ) async throws -> MeetingAnalysisResult {
        let settings = settings.settings(for: .meetingSummary)
        try ensureConfigurationValid(settings: settings)

        let alignedSegments = await alignLiveSegmentsWithLocalDiarization(
            segments: liveSegments,
            systemAudioURL: systemAudioURL,
            settings: settings,
            onStatusUpdate: onStatusUpdate
        )
        try Task.checkCancellation()

        // Apply highlight proximity flags
        let finalSegments: [TranscriptSegment] = alignedSegments.map { seg in
            var copy = seg
            if let st = seg.startTime {
                copy.isHighlighted = highlightTimestamps.contains { abs($0 - st) <= 15.0 }
            }
            return copy
        }

        let fullTranscriptText = finalSegments
            .map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }
            .joined(separator: "\n")

        onTranscriptReady?(finalSegments, fullTranscriptText)

        let highlightNote = highlightTimestamps.isEmpty
            ? "None"
            : highlightTimestamps.map { formatTimestamp($0) }.joined(separator: ", ")

        let slideNote: String = {
            guard !slides.isEmpty else { return "None" }
            let budgeted = buildBudgetedSlidesContext(slides: slides, maxChars: 14_000)
            if !budgeted.isEmpty { return budgeted }
            return slides.prefix(20).enumerated().map { idx, slide in
                "- Slide #\(idx + 1) [\(formatTimestamp(slide.timestamp))]: \(slide.caption)"
            }.joined(separator: "\n")
        }()

        let languageInstruction: String = {
            switch settings.language {
            case .thai: return "Write the summary, key points, decisions, action items, and mind map in natural Thai."
            case .english: return "Write the summary, key points, decisions, action items, and mind map in clear English."
            case .auto: return "Match the dominant language of the meeting (Thai if Thai or Thai-English mixed, English if English)."
            }
        }()

        let summaryOnlySchemaInstruction = """
        Summarize the following meeting titled "\(title)" using the template "\(template.displayName)".
        User-bookmarked highlight timestamps: \(highlightNote).
        Captured slide snapshots & extracted OCR text (incorporate exact figures, titles, and decisions shown on slides into the summary when relevant):
        \(slideNote)
        \(dictionaryContext)
        \(languageInstruction)
        IMPORTANT: Do NOT repeat or echo the full transcript or a "segments" array. Return ONLY the structured summary JSON (no markdown fences) matching this exact structure:
        {
          "suggestedTitle": "Concise descriptive meeting title (4-10 words) in the meeting's language",
          "speakerNames": { "Speaker 1": "Single person's name ONLY if that label clearly belongs to one person; omit if multiple people share the label" },
          "overview": "Concise executive summary paragraph",
          "keyPoints": ["Point 1", "Point 2"],
          "decisions": ["Decision 1"],
          "actionItems": [
            { "title": "Action description", "owner": "Person or blank", "dueDate": "Date or blank" }
          ],
          "mindMap": {
            "title": "Core Meeting / Session Theme",
            "children": [
              {
                "title": "Major Theme / Section (4–7 branches)",
                "children": [
                  {
                    "title": "Sub-topic or Workflow",
                    "children": [
                      { "title": "Concrete takeaway, tool, metric, or decision (why it matters)", "children": [] }
                    ]
                  }
                ]
              }
            ]
          }
        }
        MIND MAP QUALITY RULES:
        - Build a 3-level hierarchy (Root → 4–7 major themes → sub-topics/workflows → concrete takeaways, tools, or decisions).
        - Every node must be self-contained and informative (avoid vague 1–2 word stubs like "Skills" or "Overview"; include the key insight, e.g., "C2R2 Framework: Capture → Critique → Redesign → Rebuild").
        """

        // If Phase 3 Rolling Block Digests exist, merge them directly (Map-Reduce reuse = ~70-80% fewer input tokens!)
        let digestedIDs = Set(liveDigests.flatMap(\.sourceSegmentIDs))
        let trailingSegments = finalSegments.filter { !digestedIDs.contains($0.id) }

        let inputForSummary: String
        if !liveDigests.isEmpty {
            onStatusUpdate?(L10n.t(
                "กำลังร้อยเรียงสรุปสุดท้ายจาก \(liveDigests.count) บล็อกที่ย่อยไว้ระหว่างประชุม...",
                "Merging final summary from \(liveDigests.count) live digests..."
            ))
            let digestBlocksText = liveDigests.enumerated().map { idx, d in
                var lines = ["### Block \(idx + 1) [\(formatTimestamp(d.startTime))–\(formatTimestamp(d.endTime))]: \(d.topic)"]
                if !d.keyPoints.isEmpty {
                    lines.append("Key Points:\n" + d.keyPoints.map { "- \($0)" }.joined(separator: "\n"))
                }
                if !d.decisions.isEmpty {
                    lines.append("Decisions:\n" + d.decisions.map { "- \($0)" }.joined(separator: "\n"))
                }
                if !d.actionItems.isEmpty {
                    lines.append("Action Items:\n" + d.actionItems.map { "- \($0.title)\($0.owner.isEmpty ? "" : " (\($0.owner))")" }.joined(separator: "\n"))
                }
                return lines.joined(separator: "\n")
            }.joined(separator: "\n\n")

            let trailingText = trailingSegments
                .map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }
                .joined(separator: "\n")

            inputForSummary = trailingText.isEmpty
                ? digestBlocksText
                : digestBlocksText + "\n\n### Trailing Transcript:\n" + trailingText
        } else {
            onStatusUpdate?(L10n.t("กำลังสรุปการประชุมจากข้อความที่ถอดสด...", "Summarizing from live transcript..."))
            inputForSummary = fullTranscriptText
        }

        let summaryResult = try await summarizePreparedTranscript(
            prepared: (text: inputForSummary, segments: finalSegments),
            summarySchemaInstruction: summaryOnlySchemaInstruction,
            title: title,
            template: template,
            highlightTimestamps: highlightTimestamps,
            settings: settings,
            onStatusUpdate: onStatusUpdate
        )

        return MeetingAnalysisResult(
            segments: summaryResult.segments.isEmpty ? finalSegments : summaryResult.segments,
            fullText: fullTranscriptText,
            summary: summaryResult.summary,
            suggestedTitle: summaryResult.suggestedTitle
        )
    }

    private func summarizePreparedTranscript(
        prepared: (text: String, segments: [TranscriptSegment]),
        summarySchemaInstruction: String,
        title: String,
        template: SummaryTemplate,
        highlightTimestamps: [TimeInterval],
        settings: AppSettings,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil
    ) async throws -> MeetingAnalysisResult {
        let provider = effectiveProvider(settings: settings)
        if provider == .onDevice {
            return buildLocalMeetingAnalysis(transcript: prepared.text, existingSegments: prepared.segments, title: title, template: template, highlights: highlightTimestamps)
        }

        let systemPrompt = "You are Wipa's meeting intelligence assistant. Always output strict valid JSON without markdown code fences. Do not repeat the full transcript."
        let mapReduceThreshold = 24_000
        let rawTranscript = prepared.text

        let finalUserPrompt: String
        if rawTranscript.count > mapReduceThreshold {
            let chunks = splitTranscriptIntoChunks(rawTranscript, maxChars: 15_000)
            WipaLogger.shared.info("MeetingAI", "Transcript length \(rawTranscript.count) chars exceeds \(mapReduceThreshold) — running Map-Reduce across \(chunks.count) chunks via \(provider.rawValue)")

            var chunkSummaries = Array(repeating: "", count: chunks.count)
            let batchConcurrency = 3
            var completedChunks = 0

            for batchStart in stride(from: 0, to: chunks.count, by: batchConcurrency) {
                try Task.checkCancellation()
                let batchEnd = min(batchStart + batchConcurrency, chunks.count)
                onStatusUpdate?(L10n.t(
                    "กำลังสรุปเนื้อหาประชุมแบบแบ่งช่วง (\(batchStart + 1)–\(batchEnd)/\(chunks.count))...",
                    "Summarizing meeting sections (\(batchStart + 1)–\(batchEnd)/\(chunks.count))..."
                ))

                try await withThrowingTaskGroup(of: (Int, String).self) { group in
                    for idx in batchStart..<batchEnd {
                        let chunkText = chunks[idx]
                        let chunkNum = idx + 1
                        let totalChunks = chunks.count
                        group.addTask {
                            let mapSystem = "You are a concise meeting note extractor. Summarize the given meeting section in the same language as the transcript without inventing facts, preserving named frameworks, tools, workflows, and concrete takeaways."
                            let mapUser = """
                            Meeting title: "\(title)" (Part \(chunkNum) of \(totalChunks)).
                            Extract concise structured notes covering:
                            - Key topics & main points
                            - Decisions made (if any)
                            - Action items with owners/deadlines (if any)
                            - Any speaker names identified (e.g., Speaker 1 = Name)
                            Keep it concise and factual (bullet points, under 350 words).

                            Transcript Part \(chunkNum)/\(totalChunks):
                            \(chunkText)
                            """
                            let partial = try await self.generateText(system: mapSystem, user: mapUser, settings: settings)
                            return (idx, partial.trimmingCharacters(in: .whitespacesAndNewlines))
                        }
                    }

                    for try await (idx, partial) in group {
                        chunkSummaries[idx] = partial
                        completedChunks += 1
                        WipaLogger.shared.info("MeetingAI", "Map chunk \(idx + 1)/\(chunks.count) done (\(partial.count) chars)")
                    }
                }
            }

            let combinedPartials = chunkSummaries.enumerated()
                .map { "### Part \($0.offset + 1)/\(chunks.count)\n\($0.element)" }
                .joined(separator: "\n\n")

            try Task.checkCancellation()
            onStatusUpdate?(L10n.t("กำลังรวมสรุปภาพรวมการประชุม...", "Synthesizing final meeting summary..."))
            WipaLogger.shared.info("MeetingAI", "Running Reduce pass on \(combinedPartials.count) chars of section summaries")
            finalUserPrompt = summarySchemaInstruction + "\n\nSection-by-section meeting notes (covering the entire recording):\n" + combinedPartials
        } else {
            onStatusUpdate?(L10n.t("กำลังสรุปการประชุมด้วย AI...", "Summarizing meeting with AI..."))
            WipaLogger.shared.info("MeetingAI", "Summarizing transcript (\(rawTranscript.count) chars) in single summary-only pass via \(provider.rawValue)")
            finalUserPrompt = summarySchemaInstruction + "\n\nTranscript:\n" + rawTranscript
        }

        switch provider {
        case .gemini:
            let jsonText = try await callGeminiText(prompt: systemPrompt + "\n\n" + finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .openAI:
            let jsonText = try await callOpenAIChat(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .claudeAPI:
            let jsonText = try await callAnthropicMessages(
                baseURL: "https://api.anthropic.com",
                apiKey: settings.claudeAPIKey,
                model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                system: systemPrompt,
                user: finalUserPrompt
            )
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .openAICompatible:
            let jsonText = try await callOpenAICompatibleChat(
                baseURL: settings.openAICompatBaseURL,
                apiKey: settings.openAICompatAPIKey,
                model: settings.openAICompatModel,
                system: systemPrompt,
                user: finalUserPrompt
            )
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .anthropicCompatible:
            let jsonText = try await callAnthropicMessages(
                baseURL: settings.anthropicCompatBaseURL,
                apiKey: settings.anthropicCompatAPIKey,
                model: settings.anthropicCompatModel,
                system: systemPrompt,
                user: finalUserPrompt
            )
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .openThai:
            do {
                let jsonText = try await callOpenThaiLLMChat(system: systemPrompt, user: finalUserPrompt, settings: settings)
                return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
            } catch {
                WipaLogger.shared.warning("MeetingAI", "OpenThai LLM summary failed (\(error.localizedDescription)) — falling back to local summary")
                return buildLocalMeetingAnalysis(transcript: prepared.text, existingSegments: prepared.segments, title: title, template: template, highlights: highlightTimestamps)
            }
        case .claudeCLI:
            let jsonText = try await LocalCLIService.shared.runClaude(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .codexCLI:
            let jsonText = try await LocalCLIService.shared.runCodex(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .agyCLI:
            let jsonText = try await LocalCLIService.shared.runAgy(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .thClawsCLI:
            let jsonText = try await LocalCLIService.shared.runThClaws(system: systemPrompt, user: finalUserPrompt, settings: settings)
            return parseMeetingJSON(jsonText, fallbackTranscript: prepared.text, fallbackSegments: prepared.segments, template: template, title: title)
        case .onDevice:
            return buildLocalMeetingAnalysis(transcript: prepared.text, existingSegments: prepared.segments, title: title, template: template, highlights: highlightTimestamps)
        }
    }

    func splitTranscriptIntoChunks(_ text: String, maxChars: Int) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxChars else { return [trimmed] }

        var chunks: [String] = []
        let lines = trimmed.components(separatedBy: .newlines)
        var current = ""

        func flush() {
            let c = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !c.isEmpty { chunks.append(c) }
            current = ""
        }

        for line in lines {
            if line.count > maxChars {
                flush()
                // Split very long single-line transcripts (e.g. Apple Speech) by whitespace or fixed slices
                var startIdx = line.startIndex
                while startIdx < line.endIndex {
                    let endIdx = line.index(startIdx, offsetBy: maxChars, limitedBy: line.endIndex) ?? line.endIndex
                    var splitIdx = endIdx
                    if endIdx < line.endIndex,
                       let spaceRange = line.range(of: " ", options: .backwards, range: startIdx..<endIdx) {
                        splitIdx = spaceRange.upperBound
                    }
                    let slice = String(line[startIdx..<splitIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !slice.isEmpty { chunks.append(slice) }
                    startIdx = splitIdx
                }
                continue
            }

            if !current.isEmpty && (current.count + line.count + 1) > maxChars {
                flush()
            }
            if current.isEmpty {
                current = line
            } else {
                current += "\n" + line
            }
        }
        flush()
        return chunks.isEmpty ? [trimmed] : chunks
    }

    private func buildSegmentsFromPlainTranscript(_ transcript: String, highlights: [TimeInterval]) -> [TranscriptSegment] {
        let cleaned = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }

        let lines = cleaned
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if lines.count > 1 {
            return lines.enumerated().map { idx, line in
                TranscriptSegment(
                    speaker: "Speaker 1",
                    timestamp: formatTimestamp(TimeInterval(idx * 20)),
                    text: line,
                    isHighlighted: !highlights.isEmpty && idx == 0
                )
            }
        }

        // Single long block (e.g. Apple Speech): chunk into readable ~400-char segments
        let pieces = splitTranscriptIntoChunks(cleaned, maxChars: 420)
        return pieces.enumerated().map { idx, piece in
            TranscriptSegment(
                speaker: "Speaker 1",
                timestamp: formatTimestamp(TimeInterval(idx * 45)),
                text: piece,
                isHighlighted: !highlights.isEmpty && idx == 0
            )
        }
    }

    func translateLiveSubtitleLine(
        _ text: String,
        sourceLanguage: LiveSubtitleSourceLanguage,
        targetLanguage: LiveSubtitleTargetLanguage,
        recentContext: [String] = [],
        settings: AppSettings,
        meetingID: UUID? = nil
    ) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let routedSettings = settings.settings(for: .quickText)
        let active = effectiveProvider(settings: routedSettings)
        guard active != .onDevice else {
            throw NSError(
                domain: "Wipa.Translate",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t(
                    "ยังไม่ได้เชื่อมต่อ AI Provider (หรือสลับเป็น Apple ออฟไลน์บน macOS 15+)",
                    "No AI provider configured (or switch to Apple On-Device on macOS 15+)."
                )]
            )
        }

        let contextBlock: String = {
            let lines = recentContext.suffix(2).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard !lines.isEmpty else { return "" }
            return "\nPrevious subtitle context (for coherence only, do NOT translate these):\n" + lines.map { "- \($0)" }.joined(separator: "\n")
        }()

        let systemPrompt = """
        You are a real-time video subtitle translator.
        Translate the spoken line from \(sourceLanguage.promptLanguageName) into \(targetLanguage.promptInstruction).
        Output ONLY the translated subtitle line — no quotes, no commentary, no explanations, no speaker labels.
        If the line is already entirely in the target language, return it cleaned up naturally.
        """
        let userPrompt = "Line to translate:\n\(trimmed)\(contextBlock)"

        let raw = try await AIUsageContext.$current.withValue(
            AIUsageContext(feature: .liveTranslate, meetingID: meetingID)
        ) {
            try await generateText(system: systemPrompt, user: userPrompt, settings: routedSettings)
        }
        return raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
    }

    func translateTranscriptSegments(
        _ segments: [TranscriptSegment],
        targetLanguageCode: String,
        settings: AppSettings
    ) async throws -> [String] {
        guard !segments.isEmpty else { return [] }
        let settings = settings.settings(for: .meetingSummary)
        let active = effectiveProvider(settings: settings)
        guard active != .onDevice else {
            throw NSError(
                domain: "Wipa.Translate",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("กรุณาเชื่อมต่อ AI Provider (Gemini / OpenAI / OpenThai LLM / Claude CLI / Codex CLI) ในหน้าตั้งค่าก่อนแปลภาษา", "Please configure an AI provider in Settings before translating transcripts.")]
            )
        }

        let targetName = targetLanguageCode == "en" ? "natural English" : "natural Thai (keeping well-known technical terms in English when appropriate)"
        let systemPrompt = "You are a precise transcript translator. Return ONLY valid JSON without markdown code fences."
        var translatedAll: [String] = []
        let batchSize = 35

        for start in stride(from: 0, to: segments.count, by: batchSize) {
            let end = min(start + batchSize, segments.count)
            let batch = Array(segments[start..<end])
            let inputItems = batch.enumerated().map { idx, seg in
                ["index": idx, "text": seg.text] as [String: Any]
            }
            let inputData = try JSONSerialization.data(withJSONObject: inputItems, options: [])
            let inputJSON = String(data: inputData, encoding: .utf8) ?? "[]"

            let userPrompt = """
            Translate every item's "text" into \(targetName).
            Keep the exact same number of items and order (\(batch.count) items).
            Return ONLY valid JSON:
            { "translations": ["translated text 0", "translated text 1", ...] }

            Input:
            \(inputJSON)
            """

            let raw = try await generateText(system: systemPrompt, user: userPrompt, settings: settings)
            let cleaned = stripJSONFences(raw)
            if let data = cleaned.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = obj["translations"] as? [String],
               list.count == batch.count {
                translatedAll.append(contentsOf: list)
            } else {
                // Fallback: translate individually or map non-empty lines if array count mismatches
                let lines = cleaned
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && $0 != "{" && $0 != "}" && !$0.hasPrefix("\"translations\"") }
                if lines.count == batch.count {
                    translatedAll.append(contentsOf: lines)
                } else {
                    for seg in batch {
                        let single = try await generateText(
                            system: "Translate the following transcript line into \(targetName). Return ONLY the translated text.",
                            user: seg.text,
                            settings: settings
                        )
                        translatedAll.append(single.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
            }
        }
        return translatedAll
    }


    private func transcribeMeetingWithOptionalDiarization(
        audioURL: URL,
        micTrackURL: URL?,
        systemAudioURL: URL?,
        settings: AppSettings,
        onStatusUpdate: (@MainActor (String) -> Void)? = nil
    ) async throws -> (text: String, segments: [TranscriptSegment]) {
        let openThai = OpenThaiStreamingService.shared
        let serverOK = (settings.enableSpeakerDiarization && settings.asrEngine != .appleSpeech)
            ? await openThai.pingASRServer(baseURL: settings.openThaiASRBaseURL)
            : false
        let canUseDiarization = serverOK && openThai.diarizationReady

        if canUseDiarization {
            // Case A: Dual-track (Mic = คุณ + System = Voiceprint-diarized ผู้ร่วมประชุม 1, 2, 3...)
            if let sysURL = systemAudioURL, FileManager.default.fileExists(atPath: sysURL.path) {
                var allSegments: [TranscriptSegment] = []

                let micSource = (micTrackURL != nil && FileManager.default.fileExists(atPath: micTrackURL!.path)) ? micTrackURL! : audioURL
                do {
                    let micRes = try await openThai.transcribeFileDiarized(
                        audioURL: micSource,
                        baseURL: settings.openThaiASRBaseURL,
                        numSpeakers: 1,
                        speakerPrefix: "คุณ",
                        matchVoiceprints: false,
                        onProgress: onStatusUpdate
                    )
                    allSegments.append(contentsOf: micRes.segments.map {
                        TranscriptSegment(
                            speaker: "คุณ (ไมค์)",
                            timestamp: $0.timestamp,
                            text: $0.text,
                            isHighlighted: $0.isHighlighted,
                            startTime: $0.startTime,
                            endTime: $0.endTime,
                            isVoiceprintMatched: false
                        )
                    })
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    WipaLogger.shared.warning("Diarization", "Mic track diarization failed: \(error.localizedDescription)")
                }

                do {
                    let sysRes = try await openThai.transcribeFileDiarized(
                        audioURL: sysURL,
                        baseURL: settings.openThaiASRBaseURL,
                        numSpeakers: settings.diarizationExpectedSpeakers,
                        speakerPrefix: "ผู้ร่วมประชุม",
                        matchVoiceprints: settings.enableVoiceprintMatching,
                        voiceprintThreshold: settings.voiceprintMatchThreshold,
                        onProgress: onStatusUpdate
                    )
                    allSegments.append(contentsOf: sysRes.segments)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    WipaLogger.shared.warning("Diarization", "System track diarization failed: \(error.localizedDescription)")
                }

                if !allSegments.isEmpty {
                    allSegments.sort { $0.timestamp < $1.timestamp }
                    let fullText = allSegments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
                    return (fullText, allSegments)
                }
            }

            // Case B: Single-track (Mic-Only or System-Only) -> True Voiceprint Speaker Diarization!
            do {
                let diarized = try await openThai.transcribeFileDiarized(
                    audioURL: audioURL,
                    baseURL: settings.openThaiASRBaseURL,
                    numSpeakers: settings.diarizationExpectedSpeakers,
                    speakerPrefix: "Speaker",
                    matchVoiceprints: settings.enableVoiceprintMatching,
                    voiceprintThreshold: settings.voiceprintMatchThreshold,
                    onProgress: onStatusUpdate
                )
                if !diarized.segments.isEmpty {
                    return (diarized.fullText, diarized.segments)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                WipaLogger.shared.warning("Diarization", "Single-track diarization failed (\(error.localizedDescription)) — falling back to standard ASR")
            }
        }

        // Fallback to standard transcription
        onStatusUpdate?(L10n.t("กำลังถอดเสียงการประชุม...", "Transcribing meeting audio..."))
        let text = try await transcribeDualChannelIfAvailable(
            audioURL: audioURL,
            micTrackURL: micTrackURL,
            systemAudioURL: systemAudioURL,
            settings: settings
        )
        return (text, [])
    }

    private func transcribeDualChannelIfAvailable(
        audioURL: URL,
        micTrackURL: URL?,
        systemAudioURL: URL?,
        settings: AppSettings
    ) async throws -> String {
        // When bot-free dual-track capture recorded both Mic and System Audio, transcribe each channel cleanly
        if let sysURL = systemAudioURL, FileManager.default.fileExists(atPath: sysURL.path) {
            let micSource = (micTrackURL != nil && FileManager.default.fileExists(atPath: micTrackURL!.path)) ? micTrackURL! : audioURL
            let micText = (try? await transcribeWithOpenThaiOrApple(audioURL: micSource, settings: settings))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sysText = (try? await transcribeWithOpenThaiOrApple(audioURL: sysURL, settings: settings))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            var blocks: [String] = []
            if !micText.isEmpty {
                blocks.append("[คุณ (ไมโครโฟน)]: \(micText)")
            }
            if !sysText.isEmpty {
                blocks.append("[ผู้ร่วมประชุม (เสียงระบบ)]: \(sysText)")
            }
            if !blocks.isEmpty {
                return blocks.joined(separator: "\n\n")
            }
        }
        return try await transcribeWithOpenThaiOrApple(audioURL: audioURL, settings: settings)
    }


    func transcribeAudioOnly(audioURL: URL, settings: AppSettings) async throws -> String {
        switch settings.asrEngine {
        case .openThaiStreaming:
            return try await OpenThaiStreamingService.shared.transcribeFile(audioURL: audioURL, baseURL: settings.openThaiASRBaseURL)
        case .localWhisper:
            return try await OpenThaiStreamingService.shared.transcribeFile(
                audioURL: audioURL,
                baseURL: settings.openThaiASRBaseURL,
                engine: "whisper",
                language: settings.language.rawValue
            )
        case .appleSpeech:
            return try await SpeechService.shared.transcribeAudioFile(url: audioURL, language: settings.language)
        case .geminiAudio:
            let prompt = "Transcribe this audio accurately in its original language (Thai, English, or mixed Thai-English). Return ONLY the transcript text."
            return try await callGeminiAudio(audioURL: audioURL, prompt: prompt, settings: settings, timeoutSeconds: 30).trimmingCharacters(in: .whitespacesAndNewlines)
        case .openAIWhisper:
            return try await callOpenAIWhisper(audioURL: audioURL, language: settings.language, settings: settings)
        case .auto:
            return try await transcribeWithOpenThaiOrApple(audioURL: audioURL, settings: settings)
        }
    }

    /// Transcribes a sliced meeting audio clip `[startTime, endTime]` using the selected engine, language, and optional Voice Isolation.
    /// Every provider branch records usage via `AIUsageTracker` (respecting `@TaskLocal AIUsageContext.current`).
    func transcribeMeetingAudioRange(
        clipURL: URL,
        startTime: TimeInterval,
        endTime: TimeInterval,
        transcriptionMode: MeetingTranscriptionMode,
        languageOverride: SpeechLanguage?,
        useVoiceIsolation: Bool,
        dictionaryContext: String,
        settings: AppSettings
    ) async throws -> (text: String, diarizedSegments: [TranscriptSegment]?) {
        var workingURL = clipURL
        var isolatedTempURL: URL? = nil
        defer {
            if let isolatedTempURL {
                try? FileManager.default.removeItem(at: isolatedTempURL)
            }
        }

        if useVoiceIsolation, let isolated = await VoiceIsolationService.shared.isolateSpeech(from: clipURL) {
            workingURL = isolated
            isolatedTempURL = isolated
        }

        var effectiveSettings = settings
        if let languageOverride {
            effectiveSettings.language = languageOverride
        }

        let resolvedMode: MeetingTranscriptionMode = {
            if transcriptionMode != .auto { return transcriptionMode }
            switch effectiveSettings.asrEngine {
            case .geminiAudio: return .geminiAudio
            case .openAIWhisper: return .openAIWhisper
            case .localWhisper: return .localWhisper
            case .appleSpeech: return .appleSpeech
            case .openThaiStreaming: return .openThaiDiarized
            case .auto: return .auto
            }
        }()

        let start = Date()
        let audioSecs = await AIUsageTracker.audioDurationSeconds(for: workingURL)

        switch resolvedMode {
        case .geminiAudio:
            let langHint: String
            switch effectiveSettings.language {
            case .thai: langHint = "The audio is primarily in Thai."
            case .english: langHint = "The audio is primarily in English."
            case .auto: langHint = "Transcribe in the original spoken language (Thai, English, or mixed Thai-English)."
            }
            let dictHint = dictionaryContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? ""
                : "\nDomain vocabulary / proper nouns to spell accurately:\n\(dictionaryContext)"
            let prompt = """
            Transcribe this meeting audio clip accurately and verbatim without adding commentary or markdown.
            \(langHint)\(dictHint)
            Return ONLY the clean transcript text.
            """
            let text = try await callGeminiAudio(
                audioURL: workingURL,
                prompt: prompt,
                settings: effectiveSettings,
                timeoutSeconds: 120
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, nil)

        case .openAIWhisper:
            let text = try await callOpenAIWhisper(
                audioURL: workingURL,
                language: effectiveSettings.language,
                settings: effectiveSettings
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, nil)

        case .localWhisper:
            let text = try await OpenThaiStreamingService.shared.transcribeFile(
                audioURL: workingURL,
                baseURL: effectiveSettings.openThaiASRBaseURL,
                engine: "whisper",
                language: effectiveSettings.language.rawValue
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            AIUsageTracker.shared.record(
                feature: .asrTranscription,
                provider: "local_whisper",
                model: "sherpa-onnx-whisper-turbo",
                billingMode: .localFree,
                audioSeconds: audioSecs,
                latencyMs: latency,
                status: .success
            )
            return (text, nil)

        case .appleSpeech:
            let text = try await SpeechService.shared.transcribeAudioFile(
                url: workingURL,
                language: effectiveSettings.language
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            AIUsageTracker.shared.record(
                feature: .asrTranscription,
                provider: "apple_speech",
                model: "on-device",
                billingMode: .localFree,
                audioSeconds: audioSecs,
                latencyMs: latency,
                status: .success
            )
            return (text, nil)

        case .openThaiDiarized:
            let openThai = OpenThaiStreamingService.shared
            let serverOK = await openThai.pingASRServer(baseURL: effectiveSettings.openThaiASRBaseURL)
            if serverOK && openThai.diarizationReady && (endTime - startTime) >= 12.0 {
                let diarized = try await openThai.transcribeFileDiarized(
                    audioURL: workingURL,
                    baseURL: effectiveSettings.openThaiASRBaseURL,
                    numSpeakers: effectiveSettings.diarizationExpectedSpeakers,
                    speakerPrefix: "Speaker",
                    matchVoiceprints: effectiveSettings.enableVoiceprintMatching,
                    voiceprintThreshold: effectiveSettings.voiceprintMatchThreshold
                )
                let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
                AIUsageTracker.shared.record(
                    feature: .asrTranscription,
                    provider: "openthai_asr",
                    model: "openthai-diarized",
                    billingMode: .localFree,
                    audioSeconds: audioSecs,
                    latencyMs: latency,
                    status: .success
                )
                let offsetSegments = diarized.segments.map { seg -> TranscriptSegment in
                    let absStart = startTime + (seg.startTime ?? 0)
                    let absEnd = seg.endTime.map { startTime + $0 }
                    return TranscriptSegment(
                        speaker: seg.speaker,
                        timestamp: TranscriptRangeHelper.formatTimestamp(absStart),
                        text: seg.text,
                        isHighlighted: seg.isHighlighted,
                        startTime: absStart,
                        endTime: absEnd,
                        isVoiceprintMatched: seg.isVoiceprintMatched,
                        sourceTrack: seg.sourceTrack,
                        refinementState: .final
                    )
                }
                return (diarized.fullText.trimmingCharacters(in: .whitespacesAndNewlines), offsetSegments.isEmpty ? nil : offsetSegments)
            }
            let text = try await openThai.transcribeFile(
                audioURL: workingURL,
                baseURL: effectiveSettings.openThaiASRBaseURL
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            let latency = max(1, Int(Date().timeIntervalSince(start) * 1000))
            AIUsageTracker.shared.record(
                feature: .asrTranscription,
                provider: "openthai_asr",
                model: "openthai-streaming",
                billingMode: .localFree,
                audioSeconds: audioSecs,
                latencyMs: latency,
                status: .success
            )
            return (text, nil)

        case .auto:
            let text = try await transcribeWithOpenThaiOrApple(
                audioURL: workingURL,
                settings: effectiveSettings
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, nil)
        }
    }
}
