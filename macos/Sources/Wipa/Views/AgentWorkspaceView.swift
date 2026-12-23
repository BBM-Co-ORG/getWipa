import SwiftUI

struct AgentWorkspaceView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var assistantRunner = AssistantRunner.shared
    @ObservedObject var assistantHistory = AssistantHistoryStore.shared
    @ObservedObject var taskStore = TaskStore.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.wipaIsCompactWindow) private var isCompactWindow

    enum AssistantSurfaceMode: String, CaseIterable, Identifiable {
        case command
        case archive
        var id: String { rawValue }
    }

    private enum CompactArchivePane: String, CaseIterable, Identifiable {
        case tasks
        case logs
        var id: String { rawValue }
    }

    let isPopoutWindow: Bool
    @State private var surfaceMode: AssistantSurfaceMode
    @State private var compactArchivePane: CompactArchivePane = .tasks
    @State private var logSearchQuery: String = ""

    init(initialSurface: AssistantSurfaceMode = .command, isPopoutWindow: Bool = false) {
        self.isPopoutWindow = isPopoutWindow
        _surfaceMode = State(initialValue: initialSurface)
    }

    private enum TaskFilterMode: String, CaseIterable, Identifiable {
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

    private enum TaskSortMode: String, CaseIterable, Identifiable {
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

    @State private var commandInput: String = ""
    @State private var quickTaskTitle: String = ""
    @State private var quickTaskPriority: TaskPriority = .medium
    @State private var showClearLogsConfirm: Bool = false
    @State private var taskSearchQuery: String = ""
    @State private var taskFilter: TaskFilterMode = .all
    @State private var taskSort: TaskSortMode = .newest
    @State private var selectedTaskTag: String? = nil
    @State private var groupTasksByFolder: Bool = true
    @State private var collapsedGroupKeys: Set<String> = []
    @State private var editingTask: AgentTask? = nil
    @State private var showClearAllTasksConfirm: Bool = false
    @State private var showManageGroupsSheet: Bool = false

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
            assistantSurfaceHeaderBar
            Divider()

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

                        if isCompactWindow {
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
                        "สั่งงานข้ามแอปบน macOS ด้วยเสียง (\(store.settings.agentHotkey.symbolLabel)) หรือพิมพ์คำสั่ง",
                        "Control macOS workflows by voice (\(store.settings.agentHotkey.symbolLabel)) or text."
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(WipaTheme.textSecondary)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            if isPopoutWindow && surfaceMode == .command {
                WipaPillBadge(
                    text: store.settings.agentHotkey.symbolLabel,
                    icon: "command",
                    ink: WipaTheme.agentInk,
                    tint: WipaTheme.agentSoft
                )
                WipaPillBadge(
                    text: AIService.shared.effectiveProvider(settings: store.settings).shortName,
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
                        .background(WipaTheme.cardSurfaceTint(for: store.settings.glassFinish, isHero: false))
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
                        store.openSettings(tab: voiceReadiness.kind == .needsPermission ? .permissionsHotkeys : .aiModels)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.prismCobalt)
                    .controlSize(.mini)
                }
                .padding(10)
                .background(WipaTheme.agentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack(spacing: 10) {
                Button {
                    Task { await coordinator.toggleAgentVoiceRecording() }
                } label: {
                    Label(isAgentListening ? L10n.t("หยุดฟัง", "Stop") : L10n.t("พูดสั่งงาน", "Voice Command"), systemImage: isAgentListening ? "stop.circle.fill" : "mic.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(isAgentListening ? WipaTheme.statusRecording : WipaTheme.agentIcon)
                .disabled(!isAgentListening && !voiceReadiness.isReady)
                .help(voiceReadiness.reason ?? L10n.t("พูดสั่งงานผู้ช่วยวิภา", "Speak a command to Wipa Assistant"))

                TextField(L10n.t("เช่น \"สร้างนัดประชุมพรุ่งนี้ 14:00\" หรือ \"เพิ่มงานส่งรายงานภายในวันศุกร์\"", "e.g. \"Schedule meeting tomorrow at 2 PM\" or \"Add task to send report by Friday\""), text: $commandInput)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!textReadiness.isReady)
                    .onSubmit {
                        if textReadiness.isReady { submitCommand() }
                    }

                Button(L10n.t("สั่งงาน", "Run")) {
                    submitCommand()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!textReadiness.isReady || commandInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || assistantRunner.isBusy)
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
                                "สลับไปแท็บ \"สั่งงาน\" หรือกด \(store.settings.agentHotkey.symbolLabel) เพื่อเริ่มสั่งงานผู้ช่วยวิภา",
                                "Switch to the Command tab or press \(store.settings.agentHotkey.symbolLabel) to run a command."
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
                        store.agentLogs.removeAll { $0.id == log.id }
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

    private var allTaskTags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for t in store.tasks {
            for tag in t.tags {
                let k = tag.lowercased()
                if !seen.contains(k) {
                    seen.insert(k)
                    result.append(tag)
                }
            }
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var allTaskGroupPaths: [String] {
        let fromTasks = store.tasks.map(\.groupPath).filter { !$0.isEmpty }
        let fromSaved = store.settings.taskGroups.map { AgentTask.normalizedGroupPath($0) }.filter { !$0.isEmpty }
        return Set(fromTasks + fromSaved).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var filteredSortedTaskIndices: [Int] {
        let query = taskSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let activeTagLower = selectedTaskTag?.lowercased()
        let matching = store.tasks.indices.filter { idx in
            let t = store.tasks[idx]
            switch taskFilter {
            case .all: break
            case .open: if t.isCompleted { return false }
            case .completed: if !t.isCompleted { return false }
            }
            if let activeTagLower {
                if !t.tags.contains(where: { $0.lowercased() == activeTagLower }) {
                    return false
                }
            }
            if !query.isEmpty {
                let tagQuery = query.hasPrefix("#") ? String(query.dropFirst()) : query
                let tagsText = t.tags.map { "#\($0) \($0)" }.joined(separator: " ")
                let hay = "\(t.title) \(t.details) \(t.dueDate) \(t.source) \(t.groupPath) \(tagsText)".lowercased()
                if !hay.contains(query) && !hay.contains(tagQuery) { return false }
            }
            return true
        }

        func priorityRank(_ p: TaskPriority) -> Int {
            switch p {
            case .high: return 0
            case .medium: return 1
            case .low: return 2
            }
        }

        return matching.sorted { i, j in
            let a = store.tasks[i]
            let b = store.tasks[j]
            switch taskSort {
            case .newest:
                return a.createdAt > b.createdAt
            case .priority:
                let ra = priorityRank(a.priority)
                let rb = priorityRank(b.priority)
                if ra != rb { return ra < rb }
                if a.isCompleted != b.isCompleted { return !a.isCompleted }
                return a.createdAt > b.createdAt
            case .openFirst:
                if a.isCompleted != b.isCompleted { return !a.isCompleted }
                let ra = priorityRank(a.priority)
                let rb = priorityRank(b.priority)
                if ra != rb { return ra < rb }
                return a.createdAt > b.createdAt
            case .dueDate:
                let da = a.dueDate.trimmingCharacters(in: .whitespacesAndNewlines)
                let db = b.dueDate.trimmingCharacters(in: .whitespacesAndNewlines)
                if da.isEmpty != db.isEmpty { return !da.isEmpty }
                if da != db { return da < db }
                return a.createdAt > b.createdAt
            }
        }
    }

    private var tasksBoardColumn: some View {
        let openCount = store.tasks.filter { !$0.isCompleted }.count
        let doneCount = store.tasks.count - openCount
        let indices = filteredSortedTaskIndices

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t("รายการงาน (\(openCount) ค้าง)", "Tasks (\(openCount) open)"))
                    .font(.headline)
                Spacer()
                Button {
                    showManageGroupsSheet = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help(L10n.t("จัดการกลุ่มงาน (สร้าง / เปลี่ยนชื่อ / ลบ)", "Manage task groups (create / rename / delete)"))

                if !store.tasks.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            groupTasksByFolder.toggle()
                        }
                    } label: {
                        Image(systemName: groupTasksByFolder ? "folder.fill" : "list.bullet")
                            .font(.caption)
                            .foregroundStyle(groupTasksByFolder ? WipaTheme.prismCobalt : .secondary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(groupTasksByFolder
                          ? L10n.t("แสดงแบบจัดกลุ่ม (คลิกเพื่อสลับเป็นรายการเดี่ยว)", "Grouped view (click for flat list)")
                          : L10n.t("แสดงแบบรายการเดี่ยว (คลิกเพื่อจัดกลุ่ม)", "Flat list (click for grouped view)"))

                    if groupTasksByFolder && !allTaskGroupPaths.isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                if collapsedGroupKeys.isEmpty {
                                    collapsedGroupKeys = Set(allGroupKeysForIndices(indices))
                                } else {
                                    collapsedGroupKeys.removeAll()
                                }
                            }
                        } label: {
                            Image(systemName: collapsedGroupKeys.isEmpty ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help(collapsedGroupKeys.isEmpty
                              ? L10n.t("หุบทุกกลุ่ม", "Collapse all groups")
                              : L10n.t("ขยายทุกกลุ่ม", "Expand all groups"))
                    }

                    Menu {
                        ForEach(TaskSortMode.allCases) { mode in
                            Button {
                                taskSort = mode
                            } label: {
                                if taskSort == mode {
                                    Label(mode.label, systemImage: "checkmark")
                                } else {
                                    Text(mode.label)
                                }
                            }
                        }
                    } label: {
                        Label(L10n.t("เรียง", "Sort"), systemImage: "arrow.up.arrow.down")
                            .font(.caption)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Menu {
                        Button(L10n.t("จัดการกลุ่มงาน...", "Manage Groups...")) {
                            showManageGroupsSheet = true
                        }
                        Divider()
                        Button(L10n.t("ล้างงานที่เสร็จแล้ว (\(doneCount))", "Clear Completed (\(doneCount))")) {
                            store.tasks.removeAll { $0.isCompleted }
                        }
                        .disabled(doneCount == 0)
                        Button(L10n.t("ล้างทั้งหมด", "Clear All Tasks"), role: .destructive) {
                            showClearAllTasksConfirm = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
            .alert(L10n.t("ล้างรายการงานทั้งหมด?", "Clear all tasks?"), isPresented: $showClearAllTasksConfirm) {
                Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {}
                Button(L10n.t("ล้างทั้งหมด", "Clear All"), role: .destructive) {
                    store.tasks.removeAll()
                }
            }

            HStack(spacing: 6) {
                TextField(L10n.t("เพิ่มงานใหม่...", "Add a new task..."), text: $quickTaskTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addQuickTask() }
                Picker("", selection: $quickTaskPriority) {
                    Text(L10n.t("สูง", "High")).tag(TaskPriority.high)
                    Text(L10n.t("กลาง", "Med")).tag(TaskPriority.medium)
                    Text(L10n.t("ต่ำ", "Low")).tag(TaskPriority.low)
                }
                .labelsHidden()
                .frame(width: 68)
                .controlSize(.small)
                Button {
                    addQuickTask()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .disabled(quickTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !store.tasks.isEmpty {
                VStack(spacing: 8) {
                    Picker("", selection: $taskFilter) {
                        ForEach(TaskFilterMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)

                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField(L10n.t("ค้นหางาน หรือ #tag...", "Filter tasks or #tag..."), text: $taskSearchQuery)
                            .textFieldStyle(.plain)
                            .font(.caption)
                        if !taskSearchQuery.isEmpty {
                            Button {
                                taskSearchQuery = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(WipaTheme.subtle)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    if !allTaskTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Button {
                                    selectedTaskTag = nil
                                } label: {
                                    Text(L10n.t("ทุก Tag", "All Tags"))
                                        .font(.caption2.weight(selectedTaskTag == nil ? .semibold : .regular))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(selectedTaskTag == nil ? WipaTheme.prismCobalt : WipaTheme.subtle)
                                        .foregroundStyle(selectedTaskTag == nil ? .white : WipaTheme.textSecondary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)

                                ForEach(allTaskTags, id: \.self) { tag in
                                    let isSelected = selectedTaskTag?.lowercased() == tag.lowercased()
                                    Button {
                                        selectedTaskTag = isSelected ? nil : tag
                                    } label: {
                                        Text("#\(tag)")
                                            .font(.caption2.weight(isSelected ? .semibold : .regular))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(isSelected ? WipaTheme.prismCobalt : WipaTheme.subtle)
                                            .foregroundStyle(isSelected ? .white : WipaTheme.textSecondary)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }

            if store.tasks.isEmpty && (!groupTasksByFolder || allTaskGroupPaths.isEmpty) {
                ContentUnavailableView(
                    L10n.t("ยังไม่มีรายการงาน", "No Tasks Yet"),
                    systemImage: "checklist",
                    description: Text(L10n.t("งานจากบันทึกการประชุมและคำสั่งเสียงจะมารวมที่นี่", "Action items from meetings and voice commands appear here."))
                )
                .frame(maxHeight: .infinity)
            } else if indices.isEmpty && (!groupTasksByFolder || allTaskGroupPaths.isEmpty || taskFilter != .all || selectedTaskTag != nil || !taskSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                ContentUnavailableView(
                    L10n.t("ไม่พบงานที่ตรงเงื่อนไข", "No Matching Tasks"),
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text(L10n.t("ลองเปลี่ยนตัวกรองหรือคำค้นหา", "Try changing your filter or search text."))
                )
                .frame(maxHeight: .infinity)
            } else if groupTasksByFolder {
                let tree = buildTaskGroupTree(from: indices)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(tree.ungroupedIndices, id: \.self) { idx in
                            taskRowView(idx: idx)
                            Divider().opacity(0.45)
                        }
                        ForEach(tree.children) { node in
                            taskGroupNodeView(node: node, depth: 0)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(indices, id: \.self) { idx in
                            taskRowView(idx: idx)
                            Divider().opacity(0.45)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(16)
        .sheet(item: $editingTask) { task in
            TaskEditorSheet(
                task: task,
                existingTags: allTaskTags,
                existingGroups: allTaskGroupPaths
            ) { updated in
                if let idx = store.tasks.firstIndex(where: { $0.id == updated.id }) {
                    store.tasks[idx] = updated
                }
            } onDelete: { targetID in
                store.tasks.removeAll { $0.id == targetID }
            }
        }
        .sheet(isPresented: $showManageGroupsSheet) {
            TaskGroupsManagerSheet(
                groupPaths: allTaskGroupPaths,
                taskCountsByGroup: Dictionary(grouping: store.tasks.filter { !$0.groupPath.isEmpty }, by: \.groupPath).mapValues(\.count),
                onCreate: { newPath in createTaskGroup(newPath) },
                onRename: { oldPath, newPath in renameTaskGroup(from: oldPath, to: newPath) },
                onDelete: { path in deleteTaskGroup(path) }
            )
        }
    }

    private struct TaskGroupNode: Identifiable {
        let id: String
        let name: String
        var taskIndices: [Int]
        var children: [TaskGroupNode]

        var totalCount: Int {
            taskIndices.count + children.reduce(0) { $0 + $1.totalCount }
        }
    }

    private func buildTaskGroupTree(from indices: [Int]) -> (ungroupedIndices: [Int], children: [TaskGroupNode]) {
        var ungrouped: [Int] = []
        var groupedByRoot: [String: [(levels: [String], index: Int?)]] = [:]

        for idx in indices {
            let levels = store.tasks[idx].groupLevels
            if levels.isEmpty {
                ungrouped.append(idx)
            } else {
                groupedByRoot[levels[0], default: []].append((levels, idx))
            }
        }

        let isUnfiltered = taskFilter == .all
            && selectedTaskTag == nil
            && taskSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isUnfiltered {
            for savedPath in store.settings.taskGroups {
                let levels = AgentTask.splitGroupLevels(savedPath)
                if !levels.isEmpty {
                    groupedByRoot[levels[0], default: []].append((levels, nil))
                }
            }
        }

        func makeNode(name: String, key: String, items: [(levels: [String], index: Int?)], depth: Int) -> TaskGroupNode {
            var direct: [Int] = []
            var subMap: [String: [(levels: [String], index: Int?)]] = [:]

            for item in items {
                if item.levels.count <= depth + 1 || depth >= 2 {
                    if let idx = item.index {
                        direct.append(idx)
                    }
                } else {
                    let nextName = item.levels[depth + 1]
                    subMap[nextName, default: []].append(item)
                }
            }

            let childNodes = subMap.keys
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                .map { childName in
                    makeNode(
                        name: childName,
                        key: "\(key)/\(childName)",
                        items: subMap[childName] ?? [],
                        depth: depth + 1
                    )
                }
            return TaskGroupNode(id: key, name: name, taskIndices: direct, children: childNodes)
        }

        let rootNodes = groupedByRoot.keys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { rootName in
                makeNode(name: rootName, key: rootName, items: groupedByRoot[rootName] ?? [], depth: 0)
            }
        return (ungrouped, rootNodes)
    }

    private func allGroupKeysForIndices(_ indices: [Int]) -> [String] {
        var keys: [String] = []
        for idx in indices {
            let levels = store.tasks[idx].groupLevels
            var prefix = ""
            for level in levels {
                prefix = prefix.isEmpty ? level : "\(prefix)/\(level)"
                if !keys.contains(prefix) {
                    keys.append(prefix)
                }
            }
        }
        return keys
    }

    private func taskGroupNodeView(node: TaskGroupNode, depth: Int) -> AnyView {
        let isCollapsed = collapsedGroupKeys.contains(node.id)
        let indent = CGFloat(depth) * 14

        return AnyView(
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if isCollapsed {
                            collapsedGroupKeys.remove(node.id)
                        } else {
                            collapsedGroupKeys.insert(node.id)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 12)
                        Image(systemName: depth == 0 ? "folder.fill" : "folder")
                            .font(.caption)
                            .foregroundStyle(depth == 0 ? WipaTheme.prismCobalt : .secondary)
                        Text(node.name)
                            .font(.system(size: 12.5, weight: depth == 0 ? .semibold : .medium))
                            .foregroundStyle(WipaTheme.textPrimary)
                            .lineLimit(1)
                        Text("\(node.totalCount)")
                            .font(.caption2.monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(WipaTheme.subtle)
                            .foregroundStyle(.secondary)
                            .clipShape(Capsule())
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                    .background(WipaTheme.subtle.opacity(depth == 0 ? 0.75 : 0.4))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.leading, indent)

                if !isCollapsed {
                    ForEach(node.taskIndices, id: \.self) { idx in
                        taskRowView(idx: idx)
                            .padding(.leading, indent + 14)
                        Divider().opacity(0.45).padding(.leading, indent + 14)
                    }
                    ForEach(node.children) { child in
                        taskGroupNodeView(node: child, depth: depth + 1)
                    }
                }
            }
        )
    }

    private func taskRowView(idx: Int) -> some View {
        let task = store.tasks[idx]
        return HStack(alignment: .top, spacing: 10) {
            Button {
                store.tasks[idx].isCompleted.toggle()
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(task.isCompleted ? .green : .secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .strikethrough(task.isCompleted)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                if !task.details.isEmpty {
                    Text(task.details)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    Text(task.source)
                    if !task.dueDate.isEmpty {
                        Text("• \(task.dueDate)")
                    }
                    Text("• \(task.priority.displayName)")
                        .foregroundStyle(task.priority == .high ? .red : .secondary)
                    if !groupTasksByFolder && !task.groupPath.isEmpty {
                        Text("• \(task.groupPath)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)

                if !task.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(task.tags, id: \.self) { tag in
                            Button {
                                selectedTaskTag = (selectedTaskTag?.lowercased() == tag.lowercased()) ? nil : tag
                            } label: {
                                Text("#\(tag)")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(WipaTheme.prismCobalt.opacity(0.12))
                                    .foregroundStyle(WipaTheme.prismCobalt)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer()

            Menu {
                Button {
                    editingTask = task
                } label: {
                    Label(L10n.t("แก้ไขงาน", "Edit Task"), systemImage: "pencil")
                }
                Menu(L10n.t("ระดับความสำคัญ", "Set Priority")) {
                    ForEach(TaskPriority.allCases) { p in
                        Button {
                            store.tasks[idx].priority = p
                        } label: {
                            if task.priority == p {
                                Label(p.displayName, systemImage: "checkmark")
                            } else {
                                Text(p.displayName)
                            }
                        }
                    }
                }
                Menu(L10n.t("ย้ายไปกลุ่ม", "Move to Group")) {
                    Button(L10n.t("ไม่มีกลุ่ม", "Ungrouped")) {
                        store.tasks[idx].groupPath = ""
                    }
                    if !allTaskGroupPaths.isEmpty {
                        Divider()
                        ForEach(allTaskGroupPaths, id: \.self) { path in
                            Button(path) {
                                store.tasks[idx].groupPath = path
                            }
                        }
                    }
                }
                Button {
                    let plan = AgentActionPlan(
                        tool: .appleReminder,
                        title: task.title,
                        summary: task.details,
                        parameters: ["title": task.title, "notes": task.details]
                    )
                    Task { _ = await AgentExecutorService.shared.execute(action: plan, store: store) }
                } label: {
                    Label(L10n.t("ส่งไป Apple Reminders", "Send to Apple Reminders"), systemImage: "list.bullet.circle")
                }
                Divider()
                Button(role: .destructive) {
                    let targetID = task.id
                    store.tasks.removeAll { $0.id == targetID }
                } label: {
                    Label(L10n.t("ลบงาน", "Delete Task"), systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            editingTask = task
        }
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

    private func addQuickTask() {
        let trimmed = quickTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.tasks.insert(AgentTask(title: trimmed, priority: quickTaskPriority, source: "Manual"), at: 0)
        quickTaskTitle = ""
    }

    private func createTaskGroup(_ rawPath: String) {
        let normalized = AgentTask.normalizedGroupPath(rawPath)
        guard !normalized.isEmpty else { return }
        if !store.settings.taskGroups.contains(normalized) {
            store.settings.taskGroups.append(normalized)
        }
    }

    private func renameTaskGroup(from oldRaw: String, to newRaw: String) {
        let oldPath = AgentTask.normalizedGroupPath(oldRaw)
        let newPath = AgentTask.normalizedGroupPath(newRaw)
        guard !oldPath.isEmpty, !newPath.isEmpty, oldPath != newPath else { return }

        let oldPrefix = oldPath + "/"
        for idx in store.tasks.indices {
            let current = store.tasks[idx].groupPath
            if current == oldPath {
                store.tasks[idx].groupPath = newPath
            } else if current.hasPrefix(oldPrefix) {
                let suffix = String(current.dropFirst(oldPrefix.count))
                store.tasks[idx].groupPath = AgentTask.normalizedGroupPath("\(newPath)/\(suffix)")
            }
        }

        var updatedSaved = store.settings.taskGroups.map { path -> String in
            if path == oldPath { return newPath }
            if path.hasPrefix(oldPrefix) {
                let suffix = String(path.dropFirst(oldPrefix.count))
                return AgentTask.normalizedGroupPath("\(newPath)/\(suffix)")
            }
            return path
        }
        if !updatedSaved.contains(newPath) {
            updatedSaved.append(newPath)
        }
        store.settings.taskGroups = Array(Set(updatedSaved)).sorted()
    }

    private func deleteTaskGroup(_ rawPath: String) {
        let target = AgentTask.normalizedGroupPath(rawPath)
        guard !target.isEmpty else { return }
        let targetPrefix = target + "/"

        for idx in store.tasks.indices {
            let current = store.tasks[idx].groupPath
            if current == target || current.hasPrefix(targetPrefix) {
                store.tasks[idx].groupPath = ""
            }
        }
        store.settings.taskGroups.removeAll { $0 == target || $0.hasPrefix(targetPrefix) }
    }
}

private struct TaskGroupsManagerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let groupPaths: [String]
    let taskCountsByGroup: [String: Int]
    let onCreate: (String) -> Void
    let onRename: (String, String) -> Void
    let onDelete: (String) -> Void

    @State private var newGroupInput: String = ""
    @State private var renamingPath: String? = nil
    @State private var renameInput: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L10n.t("จัดการกลุ่มงาน (สูงสุด 3 ชั้น)", "Manage Task Groups (Up to 3 Levels)"))
                    .font(.title3.bold())
                Spacer()
                Button(L10n.t("ปิด", "Done")) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.prismCobalt)
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                TextField(L10n.t("สร้างกลุ่มใหม่ (เช่น งาน/Wipa/เปิดตัว)", "New group (e.g. Work/Wipa/Launch)"), text: $newGroupInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { createGroup() }
                Button(L10n.t("สร้างกลุ่ม", "Create")) {
                    createGroup()
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.prismCobalt)
                .disabled(AgentTask.normalizedGroupPath(newGroupInput).isEmpty)
            }

            let previewLevels = AgentTask.splitGroupLevels(newGroupInput)
            if !previewLevels.isEmpty {
                Text(L10n.t("ตัวอย่างโครงสร้าง: ", "Preview: ") + previewLevels.joined(separator: " › "))
                    .font(.caption2)
                    .foregroundStyle(WipaTheme.prismCobalt)
            }

            Divider()

            if groupPaths.isEmpty {
                ContentUnavailableView(
                    L10n.t("ยังไม่มีกลุ่มงาน", "No Groups Yet"),
                    systemImage: "folder.badge.plus",
                    description: Text(L10n.t("พิมพ์ชื่อกลุ่มด้านบนเพื่อสร้างกลุ่ม (คั่นด้วย / ได้สูงสุด 3 ชั้น)", "Type a group path above to create nested folders up to 3 levels deep."))
                )
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(groupPaths, id: \.self) { path in
                            let count = taskCountsByGroup[path] ?? 0
                            HStack(spacing: 8) {
                                Image(systemName: "folder.fill")
                                    .font(.caption)
                                    .foregroundStyle(WipaTheme.prismCobalt)

                                if renamingPath == path {
                                    TextField(L10n.t("ชื่อกลุ่มใหม่", "New group path"), text: $renameInput)
                                        .textFieldStyle(.roundedBorder)
                                        .onSubmit { commitRename(oldPath: path) }
                                    Button(L10n.t("บันทึก", "Save")) {
                                        commitRename(oldPath: path)
                                    }
                                    .controlSize(.small)
                                    Button(L10n.t("ยกเลิก", "Cancel")) {
                                        renamingPath = nil
                                    }
                                    .controlSize(.small)
                                } else {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(path.replacingOccurrences(of: "/", with: " › "))
                                            .font(.system(size: 13, weight: .medium))
                                        Text(L10n.t("\(count) งาน", "\(count) tasks"))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        renamingPath = path
                                        renameInput = path
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .help(L10n.t("เปลี่ยนชื่อกลุ่ม", "Rename group"))

                                    Button(role: .destructive) {
                                        onDelete(path)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .help(L10n.t("ลบกลุ่ม (งานข้างในจะถูกย้ายเป็นไม่มีกลุ่ม)", "Delete group (tasks become ungrouped)"))
                                }
                            }
                            .padding(8)
                            .background(WipaTheme.subtle)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                .frame(minHeight: 160, maxHeight: 280)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func createGroup() {
        let normalized = AgentTask.normalizedGroupPath(newGroupInput)
        guard !normalized.isEmpty else { return }
        onCreate(normalized)
        newGroupInput = ""
    }

    private func commitRename(oldPath: String) {
        let normalized = AgentTask.normalizedGroupPath(renameInput)
        guard !normalized.isEmpty else { return }
        onRename(oldPath, normalized)
        renamingPath = nil
    }
}

private struct TaskEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AgentTask
    @State private var newTagInput: String = ""
    let existingTags: [String]
    let existingGroups: [String]
    let onSave: (AgentTask) -> Void
    let onDelete: (UUID) -> Void

    init(
        task: AgentTask,
        existingTags: [String],
        existingGroups: [String],
        onSave: @escaping (AgentTask) -> Void,
        onDelete: @escaping (UUID) -> Void
    ) {
        _draft = State(initialValue: task)
        self.existingTags = existingTags
        self.existingGroups = existingGroups
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("แก้ไขรายการงาน", "Edit Task"))
                .font(.title3.bold())

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("ชื่องาน", "Title"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextField(L10n.t("ชื่องาน", "Task title"), text: $draft.title)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("รายละเอียด", "Details"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextField(L10n.t("รายละเอียดเพิ่มเติม (ไม่บังคับ)", "Additional details (optional)"), text: $draft.details, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("กลุ่ม (สูงสุด 3 ชั้น คั่นด้วย /)", "Group (up to 3 levels, separated by /)"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    TextField(L10n.t("เช่น งาน/Wipa/เปิดตัว", "e.g. Work/Wipa/Launch"), text: $draft.groupPath)
                        .textFieldStyle(.roundedBorder)
                    if !existingGroups.isEmpty {
                        Menu(L10n.t("เลือกกลุ่ม", "Pick")) {
                            Button(L10n.t("ไม่มีกลุ่ม", "Ungrouped")) { draft.groupPath = "" }
                            Divider()
                            ForEach(existingGroups, id: \.self) { g in
                                Button(g) { draft.groupPath = g }
                            }
                        }
                        .controlSize(.small)
                    }
                }
                let levels = AgentTask.splitGroupLevels(draft.groupPath)
                if !levels.isEmpty {
                    Text(levels.joined(separator: " › "))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.prismCobalt)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("แท็ก (Tags)", "Tags"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    TextField(L10n.t("พิมพ์แท็กแล้วกด Enter (เช่น ด่วน, ลูกค้า)", "Add tag and press Enter (e.g. urgent, client)"), text: $newTagInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { appendTagFromInput() }
                    Button(L10n.t("เพิ่ม", "Add")) {
                        appendTagFromInput()
                    }
                    .controlSize(.small)
                    .disabled(newTagInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    let unusedExisting = existingTags.filter { cand in
                        !draft.tags.contains { $0.lowercased() == cand.lowercased() }
                    }
                    if !unusedExisting.isEmpty {
                        Menu(L10n.t("แท็กที่มี", "Existing")) {
                            ForEach(unusedExisting, id: \.self) { t in
                                Button("#\(t)") {
                                    draft.tags = AgentTask.normalizedTags(draft.tags + [t])
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                }
                if !draft.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(draft.tags, id: \.self) { tag in
                                HStack(spacing: 4) {
                                    Text("#\(tag)")
                                        .font(.caption2.weight(.medium))
                                    Button {
                                        draft.tags.removeAll { $0 == tag }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption2)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(WipaTheme.prismCobalt.opacity(0.14))
                                .foregroundStyle(WipaTheme.prismCobalt)
                                .clipShape(Capsule())
                            }
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("ระดับความสำคัญ", "Priority"))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Picker("", selection: $draft.priority) {
                        ForEach(TaskPriority.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("กำหนดส่ง", "Due Date"))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    TextField("YYYY-MM-DD", text: $draft.dueDate)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Toggle(L10n.t("ทำเสร็จแล้ว", "Completed"), isOn: $draft.isCompleted)

            Divider()

            HStack {
                Button(L10n.t("ลบงานนี้", "Delete Task"), role: .destructive) {
                    onDelete(draft.id)
                    dismiss()
                }
                Spacer()
                Button(L10n.t("ยกเลิก", "Cancel")) {
                    dismiss()
                }
                Button(L10n.t("บันทึก", "Save")) {
                    appendTagFromInput()
                    let cleanTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleanTitle.isEmpty else { return }
                    draft.title = cleanTitle
                    draft.groupPath = AgentTask.normalizedGroupPath(draft.groupPath)
                    draft.tags = AgentTask.normalizedTags(draft.tags)
                    onSave(draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.prismCobalt)
                .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 470)
    }

    private func appendTagFromInput() {
        let parts = newTagInput
            .split(separator: ",")
            .map { String($0) }
        guard !parts.isEmpty else { return }
        draft.tags = AgentTask.normalizedTags(draft.tags + parts)
        newTagInput = ""
    }
}
