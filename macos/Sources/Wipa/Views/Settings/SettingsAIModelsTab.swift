import SwiftUI

extension SettingsView {
    // MARK: - Tab 2: AI & Models (3 Sub-Tabs: LLM | ASR | OCR)

    var aiModelsTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            currentModeStatusPill

            livePipelineStrip

            switch store.selectedSettingsAISubTab {
            case .asr:
                asrEngineCard
            case .llm:
                VStack(alignment: .leading, spacing: 14) {
                    activeAIEngineCard
                    advancedProviderCredentialsSection
                }
            case .ocr:
                ocrEngineCard
            case .usage:
                SettingsUsageCostView()
            }
        }
        .onChange(of: draft.provider) { _, newProvider in
            if newProvider.isRealLLM {
                editingConnectionProvider = newProvider
                if AIService.shared.configurationIssue(settings: draft) != nil {
                    showProviderCredentials = true
                }
            }
            aiTestResult = nil
        }
        .onChange(of: editingConnectionProvider) { _, _ in
            aiTestResult = nil
        }
    }

    private var currentModeStatusPill: some View {
        let matched = SimpleSettingsPreset.matchingPreset(for: draft)
        let modeBadge: AnyView = {
            if let matched {
                return AnyView(WipaPillBadge(
                    text: matched.title,
                    icon: matched.icon,
                    ink: matched.accentInk,
                    tint: matched.accentSoft
                ))
            } else {
                return AnyView(WipaPillBadge(
                    text: L10n.t("กำหนดเอง (Custom)", "Custom"),
                    icon: "slider.horizontal.3",
                    ink: WipaTheme.aiInk,
                    tint: WipaTheme.aiSoft
                ))
            }
        }()

        let changeButton = Button {
            showPresetPicker = true
            store.selectedSettingsTab = .general
        } label: {
            HStack(spacing: 4) {
                Text(L10n.t("เปลี่ยนใน ทั่วไป", "Change in General"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(WipaTheme.aiInk)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)

        return Group {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.aiInk)
                        Text(L10n.t("โหมดปัจจุบัน:", "Current Mode:"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(WipaTheme.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        changeButton
                    }
                    modeBadge
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.aiInk)
                    Text(L10n.t("โหมดปัจจุบัน:", "Current Mode:"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WipaTheme.textSecondary)
                        .lineLimit(1)
                    modeBadge
                    Spacer()
                    changeButton
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(WipaTheme.subtle)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var advancedProviderCredentialsSection: some View {
        let isExpanded = showProviderCredentials || hasUnsavedConnections
        let activeNeedsSetup = draft.provider.isRealLLM && !isDraftLLMReady
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    showProviderCredentials.toggle()
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WipaTheme.aiInk)
                    Image(systemName: "key.horizontal.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.aiInk)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.t("ตั้งค่าการเชื่อมต่อ & API Keys ขั้นสูง (Provider Credentials)", "Advanced: Provider Credentials & API Keys"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WipaTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n.t("กรอก API Key, Base URL, พาธ CLI และทดสอบการเชื่อมต่อ", "Configure API keys, custom endpoints, CLI paths, and test connections"))
                            .font(.system(size: 11))
                            .foregroundStyle(WipaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    if hasUnsavedConnections {
                        WipaPillBadge(
                            text: L10n.t("ยังไม่บันทึก", "Unsaved"),
                            ink: WipaTheme.agentInk,
                            tint: WipaTheme.agentSoft
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    } else if activeNeedsSetup {
                        WipaPillBadge(
                            text: L10n.t("ต้องตั้งค่าเพิ่ม", "Needs Setup"),
                            ink: WipaTheme.agentInk,
                            tint: WipaTheme.agentSoft
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    } else {
                        WipaPillBadge(
                            text: L10n.t("พร้อมใช้งาน", "Ready"),
                            ink: WipaTheme.statusReady,
                            tint: WipaTheme.statusReady.opacity(0.14)
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .wipaCard(cornerRadius: 12, padding: 0)
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            if isExpanded {
                aiProviderCard
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    var collapsiblePresetBar: some View {
        let matched = SimpleSettingsPreset.matchingPreset(for: draft)
        let modeBadge: AnyView = {
            if let matched {
                return AnyView(WipaPillBadge(
                    text: matched.title,
                    icon: matched.icon,
                    ink: matched.accentInk,
                    tint: matched.accentSoft
                ))
            } else {
                return AnyView(WipaPillBadge(
                    text: L10n.t("กำหนดเอง (Custom)", "Custom"),
                    icon: "slider.horizontal.3",
                    ink: WipaTheme.aiInk,
                    tint: WipaTheme.aiSoft
                ))
            }
        }()

        let toggleButton = Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                showPresetPicker.toggle()
            }
        } label: {
            HStack(spacing: 5) {
                Text(showPresetPicker
                     ? L10n.t("ซ่อนโหมดด่วน", "Hide Presets")
                     : L10n.t("เปลี่ยนโหมดด่วน", "Change Preset"))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: showPresetPicker ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)

        return Group {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WipaTheme.aiInk)
                        Text(L10n.t("โหมดตั้งค่าด่วน:", "Quick Mode:"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        toggleButton
                    }
                    modeBadge
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WipaTheme.aiInk)
                    Text(L10n.t("โหมดตั้งค่าด่วน:", "Quick Mode:"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                        .lineLimit(1)
                    modeBadge
                    Spacer()
                    toggleButton
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .wipaCard(cornerRadius: 12, padding: 0)
    }

    private var livePipelineStrip: some View {
        let monthSummary = AIUsageTracker.shared.summary(for: .thisMonth)
        let usageSummaryText: String = {
            if monthSummary.totalCalls == 0 {
                return L10n.t("ยังไม่มีรายการเดือนนี้", "No calls this month")
            }
            if monthSummary.totalCostUSD > 0 {
                return "\(AIUsageTracker.shared.formatCurrency(monthSummary.totalCostUSD)) • \(monthSummary.totalCalls) \(L10n.t("ครั้ง", "calls"))"
            }
            return L10n.t("Local ฟรี • \(monthSummary.totalCalls) ครั้ง", "Local Free • \(monthSummary.totalCalls) calls")
        }()

        let asrCard = pipelineStepCard(
            stepNumber: "1",
            title: L10n.t("ฟังเสียง", "ASR"),
            icon: "waveform",
            activeSummary: activeASRSummary,
            isReady: isDraftASRReady,
            hasUnsaved: hasUnsavedASR,
            isSelected: store.selectedSettingsAISubTab == .asr
        ) {
            store.selectedSettingsAISubTab = .asr
        }

        let llmCard = pipelineStepCard(
            stepNumber: "2",
            title: L10n.t("เกลาคำ", "LLM"),
            icon: "sparkles",
            activeSummary: activeLLMSummary,
            isReady: isDraftLLMReady,
            hasUnsaved: hasUnsavedAI || draft.dictationPolishSpeed != store.settings.dictationPolishSpeed,
            isSelected: store.selectedSettingsAISubTab == .llm
        ) {
            store.selectedSettingsAISubTab = .llm
        }

        let ocrCard = pipelineStepCard(
            stepNumber: "3",
            title: L10n.t("สไลด์", "OCR"),
            icon: "doc.viewfinder",
            activeSummary: activeOCRSummary,
            isReady: isDraftOCRReady,
            hasUnsaved: hasUnsavedOCR,
            isSelected: store.selectedSettingsAISubTab == .ocr
        ) {
            store.selectedSettingsAISubTab = .ocr
        }

        let costCard = pipelineStepCard(
            stepNumber: "4",
            title: L10n.t("ค่าใช้จ่าย", "Cost"),
            icon: "chart.bar.doc.horizontal",
            activeSummary: usageSummaryText,
            isReady: true,
            hasUnsaved: false,
            isSelected: store.selectedSettingsAISubTab == .usage
        ) {
            store.selectedSettingsAISubTab = .usage
        }

        return Group {
            if isCompactWindow {
                let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                LazyVGrid(columns: columns, spacing: 8) {
                    asrCard
                    llmCard
                    ocrCard
                    costCard
                }
            } else {
                HStack(spacing: 4) {
                    asrCard
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(WipaTheme.textTertiary)
                    llmCard
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(WipaTheme.textTertiary)
                    ocrCard
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(WipaTheme.textTertiary)
                    costCard
                }
            }
        }
    }

    private func pipelineStepCard(
        stepNumber: String,
        title: String,
        icon: String,
        activeSummary: String,
        isReady: Bool,
        hasUnsaved: Bool,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? WipaTheme.aiInk : WipaTheme.textSecondary)
                    Text("\(stepNumber). \(title)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isSelected ? WipaTheme.textPrimary : WipaTheme.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if hasUnsaved {
                        Circle()
                            .fill(WipaTheme.agentIcon)
                            .frame(width: 6, height: 6)
                    }
                    Circle()
                        .fill(isReady ? WipaTheme.statusReady : Color.orange)
                        .frame(width: 7, height: 7)
                }

                Text(activeSummary)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? WipaTheme.aiSoft.opacity(0.75) : Color(nsColor: .controlBackgroundColor).opacity(0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isSelected ? WipaTheme.aiInk.opacity(0.65) : WipaTheme.borderHairline, lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    var activeASRSummary: String {
        switch draft.asrEngine {
        case .auto:
            if draft.language != .thai && openThai.whisperReady {
                return L10n.t("Auto → Local Whisper", "Auto → Local Whisper")
            }
            return openThai.serverReachable
                ? L10n.t("Auto → OpenThai 2.0", "Auto → OpenThai 2.0")
                : L10n.t("Auto → Apple Speech", "Auto → Apple Speech")
        case .openThaiStreaming:
            return "OpenThai 2.0 Streaming"
        case .localWhisper:
            return "Local Whisper (TH+EN)"
        case .appleSpeech:
            return "Apple Speech (\(draft.language.appleLocaleIdentifier))"
        case .geminiAudio:
            let m = draft.geminiModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Gemini Audio (\(m.isEmpty ? "gemini-2.5-flash" : m))"
        case .openAIWhisper:
            return "OpenAI Whisper API"
        }
    }

    var isDraftASRReady: Bool {
        switch draft.asrEngine {
        case .auto:
            return openThai.serverReachable || openThai.whisperReady || SpeechService.shared.authorizationStatus == .authorized
        case .openThaiStreaming:
            return openThai.serverReachable
        case .localWhisper:
            return openThai.whisperReady
        case .appleSpeech:
            return SpeechService.shared.authorizationStatus == .authorized
        case .geminiAudio:
            return !draft.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .openAIWhisper:
            return !draft.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var activeLLMSummary: String {
        let overrides = [!draft.quickTextRoute.useDefault, !draft.meetingSummaryRoute.useDefault, !draft.agentRoute.useDefault].filter { $0 }.count
        if overrides > 0 {
            return L10n.t("\(draft.provider.shortName) • แยก \(overrides) งาน", "\(draft.provider.shortName) • \(overrides) override(s)")
        }
        let model = draft.defaultModel(for: draft.provider)
        if !model.isEmpty {
            return "\(draft.provider.shortName) • \(model)"
        }
        return draft.provider.shortName
    }

    var isDraftLLMReady: Bool {
        if draft.provider == .openThai {
            return openThai.llmReachable
        }
        return AIService.shared.configurationIssue(settings: draft) == nil
    }

    var activeOCRSummary: String {
        switch draft.slideOCREngine {
        case .auto: return L10n.t("Auto (OpenThai / Vision)", "Auto (OpenThai / Vision)")
        case .openThaiOCR: return "OpenThai / Typhoon OCR"
        case .appleVision: return "Apple Vision (Offline)"
        case .geminiVision: return "Gemini Vision"
        case .claudeVision: return "Claude Vision"
        }
    }

    var isDraftOCRReady: Bool {
        switch draft.slideOCREngine {
        case .auto, .appleVision: return true
        case .openThaiOCR: return !draft.openThaiOCRBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .geminiVision: return !draft.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .claudeVision: return !draft.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func knownModels(for provider: AIProvider) -> [String] {
        switch provider {
        case .onDevice: return []
        case .agyCLI: return localCLI.availableAgyModels
        case .claudeCLI: return localCLI.availableClaudeModels
        case .codexCLI: return localCLI.availableCodexModels
        case .thClawsCLI: return localCLI.availableThClawsModels
        case .gemini:
            return fetchedGeminiModels.isEmpty
                ? ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-flash-latest"]
                : fetchedGeminiModels
        case .claudeAPI:
            return fetchedClaudeAPIModels.isEmpty
                ? ["claude-sonnet-4-5", "claude-haiku-4-5", "claude-opus-4-5", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"]
                : fetchedClaudeAPIModels
        case .openAI:
            return fetchedOpenAIModels.isEmpty
                ? ["gpt-4o-mini", "gpt-4.1-mini", "gpt-4o"]
                : fetchedOpenAIModels
        case .openAICompatible: return fetchedOpenAICompatModels
        case .anthropicCompatible: return fetchedAnthropicCompatModels
        case .openThai: return openThai.availableLLMModels
        }
    }

    func isConnectionReady(_ provider: AIProvider) -> Bool {
        var temp = draft
        temp.provider = provider
        return AIService.shared.configurationIssue(settings: temp) == nil
    }

    private var aiProviderCard: some View {
        settingsCard(
            title: L10n.t("2. ตั้งค่าการเชื่อมต่อ & API Keys (Provider Credentials)", "2. Provider Credentials & Endpoints (API Keys / CLI / Local)"),
            icon: "key.horizontal.fill",
            hasUnsavedChanges: hasUnsavedConnections
        ) {
            Text(L10n.t(
                "ส่วนนี้ใช้กรอก API Key, URL และชื่อโมเดลของแต่ละผู้ให้บริการ — การเลือกด้านล่างจะไม่เปลี่ยนโมเดลที่กำลังใช้งานจนกว่าจะเลือกในการ์ด \"โมเดลที่กำลังใช้งาน\" ด้านบน",
                "Configure API keys, endpoints, and default model IDs here. Selecting a provider below edits its credentials without switching your active engine above."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            settingsPickerRow(title: L10n.t("ตั้งค่าผู้ให้บริการ", "Configure Provider")) {
                Picker(L10n.t("ตั้งค่าผู้ให้บริการ", "Configure Provider"), selection: $editingConnectionProvider) {
                    ForEach(AIProvider.llmProviders) { provider in
                        HStack {
                            Text(isConnectionReady(provider) ? "● \(provider.displayName)" : "○ \(provider.displayName)")
                        }
                        .tag(provider)
                    }
                }
            }

            if editingConnectionProvider == .openThai {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle()
                            .fill(openThai.llmReachable ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(openThai.llmReachable
                             ? L10n.t("เชื่อมต่อ OpenThai / Ollama Server สำเร็จ (\(openThai.availableLLMModels.count) โมเดล)", "Connected to OpenThai / Ollama Server (\(openThai.availableLLMModels.count) models)")
                             : L10n.t("ยังไม่พบ OpenThai LLM Server ที่ URL ด้านล่าง", "OpenThai LLM Server not reachable at URL below"))
                            .font(.caption.bold())
                        Spacer()
                        Button(L10n.t("ดึงรายชื่อโมเดล", "Fetch Models")) {
                            Task {
                                let (ok, models) = await openThai.fetchOpenAICompatibleModels(
                                    baseURL: draft.openThaiLLMBaseURL,
                                    apiKey: draft.openThaiLLMAPIKey
                                )
                                openThai.llmReachable = ok
                                openThai.availableLLMModels = models
                            }
                        }
                        .controlSize(.small)
                    }

                    TextField(L10n.t("OpenAI-Compatible Base URL (Ollama: http://127.0.0.1:11434/v1 หรือ vLLM Server)", "OpenAI-Compatible Base URL (Ollama: http://127.0.0.1:11434/v1 or vLLM)"), text: $draft.openThaiLLMBaseURL)
                        .textFieldStyle(.roundedBorder)

                    compactResponsiveFieldRow {
                        TextField(L10n.t("ชื่อโมเดล (เช่น openthai2.0 หรือโมเดลใน Ollama)", "Model Name (e.g. openthai2.0)"), text: $draft.openThaiLLMModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        if !openThai.availableLLMModels.isEmpty {
                            Menu(L10n.t("เลือกจาก Server", "Pick from Server")) {
                                ForEach(openThai.availableLLMModels, id: \.self) { m in
                                    Button(m) { draft.openThaiLLMModel = m }
                                }
                            }
                            .controlSize(.small)
                        }
                    }

                    SecureField(L10n.t("API Key (เว้นว่างได้สำหรับ Local Ollama)", "API Key (optional for Local Ollama)"), text: $draft.openThaiLLMAPIKey)
                        .textFieldStyle(.roundedBorder)

                    // Local Ollama Background Lifecycle Controls (Auto + Manual)
                    if localOllama.isLocalOllamaURL(draft.openThaiLLMBaseURL) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(
                                L10n.t(
                                    "เปิด Ollama อัตโนมัติในพื้นหลังเมื่อเปิด Wipa (และปิดเมื่อออกจากแอป)",
                                    "Auto-start Ollama in background on launch (stops cleanly on Quit)"
                                ),
                                isOn: $draft.autoStartLocalOllama
                            )
                            .font(.caption)

                            HStack(spacing: 8) {
                                Circle()
                                    .fill(openThai.llmReachable ? WipaTheme.statusReady : (localOllama.isStarting ? WipaTheme.agentIcon : WipaTheme.statusRecording))
                                    .frame(width: 8, height: 8)

                                Text(
                                    localOllama.isStarting
                                        ? L10n.t("กำลังเปิด Ollama ในพื้นหลัง...", "Starting Ollama...")
                                        : (openThai.llmReachable
                                           ? (localOllama.isManagedByWipa
                                              ? L10n.t("Ollama ทำงานอยู่ (จัดการโดย Wipa)", "Ollama running (managed by Wipa)")
                                              : L10n.t("Ollama ทำงานอยู่ (ภายนอก)", "Ollama running (external)"))
                                           : (localOllama.installedBinaryPath != nil
                                              ? L10n.t("Ollama ปิดอยู่ (พร้อมเปิดทันที)", "Ollama offline (ready to start)")
                                              : L10n.t("ยังไม่พบคำสั่ง ollama บนเครื่อง", "ollama binary not installed")))
                                )
                                .font(.caption.weight(.medium))
                                .foregroundStyle(WipaTheme.textPrimary)

                                Spacer()

                                if localOllama.isStarting {
                                    ProgressView().controlSize(.small)
                                } else if openThai.llmReachable {
                                    Button(role: .destructive) {
                                        localOllama.stopOllama(forceExternal: true)
                                    } label: {
                                        Label(L10n.t("หยุด Ollama", "Stop Ollama"), systemImage: "stop.circle.fill")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                } else {
                                    Button {
                                        let snapshot = draft
                                        Task {
                                            _ = await localOllama.startOllama(settings: snapshot)
                                        }
                                    } label: {
                                        Label(L10n.t("เปิด Ollama", "Start Ollama"), systemImage: "play.circle.fill")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(WipaTheme.prismCobalt)
                                    .controlSize(.small)
                                    .disabled(localOllama.installedBinaryPath == nil)
                                }
                            }

                            if !localOllama.statusMessage.isEmpty {
                                Text(localOllama.statusMessage)
                                    .font(.caption2)
                                    .foregroundStyle(WipaTheme.textSecondary)
                            }
                        }
                        .padding(10)
                        .background(WipaTheme.subtle)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    Text(L10n.t("ไม่จำเป็นต้องฝังโมเดลไว้ใน Wipa.app — สามารถรันผ่าน Ollama บนเครื่อง หรือชี้ไปที่ Server กลาง (vLLM) เพื่อให้เครื่องเบา", "No model weights bundled in Wipa.app — run locally via Ollama or connect to a remote vLLM server."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .claudeCLI {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        let resolved = localCLI.resolveExecutable(name: "claude", customPath: draft.claudeCLIPath)
                        Circle()
                            .fill(resolved != nil ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(resolved != nil
                             ? L10n.t("พบ Claude Code CLI: \(localCLI.claudeVersion.isEmpty ? resolved! : localCLI.claudeVersion)", "Found Claude Code CLI: \(localCLI.claudeVersion.isEmpty ? resolved! : localCLI.claudeVersion)")
                             : L10n.t("ยังไม่พบคำสั่ง claude บนเครื่อง", "claude command not found on this Mac"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            localCLI.refreshInstalledCLIs(settings: draft)
                        } label: {
                            Label(L10n.t("รีเฟรชรายการโมเดล", "Refresh Models"), systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    TextField(L10n.t("พาธคำสั่ง claude (เว้นว่างเพื่อค้นหาอัตโนมัติ)", "Path to claude binary (blank = auto-detect)"), text: $draft.claudeCLIPath)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("รุ่นโมเดล (ไม่บังคับ เช่น sonnet, claude-opus-5-5 — เว้นว่างใช้ค่าเริ่มต้นของ CLI)", "Model override (optional e.g. sonnet, claude-opus-5-5 — blank = CLI default)"), text: $draft.claudeCLIModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        Menu(localCLI.availableClaudeModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(localCLI.availableClaudeModels.count))", "Pick Model (\(localCLI.availableClaudeModels.count))")) {
                            Button(L10n.t("ค่าเริ่มต้นของ CLI (เว้นว่าง)", "CLI Default (blank)")) { draft.claudeCLIModel = "" }
                            Divider()
                            Button("haiku (\(L10n.t("เร็วสุด", "Fastest")))") { draft.claudeCLIModel = "haiku" }
                            Button("sonnet (\(L10n.t("สมดุล — แนะนำ", "Balanced — Recommended")))") { draft.claudeCLIModel = "sonnet" }
                            Button("opus (\(L10n.t("ฉลาดสุด", "Most Capable")))") { draft.claudeCLIModel = "opus" }
                            Button("fable") { draft.claudeCLIModel = "fable" }
                            if !localCLI.availableClaudeModels.isEmpty {
                                Divider()
                                ForEach(localCLI.availableClaudeModels, id: \.self) { m in
                                    Button(m) { draft.claudeCLIModel = m }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    Text(L10n.t("จับคู่กับ OpenThai 2.0 ASR Streaming หรือ Apple Speech เพื่อถอดเสียง แล้วส่งให้ Claude Code CLI (`claude -p`) ช่วยเกลาคำ สรุปประชุม และวางแผนงาน", "Pairs OpenThai 2.0 Streaming ASR or Apple Speech with Claude Code CLI (`claude -p`) for polishing, meeting summaries, and planning."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .codexCLI {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        let resolved = localCLI.resolveExecutable(name: "codex", customPath: draft.codexCLIPath)
                        Circle()
                            .fill(resolved != nil ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(resolved != nil
                             ? L10n.t("พบ Codex CLI: \(localCLI.codexVersion.isEmpty ? resolved! : localCLI.codexVersion)", "Found Codex CLI: \(localCLI.codexVersion.isEmpty ? resolved! : localCLI.codexVersion)")
                             : L10n.t("ยังไม่พบคำสั่ง codex บนเครื่อง", "codex command not found on this Mac"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            localCLI.refreshInstalledCLIs(settings: draft)
                        } label: {
                            Label(L10n.t("รีเฟรชรายการโมเดล", "Refresh Models"), systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    TextField(L10n.t("พาธคำสั่ง codex (เว้นว่างเพื่อค้นหาอัตโนมัติ)", "Path to codex binary (blank = auto-detect)"), text: $draft.codexCLIPath)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("รุ่นโมเดล (เว้นว่างใช้ค่าจาก ~/.codex/config.toml หรือเลือกจากรายการ)", "Model override (blank = ~/.codex/config.toml, or pick available model)"), text: $draft.codexCLIModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        Menu(L10n.t("เลือกโมเดล", "Pick Model")) {
                            Button(L10n.t("ค่าเริ่มต้นของ CLI (เว้นว่าง)", "CLI Default (blank)")) { draft.codexCLIModel = "" }
                            if !localCLI.availableCodexModels.isEmpty {
                                Divider()
                                ForEach(localCLI.availableCodexModels, id: \.self) { m in
                                    Button(m) { draft.codexCLIModel = m }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    Text(L10n.t("จับคู่กับ OpenThai 2.0 ASR Streaming หรือ Apple Speech เพื่อถอดเสียง แล้วส่งให้ Codex CLI (`codex exec`) ช่วยเกลาคำ สรุปประชุม และวางแผนงาน", "Pairs OpenThai 2.0 Streaming ASR or Apple Speech with Codex CLI (`codex exec`) for polishing, meeting summaries, and planning."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .agyCLI {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        let resolved = localCLI.resolveExecutable(name: "agy", customPath: draft.agyCLIPath)
                        Circle()
                            .fill(resolved != nil ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(resolved != nil
                             ? L10n.t("พบ Antigravity CLI: \(localCLI.agyVersion.isEmpty ? resolved! : localCLI.agyVersion)", "Found Antigravity CLI: \(localCLI.agyVersion.isEmpty ? resolved! : localCLI.agyVersion)")
                             : L10n.t("ยังไม่พบคำสั่ง agy บนเครื่อง", "agy command not found on this Mac"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            localCLI.refreshInstalledCLIs(settings: draft)
                        } label: {
                            Label(L10n.t("รีเฟรชรายการโมเดล", "Refresh Models"), systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    TextField(L10n.t("พาธคำสั่ง agy (เว้นว่างเพื่อค้นหาอัตโนมัติ)", "Path to agy binary (blank = auto-detect)"), text: $draft.agyCLIPath)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("รุ่นโมเดล (เว้นว่างใช้ค่าเริ่มต้นของ agy หรือเลือกจากรายการ)", "Model override (blank = agy default, or pick available model)"), text: $draft.agyCLIModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        Menu(localCLI.availableAgyModels.isEmpty ? L10n.t("เลือกโมเดล", "Pick Model") : L10n.t("เลือกโมเดล (\(localCLI.availableAgyModels.count))", "Pick Model (\(localCLI.availableAgyModels.count))")) {
                            Button(L10n.t("ค่าเริ่มต้นของ CLI (เว้นว่าง)", "CLI Default (blank)")) { draft.agyCLIModel = "" }
                            if !localCLI.availableAgyModels.isEmpty {
                                Divider()
                                ForEach(localCLI.availableAgyModels, id: \.self) { m in
                                    Button(m) { draft.agyCLIModel = m }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    Text(L10n.t("ใช้ Antigravity CLI (`agy -p`) ด้วยสิทธิ์บัญชี Google (AI Pro / AI Ultra) สำหรับเกลาคำ สรุปการประชุม แปลภาษา และวางแผนงาน โดยจับคู่กับ Apple Speech หรือ OpenThai ASR สำหรับถอดเสียง", "Uses Antigravity CLI (`agy -p`) with your local Google account (AI Pro / Ultra) for polishing, meeting summaries, translation, and planning, paired with Apple Speech or OpenThai ASR for speech-to-text."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .thClawsCLI {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        let resolved = localCLI.resolveExecutable(name: "thclaws", customPath: draft.thClawsCLIPath)
                        Circle()
                            .fill(resolved != nil ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(resolved != nil
                             ? L10n.t("พบ thClaws CLI: \(localCLI.thClawsVersion.isEmpty ? resolved! : localCLI.thClawsVersion)", "Found thClaws CLI: \(localCLI.thClawsVersion.isEmpty ? resolved! : localCLI.thClawsVersion)")
                             : L10n.t("ยังไม่พบคำสั่ง thclaws บนเครื่อง", "thclaws command not found on this Mac"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            localCLI.refreshInstalledCLIs(settings: draft)
                        } label: {
                            Label(L10n.t("รีเฟรชรายการโมเดล", "Refresh Models"), systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    TextField(L10n.t("พาธคำสั่ง thclaws (เว้นว่างเพื่อค้นหาอัตโนมัติ)", "Path to thclaws binary (blank = auto-detect)"), text: $draft.thClawsCLIPath)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("รุ่นโมเดล (เช่น opencode-go/deepseek-v4.1-flash)", "Model override (e.g. opencode-go/deepseek-v4.1-flash)"), text: $draft.thClawsCLIModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        Menu(localCLI.availableThClawsModels.isEmpty ? L10n.t("เลือกโมเดล", "Pick Model") : L10n.t("เลือกโมเดล (\(localCLI.availableThClawsModels.count))", "Pick Model (\(localCLI.availableThClawsModels.count))")) {
                            Button(L10n.t("ค่าเริ่มต้นของ CLI (เว้นว่าง)", "CLI Default (blank)")) { draft.thClawsCLIModel = "" }
                            Button("opencode-go/deepseek-v4.1-flash") { draft.thClawsCLIModel = "opencode-go/deepseek-v4.1-flash" }
                            if !localCLI.availableThClawsModels.isEmpty {
                                Divider()
                                ForEach(localCLI.availableThClawsModels, id: \.self) { m in
                                    Button(m) { draft.thClawsCLIModel = m }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    TextField(L10n.t("โฟลเดอร์ Workspace เริ่มต้นสำหรับ thClaws Harness (ไม่บังคับ)", "Default Workspace folder for thClaws Harness (optional)"), text: $draft.thClawsWorkspacePath)
                        .textFieldStyle(.roundedBorder)
                    Text(L10n.t("ใช้ thClaws CLI (`thclaws -p --output-format json`) ทั้งเป็นตัวช่วยเกลาคำ/สรุปประชุม และเป็น Agent Harness 64 tools ให้ผู้ช่วยวิภาสั่งงานได้", "Uses thClaws CLI (`thclaws -p --output-format json`) for text intelligence and as a 64-tool Agent Harness for Wipa Assistant."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .gemini {
                VStack(alignment: .leading, spacing: 8) {
                    SecureField("Gemini API Key (AIza...)", text: $draft.geminiAPIKey)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("Model (เช่น gemini-2.5-flash)", "Model (e.g. gemini-2.5-flash)"), text: $draft.geminiModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        Menu(fetchedGeminiModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(fetchedGeminiModels.count))", "Pick Model (\(fetchedGeminiModels.count))")) {
                            if !fetchedGeminiModels.isEmpty {
                                ForEach(fetchedGeminiModels, id: \.self) { m in
                                    Button(m) { draft.geminiModel = m }
                                }
                                Divider()
                            }
                            Button("gemini-2.5-flash") { draft.geminiModel = "gemini-2.5-flash" }
                            Button("gemini-2.5-pro") { draft.geminiModel = "gemini-2.5-pro" }
                            Button("gemini-2.5-flash-lite") { draft.geminiModel = "gemini-2.5-flash-lite" }
                        }
                        .controlSize(.small)
                        Button {
                            fetchGeminiModelList()
                        } label: {
                            if isFetchingGeminiModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก API", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingGeminiModels || draft.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !geminiModelsNote.isEmpty {
                        Text(geminiModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedGeminiModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.caption)
                            .foregroundStyle(WipaTheme.aiInk)
                        Text(L10n.t(
                            "API Key และชื่อโมเดลนี้ใช้ร่วมกันทั้ง Gemini LLM, Gemini Audio (ASR) และ Gemini Vision (OCR) — หากใช้ Gemini Audio แนะนำรุ่น gemini-2.5-flash",
                            "This API Key and model are shared by Gemini LLM, Gemini Audio (ASR), and Gemini Vision (OCR). For Gemini Audio, gemini-2.5-flash is recommended."
                        ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(WipaTheme.aiSoft.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text(L10n.t("Gemini รองรับไฟล์เสียงภาษาไทย-อังกฤษผสมกันโดยตรง ทั้งพิมพ์เสียง, สรุปประชุม/Mind Map และผู้ช่วยวิภาในคอลเดียว", "Gemini processes mixed Thai-English audio natively for dictation, meeting summaries, Mind Maps, and Wipa Assistant."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .openAI {
                VStack(alignment: .leading, spacing: 8) {
                    SecureField("OpenAI API Key (sk-...)", text: $draft.openAIAPIKey)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("Chat Model (เช่น gpt-4o-mini)", "Chat Model (e.g. gpt-4o-mini)"), text: $draft.openAIModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        Menu(fetchedOpenAIModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(fetchedOpenAIModels.count))", "Pick Model (\(fetchedOpenAIModels.count))")) {
                            if !fetchedOpenAIModels.isEmpty {
                                ForEach(fetchedOpenAIModels, id: \.self) { m in
                                    Button(m) { draft.openAIModel = m }
                                }
                                Divider()
                            }
                            Button("gpt-4o-mini") { draft.openAIModel = "gpt-4o-mini" }
                            Button("gpt-4.1-mini") { draft.openAIModel = "gpt-4.1-mini" }
                            Button("gpt-4o") { draft.openAIModel = "gpt-4o" }
                        }
                        .controlSize(.small)
                        Button {
                            fetchOpenAIModelList()
                        } label: {
                            if isFetchingOpenAIModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก API", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingOpenAIModels || draft.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !openAIModelsNote.isEmpty {
                        Text(openAIModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedOpenAIModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                }
            } else if editingConnectionProvider == .claudeAPI {
                VStack(alignment: .leading, spacing: 8) {
                    SecureField("Anthropic Claude API Key (sk-ant-...)", text: $draft.claudeAPIKey)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("Model (เช่น claude-sonnet-4-5, claude-haiku-4-5)", "Model (e.g. claude-sonnet-4-5, claude-haiku-4-5)"), text: $draft.claudeAPIModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        Menu(fetchedClaudeAPIModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(fetchedClaudeAPIModels.count))", "Pick Model (\(fetchedClaudeAPIModels.count))")) {
                            if !fetchedClaudeAPIModels.isEmpty {
                                ForEach(fetchedClaudeAPIModels, id: \.self) { m in
                                    Button(m) { draft.claudeAPIModel = m }
                                }
                                Divider()
                            }
                            Button("claude-sonnet-4-5") { draft.claudeAPIModel = "claude-sonnet-4-5" }
                            Button("claude-haiku-4-5") { draft.claudeAPIModel = "claude-haiku-4-5" }
                            Button("claude-opus-4-5") { draft.claudeAPIModel = "claude-opus-4-5" }
                            Button("claude-3-7-sonnet-latest") { draft.claudeAPIModel = "claude-3-7-sonnet-latest" }
                            Button("claude-3-5-haiku-latest") { draft.claudeAPIModel = "claude-3-5-haiku-latest" }
                        }
                        .controlSize(.small)
                        Button {
                            fetchClaudeAPIModelList()
                        } label: {
                            if isFetchingClaudeAPIModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก API", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingClaudeAPIModels || draft.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !claudeAPIModelsNote.isEmpty {
                        Text(claudeAPIModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedClaudeAPIModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                }
            } else if editingConnectionProvider == .openAICompatible {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(L10n.t("Base URL (เช่น https://openrouter.ai/api/v1, https://api.deepseek.com/v1)", "Base URL (e.g. https://openrouter.ai/api/v1, https://api.deepseek.com/v1)"), text: $draft.openAICompatBaseURL)
                        .textFieldStyle(.roundedBorder)
                    SecureField(L10n.t("API Key (เว้นว่างได้หาก Endpoint ไม่ต้องใช้)", "API Key (optional if endpoint needs none)"), text: $draft.openAICompatAPIKey)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("Model ID (เช่น deepseek-chat, qwen-plus)", "Model ID (e.g. deepseek-chat, qwen-plus)"), text: $draft.openAICompatModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        if !fetchedOpenAICompatModels.isEmpty {
                            Menu(L10n.t("เลือกโมเดล (\(fetchedOpenAICompatModels.count))", "Pick Model (\(fetchedOpenAICompatModels.count))")) {
                                ForEach(fetchedOpenAICompatModels, id: \.self) { m in
                                    Button(m) { draft.openAICompatModel = m }
                                }
                            }
                            .controlSize(.small)
                        }
                        Button {
                            fetchOpenAICompatModelList()
                        } label: {
                            if isFetchingOpenAICompatModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก Server", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingOpenAICompatModels || draft.openAICompatBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !openAICompatModelsNote.isEmpty {
                        Text(openAICompatModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedOpenAICompatModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                    Text(L10n.t("รองรับทุกบริการที่ใช้ OpenAI Chat Completions API (/v1/chat/completions) เช่น OpenRouter, DeepSeek, Groq, Together, LiteLLM, DashScope", "Works with any OpenAI Chat Completions API (/v1/chat/completions) such as OpenRouter, DeepSeek, Groq, Together, LiteLLM, or DashScope."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .anthropicCompatible {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(L10n.t("Base URL (เช่น https://api.z.ai/api/anthropic หรือ Proxy ขององค์กร)", "Base URL (e.g. https://api.z.ai/api/anthropic or custom proxy)"), text: $draft.anthropicCompatBaseURL)
                        .textFieldStyle(.roundedBorder)
                    SecureField(L10n.t("API Key (ส่งผ่าน Header x-api-key)", "API Key (sent via x-api-key header)"), text: $draft.anthropicCompatAPIKey)
                        .textFieldStyle(.roundedBorder)
                    compactResponsiveFieldRow {
                        TextField(L10n.t("Model ID", "Model ID"), text: $draft.anthropicCompatModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        if !fetchedAnthropicCompatModels.isEmpty {
                            Menu(L10n.t("เลือกโมเดล (\(fetchedAnthropicCompatModels.count))", "Pick Model (\(fetchedAnthropicCompatModels.count))")) {
                                ForEach(fetchedAnthropicCompatModels, id: \.self) { m in
                                    Button(m) { draft.anthropicCompatModel = m }
                                }
                            }
                            .controlSize(.small)
                        }
                        Button {
                            fetchAnthropicCompatModelList()
                        } label: {
                            if isFetchingAnthropicCompatModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก Server", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingAnthropicCompatModels || draft.anthropicCompatBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !anthropicCompatModelsNote.isEmpty {
                        Text(anthropicCompatModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedAnthropicCompatModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                    Text(L10n.t("รองรับทุกบริการที่ใช้ Anthropic Messages API (/v1/messages) พร้อม Header x-api-key และ anthropic-version", "Works with any Anthropic Messages API (/v1/messages) endpoint using x-api-key and anthropic-version headers."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let result = aiTestResult {
                engineTestResultBanner(result, isStale: aiTestedSignature != aiDraftSignature)
            }

            engineActionBar(
                testTitle: L10n.t("ทดสอบ \(editingConnectionProvider.shortName)", "Test \(editingConnectionProvider.shortName)"),
                isTesting: isTestingAI,
                hasUnsavedChanges: hasUnsavedConnections,
                onTest: { runAITest() },
                onRevert: { revertConnections() },
                onSave: { saveConnections() }
            )
        }
    }

    private var activeAIEngineCard: some View {
        let overridesCount = [!draft.quickTextRoute.useDefault, !draft.meetingSummaryRoute.useDefault, !draft.agentRoute.useDefault].filter { $0 }.count
        return settingsCard(
            title: L10n.t("1. โมเดลที่กำลังใช้งาน (Active AI Engine)", "1. Active AI Engine"),
            icon: "sparkles",
            hasUnsavedChanges: hasUnsavedRouting || draft.dictationPolishSpeed != store.settings.dictationPolishSpeed
        ) {
            VStack(alignment: .leading, spacing: 10) {
                settingsPickerRow(title: L10n.t("LLM หลักที่ใช้งาน (Active Provider)", "Active LLM Provider")) {
                    Picker(L10n.t("LLM หลักที่ใช้งาน (Active Provider)", "Active LLM Provider"), selection: $draft.provider) {
                        ForEach(AIProvider.allCases) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                }

                settingsPickerRow(title: L10n.t("ความเร็วในการเกลาคำ (Dictation Polish)", "Dictation Polish Speed")) {
                    Picker(L10n.t("ความเร็วในการเกลาคำ (Dictation Polish)", "Dictation Polish Speed"), selection: $draft.dictationPolishSpeed) {
                        ForEach(DictationPolishSpeed.allCases) { speed in
                            Text(speed.displayName).tag(speed)
                        }
                    }
                }

                let anyUsingDefault = draft.quickTextRoute.useDefault || draft.meetingSummaryRoute.useDefault || draft.agentRoute.useDefault
                if draft.provider == .onDevice && anyUsingDefault {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(L10n.t(
                            "LLM หลักถูกตั้งเป็น Off — ฟีเจอร์ AI (Voice Edit, แปลภาษา, Ask Wipa) จะถูกปิดไว้ กรุณาเลือก LLM Provider ด้านบน",
                            "Active LLM is Off — AI features (Voice Edit, Translate, Ask Wipa) are disabled. Pick an LLM Provider above."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if draft.provider == .openThai && !openThai.llmReachable {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(L10n.t(
                            "เลือก OpenThai Local (Ollama) แต่เชื่อมต่อที่ \(draft.openThaiLLMBaseURL) ไม่ได้ — กรุณาเปิด Ollama (`ollama serve`) หรือสลับไปใช้ Cloud/CLI",
                            "OpenThai Local (Ollama) is active, but \(draft.openThaiLLMBaseURL) is unreachable — start Ollama (`ollama serve`) or pick a Cloud/CLI provider."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if draft.provider.isRealLLM && anyUsingDefault,
                          let issue = AIService.shared.configurationIssue(settings: draft) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(issue)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            Divider()

            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    showAdvancedRouting.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: showAdvancedRouting ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WipaTheme.aiInk)
                    Text(L10n.t("กำหนดโมเดลแยกตามงาน (Per-Task Routing)", "Per-Task Routing (Override per Workflow)"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    if overridesCount > 0 {
                        WipaPillBadge(
                            text: L10n.t("กำหนดเอง \(overridesCount) งาน", "\(overridesCount) custom"),
                            icon: "arrow.triangle.branch",
                            ink: WipaTheme.aiInk,
                            tint: WipaTheme.aiSoft
                        )
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showAdvancedRouting {
                VStack(alignment: .leading, spacing: 10) {
                    Divider()
                    taskRouteRow(task: .quickText, route: $draft.quickTextRoute)
                    Divider()
                    taskRouteRow(task: .meetingSummary, route: $draft.meetingSummaryRoute)
                    Divider()
                    taskRouteRow(task: .agent, route: $draft.agentRoute)
                }
            }
        }
    }

    @ViewBuilder
    private func taskRouteRow(task: AITaskType, route: Binding<TaskAIRoute>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(.callout.weight(.semibold))
                    Text(task.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(L10n.t("ใช้ค่า Default", "Use Default"), isOn: route.useDefault)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            if !route.wrappedValue.useDefault {
                let providerPicker = Picker(L10n.t("Provider", "Provider"), selection: route.provider) {
                    ForEach(task.allowedProviders) { p in
                        Text(p.shortName).tag(p)
                    }
                }
                .labelsHidden()

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 6) {
                        providerPicker
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if route.wrappedValue.provider.isRealLLM {
                            HStack(spacing: 8) {
                                let defaultM = draft.defaultModel(for: route.wrappedValue.provider)
                                TextField(
                                    defaultM.isEmpty
                                        ? L10n.t("รุ่นโมเดล (เว้นว่าง = ค่าหลักของ Provider)", "Model override (blank = provider default)")
                                        : L10n.t("เว้นว่าง = \(defaultM)", "Blank = \(defaultM)"),
                                    text: route.modelOverride
                                )
                                .textFieldStyle(.roundedBorder)

                                let suggestions = knownModels(for: route.wrappedValue.provider)
                                if !suggestions.isEmpty {
                                    Menu(L10n.t("เลือก", "Pick")) {
                                        Button(L10n.t("ใช้ค่าหลักของ Provider (เว้นว่าง)", "Provider Default (blank)")) {
                                            route.wrappedValue.modelOverride = ""
                                        }
                                        Divider()
                                        ForEach(suggestions, id: \.self) { m in
                                            Button(m) { route.wrappedValue.modelOverride = m }
                                        }
                                    }
                                    .controlSize(.small)
                                }
                            }
                        } else {
                            Text(L10n.t("ทำงานแบบพื้นฐานบนเครื่อง (ไม่ส่งเข้า LLM)", "Basic local processing only (no LLM call)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        providerPicker
                            .frame(width: 175)

                        if route.wrappedValue.provider.isRealLLM {
                            let defaultM = draft.defaultModel(for: route.wrappedValue.provider)
                            TextField(
                                defaultM.isEmpty
                                    ? L10n.t("รุ่นโมเดล (เว้นว่าง = ค่าหลักของ Provider)", "Model override (blank = provider default)")
                                    : L10n.t("เว้นว่าง = \(defaultM)", "Blank = \(defaultM)"),
                                text: route.modelOverride
                            )
                            .textFieldStyle(.roundedBorder)

                            let suggestions = knownModels(for: route.wrappedValue.provider)
                            if !suggestions.isEmpty {
                                Menu(L10n.t("เลือก", "Pick")) {
                                    Button(L10n.t("ใช้ค่าหลักของ Provider (เว้นว่าง)", "Provider Default (blank)")) {
                                        route.wrappedValue.modelOverride = ""
                                    }
                                    Divider()
                                    ForEach(suggestions, id: \.self) { m in
                                        Button(m) { route.wrappedValue.modelOverride = m }
                                    }
                                }
                                .controlSize(.small)
                            }
                        } else {
                            Text(L10n.t("ทำงานแบบพื้นฐานบนเครื่อง (ไม่ส่งเข้า LLM)", "Basic local processing only (no LLM call)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if route.wrappedValue.provider.isRealLLM {
                    var checkSettings = draft
                    let _ = { checkSettings.provider = route.wrappedValue.provider }()
                    if let routeIssue = AIService.shared.configurationIssue(settings: checkSettings) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.orange)
                                .font(.caption)
                            Text(routeIssue)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }
}
