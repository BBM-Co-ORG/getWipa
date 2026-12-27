import SwiftUI

extension SettingsView {
    // MARK: - Draft Test / Save / Revert Actions

    func runAITest() {
        guard !isTestingAI else { return }
        var snapshot = draft
        snapshot.provider = editingConnectionProvider
        let sig = aiDraftSignature
        isTestingAI = true
        Task {
            let result = await AIService.shared.testProviderConnection(settings: snapshot)
            localCLI.refreshInstalledCLIs(settings: snapshot)
            if snapshot.provider == .gemini && result.success {
                fetchGeminiModelList()
            } else if snapshot.provider == .openAI && result.success {
                fetchOpenAIModelList()
            } else if snapshot.provider == .claudeAPI && result.success {
                fetchClaudeAPIModelList()
            } else if snapshot.provider == .openAICompatible && result.success {
                fetchOpenAICompatModelList()
            } else if snapshot.provider == .anthropicCompatible && result.success {
                fetchAnthropicCompatModelList()
            }
            aiTestResult = result
            aiTestedSignature = sig
            isTestingAI = false
        }
    }

    func fetchGeminiModelList() {
        guard !isFetchingGeminiModels else { return }
        let key = draft.geminiAPIKey
        isFetchingGeminiModels = true
        Task {
            let res = await AIService.shared.fetchGeminiModels(apiKey: key)
            isFetchingGeminiModels = false
            if res.ok {
                fetchedGeminiModels = res.models
                geminiModelsNote = L10n.t("ดึงรายการโมเดลจาก Gemini API แล้ว (\(res.models.count) รุ่น)", "Fetched \(res.models.count) models from Gemini API")
            } else {
                geminiModelsNote = res.error ?? L10n.t("ดึงรายการโมเดลไม่สำเร็จ", "Failed to fetch Gemini models")
            }
        }
    }

    func fetchOpenAIModelList() {
        guard !isFetchingOpenAIModels else { return }
        let key = draft.openAIAPIKey
        isFetchingOpenAIModels = true
        Task {
            let res = await AIService.shared.fetchOpenAIModels(apiKey: key)
            isFetchingOpenAIModels = false
            if res.ok {
                fetchedOpenAIModels = res.models
                openAIModelsNote = L10n.t("ดึงรายการโมเดลจาก OpenAI API แล้ว (\(res.models.count) รุ่น)", "Fetched \(res.models.count) models from OpenAI API")
            } else {
                openAIModelsNote = res.error ?? L10n.t("ดึงรายการโมเดลไม่สำเร็จ", "Failed to fetch OpenAI models")
            }
        }
    }

    func fetchClaudeAPIModelList() {
        guard !isFetchingClaudeAPIModels else { return }
        let key = draft.claudeAPIKey
        isFetchingClaudeAPIModels = true
        Task {
            let res = await AIService.shared.fetchAnthropicModels(baseURL: "https://api.anthropic.com", apiKey: key)
            isFetchingClaudeAPIModels = false
            if res.ok {
                fetchedClaudeAPIModels = res.models
                claudeAPIModelsNote = L10n.t("ดึงรายการโมเดลจาก Claude API แล้ว (\(res.models.count) รุ่น)", "Fetched \(res.models.count) models from Claude API")
            } else {
                claudeAPIModelsNote = res.error ?? L10n.t("ดึงรายการโมเดลไม่สำเร็จ", "Failed to fetch Claude models")
            }
        }
    }

    func fetchOpenAICompatModelList() {
        guard !isFetchingOpenAICompatModels else { return }
        let baseURL = draft.openAICompatBaseURL
        let key = draft.openAICompatAPIKey
        isFetchingOpenAICompatModels = true
        Task {
            let (ok, models) = await openThai.fetchOpenAICompatibleModels(baseURL: baseURL, apiKey: key)
            isFetchingOpenAICompatModels = false
            if ok && !models.isEmpty {
                fetchedOpenAICompatModels = models
                openAICompatModelsNote = L10n.t("ดึงรายการโมเดลแล้ว (\(models.count) รุ่น)", "Fetched \(models.count) models")
            } else {
                openAICompatModelsNote = L10n.t("ไม่สามารถดึงรายการโมเดลจาก Server ได้ (สามารถพิมพ์ชื่อโมเดลเองได้)", "Could not fetch model list (you can still type the model ID manually)")
            }
        }
    }

    func fetchAnthropicCompatModelList() {
        guard !isFetchingAnthropicCompatModels else { return }
        let baseURL = draft.anthropicCompatBaseURL
        let key = draft.anthropicCompatAPIKey
        isFetchingAnthropicCompatModels = true
        Task {
            let res = await AIService.shared.fetchAnthropicModels(baseURL: baseURL, apiKey: key)
            isFetchingAnthropicCompatModels = false
            if res.ok && !res.models.isEmpty {
                fetchedAnthropicCompatModels = res.models
                anthropicCompatModelsNote = L10n.t("ดึงรายการโมเดลแล้ว (\(res.models.count) รุ่น)", "Fetched \(res.models.count) models")
            } else {
                anthropicCompatModelsNote = res.error ?? L10n.t("ไม่สามารถดึงรายการโมเดลได้ (สามารถพิมพ์ชื่อโมเดลเองได้)", "Could not fetch model list (you can still type the model ID manually)")
            }
        }
    }

    func saveConnections() {
        var s = store.settings
        s.openThaiLLMBaseURL = draft.openThaiLLMBaseURL
        s.openThaiLLMModel = draft.openThaiLLMModel
        s.openThaiLLMAPIKey = draft.openThaiLLMAPIKey
        s.autoStartLocalOllama = draft.autoStartLocalOllama
        s.claudeCLIPath = draft.claudeCLIPath
        s.claudeCLIModel = draft.claudeCLIModel
        s.codexCLIPath = draft.codexCLIPath
        s.codexCLIModel = draft.codexCLIModel
        s.agyCLIPath = draft.agyCLIPath
        s.agyCLIModel = draft.agyCLIModel
        s.thClawsCLIPath = draft.thClawsCLIPath
        s.thClawsCLIModel = draft.thClawsCLIModel
        s.thClawsWorkspacePath = draft.thClawsWorkspacePath
        s.geminiAPIKey = draft.geminiAPIKey
        s.geminiModel = draft.geminiModel
        s.claudeAPIKey = draft.claudeAPIKey
        s.claudeAPIModel = draft.claudeAPIModel
        s.openAIAPIKey = draft.openAIAPIKey
        s.openAIModel = draft.openAIModel
        s.openAICompatBaseURL = draft.openAICompatBaseURL
        s.openAICompatAPIKey = draft.openAICompatAPIKey
        s.openAICompatModel = draft.openAICompatModel
        s.anthropicCompatBaseURL = draft.anthropicCompatBaseURL
        s.anthropicCompatAPIKey = draft.anthropicCompatAPIKey
        s.anthropicCompatModel = draft.anthropicCompatModel
        store.settings = s
        localCLI.refreshInstalledCLIs(settings: s)
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่าการเชื่อมต่อ LLM แล้ว", "Saved LLM Connections")
    }

    func revertConnections() {
        let s = store.settings
        draft.openThaiLLMBaseURL = s.openThaiLLMBaseURL
        draft.openThaiLLMModel = s.openThaiLLMModel
        draft.openThaiLLMAPIKey = s.openThaiLLMAPIKey
        draft.autoStartLocalOllama = s.autoStartLocalOllama
        draft.claudeCLIPath = s.claudeCLIPath
        draft.claudeCLIModel = s.claudeCLIModel
        draft.codexCLIPath = s.codexCLIPath
        draft.codexCLIModel = s.codexCLIModel
        draft.agyCLIPath = s.agyCLIPath
        draft.agyCLIModel = s.agyCLIModel
        draft.thClawsCLIPath = s.thClawsCLIPath
        draft.thClawsCLIModel = s.thClawsCLIModel
        draft.thClawsWorkspacePath = s.thClawsWorkspacePath
        draft.geminiAPIKey = s.geminiAPIKey
        draft.geminiModel = s.geminiModel
        draft.claudeAPIKey = s.claudeAPIKey
        draft.claudeAPIModel = s.claudeAPIModel
        draft.openAIAPIKey = s.openAIAPIKey
        draft.openAIModel = s.openAIModel
        draft.openAICompatBaseURL = s.openAICompatBaseURL
        draft.openAICompatAPIKey = s.openAICompatAPIKey
        draft.openAICompatModel = s.openAICompatModel
        draft.anthropicCompatBaseURL = s.anthropicCompatBaseURL
        draft.anthropicCompatAPIKey = s.anthropicCompatAPIKey
        draft.anthropicCompatModel = s.anthropicCompatModel
        aiTestResult = nil
    }

    func savePresetChanges() {
        var s = store.settings
        s.provider = draft.provider
        s.quickTextRoute = draft.quickTextRoute
        s.meetingSummaryRoute = draft.meetingSummaryRoute
        s.agentRoute = draft.agentRoute
        s.asrEngine = draft.asrEngine
        s.language = draft.language
        s.openThaiASRLatency = draft.openThaiASRLatency
        s.slideOCREngine = draft.slideOCREngine
        s.dictationPolishSpeed = draft.dictationPolishSpeed
        store.settings = s
        isPresetStaged = false
        WipaSoundService.shared.playSuccess()
        let presetLabel = SimpleSettingsPreset.matchingPreset(for: s)?.title ?? L10n.t("กำหนดเอง", "Custom")
        store.lastStatusBanner = L10n.t("บันทึกพรีเซ็ต (\(presetLabel)) แล้ว", "Saved preset (\(presetLabel))")
        Task {
            await LocalOllamaService.shared.autoStartIfNeeded(settings: s)
        }
    }

    func revertPresetChanges() {
        let s = store.settings
        draft.provider = s.provider
        draft.quickTextRoute = s.quickTextRoute
        draft.meetingSummaryRoute = s.meetingSummaryRoute
        draft.agentRoute = s.agentRoute
        draft.asrEngine = s.asrEngine
        draft.language = s.language
        draft.openThaiASRLatency = s.openThaiASRLatency
        draft.slideOCREngine = s.slideOCREngine
        draft.dictationPolishSpeed = s.dictationPolishSpeed
        isPresetStaged = false
    }

    func saveRouting() {
        var s = store.settings
        s.provider = draft.provider
        s.quickTextRoute = draft.quickTextRoute
        s.meetingSummaryRoute = draft.meetingSummaryRoute
        s.agentRoute = draft.agentRoute
        store.settings = s
        isPresetStaged = false
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่า Task Routing (\(s.provider.shortName)) แล้ว", "Saved Task Routing (\(s.provider.shortName))")
    }

    func revertRouting() {
        let s = store.settings
        draft.provider = s.provider
        draft.quickTextRoute = s.quickTextRoute
        draft.meetingSummaryRoute = s.meetingSummaryRoute
        draft.agentRoute = s.agentRoute
        isPresetStaged = false
    }

    func runASRTest() {
        guard !isTestingASR else { return }
        let snapshot = draft
        let sig = asrDraftSignature
        isTestingASR = true
        Task {
            let result = await openThai.testASREngine(settings: snapshot)
            asrTestResult = result
            asrTestedSignature = sig
            isTestingASR = false
        }
    }

    func saveASR() {
        var s = store.settings
        s.asrEngine = draft.asrEngine
        s.language = draft.language
        s.openThaiASRBaseURL = draft.openThaiASRBaseURL
        s.openThaiASRLatency = draft.openThaiASRLatency
        s.autoStartLocalASR = draft.autoStartLocalASR
        s.enableSpeakerDiarization = draft.enableSpeakerDiarization
        s.diarizationExpectedSpeakers = draft.diarizationExpectedSpeakers
        s.voiceIsolationForMeetings = draft.voiceIsolationForMeetings
        s.saveMeetingAudio = draft.saveMeetingAudio
        store.settings = s
        isPresetStaged = false
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่าเครื่องยนต์ ASR แล้ว", "Saved ASR Engine settings")
    }

    func revertASR() {
        let s = store.settings
        draft.asrEngine = s.asrEngine
        draft.language = s.language
        draft.openThaiASRBaseURL = s.openThaiASRBaseURL
        draft.openThaiASRLatency = s.openThaiASRLatency
        draft.autoStartLocalASR = s.autoStartLocalASR
        draft.enableSpeakerDiarization = s.enableSpeakerDiarization
        draft.diarizationExpectedSpeakers = s.diarizationExpectedSpeakers
        draft.voiceIsolationForMeetings = s.voiceIsolationForMeetings
        draft.saveMeetingAudio = s.saveMeetingAudio
        asrTestResult = nil
        isPresetStaged = false
    }

    func runOCRTest() {
        guard !isTestingOCR else { return }
        let snapshot = draft
        let sig = ocrDraftSignature
        isTestingOCR = true
        Task {
            let result = await slideOCR.testOCREngine(settings: snapshot)
            ocrTestResult = result
            ocrTestedSignature = sig
            isTestingOCR = false
        }
    }

    func saveOCR() {
        var s = store.settings
        s.slideOCREngine = draft.slideOCREngine
        s.slideOCRTiming = draft.slideOCRTiming
        s.openThaiOCRBaseURL = draft.openThaiOCRBaseURL
        s.openThaiOCRModel = draft.openThaiOCRModel
        s.openThaiOCRAPIKey = draft.openThaiOCRAPIKey
        store.settings = s
        isPresetStaged = false
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่า Slide OCR แล้ว", "Saved Slide OCR settings")
    }

    func revertOCR() {
        let s = store.settings
        draft.slideOCREngine = s.slideOCREngine
        draft.slideOCRTiming = s.slideOCRTiming
        draft.openThaiOCRBaseURL = s.openThaiOCRBaseURL
        draft.openThaiOCRModel = s.openThaiOCRModel
        draft.openThaiOCRAPIKey = s.openThaiOCRAPIKey
        ocrTestResult = nil
    }

    func saveAllAIModelChanges() {
        var s = store.settings
        // LLM Connections
        s.openThaiLLMBaseURL = draft.openThaiLLMBaseURL
        s.openThaiLLMModel = draft.openThaiLLMModel
        s.openThaiLLMAPIKey = draft.openThaiLLMAPIKey
        s.autoStartLocalOllama = draft.autoStartLocalOllama
        s.claudeCLIPath = draft.claudeCLIPath
        s.claudeCLIModel = draft.claudeCLIModel
        s.codexCLIPath = draft.codexCLIPath
        s.codexCLIModel = draft.codexCLIModel
        s.agyCLIPath = draft.agyCLIPath
        s.agyCLIModel = draft.agyCLIModel
        s.thClawsCLIPath = draft.thClawsCLIPath
        s.thClawsCLIModel = draft.thClawsCLIModel
        s.thClawsWorkspacePath = draft.thClawsWorkspacePath
        s.geminiAPIKey = draft.geminiAPIKey
        s.geminiModel = draft.geminiModel
        s.claudeAPIKey = draft.claudeAPIKey
        s.claudeAPIModel = draft.claudeAPIModel
        s.openAIAPIKey = draft.openAIAPIKey
        s.openAIModel = draft.openAIModel
        s.openAICompatBaseURL = draft.openAICompatBaseURL
        s.openAICompatAPIKey = draft.openAICompatAPIKey
        s.openAICompatModel = draft.openAICompatModel
        s.anthropicCompatBaseURL = draft.anthropicCompatBaseURL
        s.anthropicCompatAPIKey = draft.anthropicCompatAPIKey
        s.anthropicCompatModel = draft.anthropicCompatModel
        // LLM Active & Routing
        s.provider = draft.provider
        s.quickTextRoute = draft.quickTextRoute
        s.meetingSummaryRoute = draft.meetingSummaryRoute
        s.agentRoute = draft.agentRoute
        s.dictationPolishSpeed = draft.dictationPolishSpeed
        // ASR
        s.asrEngine = draft.asrEngine
        s.language = draft.language
        s.openThaiASRBaseURL = draft.openThaiASRBaseURL
        s.openThaiASRLatency = draft.openThaiASRLatency
        s.autoStartLocalASR = draft.autoStartLocalASR
        s.enableSpeakerDiarization = draft.enableSpeakerDiarization
        s.diarizationExpectedSpeakers = draft.diarizationExpectedSpeakers
        s.voiceIsolationForMeetings = draft.voiceIsolationForMeetings
        s.saveMeetingAudio = draft.saveMeetingAudio
        // OCR
        s.slideOCREngine = draft.slideOCREngine
        s.slideOCRTiming = draft.slideOCRTiming
        s.openThaiOCRBaseURL = draft.openThaiOCRBaseURL
        s.openThaiOCRModel = draft.openThaiOCRModel
        s.openThaiOCRAPIKey = draft.openThaiOCRAPIKey

        store.settings = s
        isPresetStaged = false
        showPresetPicker = false
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่า AI & Models แล้ว", "Saved AI & Models settings")
        Task {
            await LocalOllamaService.shared.autoStartIfNeeded(settings: s)
        }
    }

    func revertAllAIModelChanges() {
        revertConnections()
        revertRouting()
        revertASR()
        revertOCR()
        draft.dictationPolishSpeed = store.settings.dictationPolishSpeed
        isPresetStaged = false
    }

    @ViewBuilder
    func settingsPickerRow<PickerContent: View>(
        title: String,
        @ViewBuilder picker: () -> PickerContent
    ) -> some View {
        if isCompactWindow {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WipaTheme.textSecondary)
                picker()
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            picker()
        }
    }

    @ViewBuilder
    func compactResponsiveFieldRow<Field: View, Actions: View>(
        @ViewBuilder field: () -> Field,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        if isCompactWindow {
            VStack(alignment: .leading, spacing: 6) {
                field()
                HStack(spacing: 8) {
                    actions()
                    Spacer(minLength: 0)
                }
            }
        } else {
            HStack {
                field()
                actions()
            }
        }
    }

    func engineActionBar(
        testTitle: String,
        isTesting: Bool,
        hasUnsavedChanges: Bool,
        onTest: @escaping () -> Void,
        onRevert: @escaping () -> Void,
        onSave: @escaping () -> Void
    ) -> some View {
        let testButton = Button(action: onTest) {
            HStack(spacing: 6) {
                if isTesting {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "bolt.horizontal.circle.fill")
                }
                Text(isTesting ? L10n.t("กำลังทดสอบ...", "Testing...") : testTitle)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(isTesting)

        return Group {
            if isCompactWindow && hasUnsavedChanges {
                VStack(alignment: .leading, spacing: 8) {
                    testButton
                    HStack(spacing: 8) {
                        Spacer()
                        Button(L10n.t("ยกเลิก", "Revert"), action: onRevert)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(isTesting)

                        Button(action: onSave) {
                            Label(L10n.t("บันทึกการตั้งค่า", "Save Changes"), systemImage: "checkmark")
                                .lineLimit(1)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WipaTheme.prismCobalt)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(isTesting)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    testButton

                    Spacer()

                    if hasUnsavedChanges {
                        Button(L10n.t("ยกเลิก", "Revert"), action: onRevert)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(isTesting)

                        Button(action: onSave) {
                            Label(L10n.t("บันทึกการตั้งค่า", "Save Changes"), systemImage: "checkmark")
                                .lineLimit(1)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(WipaTheme.prismCobalt)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        .disabled(isTesting)
                    } else {
                        Label(L10n.t("บันทึกแล้ว", "Saved"), systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(WipaTheme.statusReady)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    func engineTestResultBanner(_ result: EngineTestResult, isStale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: result.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(result.success ? WipaTheme.statusReady : WipaTheme.statusRecording)
                    .font(.system(size: 12.5))
                Text(result.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text("\(result.latencyMs) ms")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(WipaTheme.subtle)
                    .clipShape(Capsule())
                    .fixedSize(horizontal: true, vertical: false)
            }
            if !result.detail.isEmpty {
                Text(result.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .textSelection(.enabled)
            }
            if isStale {
                Text(L10n.t("มีการแก้ไขค่าหลังการทดสอบครั้งล่าสุด — แนะนำกดทดสอบอีกครั้งก่อนบันทึก", "Values changed since last test — run Test again before saving."))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(WipaTheme.agentInk)
                    .padding(.top, 2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(result.success ? WipaTheme.statusReadySoft : WipaTheme.statusRecordingSoft)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder((result.success ? WipaTheme.statusReady : WipaTheme.statusRecording).opacity(0.32), lineWidth: 0.9)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    func settingsCard<Content: View>(
        title: String,
        icon: String,
        hasUnsavedChanges: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label(title, systemImage: icon)
                    .font(.system(size: isCompactWindow ? 14.5 : 16, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if hasUnsavedChanges {
                    WipaPillBadge(
                        text: L10n.t("ยังไม่บันทึก", "Unsaved"),
                        icon: "circle.fill",
                        ink: WipaTheme.agentInk,
                        tint: WipaTheme.agentSoft
                    )
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wipaCard(cornerRadius: 14, padding: isCompactWindow ? 14 : 18)
    }

    @ViewBuilder
    func permissionRow(title: String, granted: Bool, actionTitle: String, action: @escaping () -> Void) -> some View {
        if isCompactWindow && !granted {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(WipaTheme.agentIcon)
                        .padding(.top, 2)
                    Text(title)
                        .font(.system(size: 13))
                        .foregroundStyle(WipaTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button(actionTitle, action: action)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        } else {
            HStack(spacing: 8) {
                Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(granted ? WipaTheme.statusReady : WipaTheme.agentIcon)
                Text(title)
                    .font(.system(size: isCompactWindow ? 13 : 13.5))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                if granted {
                    WipaPillBadge(
                        text: L10n.t("อนุญาตแล้ว", "Granted"),
                        ink: WipaTheme.statusReady,
                        tint: WipaTheme.statusReadySoft
                    )
                    .fixedSize(horizontal: true, vertical: false)
                } else {
                    Button(actionTitle, action: action)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }
}
