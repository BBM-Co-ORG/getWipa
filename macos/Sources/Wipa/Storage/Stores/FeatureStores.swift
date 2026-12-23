import Foundation
import Combine
import AppKit

// MARK: - Default App Support Directory Helper

enum WipaStoragePaths {
    static var defaultBaseDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("Wipa", isDirectory: true)
    }
}

// MARK: - 1. SettingsStore

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore(
        baseDirectory: WipaStoragePaths.defaultBaseDirectory,
        enableSystemSideEffects: true
    )

    @Published var settings: AppSettings {
        didSet {
            guard !isLoading else { return }
            persistence.scheduleSave(settings, to: "settings.json")
            guard enableSystemSideEffects else { return }
            applyAppearance()
            if oldValue.appLanguage != settings.appLanguage {
                L10n.applyLanguage(settings.appLanguage)
            }
            if oldValue.dictationHotkey != settings.dictationHotkey
                || oldValue.agentHotkey != settings.agentHotkey
                || oldValue.slideCaptureHotkey != settings.slideCaptureHotkey {
                HotkeyAndPasteService.shared.registerHotkeys(
                    dictationPreset: settings.dictationHotkey,
                    agentPreset: settings.agentHotkey,
                    slidePreset: settings.slideCaptureHotkey
                )
            }
            if oldValue.holdToTalkKey != settings.holdToTalkKey
                || oldValue.enableDoubleTapHandsFree != settings.enableDoubleTapHandsFree {
                HotkeyAndPasteService.shared.configureHoldToTalkMonitor(
                    preset: settings.holdToTalkKey,
                    doubleTapEnabled: settings.enableDoubleTapHandsFree
                )
            }
            if oldValue.enableAutoMeetingDetection != settings.enableAutoMeetingDetection {
                if settings.enableAutoMeetingDetection {
                    MeetingDetectionService.shared.startMonitoring()
                } else {
                    MeetingDetectionService.shared.stopMonitoring()
                }
            }
            if oldValue.mcpServerEnabled != settings.mcpServerEnabled
                || oldValue.mcpServerPort != settings.mcpServerPort {
                WipaMCPServerService.shared.restart(settings: settings)
            }
        }
    }

    private let persistence: JSONFilePersistence
    private let enableSystemSideEffects: Bool
    private var isLoading = true

    init(baseDirectory: URL, enableSystemSideEffects: Bool = false) {
        self.persistence = JSONFilePersistence(baseDirectory: baseDirectory, queueLabel: "com.wipa.store.settings")
        self.enableSystemSideEffects = enableSystemSideEffects
        self.settings = AppSettings()
        self.settings = persistence.load(AppSettings.self, from: "settings.json") ?? AppSettings()
        if enableSystemSideEffects {
            L10n.applyLanguage(settings.appLanguage)
        }
        self.isLoading = false
    }

    func applyAppearance() {
        switch settings.appearance {
        case .system:
            NSApp?.appearance = nil
        case .light:
            NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func isToolPinned(_ tool: WipaToolboxToolID) -> Bool {
        settings.toolboxPinnedToolIDs.contains(tool.rawValue)
    }

    func toggleToolPin(_ tool: WipaToolboxToolID) {
        if let idx = settings.toolboxPinnedToolIDs.firstIndex(of: tool.rawValue) {
            settings.toolboxPinnedToolIDs.remove(at: idx)
        } else {
            settings.toolboxPinnedToolIDs.append(tool.rawValue)
        }
    }

    func recordToolUsage(_ tool: WipaToolboxToolID) {
        var list = settings.toolboxRecentToolIDs.filter { $0 != tool.rawValue }
        list.insert(tool.rawValue, at: 0)
        if list.count > 8 {
            list = Array(list.prefix(8))
        }
        settings.toolboxRecentToolIDs = list
    }

    var pinnedToolboxTools: [WipaToolboxToolID] {
        settings.toolboxPinnedToolIDs.compactMap { WipaToolboxToolID(rawValue: $0) }
    }

    var recentToolboxTools: [WipaToolboxToolID] {
        settings.toolboxRecentToolIDs.compactMap { WipaToolboxToolID(rawValue: $0) }
    }

    func flushPendingSaves() {
        persistence.flushPendingSaves()
    }
}

// MARK: - 2. LibraryStore (Dictionary & Voice Snippets)

@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore(baseDirectory: WipaStoragePaths.defaultBaseDirectory)

    @Published var dictionary: [DictionaryEntry] = [] {
        didSet {
            guard !isLoading else { return }
            persistence.scheduleSave(dictionary, to: "dictionary.json")
        }
    }

    @Published var snippets: [VoiceSnippet] = [] {
        didSet {
            guard !isLoading else { return }
            persistence.scheduleSave(snippets, to: "snippets.json")
        }
    }

    private let persistence: JSONFilePersistence
    private var isLoading = true

    init(baseDirectory: URL) {
        self.persistence = JSONFilePersistence(baseDirectory: baseDirectory, queueLabel: "com.wipa.store.library")
        self.dictionary = persistence.load([DictionaryEntry].self, from: "dictionary.json") ?? Self.defaultDictionary()
        self.snippets = persistence.load([VoiceSnippet].self, from: "snippets.json") ?? Self.defaultSnippets()
        self.isLoading = false
    }

    func applyDictionary(to text: String) -> String {
        var result = text
        for entry in dictionary where entry.isEnabled && !entry.spokenTerm.isEmpty {
            result = result.replacingOccurrences(
                of: entry.spokenTerm,
                with: entry.replacement,
                options: [.caseInsensitive]
            )
        }
        return result
    }

    func dictionaryPromptContext() -> String {
        let active = dictionary.filter { $0.isEnabled && !$0.spokenTerm.isEmpty }
        guard !active.isEmpty else { return "" }
        let lines = active.map { "- \"\($0.spokenTerm)\" -> \"\($0.replacement)\"\($0.note.isEmpty ? "" : " (\($0.note))")" }
        return "Personal dictionary / preferred spellings:\n" + lines.joined(separator: "\n")
    }

    func exactSnippetMatch(for spokenText: String) -> VoiceSnippet? {
        let normalized = normalizeSnippetTrigger(spokenText)
        guard !normalized.isEmpty else { return nil }
        return snippets.first { snippet in
            snippet.isEnabled && normalizeSnippetTrigger(snippet.triggerPhrase) == normalized
        }
    }

    func applySnippets(to text: String) -> String {
        var result = text
        let active = snippets.filter { $0.isEnabled && !$0.triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        for snippet in active.sorted(by: { $0.triggerPhrase.count > $1.triggerPhrase.count }) {
            let expanded = expandSnippetTemplate(snippet.expansion)
            result = result.replacingOccurrences(
                of: snippet.triggerPhrase,
                with: expanded,
                options: [.caseInsensitive]
            )
        }
        return result
    }

    func expandSnippetTemplate(_ template: String, now: Date = Date()) -> String {
        var out = template
        let thaiDate = DateFormatter()
        thaiDate.locale = Locale(identifier: "th_TH")
        thaiDate.dateStyle = .medium
        thaiDate.timeStyle = .none

        let timeFmt = DateFormatter()
        timeFmt.locale = Locale(identifier: "th_TH")
        timeFmt.dateFormat = "HH:mm"

        let weekdayFmt = DateFormatter()
        weekdayFmt.locale = Locale(identifier: "th_TH")
        weekdayFmt.dateFormat = "EEEE"

        let isoFmt = DateFormatter()
        isoFmt.dateFormat = "yyyy-MM-dd"

        out = out.replacingOccurrences(of: "{{date}}", with: thaiDate.string(from: now))
        out = out.replacingOccurrences(of: "{{time}}", with: timeFmt.string(from: now))
        out = out.replacingOccurrences(of: "{{weekday}}", with: weekdayFmt.string(from: now))
        out = out.replacingOccurrences(of: "{{iso_date}}", with: isoFmt.string(from: now))
        return out
    }

    private func normalizeSnippetTrigger(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return trimmed
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .lowercased()
    }

    func flushPendingSaves() {
        persistence.flushPendingSaves()
    }

    static func defaultDictionary() -> [DictionaryEntry] {
        [
            DictionaryEntry(spokenTerm: "วิภา", replacement: "Wipa", note: "ชื่อแอป (วิภา)"),
            DictionaryEntry(spokenTerm: "เอไอ", replacement: "AI", note: "คำย่อ"),
            DictionaryEntry(spokenTerm: "เอพีไอ", replacement: "API", note: "คำศัพท์เทคนิค")
        ]
    }

    static func defaultSnippets() -> [VoiceSnippet] {
        [
            VoiceSnippet(
                triggerPhrase: "ลงท้ายอีเมล",
                expansion: "ขอแสดงความนับถือ\n[ชื่อของคุณ]\nวันที่ {{date}}",
                note: "ตัวอย่างลงท้ายอีเมลพร้อมวันที่อัตโนมัติ"
            ),
            VoiceSnippet(
                triggerPhrase: "วันที่วันนี้",
                expansion: "{{weekday}} {{date}} เวลา {{time}} น.",
                note: "แทรกวันเวลาปัจจุบันทันที"
            )
        ]
    }
}

// MARK: - 3. DictationHistoryStore

@MainActor
final class DictationHistoryStore: ObservableObject {
    static let shared = DictationHistoryStore(baseDirectory: WipaStoragePaths.defaultBaseDirectory)

    @Published var entries: [DictationEntry] = [] {
        didSet {
            guard !isLoading else { return }
            persistence.scheduleSave(entries, to: "dictations.json")
        }
    }

    private let persistence: JSONFilePersistence
    private var isLoading = true

    init(baseDirectory: URL) {
        self.persistence = JSONFilePersistence(baseDirectory: baseDirectory, queueLabel: "com.wipa.store.dictation")
        self.entries = persistence.load([DictationEntry].self, from: "dictations.json") ?? []
        self.isLoading = false
    }

    func append(_ entry: DictationEntry) {
        entries.insert(entry, at: 0)
    }

    func remove(id: UUID) {
        entries.removeAll { $0.id == id }
    }

    func clearAll() {
        entries.removeAll()
    }

    func flushPendingSaves() {
        persistence.flushPendingSaves()
    }
}

// MARK: - 4. MeetingHistoryStore

@MainActor
final class MeetingHistoryStore: ObservableObject {
    static let shared = MeetingHistoryStore(baseDirectory: WipaStoragePaths.defaultBaseDirectory)

    @Published var meetings: [MeetingRecording] = [] {
        didSet {
            guard !isLoading else { return }
            persistence.scheduleSave(meetings, to: "meetings.json")
        }
    }

    let baseDirectory: URL
    let audioDirectory: URL
    let slidesDirectory: URL

    private let persistence: JSONFilePersistence
    private var isLoading = true

    init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
        self.audioDirectory = baseDirectory.appendingPathComponent("Audio", isDirectory: true)
        self.slidesDirectory = baseDirectory.appendingPathComponent("Slides", isDirectory: true)

        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: slidesDirectory, withIntermediateDirectories: true)

        self.persistence = JSONFilePersistence(baseDirectory: baseDirectory, queueLabel: "com.wipa.store.meetings")

        var loadedMeetings = persistence.load([MeetingRecording].self, from: "meetings.json") ?? []
        var recoveredStaleProcessing = false
        for i in loadedMeetings.indices where loadedMeetings[i].isProcessing {
            loadedMeetings[i].isProcessing = false
            recoveredStaleProcessing = true
        }
        self.meetings = loadedMeetings
        self.isLoading = false

        if recoveredStaleProcessing {
            persistence.scheduleSave(meetings, to: "meetings.json")
            WipaLogger.shared.warning("Meeting", "Reset stale isProcessing flag(s) left over from a previous app session")
        }
    }

    func audioURL(for fileName: String) -> URL {
        audioDirectory.appendingPathComponent(fileName)
    }

    func slideURL(for fileName: String) -> URL {
        slidesDirectory.appendingPathComponent(fileName)
    }

    func upsert(_ meeting: MeetingRecording) {
        if let idx = meetings.firstIndex(where: { $0.id == meeting.id }) {
            meetings[idx] = meeting
        } else {
            meetings.insert(meeting, at: 0)
        }
    }

    func renameSpeaker(in meetingID: UUID, from oldName: String, to newName: String) {
        let trimmedNew = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedNew.isEmpty, trimmedNew != oldName,
              let idx = meetings.firstIndex(where: { $0.id == meetingID }) else { return }

        var meeting = meetings[idx]
        for i in meeting.transcript.indices {
            if meeting.transcript[i].speaker == oldName {
                meeting.transcript[i].speaker = trimmedNew
            }
        }
        if !meeting.transcript.isEmpty {
            meeting.fullTranscriptText = meeting.transcript
                .map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }
                .joined(separator: "\n")
        } else {
            meeting.fullTranscriptText = meeting.fullTranscriptText.replacingOccurrences(of: oldName, with: trimmedNew)
        }

        if var summary = meeting.summary {
            summary.overview = summary.overview.replacingOccurrences(of: oldName, with: trimmedNew)
            summary.keyPoints = summary.keyPoints.map { $0.replacingOccurrences(of: oldName, with: trimmedNew) }
            summary.decisions = summary.decisions.map { $0.replacingOccurrences(of: oldName, with: trimmedNew) }
            for i in summary.actionItems.indices {
                summary.actionItems[i].owner = summary.actionItems[i].owner.replacingOccurrences(of: oldName, with: trimmedNew)
                summary.actionItems[i].title = summary.actionItems[i].title.replacingOccurrences(of: oldName, with: trimmedNew)
            }
            meeting.summary = summary
        }

        meetings[idx] = meeting
        WipaLogger.shared.info("Meeting", "Renamed speaker '\(oldName)' -> '\(trimmedNew)' in '\(meeting.title)'")
    }

    func renameMeeting(id: UUID, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = meetings.firstIndex(where: { $0.id == id }) else { return }
        meetings[idx].title = trimmed
        WipaLogger.shared.info("Meeting", "Renamed meeting \(id) -> '\(trimmed)'")
    }

    func deleteMeeting(_ meeting: MeetingRecording) {
        try? FileManager.default.removeItem(at: audioURL(for: meeting.audioFileName))
        if let micName = meeting.micAudioFileName {
            try? FileManager.default.removeItem(at: audioURL(for: micName))
        }
        if let sysName = meeting.systemAudioFileName {
            try? FileManager.default.removeItem(at: audioURL(for: sysName))
        }
        for slide in meeting.slides {
            try? FileManager.default.removeItem(at: slideURL(for: slide.imageFileName))
        }
        meetings.removeAll { $0.id == meeting.id }
    }

    func flushPendingSaves() {
        persistence.flushPendingSaves()
    }
}

// MARK: - 5. AssistantHistoryStore

@MainActor
final class AssistantHistoryStore: ObservableObject {
    static let shared = AssistantHistoryStore(baseDirectory: WipaStoragePaths.defaultBaseDirectory)

    @Published var logs: [AgentRunLog] = [] {
        didSet {
            guard !isLoading else { return }
            persistence.scheduleSave(logs, to: "agent_logs.json")
        }
    }

    private let persistence: JSONFilePersistence
    private var isLoading = true

    init(baseDirectory: URL) {
        self.persistence = JSONFilePersistence(baseDirectory: baseDirectory, queueLabel: "com.wipa.store.assistant")
        self.logs = persistence.load([AgentRunLog].self, from: "agent_logs.json") ?? []
        self.isLoading = false
    }

    func append(_ log: AgentRunLog) {
        logs.insert(log, at: 0)
    }

    func clearAll() {
        logs.removeAll()
    }

    func flushPendingSaves() {
        persistence.flushPendingSaves()
    }
}

// MARK: - 6. TaskStore

@MainActor
final class TaskStore: ObservableObject {
    static let shared = TaskStore(baseDirectory: WipaStoragePaths.defaultBaseDirectory)

    @Published var tasks: [AgentTask] = [] {
        didSet {
            guard !isLoading else { return }
            persistence.scheduleSave(tasks, to: "tasks.json")
        }
    }

    private let persistence: JSONFilePersistence
    private var isLoading = true

    init(baseDirectory: URL) {
        self.persistence = JSONFilePersistence(baseDirectory: baseDirectory, queueLabel: "com.wipa.store.tasks")
        self.tasks = persistence.load([AgentTask].self, from: "tasks.json") ?? []
        self.isLoading = false
    }

    func addTaskFromActionItem(_ item: ActionItem, meetingTitle: String) {
        let newTask = AgentTask(
            title: item.title,
            details: item.owner.isEmpty ? "จากบันทึกเสียง: \(meetingTitle)" : "ผู้รับผิดชอบ: \(item.owner) | จากบันทึกเสียง: \(meetingTitle)",
            dueDate: item.dueDate,
            priority: .medium,
            source: "บันทึกเสียง: \(meetingTitle)"
        )
        tasks.insert(newTask, at: 0)
    }

    func clearAll() {
        tasks.removeAll()
    }

    func flushPendingSaves() {
        persistence.flushPendingSaves()
    }
}
