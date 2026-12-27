import Foundation

extension AIService {
    // MARK: - 3. AI Agent: Intent Planning & Tool Selection

    func planAgentActions(
        command: String,
        meetingsContext: String,
        tasksContext: String,
        settings: AppSettings
    ) async throws -> AgentPlanningResult {
        let settings = settings.settings(for: .agent)
        let prompt = """
        You are Wipa Assistant — a helpful macOS personal work assistant.
        Understand the user's request (Thai or English) and produce a helpful reply plus concrete executable actions from the allowed tools:
        - "create_task": params { "title", "details", "dueDate", "priority" ("low"|"medium"|"high") }
        - "apple_reminder": params { "title", "notes" }
        - "calendar_event": params { "title", "dateOffsetDays" (integer string e.g. "0" today, "1" tomorrow), "hour" (0-23), "minute" (0-59), "durationMinutes" (e.g. "60"), "notes" }
        - "draft_email": params { "to", "subject", "body" }
        - "save_note": params { "filename", "content" }
        - "open_app": params { "appName" } (launch an installed macOS app directly, e.g. "Notes", "Calendar", "Reminders", "Mail", "Safari", "Finder", "System Settings")
        - "run_thclaws": params { "prompt", "botSlug", "workingDirectory", "newSession" ("true"|"false") } (delegate coding, file inspection, Word/PDF/Excel/PowerPoint creation, web search, or multi-step workspace agent tasks to thClaws CLI harness; set botSlug when the user asks to run a specific bot by name, e.g. "meeting-helper"; set newSession="true" only if user asks to start a fresh conversation; workingDirectory is optional)
        - "manage_thclaws_bot": params { "action" ("create"|"add_template"|"list"|"validate"|"run_workflow"), "slug", "workspacePath", "pattern" ("static-pipeline"|"batch-fanout"|"dynamic"), "args" } (create a new thClaws bot, add a bot from a cloud template, list bots in workspace, validate a bot, or run a bot's workflow)
        - "run_shortcut": params { "shortcutName", "input" }
        - "trigger_webhook": params { "event", "payload" }
        - "answer_only": params {}

        Context of recent meetings:
        \(meetingsContext)

        Context of current Wipa tasks:
        \(tasksContext)

        User command:
        \(command)

        Return ONLY valid JSON (no markdown fences):
        {
          "reply": "Short helpful response in the user's language",
          "actions": [
            {
              "tool": "create_task",
              "title": "Human readable action title",
              "summary": "What this action will do",
              "requiresConfirmation": false,
              "parameters": { "title": "...", "details": "...", "dueDate": "", "priority": "medium" }
            }
          ]
        }
        Set requiresConfirmation to true for external/system side effects like calendar_event, draft_email, run_shortcut, run_thclaws, manage_thclaws_bot, trigger_webhook.
        """

        return try await AIUsageContext.$current.withValue(AIUsageContext(feature: .assistant, meetingID: nil)) {
            switch effectiveProvider(settings: settings) {
            case .gemini:
                let jsonText = try await callGeminiText(prompt: prompt, settings: settings)
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .openAI:
                let jsonText = try await callOpenAIChat(
                    system: "You are Wipa AI Agent on macOS. Output strict valid JSON only.",
                    user: prompt,
                    settings: settings
                )
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .claudeAPI:
                let jsonText = try await callAnthropicMessages(
                    baseURL: "https://api.anthropic.com",
                    apiKey: settings.claudeAPIKey,
                    model: settings.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : settings.claudeAPIModel,
                    system: "You are Wipa AI Agent on macOS. Output strict valid JSON only without markdown fences.",
                    user: prompt
                )
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .openAICompatible:
                let jsonText = try await callOpenAICompatibleChat(
                    baseURL: settings.openAICompatBaseURL,
                    apiKey: settings.openAICompatAPIKey,
                    model: settings.openAICompatModel,
                    system: "You are Wipa AI Agent on macOS. Output strict valid JSON only without markdown fences.",
                    user: prompt
                )
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .anthropicCompatible:
                let jsonText = try await callAnthropicMessages(
                    baseURL: settings.anthropicCompatBaseURL,
                    apiKey: settings.anthropicCompatAPIKey,
                    model: settings.anthropicCompatModel,
                    system: "You are Wipa AI Agent on macOS. Output strict valid JSON only without markdown fences.",
                    user: prompt
                )
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .openThai:
                do {
                    let jsonText = try await callOpenThaiLLMChat(
                        system: "You are Wipa AI Agent on macOS. Output strict valid JSON only.",
                        user: prompt,
                        settings: settings
                    )
                    return parseAgentJSON(jsonText, fallbackCommand: command)
                } catch {
                    return planAgentLocally(command: command)
                }
            case .claudeCLI:
                let jsonText = try await meteredCLICall(provider: .claudeCLI, model: settings.claudeCLIModel.isEmpty ? "claude-cli" : settings.claudeCLIModel, promptChars: prompt) {
                    try await LocalCLIService.shared.runClaude(
                        system: "You are Wipa Assistant on macOS. Output strict valid JSON only without markdown fences.",
                        user: prompt,
                        settings: settings
                    )
                }
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .codexCLI:
                let jsonText = try await meteredCLICall(provider: .codexCLI, model: settings.codexCLIModel.isEmpty ? "codex-cli" : settings.codexCLIModel, promptChars: prompt) {
                    try await LocalCLIService.shared.runCodex(
                        system: "You are Wipa Assistant on macOS. Output strict valid JSON only without markdown fences.",
                        user: prompt,
                        settings: settings
                    )
                }
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .agyCLI:
                let jsonText = try await meteredCLICall(provider: .agyCLI, model: settings.agyCLIModel.isEmpty ? "agy-cli" : settings.agyCLIModel, promptChars: prompt) {
                    try await LocalCLIService.shared.runAgy(
                        system: "You are Wipa Assistant on macOS. Output strict valid JSON only without markdown fences.",
                        user: prompt,
                        settings: settings
                    )
                }
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .thClawsCLI:
                let jsonText = try await meteredCLICall(provider: .thClawsCLI, model: settings.thClawsCLIModel.isEmpty ? "thclaws-cli" : settings.thClawsCLIModel, promptChars: prompt) {
                    try await LocalCLIService.shared.runThClaws(
                        system: "You are Wipa Assistant on macOS. Output strict valid JSON only without markdown fences.",
                        user: prompt,
                        settings: settings
                    )
                }
                return parseAgentJSON(jsonText, fallbackCommand: command)
            case .onDevice:
                return planAgentLocally(command: command)
            }
        }
    }
}
