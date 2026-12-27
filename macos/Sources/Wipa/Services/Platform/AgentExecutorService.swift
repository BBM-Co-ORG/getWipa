import Foundation
import AppKit

@MainActor
final class AgentExecutorService {
    static let shared = AgentExecutorService()
    private init() {}

    func execute(action: AgentActionPlan, store: WipaStore) async -> String {
        switch action.tool {
        case .createTask:
            let title = action.parameters["title"] ?? action.title
            let details = action.parameters["details"] ?? action.summary
            let dueDate = action.parameters["dueDate"] ?? ""
            let priority = TaskPriority(rawValue: action.parameters["priority"] ?? "medium") ?? .medium
            let task = AgentTask(title: title, details: details, dueDate: dueDate, priority: priority, source: "Wipa Agent")
            store.tasks.insert(task, at: 0)
            return "เพิ่มงาน \"\(title)\" ลงรายการงานของ Wipa แล้ว"

        case .appleReminder:
            let title = escapeAppleScript(action.parameters["title"] ?? action.title)
            let notes = escapeAppleScript(action.parameters["notes"] ?? action.summary)
            let script = """
            tell application "Reminders"
                make new reminder with properties {name:"\(title)", body:"\(notes)"}
            end tell
            """
            return await runProcess("/usr/bin/osascript", arguments: ["-e", script], successMessage: "เพิ่มรายการใน Apple Reminders เรียบร้อยแล้ว")

        case .calendarEvent:
            let title = escapeAppleScript(action.parameters["title"] ?? action.title)
            let notes = escapeAppleScript(action.parameters["notes"] ?? action.summary)
            let offsetDays = Int(action.parameters["dateOffsetDays"] ?? "0") ?? 0
            let hour = Int(action.parameters["hour"] ?? "10") ?? 10
            let minute = Int(action.parameters["minute"] ?? "0") ?? 0
            let duration = Int(action.parameters["durationMinutes"] ?? "60") ?? 60
            let script = """
            set startDate to (current date) + (\(offsetDays) * days)
            set hours of startDate to \(hour)
            set minutes of startDate to \(minute)
            set seconds of startDate to 0
            set endDate to startDate + (\(duration) * minutes)
            tell application "Calendar"
                set targetCal to first calendar
                tell targetCal
                    make new event with properties {summary:"\(title)", start date:startDate, end date:endDate, description:"\(notes)"}
                end tell
            end tell
            """
            return await runProcess("/usr/bin/osascript", arguments: ["-e", script], successMessage: "สร้างนัดหมาย \"\(action.parameters["title"] ?? action.title)\" ใน Apple Calendar เรียบร้อยแล้ว")

        case .draftEmail:
            let to = action.parameters["to"] ?? ""
            let subject = action.parameters["subject"] ?? "Draft from Wipa"
            let body = action.parameters["body"] ?? action.summary
            var components = URLComponents()
            components.scheme = "mailto"
            components.path = to
            components.queryItems = [
                URLQueryItem(name: "subject", value: subject),
                URLQueryItem(name: "body", value: body)
            ]
            if let url = components.url {
                NSWorkspace.shared.open(url)
                return "เปิดหน้าต่างร่างอีเมลหัวข้อ \"\(subject)\" แล้ว"
            }
            return "ไม่สามารถสร้างลิงก์ร่างอีเมลได้"

        case .saveNote:
            let folderPath = NSString(string: store.settings.workspaceNotesPath).expandingTildeInPath
            let folderURL = URL(fileURLWithPath: folderPath, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
                let rawName = action.parameters["filename"] ?? "wipa-note-\(Int(Date().timeIntervalSince1970)).md"
                let safeName = rawName.replacingOccurrences(of: "/", with: "-")
                let fileURL = folderURL.appendingPathComponent(safeName.hasSuffix(".md") ? safeName : "\(safeName).md")
                let content = action.parameters["content"] ?? "# \(action.title)\n\n\(action.summary)\n"
                try content.write(to: fileURL, atomically: true, encoding: .utf8)
                return "บันทึกไฟล์โน้ตไว้ที่ \(fileURL.path)"
            } catch {
                return "บันทึกไฟล์ไม่สำเร็จ: \(error.localizedDescription)"
            }

        case .runShortcut:
            let name = action.parameters["shortcutName"] ?? store.settings.defaultShortcutName
            guard !name.isEmpty else {
                return "ยังไม่ได้ระบุชื่อ macOS Shortcut (ตั้งค่าได้ที่หน้า Settings)"
            }
            let input = action.parameters["input"] ?? ""
            if input.isEmpty {
                return await runProcess("/usr/bin/shortcuts", arguments: ["run", name], successMessage: "รัน Shortcut \"\(name)\" เรียบร้อยแล้ว")
            } else {
                return await runProcess("/usr/bin/shortcuts", arguments: ["run", name], stdinText: input, successMessage: "รัน Shortcut \"\(name)\" พร้อมข้อมูลเรียบร้อยแล้ว")
            }

        case .openApp:
            let rawName = (action.parameters["appName"] ?? action.parameters["app"] ?? action.title)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let appName = normalizedMacAppName(rawName)
            guard !appName.isEmpty else {
                return L10n.t("ไม่สำเร็จ: ไม่ได้ระบุชื่อแอปที่ต้องการเปิด", "Failed: No application name specified")
            }
            return await runProcess("/usr/bin/open", arguments: ["-a", appName], successMessage: L10n.t("เปิดแอป \"\(appName)\" เรียบร้อยแล้ว", "Opened \"\(appName)\""))

        case .runThClaws:
            let prompt = (action.parameters["prompt"] ?? action.summary)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else {
                return L10n.t("ไม่สำเร็จ: ไม่มีคำสั่งสำหรับ thClaws", "Failed: No prompt provided for thClaws")
            }
            let workspaceParam = action.parameters["workingDirectory"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let botSlug = action.parameters["botSlug"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let workDir: String
            if !botSlug.isEmpty {
                guard let resolvedBotDir = LocalCLIService.shared.resolveThClawsBotDirectory(
                    botSlug: botSlug,
                    workspacePath: workspaceParam.isEmpty ? nil : workspaceParam,
                    settings: store.settings
                ) else {
                    return L10n.t("ไม่สำเร็จ: ไม่พบ Bot ชื่อ \"\(botSlug)\" ใน workspace", "Failed: Bot \"\(botSlug)\" was not found in workspace")
                }
                workDir = resolvedBotDir
            } else {
                let configuredWorkspace = store.settings.thClawsWorkspacePath.trimmingCharacters(in: .whitespacesAndNewlines)
                workDir = !workspaceParam.isEmpty ? workspaceParam : (!configuredWorkspace.isEmpty ? configuredWorkspace : NSHomeDirectory())
            }
            let resetSession = (action.parameters["newSession"] ?? "").lowercased() == "true"
            do {
                let res = try await LocalCLIService.shared.runThClawsHarness(
                    prompt: prompt,
                    workingDirectory: workDir,
                    resetSession: resetSession,
                    settings: store.settings
                )
                let botTag = botSlug.isEmpty ? "" : "[\(botSlug)] "
                var metaParts: [String] = []
                if res.toolCalls > 0 {
                    metaParts.append(L10n.t("ใช้ \(res.toolCalls) tools", "\(res.toolCalls) tools"))
                }
                metaParts.append("\(res.elapsedMs) ms")
                if res.resumed {
                    metaParts.append(L10n.t("ต่อเนื่องจาก session เดิม", "resumed session"))
                }
                let meta = " (\(metaParts.joined(separator: " • ")))"
                return "\(botTag)\(res.result)\n\(meta)"
            } catch {
                return L10n.t("ไม่สำเร็จ: \(error.localizedDescription)", "Failed: \(error.localizedDescription)")
            }

        case .manageThClawsBot:
            let botAction = action.parameters["action"] ?? "list"
            let slug = action.parameters["slug"] ?? action.parameters["botSlug"] ?? ""
            let workspacePath = action.parameters["workspacePath"] ?? action.parameters["workingDirectory"]
            let pattern = action.parameters["pattern"]
            let workflowArgs = action.parameters["args"]
            do {
                return try await LocalCLIService.shared.manageThClawsBot(
                    action: botAction,
                    slug: slug,
                    workspacePath: workspacePath,
                    pattern: pattern,
                    workflowArgs: workflowArgs,
                    settings: store.settings
                )
            } catch {
                return L10n.t("ไม่สำเร็จ: \(error.localizedDescription)", "Failed: \(error.localizedDescription)")
            }

        case .triggerWebhook:
            let urlString = store.settings.webhookURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: urlString), !urlString.isEmpty else {
                return "ยังไม่ได้ตั้งค่า Webhook URL (ตั้งค่าได้ในหน้า Settings เพื่อเชื่อมกับ n8n / Make)"
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let payload: [String: Any] = [
                "source": "Wipa",
                "event": action.parameters["event"] ?? "agent_action",
                "title": action.title,
                "payload": action.parameters["payload"] ?? action.summary,
                "timestamp": ISO8601DateFormatter().string(from: Date())
            ]
            do {
                request.httpBody = try JSONSerialization.data(withJSONObject: payload)
                let (_, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                    return "ส่ง Webhook สำเร็จ (HTTP \(http.statusCode))"
                }
                return "Webhook ตอบกลับไม่สำเร็จ"
            } catch {
                return "ส่ง Webhook ไม่สำเร็จ: \(error.localizedDescription)"
            }

        case .answerOnly:
            return "เรียบร้อยแล้ว"
        }
    }

    private func normalizedMacAppName(_ raw: String) -> String {
        let lower = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let aliases: [String: String] = [
            "note": "Notes",
            "notes": "Notes",
            "note application": "Notes",
            "apple notes": "Notes",
            "โน้ต": "Notes",
            "แอปโน้ต": "Notes",
            "reminder": "Reminders",
            "reminders": "Reminders",
            "เตือนความจำ": "Reminders",
            "calendar": "Calendar",
            "ปฏิทิน": "Calendar",
            "mail": "Mail",
            "เมล": "Mail",
            "safari": "Safari",
            "finder": "Finder",
            "settings": "System Settings",
            "system settings": "System Settings",
            "system preferences": "System Settings",
            "ตั้งค่าระบบ": "System Settings",
            "terminal": "Terminal",
            "messages": "Messages",
            "facetime": "FaceTime",
            "music": "Music",
            "photos": "Photos"
        ]
        if let mapped = aliases[lower] {
            return mapped
        }
        return raw
    }

    private func escapeAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }

    private func runProcess(
        _ launchPath: String,
        arguments: [String],
        stdinText: String? = nil,
        successMessage: String
    ) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: launchPath)
                process.arguments = arguments

                let errPipe = Pipe()
                process.standardError = errPipe

                if let stdinText {
                    let inPipe = Pipe()
                    process.standardInput = inPipe
                    if let data = stdinText.data(using: .utf8) {
                        inPipe.fileHandleForWriting.write(data)
                    }
                    try? inPipe.fileHandleForWriting.close()
                }

                do {
                    try process.run()
                    process.waitUntilExit()
                    if process.terminationStatus == 0 {
                        continuation.resume(returning: successMessage)
                    } else {
                        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                        let errText = String(data: errData, encoding: .utf8) ?? "Exit code \(process.terminationStatus)"
                        continuation.resume(returning: "ไม่สำเร็จ: \(errText.trimmingCharacters(in: .whitespacesAndNewlines))")
                    }
                } catch {
                    continuation.resume(returning: "เกิดข้อผิดพลาด: \(error.localizedDescription)")
                }
            }
        }
    }
}
