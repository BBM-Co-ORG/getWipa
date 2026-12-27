import SwiftUI

struct AgentWorkspaceView: View {
    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var assistantRunner = AssistantRunner.shared
    @ObservedObject var assistantHistory = AssistantHistoryStore.shared
    @ObservedObject var taskStore = TaskStore.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.wipaIsCompactWindow) var isCompactWindow
    @Environment(\.wipaIsNarrowContent) var isNarrowContent

    enum AssistantSurfaceMode: String, CaseIterable, Identifiable {
        case command
        case archive
        var id: String { rawValue }
    }

    enum CompactArchivePane: String, CaseIterable, Identifiable {
        case tasks
        case logs
        var id: String { rawValue }
    }

    let isPopoutWindow: Bool
    @State var surfaceMode: AssistantSurfaceMode
    @State var compactArchivePane: CompactArchivePane = .tasks
    @State var logSearchQuery: String = ""

    init(initialSurface: AssistantSurfaceMode = .command, isPopoutWindow: Bool = false) {
        self.isPopoutWindow = isPopoutWindow
        _surfaceMode = State(initialValue: initialSurface)
    }

    enum TaskFilterMode: String, CaseIterable, Identifiable {
        case all, open, completed
        var id: String { rawValue }
        var label: String {
            switch self {
            case .all: return L10n.t("ทั้งหมด", "All")
            case .open: return L10n.t("ค้าง", "Open")
            case .completed: return L10n.t("เสร็จแล้ว", "Done")
            }
        }
    }

    enum TaskSortMode: String, CaseIterable, Identifiable {
        case newest, priority, openFirst, dueDate
        var id: String { rawValue }
        var label: String {
            switch self {
            case .newest: return L10n.t("ล่าสุดก่อน", "Newest First")
            case .priority: return L10n.t("ความสำคัญ (สูง → ต่ำ)", "Priority (High → Low)")
            case .openFirst: return L10n.t("งานค้างขึ้นก่อน", "Open Tasks First")
            case .dueDate: return L10n.t("กำหนดส่ง", "Due Date")
            }
        }
    }

    @State var commandInput: String = ""
    @State var quickTaskTitle: String = ""
    @State var quickTaskPriority: TaskPriority = .medium
    @State var showClearLogsConfirm: Bool = false
    @State var taskSearchQuery: String = ""
    @State var taskFilter: TaskFilterMode = .all
    @State var taskSort: TaskSortMode = .newest
    @State var selectedTaskTag: String? = nil
    @State var groupTasksByFolder: Bool = true
    @State var collapsedGroupKeys: Set<String> = []
    @State var editingTask: AgentTask? = nil
    @State var showClearAllTasksConfirm: Bool = false
    @State var showManageGroupsSheet: Bool = false
    @State var showCompactQuickTaskInput: Bool = false

    private struct QuickActionTile: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        let prompt: String
        let icon: String
        let tint: Color
        let softTint: Color
    }

    private var quickActionTiles: [QuickActionTile] {
        [
            QuickActionTile(
                title: L10n.t("นัดประชุม", "Schedule Meeting"),
                subtitle: L10n.t("Calendar • พรุ่งนี้ 10:00", "Calendar • Tomorrow 10 AM"),
                prompt: L10n.t("สร้างนัดประชุมทีมพรุ่งนี้ 10 โมง", "Schedule team sync tomorrow at 10 AM"),
                icon: "calendar.badge.plus",
                tint: WipaTheme.dictationInk,
                softTint: WipaTheme.dictationSoft
            ),
            QuickActionTile(
                title: L10n.t("เพิ่มงานด่วน", "Add Urgent Task"),
                subtitle: L10n.t("Task Board • ความสำคัญสูง", "Task Board • High Priority"),
                prompt: L10n.t("เพิ่มงานสรุปงบ Q4 เป็นงานด่วน", "Add urgent task to review Q4 budget"),
                icon: "checkmark.circle.fill",
                tint: WipaTheme.agentIcon,
                softTint: WipaTheme.agentSoft
            ),
            QuickActionTile(
                title: L10n.t("บันทึกโน้ต", "Save Quick Note"),
                subtitle: L10n.t("Apple Notes • เก็บไอเดีย", "Apple Notes • Capture Idea"),
                prompt: L10n.t("บันทึกโน้ตไอเดียเปิดตัว Wipa", "Save note on Wipa launch ideas"),
                icon: "note.text.badge.plus",
                tint: WipaTheme.statusReady,
                softTint: WipaTheme.statusReadySoft
            ),
            QuickActionTile(
                title: L10n.t("ร่างอีเมล", "Draft Email"),
                subtitle: L10n.t("Mail • อัปเดตงานทีม", "Mail • Weekly Update"),
                prompt: L10n.t("ร่างอีเมลอัปเดตงานให้ทีม", "Draft weekly update email for team"),
                icon: "envelope.badge.fill",
                tint: WipaTheme.aiInk,
                softTint: WipaTheme.aiSoft
            )
        ]
    }

    private var filteredAgentLogs: [AgentRunLog] {
        let q = logSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return assistantHistory.logs }
        return assistantHistory.logs.filter { log in
            log.userCommand.localizedCaseInsensitiveContains(q)
                || log.assistantReply.localizedCaseInsensitiveContains(q)
                || log.actions.contains { $0.title.localizedCaseInsensitiveContains(q) }
        }
    }

    private var pendingApprovalLogs: [AgentRunLog] {
        assistantHistory.logs.filter { log in
            log.actions.contains { !$0.executed }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !isCompactWindow || isPopoutWindow {
                assistantSurfaceHeaderBar
                Divider()
            }

            Group {
                if isPopoutWindow {
                    if surfaceMode == .command {
                        assistantCommandSurface
                    } else {
                        HSplitView {
                            agentLogStream
                                .frame(minWidth: 320, maxWidth: .infinity)

                            tasksBoardColumn
                                .frame(minWidth: 250, idealWidth: 285, maxWidth: 380)
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        commandBarHeader
                            .padding(.top, isCompactWindow ? 10 : 12)
                            .padding(.bottom, 10)

                        if !pendingApprovalLogs.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Label(
                                    L10n.t("รายการรออนุมัติ (\(pendingApprovalLogs.count))", "Pending Approvals (\(pendingApprovalLogs.count))"),
                                    systemImage: "exclamationmark.shield.fill"
                                )
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(WipaTheme.agentInk)

                                ForEach(pendingApprovalLogs) { log in
                                    agentLogCard(log)
                                }
                            }
                            .padding(.horizontal, isCompactWindow ? 12 : 18)
                            .padding(.bottom, 10)
                        }

                        Divider()

                        if isCompactWindow || isNarrowContent {
                            let openTaskCount = taskStore.tasks.filter { !$0.isCompleted }.count
                            VStack(spacing: 0) {
                                HStack(spacing: 8) {
                                    Picker("", selection: $compactArchivePane) {
                                        Text(L10n.t("งาน (\(openTaskCount))", "Tasks (\(openTaskCount))"))
                                            .tag(CompactArchivePane.tasks)
                                        Text(L10n.t("ประวัติ (\(assistantHistory.logs.count))", "Logs (\(assistantHistory.logs.count))"))
                                            .tag(CompactArchivePane.logs)
                                    }
                                    .pickerStyle(.segmented)
                                    .controlSize(.small)
                                    .frame(maxWidth: 220)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                Divider()
                                if compactArchivePane == .tasks {
                                    tasksBoardColumn
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                } else {
                                    agentLogStream
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            }
                        } else {
                            HSplitView {
                                agentLogStream
                                    .frame(minWidth: 300, maxWidth: .infinity)

                                tasksBoardColumn
                                    .frame(minWidth: 250, idealWidth: 290, maxWidth: 400)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var assistantSurfaceHeaderBar: some View {
        let compactHeader = isPopoutWindow || isCompactWindow
        return HStack(alignment: .center, spacing: compactHeader ? 8 : 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    if isPopoutWindow && surfaceMode == .command {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WipaTheme.agentIcon)
                            .frame(width: 26, height: 26)
                            .background(WipaTheme.agentSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    Text(isPopoutWindow
                         ? (surfaceMode == .command
                            ? L10n.t("สั่งงานผู้ช่วยวิภา", "Quick Assistant")
                            : L10n.t("ประวัติคำสั่ง & Task Board", "Assistant Logs & Tasks"))
                         : (isCompactWindow
                            ? L10n.t("ผู้ช่วยวิภา", "Assistant")
                            : L10n.t("ผู้ช่วยวิภา (Wipa Assistant)", "Wipa Assistant")))
                        .font(.system(size: compactHeader ? 15.5 : 20, weight: .semibold))
                        .kerning(-0.25)
                        .lineLimit(1)
                        .foregroundStyle(WipaTheme.textPrimary)

                    if assistantRunner.isVoiceRecordingActive {
                        WipaPillBadge(
                            text: L10n.t("กำลังฟัง...", "Listening..."),
                            icon: "mic.fill",
                            ink: WipaTheme.statusRecording,
                            tint: WipaTheme.statusRecordingSoft
                        )
                    } else if assistantRunner.isBusy {
                        WipaPillBadge(
                            text: L10n.t("กำลังทำ...", "Running..."),
                            icon: "cpu",
                            ink: WipaTheme.agentInk,
                            tint: WipaTheme.agentSoft
                        )
                    }
                }
                if !compactHeader {
                    Text(L10n.t(
                        "สั่งงานข้ามแอปบน macOS ด้วยเสียง (\(settingsStore.settings.agentHotkey.symbolLabel)) หรือพิมพ์คำสั่ง",
                        "Control macOS workflows by voice (\(settingsStore.settings.agentHotkey.symbolLabel)) or text."
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(WipaTheme.textSecondary)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            if isPopoutWindow && surfaceMode == .command {
                WipaPillBadge(
                    text: settingsStore.settings.agentHotkey.symbolLabel,
                    icon: "command",
                    ink: WipaTheme.agentInk,
                    tint: WipaTheme.agentSoft
                )
                WipaPillBadge(
                    text: AIService.shared.effectiveProvider(settings: settingsStore.settings).shortName,
                    ink: WipaTheme.dictationInk,
                    tint: WipaTheme.dictationSoft
                )
            }

            if !isPopoutWindow && !isCompactWindow {
                Button {
                    openWindow(id: "assistant-command")
                } label: {
                    Image(systemName: "arrow.up.forward.square")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.t("เปิดหน้าต่างสั่งงานผู้ช่วยขนาดเล็กแยกอิสระ (Pop-out)", "Pop out Quick Assistant in a separate window"))
            }
        }
        .padding(.horizontal, compactHeader ? 14 : 20)
        .padding(.vertical, compactHeader ? 9 : 12)
    }

    private var assistantCommandSurface: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isPopoutWindow ? 12 : 18) {
                commandBarHeader

                if !pendingApprovalLogs.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(
                            L10n.t("รายการรออนุมัติ (\(pendingApprovalLogs.count))", "Pending Approvals (\(pendingApprovalLogs.count))"),
                            systemImage: "exclamationmark.shield.fill"
                        )
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.agentInk)

                        ForEach(pendingApprovalLogs) { log in
                            agentLogCard(log)
                        }
                    }
                    .padding(.horizontal, isPopoutWindow ? 12 : 18)
                } else if let latestLog = assistantHistory.logs.first {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(L10n.t("คำสั่งล่าสุด", "Latest Run"), systemImage: "clock.arrow.circlepath")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(WipaTheme.textSecondary)
                            Spacer()
                            if !isPopoutWindow {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        surfaceMode = .archive
                                    }
                                } label: {
                                    Label(
                                        L10n.t("ดูประวัติทั้งหมด & Task Board", "Open Full Logs & Task Board"),
                                        systemImage: "arrow.right"
                                    )
                                    .font(.system(size: 11.5, weight: .semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        agentLogCard(latestLog)
                    }
                    .padding(.horizontal, isPopoutWindow ? 12 : 18)
                } else {
                    quickActionsGridSection
                        .padding(.horizontal, isPopoutWindow ? 12 : 18)
                }

                if isPopoutWindow {
                    compactPopoutFooter
                        .padding(.horizontal, 12)
                }
            }
            .padding(.bottom, isPopoutWindow ? 12 : 20)
        }
    }

    private var quickActionsGridSection: some View {
        let textReadiness = WipaReadinessService.shared.agentTextReadiness
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.t("คำสั่งด่วนยอดนิยม", "Quick Workflows"), systemImage: "bolt.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.textSecondary)
                Spacer()
                Text(L10n.t("คลิกเพื่อสั่งงานทันที", "Click to run"))
                    .font(.system(size: 11))
                    .foregroundStyle(WipaTheme.textTertiary)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(quickActionTiles) { tile in
                    Button {
                        commandInput = tile.prompt
                        submitCommand()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tile.icon)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(tile.tint)
                                .frame(width: 32, height: 32)
                                .background(tile.softTint)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(tile.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(WipaTheme.textPrimary)
                                    .lineLimit(1)
                                Text(tile.subtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(WipaTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WipaTheme.cardSurfaceTint(for: settingsStore.settings.glassFinish, isHero: false))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!textReadiness.isReady || assistantRunner.isBusy)
                    .opacity((!textReadiness.isReady || assistantRunner.isBusy) ? 0.5 : 1.0)
                }
            }
        }
    }

    private var compactPopoutFooter: some View {
        let openTasks = taskStore.tasks.filter { !$0.isCompleted }.count
        return HStack(spacing: 8) {
            Label(L10n.t("\(openTasks) งานค้าง", "\(openTasks) Open Tasks"), systemImage: "checklist")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(WipaTheme.textSecondary)
            Text("•")
                .foregroundStyle(WipaTheme.textTertiary)
            Label(L10n.t("\(assistantHistory.logs.count) ประวัติ", "\(assistantHistory.logs.count) Runs"), systemImage: "clock.arrow.circlepath")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(WipaTheme.textSecondary)
            Spacer()
            Button {
                openWindow(id: "assistant-archive")
            } label: {
                Label(L10n.t("เปิดประวัติ & งาน", "Logs & Tasks"), systemImage: "arrow.up.forward.square")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(WipaTheme.subtle)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var commandBarHeader: some View {
        let isAgentListening = coordinator.isAgentVoiceRecordingActive
        let voiceReadiness = WipaReadinessService.shared.agentVoiceReadiness
        let textReadiness = WipaReadinessService.shared.agentTextReadiness

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L10n.t("ส่งคำสั่งใหม่", "Run Command"), systemImage: "sparkles")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                Spacer()
                if assistantRunner.isBusy {
                    ProgressView().controlSize(.small)
                }
            }

            if !voiceReadiness.isReady, let reason = voiceReadiness.reason {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(WipaTheme.agentIcon)
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(WipaTheme.textSecondary)
                    Spacer()
                    Button(L10n.t("ไปหน้าตั้งค่า", "Open Settings")) {
                        WipaStore.shared.openSettings(tab: voiceReadiness.kind == .needsPermission ? .permissionsHotkeys : .aiModels)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.prismCobalt)
                    .controlSize(.mini)
                }
                .padding(10)
                .background(WipaTheme.agentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            let voiceButton = Button {
                Task { await coordinator.toggleAgentVoiceRecording() }
            } label: {
                Label(isAgentListening ? L10n.t("หยุดฟัง", "Stop") : L10n.t("พูดสั่งงาน", "Voice Command"), systemImage: isAgentListening ? "stop.circle.fill" : "mic.fill")
                    .lineLimit(1)
            }
            .buttonStyle(.borderedProminent)
            .tint(isAgentListening ? WipaTheme.statusRecording : WipaTheme.agentIcon)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!isAgentListening && !voiceReadiness.isReady)
            .help(voiceReadiness.reason ?? L10n.t("พูดสั่งงานผู้ช่วยวิภา", "Speak a command to Wipa Assistant"))

            let commandField = TextField(L10n.t("เช่น \"สร้างนัดประชุมพรุ่งนี้ 14:00\" หรือ \"เพิ่มงานส่งรายงานภายในวันศุกร์\"", "e.g. \"Schedule meeting tomorrow at 2 PM\" or \"Add task to send report by Friday\""), text: $commandInput)
                .textFieldStyle(.roundedBorder)
                .disabled(!textReadiness.isReady)
                .onSubmit {
                    if textReadiness.isReady { submitCommand() }
                }

            let runButton = Button(L10n.t("สั่งงาน", "Run")) {
                submitCommand()
            }
            .buttonStyle(.borderedProminent)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(!textReadiness.isReady || commandInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || assistantRunner.isBusy)

            if isCompactWindow || isNarrowContent {
                VStack(alignment: .leading, spacing: 8) {
                    commandField
                    HStack(spacing: 8) {
                        voiceButton
                        Spacer()
                        runButton
                    }
                }
            } else {
                HStack(spacing: 10) {
                    voiceButton
                    commandField
                    runButton
                }
            }

            if !isPopoutWindow {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickActionTiles) { tile in
                            Button(tile.prompt) {
                                commandInput = tile.prompt
                                submitCommand()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(!textReadiness.isReady || assistantRunner.isBusy)
                        }
                    }
                }
            }
        }
        .wipaCard(cornerRadius: isPopoutWindow ? 14 : 18, padding: isPopoutWindow ? 12 : 18, role: .hero)
        .padding(.horizontal, isPopoutWindow ? 12 : 18)
        .padding(.top, isPopoutWindow ? 10 : 12)
        .padding(.bottom, isPopoutWindow ? 6 : 10)
    }

    private var agentLogStream: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(L10n.t("ประวัติคำสั่งและการทำงานของ Agent (\(assistantHistory.logs.count))", "Assistant Activity (\(assistantHistory.logs.count))"))
                        .font(.headline)
                    Spacer()
                    if !assistantHistory.logs.isEmpty {
                        Button(role: .destructive) {
                            showClearLogsConfirm = true
                        } label: {
                            Label(L10n.t("ล้างทั้งหมด", "Clear All"), systemImage: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                .alert(L10n.t("ล้างประวัติคำสั่งทั้งหมด?", "Clear all Assistant Activity?"), isPresented: $showClearLogsConfirm) {
                    Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {}
                    Button(L10n.t("ล้างทั้งหมด", "Clear All"), role: .destructive) {
                        assistantHistory.clearAll()
                    }
                } message: {
                    Text(L10n.t("รายการคำสั่งและผลลัพธ์ทั้งหมดในหน้านี้จะถูกลบออก", "All command logs and action cards on this board will be removed."))
                }

                if !assistantHistory.logs.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(WipaTheme.textTertiary)
                        TextField(L10n.t("ค้นหาประวัติคำสั่งหรือผลลัพธ์...", "Search command logs & replies..."), text: $logSearchQuery)
                            .textFieldStyle(.plain)
                        if !logSearchQuery.isEmpty {
                            Button {
                                logSearchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(WipaTheme.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(WipaTheme.subtle)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                if filteredAgentLogs.isEmpty {
                    ContentUnavailableView(
                        assistantHistory.logs.isEmpty
                            ? L10n.t("ยังไม่มีประวัติคำสั่ง", "No Command History Yet")
                            : L10n.t("ไม่พบคำสั่งที่ตรงกับคำค้นหา", "No Matching Command Logs"),
                        systemImage: assistantHistory.logs.isEmpty ? "cpu.fill" : "magnifyingglass",
                        description: Text(assistantHistory.logs.isEmpty
                            ? L10n.t(
                                "สลับไปแท็บ \"สั่งงาน\" หรือกด \(settingsStore.settings.agentHotkey.symbolLabel) เพื่อเริ่มสั่งงานผู้ช่วยวิภา",
                                "Switch to the Command tab or press \(settingsStore.settings.agentHotkey.symbolLabel) to run a command."
                            )
                            : L10n.t("ลองเปลี่ยนคำค้นหาใหม่อีกครั้ง", "Try a different search query."))
                    )
                    .frame(maxWidth: .infinity, minHeight: 280)
                } else {
                    ForEach(filteredAgentLogs) { log in
                        agentLogCard(log)
                    }
                }
            }
            .padding(20)
        }
    }

    private func agentLogCard(_ log: AgentRunLog) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(log.userCommand, systemImage: "person.wave.2.fill")
                    .font(.headline)
                Spacer()
                Text(log.createdAt, style: .time)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        assistantHistory.logs.removeAll { $0.id == log.id }
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("ลบรายการนี้", "Delete activity"))
            }

            Text(log.assistantReply)
                .wipaReadingBody()

            ForEach(log.actions) { action in
                let failed = isActionFailure(action)
                let statusColor: Color = failed ? Color.red : (action.executed ? WipaTheme.statusReady : WipaTheme.agentIcon)
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: action.tool.icon)
                        .font(.title3)
                        .foregroundStyle(statusColor)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(action.title)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(WipaTheme.textPrimary)
                            Text("(\(action.tool.displayName))")
                                .font(.system(size: 11.5))
                                .foregroundStyle(WipaTheme.textTertiary)
                        }
                        Text(action.executionResult ?? action.summary)
                            .font(.system(size: 12.5))
                            .foregroundStyle(failed ? Color.red : (action.executed ? WipaTheme.statusReady : WipaTheme.textSecondary))
                    }

                    Spacer()

                    if let startedAt = coordinator.runningActionStartTimes[action.id] {
                        TimelineView(.periodic(from: startedAt, by: 1.0)) { context in
                            let elapsed = max(0, Int(context.date.timeIntervalSince(startedAt)))
                            Button {} label: {
                                HStack(spacing: 6) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text(L10n.t("กำลังทำงาน... \(elapsed)s", "Working... \(elapsed)s"))
                                        .monospacedDigit()
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(true)
                        }
                    } else if !action.executed {
                        Button(L10n.t("อนุมัติ & รัน", "Approve & Run")) {
                            Task { await coordinator.approveAndExecuteAction(logID: log.id, actionID: action.id) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WipaTheme.prismCobalt)
                        .controlSize(.small)
                    } else if failed {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundStyle(Color.red)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(WipaTheme.statusReady)
                    }
                }
                .padding(12)
                .background(WipaTheme.subtle)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .wipaCard(cornerRadius: 14, padding: 18)
    }

    private func submitCommand() {
        let cmd = commandInput
        commandInput = ""
        Task { await coordinator.runAgentCommand(cmd) }
    }

    private func isActionFailure(_ action: AgentActionPlan) -> Bool {
        guard action.executed, let result = action.executionResult else { return false }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        let failurePrefixes = ["ไม่สำเร็จ", "ไม่สามารถ", "ยังไม่ได้", "Failed", "Error", "Webhook ตอบกลับไม่สำเร็จ"]
        return failurePrefixes.contains { trimmed.hasPrefix($0) }
    }
}
