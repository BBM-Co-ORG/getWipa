import SwiftUI

struct TaskGroupsManagerSheet: View {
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

struct TaskEditorSheet: View {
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
