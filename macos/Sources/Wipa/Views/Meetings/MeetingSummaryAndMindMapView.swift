import SwiftUI
import AppKit

extension MeetingsView {
    func summaryTabView(_ meeting: MeetingRecording) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let summary = meeting.summary {
                    sectionCard(title: L10n.t("สรุปภาพรวม", "Overview"), icon: "text.alignleft", tint: WipaTheme.dictationInk) {
                        Text(summary.overview)
                            .wipaReadingBody()
                            .textSelection(.enabled)
                    }

                    if !summary.keyPoints.isEmpty {
                        sectionCard(title: L10n.t("ประเด็นสำคัญ", "Key Takeaways"), icon: "star.fill", tint: WipaTheme.agentInk) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(summary.keyPoints, id: \.self) { point in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("•").bold().foregroundStyle(WipaTheme.agentIcon)
                                        Text(point)
                                            .wipaReadingBody()
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }

                    if !summary.decisions.isEmpty {
                        sectionCard(title: L10n.t("ข้อสรุป / การตัดสินใจ", "Decisions"), icon: "checkmark.seal.fill", tint: WipaTheme.statusReady) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(summary.decisions, id: \.self) { decision in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "checkmark.circle")
                                            .foregroundStyle(WipaTheme.statusReady)
                                            .padding(.top, 3)
                                        Text(decision)
                                            .wipaReadingBody()
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }

                    sectionCard(title: L10n.t("รายการที่ต้องทำ (\(summary.actionItems.count))", "Action Items (\(summary.actionItems.count))"), icon: "checklist", tint: WipaTheme.agentInk) {
                        if summary.actionItems.isEmpty {
                            Text(L10n.t("ไม่พบรายการที่ต้องทำในบันทึกนี้", "No action items found in this meeting"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                if summary.actionItems.count > 1 {
                                    HStack {
                                        Spacer()
                                        Button {
                                            for item in summary.actionItems {
                                                store.addTaskFromActionItem(item, meetingTitle: meeting.title)
                                            }
                                            store.lastStatusBanner = L10n.t(
                                                "ส่งงานทั้งหมด \(summary.actionItems.count) รายการไปที่ผู้ช่วยวิภาแล้ว",
                                                "Sent all \(summary.actionItems.count) action items to Wipa Assistant"
                                            )
                                        } label: {
                                            Label(
                                                L10n.t("ส่งทั้งหมด (\(summary.actionItems.count) งาน) ไปผู้ช่วยวิภา", "Send All (\(summary.actionItems.count)) to Assistant"),
                                                systemImage: "tray.and.arrow.down.fill"
                                            )
                                                .font(.caption)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }
                                }
                                ForEach(summary.actionItems) { item in
                                    HStack(alignment: .center, spacing: 10) {
                                        Image(systemName: item.isCompleted ? "checkmark.square.fill" : "square")
                                            .foregroundStyle(item.isCompleted ? .green : .secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.body)
                                            if !item.owner.isEmpty || !item.dueDate.isEmpty {
                                                Text([item.owner, item.dueDate].filter { !$0.isEmpty }.joined(separator: " • "))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Button {
                                            store.addTaskFromActionItem(item, meetingTitle: meeting.title)
                                        } label: {
                                            Label(L10n.t("ส่งไปผู้ช่วยวิภา", "Send to Assistant"), systemImage: "arrow.right.circle.fill")
                                                .font(.caption)
                                                .lineLimit(1)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .fixedSize()
                                    }
                                    .padding(10)
                                    .background(Color.secondary.opacity(0.07))
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 32))
                            .foregroundStyle(WipaTheme.textTertiary)
                        Text(L10n.t("ยังไม่มีข้อมูลสรุปสำหรับบันทึกเสียงนี้", "No Summary Generated Yet"))
                            .font(.headline)
                        Text(L10n.t(
                            "กดปุ่มด้านล่างเพื่อถอดเสียง แยกผู้พูด และสรุปประเด็นสำคัญทันที (โหมดปัจจุบัน: \(AIService.shared.effectiveProvider(settings: store.settings).shortName))",
                            "Click below to transcribe, diarize speakers, and generate a summary (Current AI: \(AIService.shared.effectiveProvider(settings: store.settings).shortName))."
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                        Button {
                            Task { await coordinator.processMeeting(meetingID: meeting.id, template: coordinator.draftMeetingTemplate) }
                        } label: {
                            Label(L10n.t("ถอดเสียง & สรุปบันทึกนี้เลย", "Transcribe & Summarize Now"), systemImage: "sparkles")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WipaTheme.prismCobalt)
                        .controlSize(.regular)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                }
            }
            .padding(20)
        }
    }


    func mindMapTabView(_ meeting: MeetingRecording) -> some View {
        Group {
            if let root = meeting.summary?.mindMap {
                MindMapCanvasView(root: root)
            } else {
                Text(L10n.t("ยังไม่มีข้อมูล Mind Map", "No Mind Map data yet"))
                    .foregroundStyle(.secondary)
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

}

private struct MindMapChildAnchorKey: PreferenceKey {
    static var defaultValue: [UUID: CGPoint] = [:]
    static func reduce(value: inout [UUID: CGPoint], nextValue: () -> [UUID: CGPoint]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct MindMapParentAnchorKey: PreferenceKey {
    static var defaultValue: [UUID: CGPoint] = [:]
    static func reduce(value: inout [UUID: CGPoint], nextValue: () -> [UUID: CGPoint]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct MindMapCanvasView: View {
    let root: MindMapNode

    @State private var scale: CGFloat = 1.0
    @State private var collapsedIDs: Set<UUID> = []
    @State private var copiedBadge: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            scale = max(0.55, scale - 0.15)
                        }
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Text("\(Int((scale * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 40)

                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            scale = min(1.6, scale + 0.15)
                        }
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if abs(scale - 1.0) > 0.01 {
                        Button("100%") {
                            withAnimation(.easeOut(duration: 0.15)) {
                                scale = 1.0
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                Divider().frame(height: 16)

                Button(collapsedIDs.isEmpty
                       ? L10n.t("ยุบทั้งหมด", "Collapse Branches")
                       : L10n.t("กางทั้งหมด", "Expand All")) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if collapsedIDs.isEmpty {
                            collapsedIDs = Set(root.children.map(\.id))
                        } else {
                            collapsedIDs.removeAll()
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                if let copiedBadge {
                    Text(copiedBadge)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                        .transition(.opacity)
                }

                Button {
                    copyToPasteboard(markdownOutline(node: root, indent: 0), label: L10n.t("คัดลอก Markdown แล้ว", "Copied Markdown"))
                } label: {
                    Label("Markdown", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    copyToPasteboard(mermaidMindmap(root: root), label: L10n.t("คัดลอก Mermaid แล้ว", "Copied Mermaid"))
                } label: {
                    Label("Mermaid", systemImage: "point.3.connected.trianglepath.dotted")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))

            Divider()

            ScrollView([.horizontal, .vertical]) {
                MindMapNodeView(
                    node: root,
                    depth: 0,
                    branchIndex: 0,
                    collapsedIDs: $collapsedIDs
                )
                .padding(32)
                .scaleEffect(scale, anchor: .topLeading)
            }
        }
    }

    private func copyToPasteboard(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        withAnimation { copiedBadge = label }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation { copiedBadge = nil }
        }
    }

    private func markdownOutline(node: MindMapNode, indent: Int) -> String {
        let prefix = indent == 0 ? "# " : String(repeating: "  ", count: indent - 1) + "- "
        var lines = [prefix + node.title]
        for child in node.children {
            lines.append(markdownOutline(node: child, indent: indent + 1))
        }
        return lines.joined(separator: "\n")
    }

    private func mermaidMindmap(root: MindMapNode) -> String {
        func walk(_ node: MindMapNode, level: Int) -> [String] {
            let safe = node.title.replacingOccurrences(of: "\"", with: "'")
            let pad = String(repeating: "  ", count: level)
            let line = level == 1 ? "\(pad)root((\"\(safe)\"))" : "\(pad)\"\(safe)\""
            return [line] + node.children.flatMap { walk($0, level: level + 1) }
        }
        return (["mindmap"] + walk(root, level: 1)).joined(separator: "\n")
    }
}

struct MindMapNodeView: View {
    let node: MindMapNode
    let depth: Int
    var branchIndex: Int = 0
    @Binding var collapsedIDs: Set<UUID>

    @State private var parentAnchors: [UUID: CGPoint] = [:]
    @State private var childAnchors: [UUID: CGPoint] = [:]

    private static let branchPalette: [Color] = [
        .cyan, .purple, .orange, .mint, .pink, .indigo, .teal
    ]

    private var nodeColor: Color {
        if depth == 0 { return .pink }
        return Self.branchPalette[branchIndex % Self.branchPalette.count]
    }

    private var isCollapsed: Bool {
        collapsedIDs.contains(node.id)
    }

    private var spaceName: String { "mindmap-node-\(node.id.uuidString)" }

    var body: some View {
        HStack(alignment: .center, spacing: 36) {
            nodeCard
                .background(
                    GeometryReader { geo in
                        let frame = geo.frame(in: .named(spaceName))
                        Color.clear.preference(
                            key: MindMapParentAnchorKey.self,
                            value: [node.id: CGPoint(x: frame.maxX, y: frame.midY)]
                        )
                    }
                )

            if !node.children.isEmpty && !isCollapsed {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(node.children.enumerated()), id: \.element.id) { idx, child in
                        let childBranch = depth == 0 ? idx : branchIndex
                        MindMapNodeView(
                            node: child,
                            depth: depth + 1,
                            branchIndex: childBranch,
                            collapsedIDs: $collapsedIDs
                        )
                        .background(
                            GeometryReader { geo in
                                let frame = geo.frame(in: .named(spaceName))
                                Color.clear.preference(
                                    key: MindMapChildAnchorKey.self,
                                    value: [child.id: CGPoint(x: frame.minX, y: frame.midY)]
                                )
                            }
                        )
                    }
                }
            }
        }
        .coordinateSpace(name: spaceName)
        .onPreferenceChange(MindMapParentAnchorKey.self) { parentAnchors = $0 }
        .onPreferenceChange(MindMapChildAnchorKey.self) { childAnchors = $0 }
        .background {
            if !node.children.isEmpty && !isCollapsed, let start = parentAnchors[node.id] {
                Canvas { context, _ in
                    for (idx, child) in node.children.enumerated() {
                        guard let end = childAnchors[child.id] else { continue }
                        let color = depth == 0
                            ? Self.branchPalette[idx % Self.branchPalette.count]
                            : nodeColor
                        let dx = max(18, (end.x - start.x) * 0.55)
                        var path = Path()
                        path.move(to: start)
                        path.addCurve(
                            to: end,
                            control1: CGPoint(x: start.x + dx, y: start.y),
                            control2: CGPoint(x: end.x - dx, y: end.y)
                        )
                        context.stroke(
                            path,
                            with: .color(color.opacity(0.55)),
                            style: StrokeStyle(lineWidth: depth == 0 ? 2.0 : 1.5, lineCap: .round)
                        )
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }

    private var nodeCard: some View {
        HStack(spacing: 8) {
            Text(node.title)
                .font(depth == 0 ? .headline : (depth == 1 ? .subheadline.weight(.semibold) : .callout))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            if !node.children.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        if isCollapsed {
                            collapsedIDs.remove(node.id)
                        } else {
                            collapsedIDs.insert(node.id)
                        }
                    }
                } label: {
                    HStack(spacing: 2) {
                        if isCollapsed {
                            Text("\(node.children.count)")
                                .font(.caption2.monospacedDigit().weight(.bold))
                        }
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(nodeColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(nodeColor.opacity(0.16))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? L10n.t("กางสาขานี้", "Expand branch") : L10n.t("ยุบสาขานี้", "Collapse branch"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(nodeColor.opacity(depth == 0 ? 0.20 : (depth == 1 ? 0.13 : 0.08)))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(nodeColor.opacity(depth == 0 ? 0.78 : 0.55), lineWidth: depth == 0 ? 1.4 : 1.1)
                )
        )
        .frame(maxWidth: depth == 0 ? 260 : 280, alignment: .leading)
    }
}
