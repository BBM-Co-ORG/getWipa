import SwiftUI

extension AgentWorkspaceView {
    var allTaskTags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for t in taskStore.tasks {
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

    var allTaskGroupPaths: [String] {
        let fromTasks = taskStore.tasks.map(\.groupPath).filter { !$0.isEmpty }
        let fromSaved = settingsStore.settings.taskGroups.map { AgentTask.normalizedGroupPath($0) }.filter { !$0.isEmpty }
        return Set(fromTasks + fromSaved).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var filteredSortedTaskIndices: [Int] {
        let query = taskSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let activeTagLower = selectedTaskTag?.lowercased()
        let matching = taskStore.tasks.indices.filter { idx in
            let t = taskStore.tasks[idx]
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
            let a = taskStore.tasks[i]
            let b = taskStore.tasks[j]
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

    var tasksBoardColumn: some View {
        let openCount = taskStore.tasks.filter { !$0.isCompleted }.count
        let doneCount = taskStore.tasks.count - openCount
        let indices = filteredSortedTaskIndices

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t("รายการงาน (\(openCount) ค้าง)", "Tasks (\(openCount) open)"))
                    .font(.headline)
                Spacer()
                if isCompactWindow {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            showCompactQuickTaskInput.toggle()
                        }
                    } label: {
                        Label(L10n.t("เพิ่มงาน", "Add Task"), systemImage: showCompactQuickTaskInput ? "xmark" : "plus")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                Button {
                    showManageGroupsSheet = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help(L10n.t("จัดการกลุ่มงาน (สร้าง / เปลี่ยนชื่อ / ลบ)", "Manage task groups (create / rename / delete)"))

                if !taskStore.tasks.isEmpty {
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
                            taskStore.tasks.removeAll { $0.isCompleted }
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
                    taskStore.tasks.removeAll()
                }
            }

            if !isCompactWindow || showCompactQuickTaskInput {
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
            }

            if !taskStore.tasks.isEmpty {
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

            if taskStore.tasks.isEmpty && (!groupTasksByFolder || allTaskGroupPaths.isEmpty) {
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
                if let idx = taskStore.tasks.firstIndex(where: { $0.id == updated.id }) {
                    taskStore.tasks[idx] = updated
                }
            } onDelete: { targetID in
                taskStore.tasks.removeAll { $0.id == targetID }
            }
        }
        .sheet(isPresented: $showManageGroupsSheet) {
            TaskGroupsManagerSheet(
                groupPaths: allTaskGroupPaths,
                taskCountsByGroup: Dictionary(grouping: taskStore.tasks.filter { !$0.groupPath.isEmpty }, by: \.groupPath).mapValues(\.count),
                onCreate: { newPath in createTaskGroup(newPath) },
                onRename: { oldPath, newPath in renameTaskGroup(from: oldPath, to: newPath) },
                onDelete: { path in deleteTaskGroup(path) }
            )
        }
    }

    struct TaskGroupNode: Identifiable {
        let id: String
        let name: String
        var taskIndices: [Int]
        var children: [TaskGroupNode]

        var totalCount: Int {
            taskIndices.count + children.reduce(0) { $0 + $1.totalCount }
        }
    }

    func buildTaskGroupTree(from indices: [Int]) -> (ungroupedIndices: [Int], children: [TaskGroupNode]) {
        var ungrouped: [Int] = []
        var groupedByRoot: [String: [(levels: [String], index: Int?)]] = [:]

        for idx in indices {
            let levels = taskStore.tasks[idx].groupLevels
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
            for savedPath in settingsStore.settings.taskGroups {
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

    func allGroupKeysForIndices(_ indices: [Int]) -> [String] {
        var keys: [String] = []
        for idx in indices {
            let levels = taskStore.tasks[idx].groupLevels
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

    func taskGroupNodeView(node: TaskGroupNode, depth: Int) -> AnyView {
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

    func taskRowView(idx: Int) -> some View {
        let task = taskStore.tasks[idx]
        return HStack(alignment: .top, spacing: 10) {
            Button {
                taskStore.tasks[idx].isCompleted.toggle()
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
                            taskStore.tasks[idx].priority = p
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
                        taskStore.tasks[idx].groupPath = ""
                    }
                    if !allTaskGroupPaths.isEmpty {
                        Divider()
                        ForEach(allTaskGroupPaths, id: \.self) { path in
                            Button(path) {
                                taskStore.tasks[idx].groupPath = path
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
                    Task { _ = await AgentExecutorService.shared.execute(action: plan, store: WipaStore.shared) }
                } label: {
                    Label(L10n.t("ส่งไป Apple Reminders", "Send to Apple Reminders"), systemImage: "list.bullet.circle")
                }
                Divider()
                Button(role: .destructive) {
                    let targetID = task.id
                    taskStore.tasks.removeAll { $0.id == targetID }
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

    func addQuickTask() {
        let trimmed = quickTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        taskStore.tasks.insert(AgentTask(title: trimmed, priority: quickTaskPriority, source: "Manual"), at: 0)
        quickTaskTitle = ""
    }

    func createTaskGroup(_ rawPath: String) {
        let normalized = AgentTask.normalizedGroupPath(rawPath)
        guard !normalized.isEmpty else { return }
        if !settingsStore.settings.taskGroups.contains(normalized) {
            settingsStore.settings.taskGroups.append(normalized)
        }
    }

    func renameTaskGroup(from oldRaw: String, to newRaw: String) {
        let oldPath = AgentTask.normalizedGroupPath(oldRaw)
        let newPath = AgentTask.normalizedGroupPath(newRaw)
        guard !oldPath.isEmpty, !newPath.isEmpty, oldPath != newPath else { return }

        let oldPrefix = oldPath + "/"
        for idx in taskStore.tasks.indices {
            let current = taskStore.tasks[idx].groupPath
            if current == oldPath {
                taskStore.tasks[idx].groupPath = newPath
            } else if current.hasPrefix(oldPrefix) {
                let suffix = String(current.dropFirst(oldPrefix.count))
                taskStore.tasks[idx].groupPath = AgentTask.normalizedGroupPath("\(newPath)/\(suffix)")
            }
        }

        var updatedSaved = settingsStore.settings.taskGroups.map { path -> String in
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
        settingsStore.settings.taskGroups = Array(Set(updatedSaved)).sorted()
    }

    func deleteTaskGroup(_ rawPath: String) {
        let target = AgentTask.normalizedGroupPath(rawPath)
        guard !target.isEmpty else { return }
        let targetPrefix = target + "/"

        for idx in taskStore.tasks.indices {
            let current = taskStore.tasks[idx].groupPath
            if current == target || current.hasPrefix(targetPrefix) {
                taskStore.tasks[idx].groupPath = ""
            }
        }
        settingsStore.settings.taskGroups.removeAll { $0 == target || $0.hasPrefix(targetPrefix) }
    }
}
