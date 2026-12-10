import Foundation
import AppKit

@MainActor
final class MeetingExportService {
    static let shared = MeetingExportService()

    private init() {}

    // MARK: - 1. Chat-Ready Summary (LINE / Slack / Teams)

    func formatForChat(_ meeting: MeetingRecording) -> String {
        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "th_TH")
        dateFmt.dateStyle = .medium
        dateFmt.timeStyle = .short

        var lines: [String] = [
            "สรุปการประชุม: \(meeting.title)",
            "วันที่: \(dateFmt.string(from: meeting.createdAt)) • ระยะเวลา \(formatDuration(meeting.durationSeconds))"
        ]

        if let summary = meeting.summary {
            if !summary.overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                lines.append("")
                lines.append("[ภาพรวม]")
                lines.append(summary.overview.trimmingCharacters(in: .whitespacesAndNewlines))
            }

            if !summary.keyPoints.isEmpty {
                lines.append("")
                lines.append("[ประเด็นสำคัญ]")
                for pt in summary.keyPoints {
                    lines.append("- \(pt)")
                }
            }

            if !summary.decisions.isEmpty {
                lines.append("")
                lines.append("[ข้อสรุป / การตัดสินใจ]")
                for d in summary.decisions {
                    lines.append("- \(d)")
                }
            }

            if !summary.actionItems.isEmpty {
                lines.append("")
                lines.append("[Action Items]")
                for item in summary.actionItems {
                    let meta = [item.owner, item.dueDate].filter { !$0.isEmpty }.joined(separator: " | ")
                    lines.append(meta.isEmpty ? "- [ ] \(item.title)" : "- [ ] \(item.title) (\(meta))")
                }
            }
        } else if !meeting.fullTranscriptText.isEmpty {
            lines.append("")
            lines.append("[คำถอดเสียง]")
            lines.append(meeting.fullTranscriptText)
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - 2. Full Markdown Document (with Slides + OCR + Transcript)

    func formatMarkdown(_ meeting: MeetingRecording, slideRelativePaths: [UUID: String] = [:]) -> String {
        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "th_TH")
        dateFmt.dateStyle = .medium
        dateFmt.timeStyle = .short

        var md: [String] = [
            "# \(meeting.title)",
            "",
            "- **วันที่:** \(dateFmt.string(from: meeting.createdAt))",
            "- **ระยะเวลา:** \(formatDuration(meeting.durationSeconds))",
            "- **แหล่งเสียง:** \(meeting.audioSource.displayName)"
        ]

        if let summary = meeting.summary {
            md.append("- **เทมเพลต:** \(summary.templateUsed.displayName)")
            md.append("")
            md.append("## สรุปภาพรวม")
            md.append(summary.overview)

            if !summary.keyPoints.isEmpty {
                md.append("")
                md.append("## ประเด็นสำคัญ (Key Takeaways)")
                for pt in summary.keyPoints {
                    md.append("- \(pt)")
                }
            }

            if !summary.decisions.isEmpty {
                md.append("")
                md.append("## ข้อสรุป / การตัดสินใจ")
                for d in summary.decisions {
                    md.append("- \(d)")
                }
            }

            if !summary.actionItems.isEmpty {
                md.append("")
                md.append("## Action Items")
                for item in summary.actionItems {
                    let check = item.isCompleted ? "x" : " "
                    let meta = [item.owner, item.dueDate].filter { !$0.isEmpty }.joined(separator: " • ")
                    md.append(meta.isEmpty ? "- [\(check)] \(item.title)" : "- [\(check)] \(item.title) *(\(meta))*")
                }
            }
        }

        if !meeting.slides.isEmpty {
            md.append("")
            md.append("## สไลด์ที่บันทึกไว้ (\(meeting.slides.count) ภาพ)")
            for (idx, slide) in meeting.slides.enumerated() {
                md.append("")
                md.append("### สไลด์ที่ \(idx + 1) (\(formatDuration(slide.timestamp)))")
                if let rel = slideRelativePaths[slide.id] {
                    md.append("![\(slide.caption)](\(rel))")
                }
                let cleanOCR = slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanOCR.isEmpty {
                    md.append("")
                    md.append(cleanOCR)
                }
            }
        }

        if !meeting.transcript.isEmpty || !meeting.fullTranscriptText.isEmpty {
            md.append("")
            md.append("## คำถอดเสียง")
            if !meeting.transcript.isEmpty {
                for seg in meeting.transcript {
                    let mark = seg.isHighlighted ? " ★" : ""
                    md.append("- **[\(seg.timestamp)] \(seg.speaker)**\(mark): \(seg.text)")
                }
            } else {
                md.append(meeting.fullTranscriptText)
            }
        }

        return md.joined(separator: "\n") + "\n"
    }

    func exportMarkdownToNotesFolder(_ meeting: MeetingRecording, store: WipaStore) throws -> URL {
        let rawPath = store.settings.workspaceNotesPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded = (rawPath.isEmpty ? "~/Documents/WipaNotes" : rawPath as NSString).expandingTildeInPath
        let notesDir = URL(fileURLWithPath: expanded, isDirectory: true)
        try FileManager.default.createDirectory(at: notesDir, withIntermediateDirectories: true)

        let datePrefixFmt = DateFormatter()
        datePrefixFmt.dateFormat = "yyyy-MM-dd"
        let datePrefix = datePrefixFmt.string(from: meeting.createdAt)
        let slug = sanitizeFileName(meeting.title)
        let baseName = "\(datePrefix)-\(slug)"

        // Copy slide PNGs into assets/ so Obsidian / Markdown editors render them inline
        var relativePaths: [UUID: String] = [:]
        if !meeting.slides.isEmpty {
            let assetsDir = notesDir.appendingPathComponent("assets", isDirectory: true)
            try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)
            for (idx, slide) in meeting.slides.enumerated() {
                let srcURL = store.slideURL(for: slide.imageFileName)
                guard FileManager.default.fileExists(atPath: srcURL.path) else { continue }
                let ext = srcURL.pathExtension.isEmpty ? "png" : srcURL.pathExtension
                let destName = "\(baseName)-slide-\(idx + 1).\(ext)"
                let destURL = assetsDir.appendingPathComponent(destName)
                if FileManager.default.fileExists(atPath: destURL.path) {
                    try? FileManager.default.removeItem(at: destURL)
                }
                try? FileManager.default.copyItem(at: srcURL, to: destURL)
                relativePaths[slide.id] = "assets/\(destName)"
            }
        }

        let mdContent = formatMarkdown(meeting, slideRelativePaths: relativePaths)
        let mdURL = notesDir.appendingPathComponent("\(baseName).md")
        try mdContent.write(to: mdURL, atomically: true, encoding: .utf8)

        WipaLogger.shared.info("Export", "Exported meeting Markdown to \(mdURL.path)")
        return mdURL
    }

    // MARK: - 3. Draft Follow-Up Email (Native Apple Mail Compose)

    func draftFollowUpEmail(_ meeting: MeetingRecording, store: WipaStore) {
        let subject = "สรุปการประชุม: \(meeting.title)"
        let body = """
        สวัสดีครับ/ค่ะ

        ขอส่งสรุปการประชุมและรายการที่ต้องดำเนินการต่อจากการประชุม "\(meeting.title)" ดังนี้ครับ:

        \(formatForChat(meeting))

        หากมีประเด็นใดเพิ่มเติมหรือต้องปรับแก้ แจ้งกลับมาได้เลยครับ
        """

        if let service = NSSharingService(named: .composeEmail) {
            service.subject = subject
            var items: [Any] = [body]
            for slide in meeting.slides.prefix(6) {
                let url = store.slideURL(for: slide.imageFileName)
                if FileManager.default.fileExists(atPath: url.path) {
                    items.append(url)
                }
            }
            service.perform(withItems: items)
            WipaLogger.shared.info("Export", "Opened native Mail compose for '\(meeting.title)'")
            return
        }

        // Fallback to mailto: URL
        var comps = URLComponents()
        comps.scheme = "mailto"
        comps.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body)
        ]
        if let mailURL = comps.url {
            NSWorkspace.shared.open(mailURL)
        }
    }

    // MARK: - Helpers

    private func sanitizeFileName(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = raw
            .components(separatedBy: invalid)
            .joined(separator: "-")
            .replacingOccurrences(of: " ", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "- "))
        return cleaned.isEmpty ? "wipa-meeting" : String(cleaned.prefix(60))
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
