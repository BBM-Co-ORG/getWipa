import SwiftUI

struct SettingsView: View {
    @Environment(\.wipaIsNarrowContent) var isCompactWindow
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var hotkeys = HotkeyAndPasteService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localOllama = LocalOllamaService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var slideOCR = SlideOCRService.shared
    @ObservedObject var logger = WipaLogger.shared
    @ObservedObject var mcpServer = WipaMCPServerService.shared

    // Draft-before-save state for AI Provider, ASR Engine, and Slide OCR Engine
    @State var draft: AppSettings = WipaStore.shared.settings
    @State var mcpConfigCopied: Bool = false
    @State var mcpPromptCopied: Bool = false
    @State var isTestingAI: Bool = false
    @State var aiTestResult: EngineTestResult? = nil
    @State var aiTestedSignature: String = ""
    @State var isTestingASR: Bool = false
    @State var asrTestResult: EngineTestResult? = nil
    @State var asrTestedSignature: String = ""
    @State var isTestingOCR: Bool = false
    @State var ocrTestResult: EngineTestResult? = nil
    @State var ocrTestedSignature: String = ""
    @State var fetchedGeminiModels: [String] = []
    @State var isFetchingGeminiModels: Bool = false
    @State var geminiModelsNote: String = ""
    @State var fetchedOpenAIModels: [String] = []
    @State var isFetchingOpenAIModels: Bool = false
    @State var openAIModelsNote: String = ""
    @State var fetchedClaudeAPIModels: [String] = []
    @State var isFetchingClaudeAPIModels: Bool = false
    @State var claudeAPIModelsNote: String = ""
    @State var fetchedOpenAICompatModels: [String] = []
    @State var isFetchingOpenAICompatModels: Bool = false
    @State var openAICompatModelsNote: String = ""
    @State var fetchedAnthropicCompatModels: [String] = []
    @State var isFetchingAnthropicCompatModels: Bool = false
    @State var anthropicCompatModelsNote: String = ""
    @State var isFetchingOCRModels: Bool = false
    @State var editingConnectionProvider: AIProvider = .agyCLI
    @State var showAdvancedRouting: Bool = false
    @State var showProviderCredentials: Bool = false
    @State var isPresetStaged: Bool = false
    @State var showPresetPicker: Bool = false
    @State var pendingDeleteASRModel: LocalASRModelKind? = nil

    var aiDraftSignature: String {
        [
            draft.provider.rawValue,
            editingConnectionProvider.rawValue,
            draft.openThaiLLMBaseURL, draft.openThaiLLMModel, draft.openThaiLLMAPIKey, "\(draft.autoStartLocalOllama)",
            draft.claudeCLIPath, draft.claudeCLIModel,
            draft.codexCLIPath, draft.codexCLIModel,
            draft.agyCLIPath, draft.agyCLIModel,
            draft.thClawsCLIPath, draft.thClawsCLIModel, draft.thClawsWorkspacePath,
            draft.geminiAPIKey, draft.geminiModel,
            draft.claudeAPIKey, draft.claudeAPIModel,
            draft.openAIAPIKey, draft.openAIModel,
            draft.openAICompatBaseURL, draft.openAICompatAPIKey, draft.openAICompatModel,
            draft.anthropicCompatBaseURL, draft.anthropicCompatAPIKey, draft.anthropicCompatModel,
            "\(draft.quickTextRoute.useDefault):\(draft.quickTextRoute.provider.rawValue):\(draft.quickTextRoute.modelOverride)",
            "\(draft.meetingSummaryRoute.useDefault):\(draft.meetingSummaryRoute.provider.rawValue):\(draft.meetingSummaryRoute.modelOverride)",
            "\(draft.agentRoute.useDefault):\(draft.agentRoute.provider.rawValue):\(draft.agentRoute.modelOverride)"
        ].joined(separator: "|")
    }

    var asrDraftSignature: String {
        [
            draft.asrEngine.rawValue,
            draft.language.rawValue,
            draft.openThaiASRBaseURL,
            draft.openThaiASRLatency.rawValue,
            "\(draft.autoStartLocalASR)",
            "\(draft.enableSpeakerDiarization)",
            "\(draft.diarizationExpectedSpeakers)"
        ].joined(separator: "|")
    }

    var ocrDraftSignature: String {
        [
            draft.slideOCREngine.rawValue,
            draft.openThaiOCRBaseURL,
            draft.openThaiOCRModel,
            draft.openThaiOCRAPIKey
        ].joined(separator: "|")
    }

    var hasUnsavedConnections: Bool {
        let s = store.settings
        return draft.openThaiLLMBaseURL != s.openThaiLLMBaseURL
            || draft.openThaiLLMModel != s.openThaiLLMModel
            || draft.openThaiLLMAPIKey != s.openThaiLLMAPIKey
            || draft.autoStartLocalOllama != s.autoStartLocalOllama
            || draft.claudeCLIPath != s.claudeCLIPath
            || draft.claudeCLIModel != s.claudeCLIModel
            || draft.codexCLIPath != s.codexCLIPath
            || draft.codexCLIModel != s.codexCLIModel
            || draft.agyCLIPath != s.agyCLIPath
            || draft.agyCLIModel != s.agyCLIModel
            || draft.thClawsCLIPath != s.thClawsCLIPath
            || draft.thClawsCLIModel != s.thClawsCLIModel
            || draft.thClawsWorkspacePath != s.thClawsWorkspacePath
            || draft.geminiAPIKey != s.geminiAPIKey
            || draft.geminiModel != s.geminiModel
            || draft.claudeAPIKey != s.claudeAPIKey
            || draft.claudeAPIModel != s.claudeAPIModel
            || draft.openAIAPIKey != s.openAIAPIKey
            || draft.openAIModel != s.openAIModel
            || draft.openAICompatBaseURL != s.openAICompatBaseURL
            || draft.openAICompatAPIKey != s.openAICompatAPIKey
            || draft.openAICompatModel != s.openAICompatModel
            || draft.anthropicCompatBaseURL != s.anthropicCompatBaseURL
            || draft.anthropicCompatAPIKey != s.anthropicCompatAPIKey
            || draft.anthropicCompatModel != s.anthropicCompatModel
    }

    var hasUnsavedRouting: Bool {
        let s = store.settings
        return draft.provider != s.provider
            || draft.quickTextRoute != s.quickTextRoute
            || draft.meetingSummaryRoute != s.meetingSummaryRoute
            || draft.agentRoute != s.agentRoute
    }

    var hasUnsavedAI: Bool {
        hasUnsavedConnections || hasUnsavedRouting
    }

    var hasUnsavedASR: Bool {
        let s = store.settings
        return draft.asrEngine != s.asrEngine
            || draft.language != s.language
            || draft.openThaiASRBaseURL != s.openThaiASRBaseURL
            || draft.openThaiASRLatency != s.openThaiASRLatency
            || draft.autoStartLocalASR != s.autoStartLocalASR
            || draft.enableSpeakerDiarization != s.enableSpeakerDiarization
            || draft.diarizationExpectedSpeakers != s.diarizationExpectedSpeakers
            || draft.voiceIsolationForMeetings != s.voiceIsolationForMeetings
            || draft.saveMeetingAudio != s.saveMeetingAudio
    }

    var hasUnsavedOCR: Bool {
        let s = store.settings
        return draft.slideOCREngine != s.slideOCREngine
            || draft.slideOCRTiming != s.slideOCRTiming
            || draft.openThaiOCRBaseURL != s.openThaiOCRBaseURL
            || draft.openThaiOCRModel != s.openThaiOCRModel
            || draft.openThaiOCRAPIKey != s.openThaiOCRAPIKey
    }

    var hasUnsavedPreset: Bool {
        let s = store.settings
        return draft.provider != s.provider
            || draft.quickTextRoute != s.quickTextRoute
            || draft.meetingSummaryRoute != s.meetingSummaryRoute
            || draft.agentRoute != s.agentRoute
            || draft.asrEngine != s.asrEngine
            || draft.openThaiASRLatency != s.openThaiASRLatency
            || draft.slideOCREngine != s.slideOCREngine
            || draft.dictationPolishSpeed != s.dictationPolishSpeed
    }

    var preferredPresetCloudProvider: AIProvider {
        let candidates: [AIProvider] = [.gemini, .agyCLI, .claudeCLI, .codexCLI, .thClawsCLI, .claudeAPI, .openAI]
        return candidates.first(where: { isConnectionReady($0) }) ?? .gemini
    }

    var hasAnyUnsavedAIModelChanges: Bool {
        hasUnsavedAI || hasUnsavedASR || hasUnsavedOCR || hasUnsavedPreset
    }

    var unsavedAIModelSectionNames: [String] {
        var sections: [String] = []
        if hasUnsavedASR { sections.append(L10n.t("ฟังเสียง (ASR)", "Speech (ASR)")) }
        if hasUnsavedAI || draft.dictationPolishSpeed != store.settings.dictationPolishSpeed {
            sections.append(L10n.t("เกลาคำ (LLM)", "AI (LLM)"))
        }
        if hasUnsavedOCR { sections.append(L10n.t("สไลด์ (OCR)", "Slide OCR")) }
        return sections
    }

    private var aiTabNeedsAttention: Bool {
        hasUnsavedAI || hasUnsavedASR || hasUnsavedOCR
            || WipaReadinessService.shared.aiConfigIssue != nil
            || (store.settings.asrEngine == .openThaiStreaming && !openThai.serverReachable)
            || (store.settings.asrEngine == .localWhisper && !openThai.whisperReady)
    }

    private var permissionsTabNeedsAttention: Bool {
        !recorder.microphoneAuthorized
            || !systemCapture.isScreenCaptureAuthorized
            || !hotkeys.isHotkeyRegistered
    }

    var body: some View {
        VStack(spacing: 0) {
            // Sticky Header + 5-Tab Bar
            VStack(alignment: .leading, spacing: isCompactWindow ? 10 : 12) {
                HStack(alignment: .center, spacing: 8) {
                    Text(L10n.t("ตั้งค่า Wipa", "Wipa Settings"))
                        .font(.system(size: isCompactWindow ? 19 : 22, weight: .semibold))
                        .kerning(-0.35)
                        .foregroundStyle(WipaTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 8)
                    Button {
                        WipaReadinessService.shared.refreshAllChecks()
                    } label: {
                        Label(
                            isCompactWindow ? L10n.t("รีเฟรช", "Refresh") : L10n.t("รีเฟรชสถานะ", "Refresh Status"),
                            systemImage: "arrow.clockwise"
                        )
                        .font(.caption)
                        .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // 6-Tab Horizontal Bar (scrollable so labels never truncate on narrower widths)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(SettingsTab.allCases) { tab in
                            settingsTabButton(tab)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
            .padding(.horizontal, isCompactWindow ? 14 : 24)
            .padding(.top, isCompactWindow ? 14 : 18)
            .padding(.bottom, isCompactWindow ? 12 : 14)

            Divider()

            // Active Tab Content (compact, fits ~1 screen!)
            ScrollView {
                VStack(alignment: .leading, spacing: isCompactWindow ? 14 : 18) {
                    switch store.selectedSettingsTab {
                    case .general:
                        generalTabContent
                    case .aiModels:
                        aiModelsTabContent
                    case .meetings:
                        meetingsSettingsTabContent
                    case .library:
                        LibraryView()
                    case .permissionsHotkeys:
                        permissionsHotkeysTabContent
                    case .integrations:
                        integrationsTabContent
                    case .diagnostics:
                        diagnosticsTabContent
                    }
                }
                .padding(isCompactWindow ? 14 : 24)
            }

            if (store.selectedSettingsTab == .aiModels || store.selectedSettingsTab == .general) && hasAnyUnsavedAIModelChanges {
                Divider()
                let names = unsavedAIModelSectionNames.joined(separator: " • ")
                let statusRow = HStack(spacing: 8) {
                    Circle()
                        .fill(WipaTheme.agentIcon)
                        .frame(width: 8, height: 8)
                    Text(L10n.t(
                        "มีการเปลี่ยนแปลงที่ยังไม่บันทึก\(names.isEmpty ? "" : " (\(names))")",
                        "Unsaved changes\(names.isEmpty ? "" : " (\(names))")"
                    ))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                let actionButtons = HStack(spacing: 8) {
                    Button(L10n.t("ยกเลิกทั้งหมด", "Revert All")) {
                        revertAllAIModelChanges()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(isCompactWindow ? .small : .regular)
                    .fixedSize(horizontal: true, vertical: false)

                    Button(L10n.t("บันทึกการตั้งค่า", "Save Changes")) {
                        saveAllAIModelChanges()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(isCompactWindow ? .small : .regular)
                    .fixedSize(horizontal: true, vertical: false)
                }

                Group {
                    if isCompactWindow {
                        VStack(alignment: .leading, spacing: 8) {
                            statusRow
                            HStack {
                                Spacer()
                                actionButtons
                            }
                        }
                    } else {
                        HStack(spacing: 12) {
                            statusRow
                            Spacer()
                            actionButtons
                        }
                    }
                }
                .padding(.horizontal, isCompactWindow ? 14 : 24)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
            }
        }
        .onAppear {
            draft = store.settings
            editingConnectionProvider = store.settings.provider.isRealLLM ? store.settings.provider : .agyCLI
            if store.settings.provider.isRealLLM && AIService.shared.configurationIssue(settings: store.settings) != nil {
                showProviderCredentials = true
            }
            localCLI.refreshInstalledCLIs(settings: store.settings)
            WipaReadinessService.shared.refreshAllChecks()
            if !store.settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && fetchedGeminiModels.isEmpty {
                fetchGeminiModelList()
            }
            if !store.settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && fetchedOpenAIModels.isEmpty {
                fetchOpenAIModelList()
            }
        }
    }

    private func settingsTabButton(_ tab: SettingsTab) -> some View {
        let isSelected = store.selectedSettingsTab == tab
        let hasBadge = (tab == .aiModels && aiTabNeedsAttention)
            || (tab == .permissionsHotkeys && permissionsTabNeedsAttention)

        return Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                store.selectedSettingsTab = tab
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.icon)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(tab.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                if hasBadge {
                    Circle()
                        .fill(WipaTheme.agentIcon)
                        .frame(width: 6, height: 6)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isSelected ? .white : WipaTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(WipaTheme.prismGradient)
                    } else {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(WipaTheme.subtle)
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

}
