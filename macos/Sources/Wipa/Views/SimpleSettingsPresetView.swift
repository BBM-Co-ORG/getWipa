import SwiftUI

enum SimpleSettingsPreset: String, CaseIterable, Identifiable {
    case localPrivate = "local_private"
    case balanced = "balanced"
    case fastest = "fastest"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .localPrivate:
            return L10n.t("Local / ส่วนตัว 100%", "Local / Private")
        case .balanced:
            return L10n.t("สมดุล (แนะนำ)", "Balanced")
        case .fastest:
            return L10n.t("เร็วที่สุด ⚡", "Fastest ⚡")
        }
    }

    var badgeText: String {
        switch self {
        case .localPrivate:
            return L10n.t("ออฟไลน์", "On-Device")
        case .balanced:
            return L10n.t("แนะนำ", "Recommended")
        case .fastest:
            return L10n.t("ความหน่วงต่ำ", "Low Latency")
        }
    }

    var subtitle: String {
        switch self {
        case .localPrivate:
            return L10n.t(
                "ประมวลผลบนเครื่องทั้งหมดด้วย OpenThai / Apple Speech, Ollama และ Apple Vision OCR",
                "Keeps everything on-device with OpenThai / Apple Speech ASR, local OpenThai LLM, and Apple Vision OCR."
            )
        case .balanced:
            return L10n.t(
                "ผสมผสานความแม่นยำและความเร็ว: ASR อัตโนมัติ, Slide OCR อัตโนมัติ และ AI เกลาข้อความสมดุล",
                "Everyday mix: Auto ASR, Auto Slide OCR, and balanced AI polish with your configured LLM."
            )
        case .fastest:
            return L10n.t(
                "เน้นความไวสูงสุด: OpenThai Streaming 80ms, Fast Polish และ Apple Vision OCR ทันที",
                "Lowest latency: 80 ms OpenThai Streaming ASR, Fast Polish, and instant Apple Vision OCR."
            )
        }
    }

    var summaryChips: [String] {
        switch self {
        case .localPrivate:
            return [
                L10n.t("LLM: OpenThai Local", "LLM: OpenThai Local"),
                L10n.t("ASR: Auto (บนเครื่อง)", "ASR: Auto (On-Device)"),
                L10n.t("OCR: Apple Vision", "OCR: Apple Vision")
            ]
        case .balanced:
            return [
                L10n.t("LLM: Cloud / CLI", "LLM: Cloud / CLI"),
                L10n.t("ASR: Auto (560ms)", "ASR: Auto (560ms)"),
                L10n.t("OCR: Auto", "OCR: Auto")
            ]
        case .fastest:
            return [
                L10n.t("LLM: Fast Polish ⚡", "LLM: Fast Polish ⚡"),
                L10n.t("ASR: Streaming 80ms", "ASR: Streaming 80ms"),
                L10n.t("OCR: Apple Vision", "OCR: Apple Vision")
            ]
        }
    }

    var icon: String {
        switch self {
        case .localPrivate: return "lock.shield.fill"
        case .balanced: return "sparkles"
        case .fastest: return "bolt.fill"
        }
    }

    var accentInk: Color {
        switch self {
        case .localPrivate: return WipaTheme.statusReady
        case .balanced: return WipaTheme.prismCobalt
        case .fastest: return WipaTheme.agentIcon
        }
    }

    var accentSoft: Color {
        switch self {
        case .localPrivate: return WipaTheme.statusReadySoft
        case .balanced: return WipaTheme.dictationSoft
        case .fastest: return WipaTheme.agentSoft
        }
    }

    static func matchingPreset(for settings: AppSettings) -> SimpleSettingsPreset? {
        let usesUniformDefaultRoutes = settings.quickTextRoute.useDefault
            && settings.meetingSummaryRoute.useDefault
            && settings.agentRoute.useDefault
        guard usesUniformDefaultRoutes else { return nil }

        if settings.provider == .openThai
            && settings.asrEngine == .auto
            && settings.openThaiASRLatency == .balanced560
            && settings.slideOCREngine == .appleVision
            && settings.dictationPolishSpeed == .balanced {
            return .localPrivate
        }

        if settings.provider != .onDevice
            && (settings.asrEngine == .auto || settings.asrEngine == .openThaiStreaming)
            && settings.openThaiASRLatency == .ultraFast80
            && settings.slideOCREngine == .appleVision
            && settings.dictationPolishSpeed == .fast {
            return .fastest
        }

        if settings.provider != .openThai
            && settings.provider != .onDevice
            && settings.asrEngine == .auto
            && settings.openThaiASRLatency == .balanced560
            && settings.slideOCREngine == .auto
            && settings.dictationPolishSpeed == .balanced {
            return .balanced
        }

        return nil
    }

    func apply(to draft: inout AppSettings, preferredCloudOrCLIProvider: AIProvider = .gemini) {
        let resolvedCloudOrCLI: AIProvider = (draft.provider != .openThai && draft.provider != .onDevice)
            ? draft.provider
            : preferredCloudOrCLIProvider

        switch self {
        case .localPrivate:
            draft.provider = .openThai
            draft.asrEngine = .auto
            draft.openThaiASRLatency = .balanced560
            draft.slideOCREngine = .appleVision
            draft.dictationPolishSpeed = .balanced
        case .balanced:
            draft.provider = resolvedCloudOrCLI
            draft.asrEngine = .auto
            draft.openThaiASRLatency = .balanced560
            draft.slideOCREngine = .auto
            draft.dictationPolishSpeed = .balanced
        case .fastest:
            draft.provider = draft.provider.isRealLLM ? draft.provider : preferredCloudOrCLIProvider
            draft.asrEngine = .auto
            draft.openThaiASRLatency = .ultraFast80
            draft.slideOCREngine = .appleVision
            draft.dictationPolishSpeed = .fast
        }

        draft.quickTextRoute = TaskAIRoute(useDefault: true, provider: draft.provider, modelOverride: "")
        draft.meetingSummaryRoute = TaskAIRoute(useDefault: true, provider: draft.provider, modelOverride: "")
        draft.agentRoute = TaskAIRoute(useDefault: true, provider: draft.provider, modelOverride: "")
    }
}

struct SimpleSettingsPresetView: View {
    @Binding var draft: AppSettings
    @Binding var showAdvancedRouting: Bool
    var hasUnsavedChanges: Bool
    var preferredCloudOrCLIProvider: AIProvider = .gemini
    var showAdvancedToggle: Bool = true
    var onSave: () -> Void
    var onRevert: () -> Void
    var onOpenAdvancedTab: (() -> Void)? = nil

    private var activePreset: SimpleSettingsPreset? {
        SimpleSettingsPreset.matchingPreset(for: draft)
    }

    private var hasPerTaskOverrides: Bool {
        !draft.quickTextRoute.useDefault || !draft.meetingSummaryRoute.useDefault || !draft.agentRoute.useDefault
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow

            HStack(alignment: .top, spacing: 10) {
                ForEach(SimpleSettingsPreset.allCases) { preset in
                    presetCard(preset)
                }
            }

            if hasUnsavedChanges {
                unsavedBar
            }

            if showAdvancedToggle {
                advancedToggleRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wipaCard(cornerRadius: 14, padding: 18)
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Label(
                L10n.t("ตั้งค่าด่วน (Simple Presets)", "Quick Setup Presets"),
                systemImage: "wand.and.stars"
            )
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(WipaTheme.textPrimary)

            Spacer()

            if let activePreset {
                WipaPillBadge(
                    text: activePreset.title,
                    icon: activePreset.icon,
                    ink: activePreset.accentInk,
                    tint: activePreset.accentSoft
                )
            } else {
                WipaPillBadge(
                    text: L10n.t("กำหนดเอง (Custom)", "Custom"),
                    icon: "slider.horizontal.3",
                    ink: WipaTheme.aiInk,
                    tint: WipaTheme.aiSoft
                )
            }

            if hasUnsavedChanges {
                WipaPillBadge(
                    text: L10n.t("ยังไม่บันทึก", "Unsaved"),
                    icon: "circle.fill",
                    ink: WipaTheme.agentInk,
                    tint: WipaTheme.agentSoft
                )
            }
        }
    }

    private func presetCard(_ preset: SimpleSettingsPreset) -> some View {
        let isSelected = activePreset == preset

        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                preset.apply(to: &draft, preferredCloudOrCLIProvider: preferredCloudOrCLIProvider)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: preset.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(preset.accentInk)

                    Text(preset.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(preset.accentInk)
                    }
                }

                Text(preset.badgeText)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(preset.accentInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(preset.accentSoft)
                    .clipShape(Capsule())

                Text(preset.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()
                    .opacity(0.6)

                VStack(alignment: .leading, spacing: 3) {
                    ForEach(preset.summaryChips, id: \.self) { chip in
                        Text("• \(chip)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(WipaTheme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 156, alignment: .topLeading)
            .background(isSelected ? preset.accentSoft.opacity(0.55) : WipaTheme.subtle)
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected ? preset.accentInk.opacity(0.75) : WipaTheme.borderHairline,
                        lineWidth: isSelected ? 1.4 : 0.8
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var unsavedBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(WipaTheme.agentInk)
                .font(.caption)
            Text(L10n.t(
                "เลือกพรีเซ็ตแล้ว กด \"บันทึกการตั้งค่า\" เพื่อใช้งานจริง หรือทดสอบในแท็บ AI & โมเดล",
                "Preset staged in draft. Save to apply, or test connections in AI & Models."
            ))
            .font(.caption)
            .foregroundStyle(WipaTheme.textSecondary)
            Spacer()
            Button(L10n.t("ยกเลิก", "Revert")) {
                onRevert()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(L10n.t("บันทึกการตั้งค่า", "Save Preset")) {
                onSave()
            }
            .buttonStyle(.borderedProminent)
            .tint(WipaTheme.prismCobalt)
            .controlSize(.small)
        }
        .padding(10)
        .background(WipaTheme.agentSoft.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var advancedToggleRow: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    showAdvancedRouting.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: showAdvancedRouting ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text(L10n.t(
                        "ขั้นสูง / กำหนดโมเดลแยกตามงาน (Advanced / Per-Task Routing)",
                        "Advanced / Per-Task Routing"
                    ))
                    .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(WipaTheme.textSecondary)
            }
            .buttonStyle(.plain)

            if hasPerTaskOverrides {
                WipaPillBadge(
                    text: L10n.t("ปรับแยกตามงานอยู่", "Per-Task Active"),
                    ink: WipaTheme.aiInk,
                    tint: WipaTheme.aiSoft
                )
            }

            Spacer()

            if let onOpenAdvancedTab {
                Button(L10n.t("ตั้งค่า API Key / โมเดล", "Configure Keys & Models")) {
                    onOpenAdvancedTab()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.top, 2)
    }
}
