import Foundation
import Combine
import AppKit

@MainActor
final class WipaStore: ObservableObject {
    static let shared = WipaStore()

    @Published var settings: AppSettings {
        didSet {
            saveSettings()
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
    @Published var dictations: [DictationEntry] = [] {
        didSet { saveDictations() }
    }
    @Published var dictionary: [DictionaryEntry] = [] {
        didSet { saveDictionary() }
    }
    @Published var snippets: [VoiceSnippet] = [] {
        didSet { saveSnippets() }
    }
    @Published var meetings: [MeetingRecording] = [] {
        didSet { saveMeetings() }
    }
    @Published var tasks: [AgentTask] = [] {
        didSet { saveTasks() }
    }
    @Published var agentLogs: [AgentRunLog] = [] {
        didSet { saveAgentLogs() }
    }

    @Published var selectedSection: SidebarSection = .dictation
    @Published var selectedSettingsTab: SettingsTab = .general
    @Published var selectedSettingsAISubTab: SettingsAISubTab = .llm
    @Published var selectedLibrarySubTab: SettingsLibrarySubTab = .dictionary
    @Published var selectedMeetingID: UUID?
    @Published var hudMode: HUDMode = .idle
    @Published var hudLevel: Float = 0.0
    @Published var lastStatusBanner: String?
    @Published var showQuickGuideSheet: Bool = false

    func openSettings(
        tab: SettingsTab,
        aiSubTab: SettingsAISubTab? = nil,
        librarySubTab: SettingsLibrarySubTab? = nil
    ) {
        selectedSettingsTab = tab
        if let aiSubTab {
            selectedSettingsAISubTab = aiSubTab
        }
        if let librarySubTab {
            selectedLibrarySubTab = librarySubTab
        }
        selectedSection = .settings
    }

    let baseDirectory: URL
    let audioDirectory: URL
    let slidesDirectory: URL

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let saveQueue = DispatchQueue(label: "com.wipa.store.save", qos: .utility)
    private var pendingSaveWorkItems: [String: DispatchWorkItem] = [:]
    private var isLoading = true

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.baseDirectory = appSupport.appendingPathComponent("Wipa", isDirectory: true)
        self.audioDirectory = baseDirectory.appendingPathComponent("Audio", isDirectory: true)
        self.slidesDirectory = baseDirectory.appendingPathComponent("Slides", isDirectory: true)

        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: slidesDirectory, withIntermediateDirectories: true)

        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601

        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601

        self.settings = AppSettings()
        loadAll()
        L10n.applyLanguage(settings.appLanguage)
        isLoading = false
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

    // MARK: - Helpers

    func audioURL(for fileName: String) -> URL {
        audioDirectory.appendingPathComponent(fileName)
    }

    func slideURL(for fileName: String) -> URL {
        slidesDirectory.appendingPathComponent(fileName)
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

    // MARK: - Voice Snippets Expansion (Supports {{date}}, {{time}}, {{weekday}}, {{iso_date}})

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
        // Sort longer triggers first to avoid partial overlap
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
        let url = audioURL(for: meeting.audioFileName)
        try? FileManager.default.removeItem(at: url)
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
        if selectedMeetingID == meeting.id {
            selectedMeetingID = meetings.first?.id
        }
    }

    // MARK: - Toolbox Pin & Recent Helpers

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
        let resolved = settings.toolboxPinnedToolIDs.compactMap { WipaToolboxToolID(rawValue: $0) }
        return resolved
    }

    var recentToolboxTools: [WipaToolboxToolID] {
        settings.toolboxRecentToolIDs.compactMap { WipaToolboxToolID(rawValue: $0) }
    }

    // MARK: - Persistence

    private func loadAll() {
        settings = load(AppSettings.self, from: "settings.json") ?? AppSettings()
        dictations = load([DictationEntry].self, from: "dictations.json") ?? []
        dictionary = load([DictionaryEntry].self, from: "dictionary.json") ?? defaultDictionary()
        snippets = load([VoiceSnippet].self, from: "snippets.json") ?? defaultSnippets()
        var loadedMeetings = load([MeetingRecording].self, from: "meetings.json") ?? []
        var recoveredStaleProcessing = false
        for i in loadedMeetings.indices where loadedMeetings[i].isProcessing {
            loadedMeetings[i].isProcessing = false
            recoveredStaleProcessing = true
        }
        meetings = loadedMeetings
        if recoveredStaleProcessing {
            // Persist healed flags after isLoading finishes
            DispatchQueue.main.async { [weak self] in
                self?.saveMeetings()
            }
            WipaLogger.shared.warning("Meeting", "Reset stale isProcessing flag(s) left over from a previous app session")
        }
        tasks = load([AgentTask].self, from: "tasks.json") ?? []
        agentLogs = load([AgentRunLog].self, from: "agent_logs.json") ?? []
        selectedMeetingID = meetings.first?.id
    }

    private func defaultDictionary() -> [DictionaryEntry] {
        [
            DictionaryEntry(spokenTerm: "วิภา", replacement: "Wipa", note: "ชื่อแอป (วิภา)"),
            DictionaryEntry(spokenTerm: "เอไอ", replacement: "AI", note: "คำย่อ"),
            DictionaryEntry(spokenTerm: "เอพีไอ", replacement: "API", note: "คำศัพท์เทคนิค")
        ]
    }

    private func defaultSnippets() -> [VoiceSnippet] {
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

    private func load<T: Decodable>(_ type: T.Type, from filename: String) -> T? {
        let url = baseDirectory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func save<T: Encodable & Sendable>(_ value: T, to filename: String) {
        guard !isLoading else { return }
        let url = baseDirectory.appendingPathComponent(filename)
        pendingSaveWorkItems[filename]?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let localEncoder = JSONEncoder()
            localEncoder.outputFormatting = self.encoder.outputFormatting
            localEncoder.dateEncodingStrategy = .iso8601
            if let data = try? localEncoder.encode(value) {
                try? data.write(to: url, options: .atomic)
            }
        }
        pendingSaveWorkItems[filename] = workItem
        saveQueue.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    func flushPendingSaves() {
        let items = pendingSaveWorkItems
        pendingSaveWorkItems.removeAll()
        for (_, item) in items {
            item.cancel()
            saveQueue.sync {
                item.perform()
            }
        }
    }

    private func saveSettings() { save(settings, to: "settings.json") }
    private func saveDictations() { save(dictations, to: "dictations.json") }
    private func saveDictionary() { save(dictionary, to: "dictionary.json") }
    private func saveSnippets() { save(snippets, to: "snippets.json") }
    private func saveMeetings() { save(meetings, to: "meetings.json") }
    private func saveTasks() { save(tasks, to: "tasks.json") }
    private func saveAgentLogs() { save(agentLogs, to: "agent_logs.json") }
}
