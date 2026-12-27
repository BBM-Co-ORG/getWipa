import SwiftUI

enum SimpleSettingsPreset: String, CaseIterable, Identifiable {
    case bilingualCloud = "bilingual_cloud"
    case hybridBilingual = "hybrid_bilingual"
    case balanced = "balanced"
    case localPrivate = "local_private"
    case fastest = "fastest"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bilingualCloud:
            return L10n.t("ไทย + อังกฤษ แม่นสุด", "Thai + English Best")
        case .hybridBilingual:
            return L10n.t("ไทย + อังกฤษ ประหยัด & ไว (Hybrid)", "Thai + English Hybrid")
        case .balanced:
            return L10n.t("สมดุล (ใช้ทั่วไป)", "Balanced")
        case .localPrivate:
            return L10n.t("ออฟไลน์ 100% (ส่วนตัว)", "Local / Private")
        case .fastest:
            return L10n.t("ไทยล้วน เร็วที่สุด ⚡", "Fastest Thai ⚡")
        }
    }

    var badgeText: String {
        switch self {
        case .bilingualCloud:
            return L10n.t("Cloud แม่นสุด", "Best Cloud")
        case .hybridBilingual:
            return L10n.t("คุ้มค่า • ออฟไลน์+Cloud", "Best Value")
        case .balanced:
            return L10n.t("แนะนำ", "Recommended")
        case .localPrivate:
            return L10n.t("ออฟไลน์", "On-Device")
        case .fastest:
            return L10n.t("ความหน่วงต่ำ", "Low Latency")
        }
    }

    var subtitle: String {
        switch self {
        case .bilingualCloud:
            return L10n.t(
                "พูดไทยปนอังกฤษหรืออังกฤษล้วนได้แม่นที่สุดด้วย Gemini Audio (2.5 Flash) + AI เกลาคำ",
                "Best accuracy for mixed Thai-English or English speech via Gemini Audio (2.5 Flash) + AI polish."
            )
        case .hybridBilingual:
            return L10n.t(
                "ฟังเสียงฟรีบนเครื่องด้วย Local Whisper Multilingual (ไม่ติดลูป) + เกลาคำไวด้วย Cloud/CLI LLM",
                "Free offline Local Whisper Multilingual ASR (no audio loops) paired with fast Cloud/CLI LLM polishing."
            )
        case .balanced:
            return L10n.t(
                "ใช้งานทั่วไปทุกวัน: ฟังเสียงอัตโนมัติ (ใช้ Local Whisper ถ้าติดตั้งไว้), OCR อัตโนมัติ และ AI เกลาคำสมดุล",
                "Everyday mix: Smart Auto ASR (uses Local Whisper if installed), Auto OCR, and balanced AI polish."
            )
        case .localPrivate:
            return L10n.t(
                "ประมวลผลบนเครื่องทั้งหมดด้วย Local Whisper / OpenThai / Apple Speech, Ollama และ Apple Vision OCR",
                "100% on-device privacy with Local Whisper / OpenThai / Apple Speech, local Ollama LLM, and Apple Vision OCR."
            )
        case .fastest:
            return L10n.t(
                "เน้นพูดไทยไวสุด: OpenThai Streaming 80ms, Fast Polish (คำสั้นวางทันที) และ Apple Vision OCR",
                "Lowest latency for Thai: 80 ms OpenThai Streaming, Fast Polish, and instant Apple Vision OCR."
            )
        }
    }

    var summaryChips: [String] {
        switch self {
        case .bilingualCloud:
            return [
                L10n.t("ฟังเสียง: Gemini Audio (2.5 Flash)", "ASR: Gemini Audio (2.5 Flash)"),
                L10n.t("เกลาคำ: Cloud / CLI", "LLM: Cloud / CLI"),
                L10n.t("OCR: อัตโนมัติ", "OCR: Auto")
            ]
        case .hybridBilingual:
            return [
                L10n.t("ฟังเสียง: Local Whisper (ฟรี/ออฟไลน์)", "ASR: Local Whisper (Free/Offline)"),
                L10n.t("เกลาคำ: Cloud / CLI (ไวและถูก)", "LLM: Cloud / CLI (Fast & Low Cost)"),
                L10n.t("OCR: Apple Vision", "OCR: Apple Vision")
            ]
        case .balanced:
            return [
                L10n.t("ฟังเสียง: อัตโนมัติ (Whisper/OpenThai)", "ASR: Smart Auto"),
                L10n.t("เกลาคำ: Cloud / CLI", "LLM: Cloud / CLI"),
                L10n.t("OCR: อัตโนมัติ", "OCR: Auto")
            ]
        case .localPrivate:
            return [
                L10n.t("ฟังเสียง: ออฟไลน์ (บนเครื่อง)", "ASR: Auto (On-Device)"),
                L10n.t("เกลาคำ: OpenThai Local", "LLM: OpenThai Local"),
                L10n.t("OCR: Apple Vision", "OCR: Apple Vision")
            ]
        case .fastest:
            return [
                L10n.t("ฟังเสียง: Streaming 80ms", "ASR: Streaming 80ms"),
                L10n.t("เกลาคำ: Fast Polish ⚡", "LLM: Fast Polish ⚡"),
                L10n.t("OCR: Apple Vision", "OCR: Apple Vision")
            ]
        }
    }

    var icon: String {
        switch self {
        case .bilingualCloud: return "globe"
        case .hybridBilingual: return "cpu"
        case .balanced: return "sparkles"
        case .localPrivate: return "lock.shield.fill"
        case .fastest: return "bolt.fill"
        }
    }

    var accentInk: Color {
        switch self {
        case .bilingualCloud: return WipaTheme.aiInk
        case .hybridBilingual: return WipaTheme.dictationInk
        case .balanced: return WipaTheme.prismCobalt
        case .localPrivate: return WipaTheme.statusReady
        case .fastest: return WipaTheme.agentIcon
        }
    }

    var accentSoft: Color {
        switch self {
        case .bilingualCloud: return WipaTheme.aiSoft
        case .hybridBilingual: return WipaTheme.dictationSoft
        case .balanced: return WipaTheme.dictationSoft
        case .localPrivate: return WipaTheme.statusReadySoft
        case .fastest: return WipaTheme.agentSoft
        }
    }

    static func matchingPreset(for settings: AppSettings) -> SimpleSettingsPreset? {
        let usesUniformDefaultRoutes = settings.quickTextRoute.useDefault
            && settings.meetingSummaryRoute.useDefault
            && settings.agentRoute.useDefault
        guard usesUniformDefaultRoutes else { return nil }

        if settings.provider != .openThai
            && settings.provider != .onDevice
            && settings.asrEngine == .geminiAudio
            && settings.slideOCREngine == .auto
            && settings.dictationPolishSpeed == .balanced {
            return .bilingualCloud
        }

        if settings.provider != .openThai
            && settings.provider != .onDevice
            && settings.asrEngine == .localWhisper
            && settings.slideOCREngine == .appleVision
            && settings.dictationPolishSpeed == .balanced {
            return .hybridBilingual
        }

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
        case .bilingualCloud:
            let hasGeminiKey = !draft.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            draft.provider = hasGeminiKey ? .gemini : resolvedCloudOrCLI
            draft.asrEngine = .geminiAudio
            draft.language = .auto
            if draft.geminiModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || draft.geminiModel.lowercased().contains("lite") {
                draft.geminiModel = "gemini-2.5-flash"
            }
            draft.slideOCREngine = .auto
            draft.dictationPolishSpeed = .balanced
        case .hybridBilingual:
            draft.provider = resolvedCloudOrCLI
            draft.asrEngine = .localWhisper
            draft.language = .auto
            draft.slideOCREngine = .appleVision
            draft.dictationPolishSpeed = .balanced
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
    @Environment(\.wipaIsNarrowContent) private var isCompactWindow
    @Binding var draft: AppSettings
    @Binding var showAdvancedRouting: Bool
    var hasUnsavedChanges: Bool
    var preferredCloudOrCLIProvider: AIProvider = .gemini
    var showAdvancedToggle: Bool = true
    var showSaveBar: Bool = true
    var onSave: () -> Void
    var onRevert: () -> Void
    var onSelectPreset: (() -> Void)? = nil
    var onToggleAdvanced: ((Bool) -> Void)? = nil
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

            let columns = isCompactWindow
                ? [GridItem(.flexible())]
                : [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(SimpleSettingsPreset.allCases) { preset in
                    presetCard(preset)
                }
            }

            if showSaveBar && hasUnsavedChanges {
                unsavedBar
            }

            if showAdvancedToggle {
                advancedToggleRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wipaCard(cornerRadius: 14, padding: isCompactWindow ? 14 : 18)
    }

    @ViewBuilder
    private var headerRow: some View {
        let titleLabel = Label(
            L10n.t("ตั้งค่าด่วน (Simple Presets)", "Quick Setup Presets"),
            systemImage: "wand.and.stars"
        )
        .font(.system(size: isCompactWindow ? 14.5 : 16, weight: .semibold))
        .foregroundStyle(WipaTheme.textPrimary)

        let badges = HStack(spacing: 6) {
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

        if isCompactWindow {
            VStack(alignment: .leading, spacing: 6) {
                titleLabel
                badges
            }
        } else {
            HStack(alignment: .center, spacing: 8) {
                titleLabel
                Spacer()
                badges
            }
        }
    }

    private func presetCard(_ preset: SimpleSettingsPreset) -> some View {
        let isSelected = activePreset == preset

        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                preset.apply(to: &draft, preferredCloudOrCLIProvider: preferredCloudOrCLIProvider)
                onSelectPreset?()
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
            .frame(maxWidth: .infinity, minHeight: isCompactWindow ? nil : 156, alignment: .topLeading)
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
                    onToggleAdvanced?(showAdvancedRouting)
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
