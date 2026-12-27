import Foundation

// MARK: - AI Agent Mode Models

enum AgentToolType: String, Codable, CaseIterable, Identifiable {
    case createTask = "create_task"
    case appleReminder = "apple_reminder"
    case calendarEvent = "calendar_event"
    case draftEmail = "draft_email"
    case saveNote = "save_note"
    case runShortcut = "run_shortcut"
    case openApp = "open_app"
    case runThClaws = "run_thclaws"
    case manageThClawsBot = "manage_thclaws_bot"
    case triggerWebhook = "trigger_webhook"
    case answerOnly = "answer_only"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .createTask: return L10n.t("สร้างงานใน Wipa", "Create Wipa Task")
        case .appleReminder: return L10n.t("เพิ่มใน Apple Reminders", "Add to Apple Reminders")
        case .calendarEvent: return L10n.t("สร้างนัดหมาย Calendar", "Create Calendar Event")
        case .draftEmail: return L10n.t("ร่างอีเมล (Mail)", "Draft Email (Mail)")
        case .saveNote: return L10n.t("บันทึกไฟล์โน้ต Markdown", "Save Markdown Note")
        case .runShortcut: return L10n.t("รัน macOS Shortcut", "Run macOS Shortcut")
        case .openApp: return L10n.t("เปิดแอปบน macOS", "Open macOS App")
        case .runThClaws: return L10n.t("สั่งงาน thClaws Harness", "Run thClaws Harness")
        case .manageThClawsBot: return L10n.t("สร้าง/จัดการ Bot ใน thClaws", "Manage thClaws Bot")
        case .triggerWebhook: return L10n.t("ส่ง Webhook (n8n / Make)", "Trigger Webhook")
        case .answerOnly: return L10n.t("ตอบคำถาม / แนะนำ", "Answer / Advice")
        }
    }

    var icon: String {
        switch self {
        case .createTask: return "checkmark.circle.fill"
        case .appleReminder: return "list.bullet.circle.fill"
        case .calendarEvent: return "calendar.badge.plus"
        case .draftEmail: return "envelope.fill"
        case .saveNote: return "doc.badge.plus"
        case .runShortcut: return "bolt.circle.fill"
        case .openApp: return "app.badge.checkmark"
        case .runThClaws: return "cpu.fill"
        case .manageThClawsBot: return "square.stack.3d.up.fill"
        case .triggerWebhook: return "network"
        case .answerOnly: return "sparkles"
        }
    }
}

enum TaskPriority: String, Codable, CaseIterable, Identifiable {
    case low = "low"
    case medium = "medium"
    case high = "high"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .low: return L10n.t("ต่ำ", "Low")
        case .medium: return L10n.t("ปกติ", "Normal")
        case .high: return L10n.t("ด่วน", "High")
        }
    }
}

struct AgentTask: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var details: String = ""
    var dueDate: String = ""
    var priority: TaskPriority = .medium
    var isCompleted: Bool = false
    var source: String = "Voice Agent"
    var createdAt: Date = Date()
    var tags: [String] = []
    var groupPath: String = ""

    enum CodingKeys: String, CodingKey {
        case id, title, details, dueDate, priority, isCompleted, source, createdAt, tags, groupPath
    }

    init(
        id: UUID = UUID(),
        title: String,
        details: String = "",
        dueDate: String = "",
        priority: TaskPriority = .medium,
        isCompleted: Bool = false,
        source: String = "Voice Agent",
        createdAt: Date = Date(),
        tags: [String] = [],
        groupPath: String = ""
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.dueDate = dueDate
        self.priority = priority
        self.isCompleted = isCompleted
        self.source = source
        self.createdAt = createdAt
        self.tags = Self.normalizedTags(tags)
        self.groupPath = Self.normalizedGroupPath(groupPath)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        details = try c.decodeIfPresent(String.self, forKey: .details) ?? ""
        dueDate = try c.decodeIfPresent(String.self, forKey: .dueDate) ?? ""
        priority = try c.decodeIfPresent(TaskPriority.self, forKey: .priority) ?? .medium
        isCompleted = try c.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "Voice Agent"
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        tags = Self.normalizedTags(try c.decodeIfPresent([String].self, forKey: .tags) ?? [])
        groupPath = Self.normalizedGroupPath(try c.decodeIfPresent(String.self, forKey: .groupPath) ?? "")
    }

    var groupLevels: [String] {
        Self.splitGroupLevels(groupPath)
    }

    static func splitGroupLevels(_ raw: String) -> [String] {
        let parts = raw
            .split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return Array(parts.prefix(3))
    }

    static func normalizedGroupPath(_ raw: String) -> String {
        splitGroupLevels(raw).joined(separator: "/")
    }

    static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            let clean = item
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            let key = clean.lowercased()
            if !clean.isEmpty, !seen.contains(key) {
                seen.insert(key)
                result.append(clean)
            }
        }
        return result
    }
}

struct AgentActionPlan: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var tool: AgentToolType
    var title: String
    var summary: String
    var parameters: [String: String]
    var requiresConfirmation: Bool = false
    var executed: Bool = false
    var executionResult: String?
}

struct AgentRunLog: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var userCommand: String
    var assistantReply: String
    var actions: [AgentActionPlan]
}
