import SwiftUI

struct SettingsWasmPluginsCard: View {
    @Environment(\.wipaIsNarrowContent) private var isCompactWindow
    @ObservedObject var pluginService = WipaPluginService.shared
    @ObservedObject var meetingHistory = MeetingHistoryStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let headerTitle = HStack(spacing: 8) {
                Image(systemName: "puzzlepiece.extension.fill")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.aiInk)
                Text(L10n.t("Wasm Plugins (Sandbox Runtime)", "Wasm Plugins (Sandbox Runtime)"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let statusBadge = WipaPillBadge(
                text: pluginService.isRuntimeAvailable
                    ? L10n.t("Sandbox พร้อมใช้งาน", "Sandbox Ready")
                    : L10n.t("ยังไม่ได้ build runtime", "Runtime Not Built"),
                icon: pluginService.isRuntimeAvailable ? "checkmark.shield.fill" : "exclamationmark.triangle.fill",
                ink: pluginService.isRuntimeAvailable ? WipaTheme.statusReady : WipaTheme.agentIcon,
                tint: pluginService.isRuntimeAvailable ? WipaTheme.statusReadySoft : WipaTheme.agentIcon.opacity(0.12)
            )
            .fixedSize(horizontal: true, vertical: false)

            if isCompactWindow {
                VStack(alignment: .leading, spacing: 6) {
                    headerTitle
                    statusBadge
                }
            } else {
                HStack(spacing: 8) {
                    headerTitle
                    Spacer()
                    statusBadge
                }
            }

            Text(L10n.t(
                "รันปลั๊กอิน .wasm ภายนอกใน wasmi Sandbox ที่จำกัด Fuel และหน่วยความจำ โดยไม่สามารถเข้าถึงไฟล์หรือ API Key ของคุณได้",
                "Run external .wasm plugins inside a fuel-metered, memory-capped wasmi sandbox with zero filesystem or API key access."
            ))
            .font(.caption)
            .foregroundStyle(WipaTheme.textSecondary)

            HStack(spacing: 8) {
                Button {
                    pluginService.openPluginsFolder()
                } label: {
                    Label(L10n.t("เปิดโฟลเดอร์ Plugins", "Open Plugins Folder"), systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    pluginService.refresh()
                } label: {
                    Label(L10n.t("สแกนใหม่", "Rescan"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if pluginService.plugins.isEmpty {
                Text(L10n.t(
                    "ยังไม่พบปลั๊กอิน .wasm — วางโฟลเดอร์ที่มี manifest.json + plugin.wasm ลงใน ~/Library/Application Support/Wipa/Plugins/",
                    "No .wasm plugins found yet — drop a folder containing manifest.json + plugin.wasm into ~/Library/Application Support/Wipa/Plugins/."
                ))
                .font(.caption)
                .foregroundStyle(WipaTheme.textTertiary)
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(pluginService.plugins) { plugin in
                        pluginRow(plugin)
                    }
                }
            }
        }
        .wipaCard(cornerRadius: 12, padding: 14)
        .onAppear {
            pluginService.refresh()
        }
    }

    private func pluginRow(_ plugin: WipaDiscoveredPlugin) -> some View {
        let isRunning = pluginService.isRunningPluginID == plugin.id
        let lastResult = pluginService.lastRunResultByID[plugin.id]

        let pluginMeta = VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(plugin.manifest.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .lineLimit(1)
                Text("v\(plugin.manifest.version)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(WipaTheme.textTertiary)
                Text(plugin.manifest.kind.displayName)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.aiInk)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(WipaTheme.aiSoft))
            }
            if !plugin.manifest.description.isEmpty {
                Text(plugin.manifest.description)
                    .font(.caption)
                    .foregroundStyle(WipaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let entryLabel = plugin.wasmExists
                ? "\(plugin.manifest.entry) (\(ByteCountFormatter.string(fromByteCount: Int64(plugin.wasmSizeBytes), countStyle: .file)))"
                : L10n.t("ยังไม่พบไฟล์ \(plugin.manifest.entry)", "Missing \(plugin.manifest.entry)")
            let hostLabel = plugin.manifest.capabilities.allowedHosts.isEmpty
                ? L10n.t("ออฟไลน์ล้วน", "Zero Network")
                : "\(plugin.manifest.capabilities.allowedHosts.count) hosts"
            Text("\(entryLabel) • Fuel \(plugin.manifest.capabilities.maxFuel / 1_000_000)M • RAM \(Int(plugin.manifest.capabilities.maxMemoryPages) * 64 / 1024) MB • \(hostLabel)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(WipaTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }

        let testRunButton = Button {
            Task {
                let sampleJSON = buildSampleInputJSON()
                _ = await pluginService.runPlugin(plugin, inputJSON: sampleJSON)
            }
        } label: {
            if isRunning {
                ProgressView().controlSize(.small)
            } else {
                Label(L10n.t("ทดลองรัน", "Test Run"), systemImage: "play.fill")
                    .font(.system(size: 11, weight: .semibold))
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(WipaTheme.prismCobalt)
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(isRunning || !plugin.wasmExists || !pluginService.isRuntimeAvailable)

        return VStack(alignment: .leading, spacing: 8) {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 8) {
                    pluginMeta
                    HStack {
                        Spacer()
                        testRunButton
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    pluginMeta
                    Spacer()
                    testRunButton
                }
            }

            if let lastResult {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: lastResult.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(lastResult.ok ? WipaTheme.statusReady : WipaTheme.statusRecording)
                            .font(.caption)
                        Text(lastResult.ok
                             ? L10n.t("รันสำเร็จใน \(lastResult.elapsedMs) ms • ใช้ Fuel \(lastResult.fuelConsumed)", "Succeeded in \(lastResult.elapsedMs) ms • Fuel \(lastResult.fuelConsumed)")
                             : (lastResult.error ?? "Plugin error"))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(lastResult.ok ? WipaTheme.statusReady : WipaTheme.statusRecording)
                    }
                    if let formatted = extractFormattedPreview(from: lastResult.outputJson) {
                        Text(formatted)
                            .font(.system(size: 11))
                            .foregroundStyle(WipaTheme.textPrimary)
                            .textSelection(.enabled)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WipaTheme.elevated))
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(WipaTheme.subtle))
    }

    private func buildSampleInputJSON() -> String {
        if let latest = meetingHistory.meetings.first, let summary = latest.summary {
            let payload: [String: Any] = [
                "title": latest.title,
                "overview": summary.overview,
                "decisions": summary.decisions,
                "actionItems": summary.actionItems.map { $0.title }
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload),
               let str = String(data: data, encoding: .utf8) {
                return str
            }
        }
        return #"{"title":"Wipa Sandbox Test","overview":"ทดสอบปลั๊กอิน .wasm ใน Sandbox","decisions":["รันแบบ Zero-Network ปลอดภัย"],"actionItems":["ติดตั้งปลั๊กอินเพิ่มเติมในโฟลเดอร์ Plugins"]}"#
    }

    private func extractFormattedPreview(from rawJSON: String?) -> String? {
        guard let rawJSON, let data = rawJSON.data(using: .utf8) else { return nil }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let formatted = obj["formatted"] as? String {
            return formatted
        }
        return rawJSON
    }
}
