import SwiftUI
import AppKit

/// History-side archive & management surface for Quick Dictate (Phase 2.1).
///
/// Observes `DictationHistoryStore` and `AIUsageTracker` directly — zero coupling
/// to microphone capture, `DictationRunner`, or live HUD state.
struct DictationHistoryView: View {
    @Environment(\.wipaIsNarrowContent) private var isCompactWindow
    @ObservedObject var historyStore = DictationHistoryStore.shared
    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var usageTracker = AIUsageTracker.shared

    @State private var searchQuery: String = ""
    @State private var selectedStyleFilter: DictationStyle? = nil
    @State private var expandedRawIDs: Set<UUID> = []
    @State private var showClearAllConfirm: Bool = false
    @State private var entryToDelete: DictationEntry? = nil

    private var filteredEntries: [DictationEntry] {
        historyStore.entries.filter { item in
            if let styleFilter = selectedStyleFilter, item.style != styleFilter {
                return false
            }
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            return item.polishedText.localizedCaseInsensitiveContains(q)
                || item.rawText.localizedCaseInsensitiveContains(q)
                || (item.targetAppName?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        let searchBar = HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(WipaTheme.textTertiary)
            TextField(L10n.t("ค้นหาข้อความที่เกลาแล้ว เสียงดิบ หรือชื่อแอป...", "Search polished text, raw transcript, or app..."), text: $searchQuery)
                .textFieldStyle(.plain)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(WipaTheme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(WipaTheme.subtle)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

        let stylePicker = Picker(L10n.t("สไตล์", "Style"), selection: $selectedStyleFilter) {
            Text(L10n.t("ทุกสไตล์", "All Styles")).tag(DictationStyle?.none)
            ForEach(DictationStyle.allCases) { style in
                Text(style.shortName).tag(DictationStyle?.some(style))
            }
        }
        .labelsHidden()
        .frame(width: isCompactWindow ? 128 : 140)

        let clearButton = Group {
            if !historyStore.entries.isEmpty {
                Button(role: .destructive) {
                    showClearAllConfirm = true
                } label: {
                    Label(L10n.t("ล้างทั้งหมด", "Clear All"), systemImage: "trash")
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }
        }

        return VStack(spacing: 0) {
            // Search & Filter Toolbar
            Group {
                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        searchBar
                        HStack(spacing: 8) {
                            stylePicker
                            Spacer()
                            clearButton
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                } else {
                    HStack(spacing: 10) {
                        searchBar
                        stylePicker
                        clearButton
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                }
            }

            Divider()

            if filteredEntries.isEmpty {
                ContentUnavailableView(
                    historyStore.entries.isEmpty
                        ? L10n.t("ยังไม่มีประวัติการพิมพ์ด้วยเสียง", "No Dictation History Yet")
                        : L10n.t("ไม่พบรายการที่ตรงกับคำค้นหา", "No Matching Entries"),
                    systemImage: historyStore.entries.isEmpty ? "waveform.and.mic" : "magnifyingglass",
                    description: Text(historyStore.entries.isEmpty
                        ? L10n.t(
                            "สลับไปแท็บ \"สั่งงาน\" หรือกด \(settingsStore.settings.dictationHotkey.symbolLabel) จากแอปใดก็ได้เพื่อเริ่มพูด",
                            "Switch to the Command tab or press \(settingsStore.settings.dictationHotkey.symbolLabel) in any app to start speaking."
                        )
                        : L10n.t("ลองเปลี่ยนคำค้นหาหรือล้างตัวกรองสไตล์", "Try a different search query or clear the style filter."))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: isCompactWindow ? 10 : 12) {
                        ForEach(filteredEntries) { item in
                            dictationCard(item)
                        }
                    }
                    .padding(isCompactWindow ? 12 : 24)
                }
            }
        }
        .alert(L10n.t("ล้างประวัติการพิมพ์ด้วยเสียงทั้งหมด?", "Clear All Dictation History?"), isPresented: $showClearAllConfirm) {
            Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {}
            Button(L10n.t("ล้างทั้งหมด", "Clear All"), role: .destructive) {
                historyStore.clearAll()
            }
        } message: {
            Text(L10n.t(
                "ประวัติการพิมพ์ด้วยเสียงทั้งหมด \(historyStore.entries.count) รายการจะถูกลบออกถาวร",
                "All \(historyStore.entries.count) dictation entries will be permanently deleted."
            ))
        }
        .alert(L10n.t("ลบรายการนี้?", "Delete This Entry?"), isPresented: Binding(
            get: { entryToDelete != nil },
            set: { if !$0 { entryToDelete = nil } }
        )) {
            Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {
                entryToDelete = nil
            }
            Button(L10n.t("ลบ", "Delete"), role: .destructive) {
                if let target = entryToDelete {
                    historyStore.remove(id: target.id)
                }
                entryToDelete = nil
            }
        } message: {
            Text(L10n.t("รายการประวัติการพิมพ์ด้วยเสียงนี้จะถูกลบออกถาวร", "This dictation history entry will be permanently deleted."))
        }
    }

    private func dictationCard(_ item: DictationEntry) -> some View {
        let isExpanded = expandedRawIDs.contains(item.id)
        return VStack(alignment: .leading, spacing: 10) {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if item.isVoiceCommandEdit {
                            WipaPillBadge(
                                text: L10n.t("สั่งแก้", "Voice Edit"),
                                icon: "wand.and.stars",
                                ink: WipaTheme.aiInk,
                                tint: WipaTheme.aiSoft
                            )
                        }
                        if let app = item.targetAppName, !app.isEmpty {
                            WipaPillBadge(
                                text: app,
                                icon: "macwindow",
                                ink: WipaTheme.aiInk,
                                tint: WipaTheme.aiSoft
                            )
                        }
                        WipaPillBadge(
                            text: item.style.shortName,
                            icon: "sparkles",
                            ink: WipaTheme.dictationInk,
                            tint: WipaTheme.dictationSoft
                        )
                        Spacer(minLength: 4)
                        Text(item.createdAt, style: .time)
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(WipaTheme.textTertiary)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    HStack(spacing: 6) {
                        if item.pastedAutomatically {
                            WipaPillBadge(
                                text: L10n.t("วางอัตโนมัติ", "Auto-Pasted"),
                                ink: WipaTheme.statusReady,
                                tint: WipaTheme.statusReadySoft
                            )
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        Text(item.providerUsed.shortName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(WipaTheme.textSecondary)
                            .lineLimit(1)
                        if let latency = item.polishLatencySeconds {
                            let unit = L10n.t("วิ", "s")
                            Text(latency < 0.2 ? "⚡ \(String(format: "%.2f", latency))\(unit)" : "\(String(format: "%.1f", latency))\(unit)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(latency < 0.5 ? WipaTheme.statusReady : WipaTheme.textTertiary)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        Spacer(minLength: 4)
                        if let costUSD = item.estimatedCostUSD {
                            let isPaid = costUSD > 0
                            let isCLI = [.claudeCLI, .codexCLI, .agyCLI, .thClawsCLI].contains(item.providerUsed)
                            let costText: String = {
                                if isPaid {
                                    return usageTracker.formatCurrency(costUSD)
                                }
                                return isCLI ? L10n.t("CLI", "CLI Plan") : L10n.t("ฟรี", "Free")
                            }()
                            WipaPillBadge(
                                text: costText,
                                icon: isPaid ? "dollarsign.circle" : "leaf.fill",
                                ink: isPaid ? WipaTheme.aiInk : WipaTheme.statusReady,
                                tint: isPaid ? WipaTheme.aiSoft : WipaTheme.statusReadySoft
                            )
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    if item.isVoiceCommandEdit {
                        WipaPillBadge(
                            text: L10n.t("สั่งแก้ข้อความ", "Voice Edit"),
                            icon: "wand.and.stars",
                            ink: WipaTheme.aiInk,
                            tint: WipaTheme.aiSoft
                        )
                    }
                    if let app = item.targetAppName, !app.isEmpty {
                        WipaPillBadge(
                            text: app,
                            icon: "macwindow",
                            ink: WipaTheme.aiInk,
                            tint: WipaTheme.aiSoft
                        )
                    }
                    WipaPillBadge(
                        text: item.style.shortName,
                        icon: "sparkles",
                        ink: WipaTheme.dictationInk,
                        tint: WipaTheme.dictationSoft
                    )
                    Text(item.providerUsed.shortName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(WipaTheme.textSecondary)
                        .lineLimit(1)
                    if item.pastedAutomatically {
                        WipaPillBadge(
                            text: L10n.t("พิมพ์อัตโนมัติแล้ว", "Auto-Pasted"),
                            ink: WipaTheme.statusReady,
                            tint: WipaTheme.statusReadySoft
                        )
                    }
                    if let latency = item.polishLatencySeconds {
                        let unit = L10n.t("วิ", "s")
                        Text(latency < 0.2 ? "⚡ \(String(format: "%.2f", latency)) \(unit)" : "\(String(format: "%.1f", latency)) \(unit)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(latency < 0.5 ? WipaTheme.statusReady : WipaTheme.textTertiary)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if let costUSD = item.estimatedCostUSD {
                        let isPaid = costUSD > 0
                        let isCLI = [.claudeCLI, .codexCLI, .agyCLI, .thClawsCLI].contains(item.providerUsed)
                        let costText: String = {
                            if isPaid {
                                if let tok = item.totalTokens, tok > 0 {
                                    return "\(usageTracker.formatCurrency(costUSD)) · \(AIUsageTracker.formatTokenCount(tok))"
                                }
                                return usageTracker.formatCurrency(costUSD)
                            }
                            return isCLI ? L10n.t("แพ็กเกจ CLI", "CLI Plan") : L10n.t("Local ฟรี", "Local Free")
                        }()
                        WipaPillBadge(
                            text: costText,
                            icon: isPaid ? "dollarsign.circle" : "leaf.fill",
                            ink: isPaid ? WipaTheme.aiInk : WipaTheme.statusReady,
                            tint: isPaid ? WipaTheme.aiSoft : WipaTheme.statusReadySoft
                        )
                    }
                    Spacer()
                    Text(item.createdAt, style: .time)
                        .font(.system(size: 11.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(WipaTheme.textTertiary)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            Text(item.polishedText)
                .wipaReadingBody()
                .textSelection(.enabled)

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("เสียงดิบก่อนเกลาคำ", "Raw Transcript Before Polish"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WipaTheme.textTertiary)
                    Text(item.rawText)
                        .font(.system(size: 13))
                        .lineSpacing(5)
                        .foregroundStyle(WipaTheme.textSecondary)
                        .textSelection(.enabled)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WipaTheme.subtle)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack(spacing: 10) {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.polishedText, forType: .string)
                } label: {
                    Label(L10n.t("คัดลอก", "Copy"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    if isExpanded {
                        expandedRawIDs.remove(item.id)
                    } else {
                        expandedRawIDs.insert(item.id)
                    }
                } label: {
                    Label(
                        isExpanded ? L10n.t("ซ่อนเสียงดิบ", "Hide Raw") : L10n.t("ดูเทียบเสียงดิบ", "Compare Raw"),
                        systemImage: "text.magnifyingglass"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    WipaStore.shared.selectedSection = .agent
                    Task { await AssistantRunner.shared.runCommand(item.polishedText) }
                } label: {
                    Label(L10n.t("ส่งให้ผู้ช่วยวิภา", "Send to Assistant"), systemImage: "cpu")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(role: .destructive) {
                    entryToDelete = item
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }
        }
        .wipaCard(cornerRadius: 14, padding: 18)
    }
}
