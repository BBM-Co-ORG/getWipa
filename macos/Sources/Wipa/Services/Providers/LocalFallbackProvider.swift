import Foundation

extension AIService {
    // MARK: - Local / Deterministic Fallback Engines

    func cleanDictationLocally(_ raw: String, style: DictationStyle) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let fillers = ["เอ่อ ", "อ่า ", "อืม ", "แบบว่า ", "คือว่า ", "เอ่อ", "อ่า", "um ", "uh ", "uhh ", "umm "]
        for filler in fillers {
            text = text.replacingOccurrences(of: filler, with: "", options: [.caseInsensitive])
        }
        while text.contains("  ") {
            text = text.replacingOccurrences(of: "  ", with: " ")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if style == .bulletPoints {
            let parts = text
                .components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if parts.count > 1 {
                return parts.map { "• \($0)" }.joined(separator: "\n")
            }
        }
        return text
    }

    func buildLocalMeetingAnalysis(
        transcript: String,
        existingSegments: [TranscriptSegment] = [],
        title: String,
        template: SummaryTemplate,
        highlights: [TimeInterval]
    ) -> MeetingAnalysisResult {
        let sentences = transcript
            .components(separatedBy: CharacterSet(charactersIn: "\n.!?"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let segments: [TranscriptSegment]
        if !existingSegments.isEmpty {
            segments = existingSegments
        } else {
            segments = sentences.isEmpty
                ? [TranscriptSegment(speaker: "Speaker 1", timestamp: "00:00", text: transcript)]
                : sentences.enumerated().map { idx, line in
                    TranscriptSegment(
                        speaker: "Speaker 1",
                        timestamp: formatTimestamp(TimeInterval(idx * 10)),
                        text: line,
                        isHighlighted: !highlights.isEmpty && idx == 0
                    )
                }
        }

        let actionKeywords = ["ต้อง", "จะทำ", "ส่ง", "นัด", "ติดตาม", "todo", "action", "follow up", "deadline", "สร้าง", "เช็ค"]
        let actionItems = sentences
            .filter { line in actionKeywords.contains(where: { line.localizedCaseInsensitiveContains($0) }) }
            .prefix(6)
            .map { ActionItem(title: $0) }

        let keyPoints = Array(sentences.prefix(5))
        let overview = sentences.prefix(3).joined(separator: " ")

        let mindMap = MindMapNode(
            title: title,
            children: [
                MindMapNode(title: "ประเด็นหลัก", children: keyPoints.prefix(3).map { MindMapNode(title: String($0.prefix(48))) }),
                MindMapNode(title: "Action Items", children: actionItems.isEmpty
                    ? [MindMapNode(title: "ยังไม่มีงานที่ระบุชัดเจน")]
                    : actionItems.prefix(3).map { MindMapNode(title: String($0.title.prefix(48))) })
            ]
        )

        let summary = MeetingSummary(
            overview: overview.isEmpty ? "ถอดเสียงเรียบร้อย (โหมด Local — เพิ่ม Gemini หรือ OpenAI API Key ในหน้าตั้งค่าเพื่อสรุปเชิงลึกและแยกผู้พูดอัตโนมัติ)" : overview,
            keyPoints: keyPoints.isEmpty ? [transcript] : keyPoints,
            decisions: [],
            actionItems: Array(actionItems),
            mindMap: mindMap,
            templateUsed: template
        )

        return MeetingAnalysisResult(segments: segments, fullText: transcript, summary: summary)
    }

    func answerMeetingLocally(question: String, meeting: MeetingRecording) -> String {
        let tokens = question
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }

        let matches = meeting.transcript.filter { seg in
            tokens.contains { seg.text.lowercased().contains($0) }
        }

        if !matches.isEmpty {
            let excerpts = matches.prefix(3).map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
            return "พบช่วงที่เกี่ยวข้องในบันทึกการประชุมนี้:\n\(excerpts)"
        }

        if let overview = meeting.summary?.overview, !overview.isEmpty {
            return "สรุปภาพรวมของประชุม \"\(meeting.title)\":\n\(overview)\n\n(เคล็ดลับ: เพิ่ม Gemini API Key ในหน้าตั้งค่าเพื่อถาม-ตอบเชิงลึกแบบ AI เต็มรูปแบบ)"
        }
        return "ยังไม่พบคำที่ตรงกันในบันทึกการประชุมนี้ครับ"
    }

    func planAgentLocally(command: String) -> AgentPlanningResult {
        let lower = command.lowercased()
        var actions: [AgentActionPlan] = []

        if lower.contains("นัด") || lower.contains("ประชุม") || lower.contains("calendar") || lower.contains("meeting") {
            let offset = lower.contains("พรุ่งนี้") || lower.contains("tomorrow") ? "1" : "0"
            actions.append(
                AgentActionPlan(
                    tool: .calendarEvent,
                    title: "สร้างนัดหมายใน Apple Calendar",
                    summary: "สร้างนัดหมาย: \(command)",
                    parameters: [
                        "title": command,
                        "dateOffsetDays": offset,
                        "hour": "10",
                        "minute": "0",
                        "durationMinutes": "60",
                        "notes": "สร้างโดย Wipa AI Agent"
                    ],
                    requiresConfirmation: true
                )
            )
        }

        if lower.contains("อีเมล") || lower.contains("เมล") || lower.contains("email") || lower.contains("mail") {
            actions.append(
                AgentActionPlan(
                    tool: .draftEmail,
                    title: "เปิดร่างอีเมลใน Apple Mail",
                    summary: "สร้างร่างอีเมลจากคำสั่งเสียง",
                    parameters: [
                        "to": "",
                        "subject": "Draft from Wipa",
                        "body": command
                    ],
                    requiresConfirmation: true
                )
            )
        }

        if lower.contains("โน้ต") || lower.contains("บันทึกไฟล์") || lower.contains("note") || lower.contains("markdown") {
            actions.append(
                AgentActionPlan(
                    tool: .saveNote,
                    title: "บันทึกไฟล์โน้ต Markdown",
                    summary: "บันทึกข้อความลงโฟลเดอร์ WipaNotes",
                    parameters: [
                        "filename": "note-\(Int(Date().timeIntervalSince1970)).md",
                        "content": "# Wipa Note\n\n\(command)\n"
                    ],
                    requiresConfirmation: false
                )
            )
        }

        if lower.contains("เตือน") || lower.contains("reminder") {
            actions.append(
                AgentActionPlan(
                    tool: .appleReminder,
                    title: "เพิ่มใน Apple Reminders",
                    summary: "สร้างรายการเตือนความจำ: \(command)",
                    parameters: [
                        "title": command,
                        "notes": "สร้างจาก Wipa AI Agent"
                    ],
                    requiresConfirmation: false
                )
            )
        }

        if lower.contains("webhook") || lower.contains("n8n") || lower.contains("ส่งต่อ") {
            actions.append(
                AgentActionPlan(
                    tool: .triggerWebhook,
                    title: "ส่งข้อมูลไปยัง Webhook",
                    summary: "ยิง Webhook พร้อมคำสั่งของคุณ",
                    parameters: [
                        "event": "wipa_voice_command",
                        "payload": command
                    ],
                    requiresConfirmation: true
                )
            )
        }

        if actions.isEmpty {
            actions.append(
                AgentActionPlan(
                    tool: .createTask,
                    title: "สร้างงานใหม่ใน Wipa",
                    summary: "บันทึกงาน: \(command)",
                    parameters: [
                        "title": command,
                        "details": "สร้างจากคำสั่งเสียง (Local Mode)",
                        "dueDate": "",
                        "priority": lower.contains("ด่วน") || lower.contains("urgent") ? "high" : "medium"
                    ],
                    requiresConfirmation: false
                )
            )
        }

        let reply = "เตรียมแผนงานจากคำสั่งของคุณเรียบร้อยแล้ว (\(actions.count) รายการ) — หากต้องการให้ AI คิดแผนหลายขั้นตอนและร่างเนื้อหาอัตโนมัติ แนะนำเชื่อม Gemini API ในหน้าตั้งค่าครับ"
        return AgentPlanningResult(reply: reply, actions: actions)
    }

    // MARK: - JSON Parsers

    func parseMeetingJSON(
        _ rawJSON: String,
        fallbackTranscript: String,
        fallbackSegments: [TranscriptSegment] = [],
        template: SummaryTemplate,
        title: String
    ) -> MeetingAnalysisResult {
        let cleaned = stripJSONFences(rawJSON)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return buildLocalMeetingAnalysis(
                transcript: fallbackTranscript.isEmpty ? rawJSON : fallbackTranscript,
                existingSegments: fallbackSegments,
                title: title,
                template: template,
                highlights: []
            )
        }

        let rawSegments = obj["segments"] as? [[String: Any]] ?? []
        let parsedSegments: [TranscriptSegment] = rawSegments.map { item in
            TranscriptSegment(
                speaker: item["speaker"] as? String ?? "Speaker",
                timestamp: item["timestamp"] as? String ?? "00:00",
                text: item["text"] as? String ?? "",
                isHighlighted: item["isHighlighted"] as? Bool ?? false
            )
        }.filter { !$0.text.isEmpty }

        let speakerNames = obj["speakerNames"] as? [String: String] ?? [:]
        let baseSegments = parsedSegments.isEmpty ? fallbackSegments : parsedSegments
        let segments: [TranscriptSegment] = speakerNames.isEmpty ? baseSegments : baseSegments.map { seg in
            guard let mapped = speakerNames[seg.speaker]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !mapped.isEmpty,
                  mapped.count <= 48,
                  !mapped.contains(", "),
                  !mapped.localizedCaseInsensitiveContains(" and "),
                  !mapped.contains(" & "),
                  !mapped.contains(" และ "),
                  mapped != seg.speaker,
                  !seg.speaker.contains(mapped) else {
                return seg
            }
            return TranscriptSegment(
                id: seg.id,
                speaker: "\(seg.speaker) (\(mapped))",
                timestamp: seg.timestamp,
                text: seg.text,
                isHighlighted: seg.isHighlighted,
                translatedText: seg.translatedText
            )
        }

        let fullText = segments.isEmpty
            ? fallbackTranscript
            : segments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")

        let rawActions = obj["actionItems"] as? [[String: Any]] ?? []
        let actionItems: [ActionItem] = rawActions.map { item in
            ActionItem(
                title: item["title"] as? String ?? "",
                owner: item["owner"] as? String ?? "",
                dueDate: item["dueDate"] as? String ?? ""
            )
        }.filter { !$0.title.isEmpty }

        let mindMapObj = obj["mindMap"] as? [String: Any]
        let mindMap = parseMindMapNode(mindMapObj) ?? MindMapNode(title: title, children: [])

        let summary = MeetingSummary(
            overview: obj["overview"] as? String ?? "",
            keyPoints: obj["keyPoints"] as? [String] ?? [],
            decisions: obj["decisions"] as? [String] ?? [],
            actionItems: actionItems,
            mindMap: mindMap,
            templateUsed: template
        )

        let rawSuggestedTitle = (obj["suggestedTitle"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackMindMapTitle: String? = {
            let mt = mindMap.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !mt.isEmpty, mt != title, mt.lowercased() != "main topic", mt.count >= 4 else { return nil }
            return mt
        }()
        let resolvedSuggestedTitle = (rawSuggestedTitle?.isEmpty == false ? rawSuggestedTitle : fallbackMindMapTitle)

        return MeetingAnalysisResult(
            segments: segments,
            fullText: fullText,
            summary: summary,
            suggestedTitle: resolvedSuggestedTitle
        )
    }

    private func parseMindMapNode(_ dict: [String: Any]?) -> MindMapNode? {
        guard let dict, let title = dict["title"] as? String else { return nil }
        let rawChildren = dict["children"] as? [[String: Any]] ?? []
        let children = rawChildren.compactMap { parseMindMapNode($0) }
        return MindMapNode(title: title, children: children)
    }

    func parseAgentJSON(_ rawJSON: String, fallbackCommand: String) -> AgentPlanningResult {
        let cleaned = stripJSONFences(rawJSON)
        guard let data = cleaned.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return AgentPlanningResult(reply: rawJSON, actions: [])
        }

        let reply = obj["reply"] as? String ?? "ดำเนินการวางแผนเรียบร้อยครับ"
        let rawActions = obj["actions"] as? [[String: Any]] ?? []
        let actions: [AgentActionPlan] = rawActions.compactMap { item in
            guard let toolRaw = item["tool"] as? String,
                  let tool = AgentToolType(rawValue: toolRaw) else { return nil }
            let rawParams = item["parameters"] as? [String: Any] ?? [:]
            var stringParams: [String: String] = [:]
            for (k, v) in rawParams {
                stringParams[k] = "\(v)"
            }
            return AgentActionPlan(
                tool: tool,
                title: item["title"] as? String ?? tool.displayName,
                summary: item["summary"] as? String ?? fallbackCommand,
                parameters: stringParams,
                requiresConfirmation: item["requiresConfirmation"] as? Bool ?? false
            )
        }

        return AgentPlanningResult(reply: reply, actions: actions)
    }
}
