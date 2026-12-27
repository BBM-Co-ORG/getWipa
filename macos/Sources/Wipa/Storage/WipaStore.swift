import Foundation
import Combine

/// Backward-compatible Facade over independent feature stores during Modular Redesign (Phase 0–2).
///
/// New views and feature runners should observe the dedicated feature stores directly
/// (`SettingsStore`, `LibraryStore`, `DictationHistoryStore`, `MeetingHistoryStore`,
/// `AssistantHistoryStore`, `TaskStore`) to avoid unrelated SwiftUI redraws.
@MainActor
final class WipaStore: ObservableObject {
    static let shared = WipaStore()

    let settingsStore: SettingsStore
    let libraryStore: LibraryStore
    let dictationHistory: DictationHistoryStore
    let meetingHistory: MeetingHistoryStore
    let assistantHistory: AssistantHistoryStore
    let taskStore: TaskStore

    // MARK: - Facade Data Properties (Single Source of Truth in Feature Stores)

    var settings: AppSettings {
        get { settingsStore.settings }
        set { settingsStore.settings = newValue }
    }

    var dictations: [DictationEntry] {
        get { dictationHistory.entries }
        set { dictationHistory.entries = newValue }
    }

    var dictionary: [DictionaryEntry] {
        get { libraryStore.dictionary }
        set { libraryStore.dictionary = newValue }
    }

    var snippets: [VoiceSnippet] {
        get { libraryStore.snippets }
        set { libraryStore.snippets = newValue }
    }

    var meetings: [MeetingRecording] {
        get { meetingHistory.meetings }
        set { meetingHistory.meetings = newValue }
    }

    var tasks: [AgentTask] {
        get { taskStore.tasks }
        set { taskStore.tasks = newValue }
    }

    var agentLogs: [AgentRunLog] {
        get { assistantHistory.logs }
        set { assistantHistory.logs = newValue }
    }

    // MARK: - App Navigation & Transient HUD State

    @Published var selectedSection: SidebarSection = .dictation
    @Published var selectedSettingsTab: SettingsTab = .general
    @Published var selectedSettingsAISubTab: SettingsAISubTab = .llm
    @Published var selectedLibrarySubTab: SettingsLibrarySubTab = .dictionary
    @Published var selectedMeetingID: UUID?
    var hudMode: HUDMode {
        get { HUDStateStore.shared.mode }
        set { HUDStateStore.shared.mode = newValue }
    }
    var hudLevel: Float {
        get { HUDStateStore.shared.level }
        set { HUDStateStore.shared.level = newValue }
    }
    @Published var lastStatusBanner: String?
    @Published var showQuickGuideSheet: Bool = false
    @Published var showOnboardingSheet: Bool = false

    func openLibrary(subTab: SettingsLibrarySubTab? = nil) {
        openSettings(tab: .library, librarySubTab: subTab)
    }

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

    var baseDirectory: URL { meetingHistory.baseDirectory }
    var audioDirectory: URL { meetingHistory.audioDirectory }
    var slidesDirectory: URL { meetingHistory.slidesDirectory }

    private var cancellables: Set<AnyCancellable> = []

    private convenience init() {
        self.init(
            settingsStore: .shared,
            libraryStore: .shared,
            dictationHistory: .shared,
            meetingHistory: .shared,
            assistantHistory: .shared,
            taskStore: .shared
        )
    }

    private init(
        settingsStore: SettingsStore,
        libraryStore: LibraryStore,
        dictationHistory: DictationHistoryStore,
        meetingHistory: MeetingHistoryStore,
        assistantHistory: AssistantHistoryStore,
        taskStore: TaskStore
    ) {
        self.settingsStore = settingsStore
        self.libraryStore = libraryStore
        self.dictationHistory = dictationHistory
        self.meetingHistory = meetingHistory
        self.assistantHistory = assistantHistory
        self.taskStore = taskStore
        self.selectedMeetingID = meetingHistory.meetings.first?.id

        // Forward feature-store changes so legacy views observing `WipaStore.shared` stay in sync.
        settingsStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        libraryStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        dictationHistory.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        meetingHistory.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        assistantHistory.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        taskStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    func applyAppearance() {
        settingsStore.applyAppearance()
    }

    // MARK: - Delegated Helpers

    func audioURL(for fileName: String) -> URL {
        meetingHistory.audioURL(for: fileName)
    }

    func slideURL(for fileName: String) -> URL {
        meetingHistory.slideURL(for: fileName)
    }

    func applyDictionary(to text: String) -> String {
        libraryStore.applyDictionary(to: text)
    }

    func dictionaryPromptContext() -> String {
        libraryStore.dictionaryPromptContext()
    }

    func exactSnippetMatch(for spokenText: String) -> VoiceSnippet? {
        libraryStore.exactSnippetMatch(for: spokenText)
    }

    func applySnippets(to text: String) -> String {
        libraryStore.applySnippets(to: text)
    }

    func expandSnippetTemplate(_ template: String, now: Date = Date()) -> String {
        libraryStore.expandSnippetTemplate(template, now: now)
    }

    func addTaskFromActionItem(_ item: ActionItem, meetingTitle: String) {
        taskStore.addTaskFromActionItem(item, meetingTitle: meetingTitle)
    }

    func renameSpeaker(in meetingID: UUID, from oldName: String, to newName: String) {
        meetingHistory.renameSpeaker(in: meetingID, from: oldName, to: newName)
    }

    func renameMeeting(id: UUID, to newTitle: String) {
        meetingHistory.renameMeeting(id: id, to: newTitle)
    }

    func deleteMeeting(_ meeting: MeetingRecording) {
        meetingHistory.deleteMeeting(meeting)
        if selectedMeetingID == meeting.id {
            selectedMeetingID = meetingHistory.meetings.first?.id
        }
    }

    // MARK: - Toolbox Pin & Recent Helpers

    func isToolPinned(_ tool: WipaToolboxToolID) -> Bool {
        settingsStore.isToolPinned(tool)
    }

    func toggleToolPin(_ tool: WipaToolboxToolID) {
        settingsStore.toggleToolPin(tool)
    }

    func recordToolUsage(_ tool: WipaToolboxToolID) {
        settingsStore.recordToolUsage(tool)
    }

    var pinnedToolboxTools: [WipaToolboxToolID] {
        settingsStore.pinnedToolboxTools
    }

    var recentToolboxTools: [WipaToolboxToolID] {
        settingsStore.recentToolboxTools
    }

    // MARK: - Persistence Flush

    func flushPendingSaves() {
        settingsStore.flushPendingSaves()
        libraryStore.flushPendingSaves()
        dictationHistory.flushPendingSaves()
        meetingHistory.flushPendingSaves()
        assistantHistory.flushPendingSaves()
        taskStore.flushPendingSaves()
    }
}
