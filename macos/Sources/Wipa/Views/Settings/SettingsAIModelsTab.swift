import SwiftUI

extension SettingsView {
    // MARK: - Tab 2: AI & Models (3 Sub-Tabs: LLM | ASR | OCR)

    var aiModelsTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            SimpleSettingsPresetView(
                draft: $draft,
                showAdvancedRouting: $showAdvancedRouting,
                hasUnsavedChanges: hasUnsavedPreset,
                preferredCloudOrCLIProvider: preferredPresetCloudProvider,
                showAdvancedToggle: true,
                onSave: savePresetChanges,
                onRevert: revertPresetChanges
            )

            Picker("", selection: $store.selectedSettingsAISubTab) {
                Text(hasUnsavedAI ? "\(SettingsAISubTab.llm.title) •" : SettingsAISubTab.llm.title)
                    .tag(SettingsAISubTab.llm)
                Text(hasUnsavedASR ? "\(SettingsAISubTab.asr.title) •" : SettingsAISubTab.asr.title)
                    .tag(SettingsAISubTab.asr)
                Text(hasUnsavedOCR ? "\(SettingsAISubTab.ocr.title) •" : SettingsAISubTab.ocr.title)
                    .tag(SettingsAISubTab.ocr)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch store.selectedSettingsAISubTab {
            case .llm:
                VStack(alignment: .leading, spacing: 14) {
                    aiProviderCard
                    if showAdvancedRouting {
                        taskRoutingCard
                    }
                }
            case .asr:
                asrEngineCard
            case .ocr:
                ocrEngineCard
            }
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
            title: L10n.t("1. การเชื่อมต่อ LLM (Connections — CLI / API Key / Endpoint)", "1. LLM Connections (CLI / API Keys / Custom Endpoints)"),
            icon: "network",
            hasUnsavedChanges: hasUnsavedConnections
        ) {
            Picker(L10n.t("ตั้งค่าการเชื่อมต่อ", "Configure Connection"), selection: $editingConnectionProvider) {
                ForEach(AIProvider.llmProviders) { provider in
                    HStack {
                        Text(isConnectionReady(provider) ? "● \(provider.displayName)" : "○ \(provider.displayName)")
                    }
                    .tag(provider)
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

                    HStack {
                        TextField(L10n.t("ชื่อโมเดล (เช่น openthai2.0 หรือโมเดลใน Ollama)", "Model Name (e.g. openthai2.0)"), text: $draft.openThaiLLMModel)
                            .textFieldStyle(.roundedBorder)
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
                    HStack {
                        TextField(L10n.t("รุ่นโมเดล (ไม่บังคับ เช่น sonnet, claude-opus-5-5 — เว้นว่างใช้ค่าเริ่มต้นของ CLI)", "Model override (optional e.g. sonnet, claude-opus-5-5 — blank = CLI default)"), text: $draft.claudeCLIModel)
                            .textFieldStyle(.roundedBorder)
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
                    HStack {
                        TextField(L10n.t("รุ่นโมเดล (เว้นว่างใช้ค่าจาก ~/.codex/config.toml หรือเลือกจากรายการ)", "Model override (blank = ~/.codex/config.toml, or pick available model)"), text: $draft.codexCLIModel)
                            .textFieldStyle(.roundedBorder)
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
                    HStack {
                        TextField(L10n.t("รุ่นโมเดล (เว้นว่างใช้ค่าเริ่มต้นของ agy หรือเลือกจากรายการ)", "Model override (blank = agy default, or pick available model)"), text: $draft.agyCLIModel)
                            .textFieldStyle(.roundedBorder)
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
                    HStack {
                        TextField(L10n.t("รุ่นโมเดล (เช่น opencode-go/deepseek-v4.1-flash)", "Model override (e.g. opencode-go/deepseek-v4.1-flash)"), text: $draft.thClawsCLIModel)
                            .textFieldStyle(.roundedBorder)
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
                    HStack {
                        TextField(L10n.t("Model (เช่น gemini-2.5-flash)", "Model (e.g. gemini-2.5-flash)"), text: $draft.geminiModel)
                            .textFieldStyle(.roundedBorder)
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
                    Text(L10n.t("Gemini รองรับไฟล์เสียงภาษาไทย-อังกฤษผสมกันโดยตรง ทั้งพิมพ์เสียง, สรุปประชุม/Mind Map และผู้ช่วยวิภาในคอลเดียว", "Gemini processes mixed Thai-English audio natively for dictation, meeting summaries, Mind Maps, and Wipa Assistant."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .openAI {
                VStack(alignment: .leading, spacing: 8) {
                    SecureField("OpenAI API Key (sk-...)", text: $draft.openAIAPIKey)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("Chat Model (เช่น gpt-4o-mini)", "Chat Model (e.g. gpt-4o-mini)"), text: $draft.openAIModel)
                            .textFieldStyle(.roundedBorder)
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
                    HStack {
                        TextField(L10n.t("Model (เช่น claude-sonnet-4-5, claude-haiku-4-5)", "Model (e.g. claude-sonnet-4-5, claude-haiku-4-5)"), text: $draft.claudeAPIModel)
                            .textFieldStyle(.roundedBorder)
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
                    HStack {
                        TextField(L10n.t("Model ID (เช่น deepseek-chat, qwen-plus)", "Model ID (e.g. deepseek-chat, qwen-plus)"), text: $draft.openAICompatModel)
                            .textFieldStyle(.roundedBorder)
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
                    HStack {
                        TextField(L10n.t("Model ID", "Model ID"), text: $draft.anthropicCompatModel)
                            .textFieldStyle(.roundedBorder)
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

    private var taskRoutingCard: some View {
        settingsCard(
            title: L10n.t("2. เลือก LLM & โมเดลแยกตามงาน (Task Routing)", "2. Task Routing — Pick Provider & Model per Task"),
            icon: "arrow.triangle.branch",
            hasUnsavedChanges: hasUnsavedRouting
        ) {
            VStack(alignment: .leading, spacing: 6) {
                Picker(L10n.t("LLM หลัก (Default)", "Default LLM"), selection: $draft.provider) {
                    ForEach(AIProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                Text(L10n.t("ใช้สำหรับงานที่เปิด \"ใช้ค่า Default\" (การถอดเสียง ASR แยกตั้งค่าอิสระในแท็บ ASR — Apple Speech ไม่ใช่ LLM)", "Used by tasks set to \"Use Default\". Speech-to-text (ASR) is configured separately in the ASR tab — Apple Speech is not an LLM."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                let anyUsingDefault = draft.quickTextRoute.useDefault || draft.meetingSummaryRoute.useDefault || draft.agentRoute.useDefault
                if draft.provider == .onDevice && anyUsingDefault {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(L10n.t(
                            "Default LLM ถูกตั้งเป็น Off — งานที่เปิด \"ใช้ค่า Default\" จะใช้งานฟีเจอร์ AI ไม่ได้ (เช่น Voice Edit, แปลภาษา, Ask Wipa และผู้ช่วยวิภาจะถูกปิดเป็นสีเทา) กรุณาเลือก LLM Provider ด้านบนหรือกำหนดแยกแต่ละงาน",
                            "Default LLM is Off — tasks using \"Use Default\" will have AI features disabled (Voice Edit, Translate, Ask Wipa, and Wipa Assistant will be greyed out). Pick an LLM Provider above or override each task."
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

            taskRouteRow(task: .quickText, route: $draft.quickTextRoute)
            Divider()
            taskRouteRow(task: .meetingSummary, route: $draft.meetingSummaryRoute)
            Divider()
            taskRouteRow(task: .agent, route: $draft.agentRoute)

            if hasUnsavedRouting {
                Divider()
                HStack {
                    Spacer()
                    Button(L10n.t("ยกเลิก", "Revert")) { revertRouting() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(L10n.t("บันทึก Task Routing", "Save Task Routing")) { saveRouting() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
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
                HStack(spacing: 8) {
                    Picker(L10n.t("Provider", "Provider"), selection: route.provider) {
                        ForEach(task.allowedProviders) { p in
                            Text(p.shortName).tag(p)
                        }
                    }
                    .labelsHidden()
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
