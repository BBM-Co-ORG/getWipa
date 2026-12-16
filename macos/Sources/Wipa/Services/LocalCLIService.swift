import Foundation

@MainActor
final class LocalCLIService: ObservableObject {
    static let shared = LocalCLIService()

    @Published var claudePath: String?
    @Published var claudeVersion: String = ""
    @Published var availableClaudeModels: [String] = []
    @Published var codexPath: String?
    @Published var codexVersion: String = ""
    @Published var availableCodexModels: [String] = []
    @Published var agyPath: String?
    @Published var agyVersion: String = ""
    @Published var availableAgyModels: [String] = []
    @Published var thClawsPath: String?
    @Published var thClawsVersion: String = ""
    @Published var availableThClawsModels: [String] = []
    @Published var lastTestMessage: String = ""
    @Published var isTesting: Bool = false

    private init() {
        refreshInstalledCLIs()
    }

    func refreshInstalledCLIs(settings: AppSettings? = nil) {
        let customClaude = settings?.claudeCLIPath.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let customCodex = settings?.codexCLIPath.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let customAgy = settings?.agyCLIPath.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let customThClaws = settings?.thClawsCLIPath.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        claudePath = resolveExecutable(name: "claude", customPath: customClaude)
        codexPath = resolveExecutable(name: "codex", customPath: customCodex)
        agyPath = resolveExecutable(name: "agy", customPath: customAgy)
        thClawsPath = resolveExecutable(name: "thclaws", customPath: customThClaws)
        availableClaudeModels = loadCachedClaudeModels()
        availableCodexModels = loadCachedCodexModels()
        availableThClawsModels = loadCachedThClawsModels()

        Task {
            if let path = claudePath {
                let ver = await quickVersion(executable: path)
                await MainActor.run { self.claudeVersion = ver }
            } else {
                await MainActor.run { self.claudeVersion = "" }
            }

            if let path = codexPath {
                let ver = await quickVersion(executable: path)
                await MainActor.run { self.codexVersion = ver }
            } else {
                await MainActor.run { self.codexVersion = "" }
            }

            if let path = agyPath {
                let ver = await quickVersion(executable: path)
                let models = await fetchAgyModels(executable: path)
                await MainActor.run {
                    self.agyVersion = ver
                    if !models.isEmpty {
                        self.availableAgyModels = models
                    }
                }
            } else {
                await MainActor.run {
                    self.agyVersion = ""
                    self.availableAgyModels = []
                }
            }

            if let path = thClawsPath {
                let ver = await quickVersion(executable: path)
                await MainActor.run { self.thClawsVersion = ver }
            } else {
                await MainActor.run { self.thClawsVersion = "" }
            }
        }
    }

    func resolveExecutable(name: String, customPath: String) -> String? {
        let fm = FileManager.default
        if !customPath.isEmpty {
            let expanded = NSString(string: customPath).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) {
                return expanded
            }
        }

        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "\(home)/.npm-global/bin/\(name)",
            "/usr/bin/\(name)"
        ]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    private func loadCachedClaudeModels() -> [String] {
        let catalogDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/cache/model-catalog")
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: catalogDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let candidates = urls.filter { url in
            let name = url.lastPathComponent
            return (name.hasSuffix("-cc.json") || name.hasSuffix("-ccd.json")) && !name.hasSuffix(".badges.json")
        }.sorted { lhs, rhs in
            let lIsCC = lhs.lastPathComponent.hasSuffix("-cc.json")
            let rIsCC = rhs.lastPathComponent.hasSuffix("-cc.json")
            if lIsCC != rIsCC { return lIsCC }
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return lDate > rDate
        }

        guard let latestURL = candidates.first,
              let data = try? Data(contentsOf: latestURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let catalog = json["catalog"] as? [String: Any],
              let config = catalog["config"] as? [String: Any],
              let models = config["models"] as? [[String: Any]] else {
            return []
        }

        let ordered = models.sorted { lhs, rhs in
            let lMain = (lhs["section"] as? String ?? "") == "main"
            let rMain = (rhs["section"] as? String ?? "") == "main"
            return lMain && !rMain
        }
        var results: [String] = []
        for item in ordered {
            if let id = item["id"] as? String, !id.isEmpty, !results.contains(id) {
                results.append(id)
            }
        }
        return results
    }

    private func loadCachedCodexModels() -> [String] {
        let cacheURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/models_cache.json")
        guard let data = try? Data(contentsOf: cacheURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            return []
        }
        let sorted = models.sorted { lhs, rhs in
            let p1 = lhs["priority"] as? Int ?? Int.max
            let p2 = rhs["priority"] as? Int ?? Int.max
            return p1 < p2
        }
        var results: [String] = []
        for item in sorted {
            let visibility = (item["visibility"] as? String ?? "").lowercased()
            guard visibility.isEmpty || visibility == "list" else { continue }
            if let slug = (item["slug"] as? String) ?? (item["id"] as? String), !slug.isEmpty, !results.contains(slug) {
                results.append(slug)
            }
        }
        return results
    }

    private func loadCachedThClawsModels() -> [String] {
        let cacheURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/thclaws/model_catalogue.json")
        guard let data = try? Data(contentsOf: cacheURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let providers = json["providers"] as? [String: Any] else {
            return []
        }

        let preferredOrder = ["opencode-go", "deepseek", "anthropic", "gemini", "openai", "ollama", "qwen-cloud", "openrouter"]
        let sortedProviders = providers.keys.sorted { lhs, rhs in
            let lIdx = preferredOrder.firstIndex(of: lhs) ?? Int.max
            let rIdx = preferredOrder.firstIndex(of: rhs) ?? Int.max
            if lIdx != rIdx { return lIdx < rIdx }
            return lhs < rhs
        }

        var results: [String] = []
        for providerKey in sortedProviders {
            guard let pDict = providers[providerKey] as? [String: Any],
                  let models = pDict["models"] as? [String: Any] else { continue }
            for modelID in models.keys.sorted() where !modelID.isEmpty && !results.contains(modelID) {
                results.append(modelID)
            }
        }
        return results
    }

    // MARK: - Claude Code CLI (`claude -p`)

    func runClaude(system: String, user: String, settings: AppSettings) async throws -> String {
        guard let execPath = resolveExecutable(name: "claude", customPath: settings.claudeCLIPath) else {
            throw NSError(
                domain: "Wipa.ClaudeCLI",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่พบคำสั่ง claude บนเครื่อง กรุณาติดตั้ง Claude Code CLI หรือระบุพาธในหน้าตั้งค่า", "claude binary not found on this Mac. Install Claude Code CLI or set its path in Settings.")]
            )
        }

        var args = [
            "-p",
            "--output-format", "text",
            "--no-session-persistence",
            "--tools", "",
            "--system-prompt", system
        ]
        let model = settings.claudeCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty {
            args.append(contentsOf: ["--model", model])
        }

        let output = try await runProcess(executable: execPath, arguments: args, stdinText: user)
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "Wipa.ClaudeCLI", code: 2, userInfo: [NSLocalizedDescriptionKey: L10n.t("Claude CLI ไม่ได้ส่งข้อความตอบกลับ", "Claude CLI returned an empty response.")])
        }
        return trimmed
    }

    // MARK: - Codex CLI (`codex exec`)

    func runCodex(system: String, user: String, settings: AppSettings) async throws -> String {
        guard let execPath = resolveExecutable(name: "codex", customPath: settings.codexCLIPath) else {
            throw NSError(
                domain: "Wipa.CodexCLI",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่พบคำสั่ง codex บนเครื่อง กรุณาติดตั้ง Codex CLI หรือระบุพาธในหน้าตั้งค่า", "codex binary not found on this Mac. Install Codex CLI or set its path in Settings.")]
            )
        }

        let tempOut = FileManager.default.temporaryDirectory
            .appendingPathComponent("wipa-codex-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: tempOut) }

        var args = [
            "exec",
            "--skip-git-repo-check",
            "--ephemeral",
            "-s", "read-only",
            "-o", tempOut.path
        ]
        let model = settings.codexCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty {
            args.append(contentsOf: ["-m", model])
        }
        args.append("-")

        let combinedPrompt = """
        [SYSTEM INSTRUCTIONS]
        \(system)

        [USER INPUT]
        \(user)
        """

        let stdout = try await runProcess(executable: execPath, arguments: args, stdinText: combinedPrompt)

        if let fileText = try? String(contentsOf: tempOut, encoding: .utf8) {
            let trimmed = fileText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }

        let fallback = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fallback.isEmpty else {
            throw NSError(domain: "Wipa.CodexCLI", code: 2, userInfo: [NSLocalizedDescriptionKey: L10n.t("Codex CLI ไม่ได้ส่งข้อความตอบกลับ", "Codex CLI returned an empty response.")])
        }
        return fallback
    }

    // MARK: - Antigravity CLI (`agy -p`)

    private func fetchAgyModels(executable: String) async -> [String] {
        guard let output = try? await runProcess(executable: executable, arguments: ["models"], stdinText: nil) else {
            return []
        }
        var results: [String] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("Fetching") else { continue }
            let parts = line.components(separatedBy: CharacterSet.whitespaces).filter { !$0.isEmpty }
            if let modelID = parts.first, !modelID.isEmpty, !results.contains(modelID) {
                results.append(modelID)
            }
        }
        return results
    }

    func runAgy(system: String, user: String, settings: AppSettings) async throws -> String {
        guard let execPath = resolveExecutable(name: "agy", customPath: settings.agyCLIPath) else {
            throw NSError(
                domain: "Wipa.AgyCLI",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่พบคำสั่ง agy บนเครื่อง กรุณาติดตั้ง Antigravity CLI หรือระบุพาธในหน้าตั้งค่า", "agy binary not found on this Mac. Install Antigravity CLI or set its path in Settings.")]
            )
        }

        var combinedPrompt = """
        [SYSTEM INSTRUCTIONS]
        \(system)
        Do not invoke tools or read/edit workspace files. Respond directly in plain text matching the instructions above.

        [USER INPUT]
        \(user)
        """

        // Hard safety guard below macOS ARG_MAX (256 KB) & agy CLI ~180 KB prompt truncation limit
        let maxArgChars = 145_000
        if combinedPrompt.count > maxArgChars {
            combinedPrompt = String(combinedPrompt.prefix(maxArgChars)) + "\n\n[...context trimmed to fit CLI prompt limit...]"
        }

        var args = [
            "--disable-slash-commands",
            "--output-format", "text"
        ]
        let model = settings.agyCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty {
            args.append(contentsOf: ["--model", model])
        }
        args.append("-p=\(combinedPrompt)")

        let output = try await runProcess(executable: execPath, arguments: args, stdinText: nil)
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "Wipa.AgyCLI", code: 2, userInfo: [NSLocalizedDescriptionKey: L10n.t("Antigravity CLI ไม่ได้ส่งข้อความตอบกลับ", "Antigravity CLI returned an empty response.")])
        }
        return trimmed
    }

    // MARK: - thClaws CLI (`thclaws -p --output-format json`)

    func runThClaws(system: String, user: String, settings: AppSettings) async throws -> String {
        guard let execPath = resolveExecutable(name: "thclaws", customPath: settings.thClawsCLIPath) else {
            throw NSError(
                domain: "Wipa.thClawsCLI",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่พบคำสั่ง thclaws บนเครื่อง กรุณาติดตั้ง thClaws CLI หรือระบุพาธในหน้าตั้งค่า", "thclaws binary not found on this Mac. Install thClaws CLI or set its path in Settings.")]
            )
        }

        var args = [
            "-p",
            "--no-session",
            "--output-format", "json",
            "--bare",
            "--max-iterations", "1",
            "--timeout", "60",
            "--system-prompt", system,
            "--prompt-file", "-"
        ]
        let model = settings.thClawsCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !model.isEmpty {
            args.append(contentsOf: ["-m", model])
        }

        let stdout = try await runProcess(executable: execPath, arguments: args, stdinText: user)
        let parsed = try parseThClawsJSONResult(stdout)
        return parsed.result
    }

    func runThClawsHarness(
        prompt: String,
        workingDirectory: String?,
        resetSession: Bool = false,
        settings: AppSettings
    ) async throws -> (result: String, elapsedMs: Int, toolCalls: Int, sessionID: String?, resumed: Bool) {
        guard let execPath = resolveExecutable(name: "thclaws", customPath: settings.thClawsCLIPath) else {
            throw NSError(
                domain: "Wipa.thClawsCLI",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่พบคำสั่ง thclaws บนเครื่อง กรุณาติดตั้ง thClaws CLI หรือระบุพาธในหน้าตั้งค่า", "thclaws binary not found on this Mac. Install thClaws CLI or set its path in Settings.")]
            )
        }

        var workDirURL: URL? = nil
        var sessionKey = "__default__"
        if let rawDir = workingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines), !rawDir.isEmpty {
            let expanded = NSString(string: rawDir).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
                workDirURL = URL(fileURLWithPath: expanded, isDirectory: true)
                sessionKey = expanded
            }
        }

        var sessionMap = loadThClawsSessionMap()
        if resetSession {
            sessionMap.removeValue(forKey: sessionKey)
            saveThClawsSessionMap(sessionMap)
        }

        let existingSessionID = sessionMap[sessionKey]
        let model = settings.thClawsCLIModel.trimmingCharacters(in: .whitespacesAndNewlines)

        func buildArgs(resumeID: String?) -> [String] {
            var args = [
                "-p",
                "--output-format", "json",
                "--permission-mode", "auto",
                "--max-iterations", "25",
                "--timeout", "180",
                "--prompt-file", "-"
            ]
            if let resumeID, !resumeID.isEmpty {
                args.append(contentsOf: ["--resume", resumeID])
            }
            if !model.isEmpty {
                args.append(contentsOf: ["-m", model])
            }
            return args
        }

        do {
            let (stdout, stderr, exitCode) = try await runProcessRaw(
                executable: execPath,
                arguments: buildArgs(resumeID: existingSessionID),
                stdinText: prompt,
                workingDirectory: workDirURL
            )
            let parsed = try parseThClawsJSONResult(stdout, stderr: stderr, processExitCode: exitCode)
            if let sid = parsed.sessionID, !sid.isEmpty {
                sessionMap[sessionKey] = sid
                saveThClawsSessionMap(sessionMap)
            }
            return (parsed.result, parsed.elapsedMs, parsed.toolCalls, parsed.sessionID, existingSessionID != nil)
        } catch {
            // If resuming a stale/deleted session failed, retry once as a fresh session
            if existingSessionID != nil {
                sessionMap.removeValue(forKey: sessionKey)
                saveThClawsSessionMap(sessionMap)
                let (stdout, stderr, exitCode) = try await runProcessRaw(
                    executable: execPath,
                    arguments: buildArgs(resumeID: nil),
                    stdinText: prompt,
                    workingDirectory: workDirURL
                )
                let parsed = try parseThClawsJSONResult(stdout, stderr: stderr, processExitCode: exitCode)
                if let sid = parsed.sessionID, !sid.isEmpty {
                    sessionMap[sessionKey] = sid
                    saveThClawsSessionMap(sessionMap)
                }
                return (parsed.result, parsed.elapsedMs, parsed.toolCalls, parsed.sessionID, false)
            }
            throw error
        }
    }

    private func thClawsSessionMapURL() -> URL {
        WipaStore.shared.baseDirectory.appendingPathComponent("thclaws_sessions.json")
    }

    private func loadThClawsSessionMap() -> [String: String] {
        guard let data = try? Data(contentsOf: thClawsSessionMapURL()),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return [:]
        }
        return dict
    }

    private func saveThClawsSessionMap(_ map: [String: String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: map, options: [.prettyPrinted]) else { return }
        try? data.write(to: thClawsSessionMapURL(), options: .atomic)
    }

    private func parseThClawsJSONResult(
        _ stdout: String,
        stderr: String = "",
        processExitCode: Int32 = 0
    ) throws -> (result: String, elapsedMs: Int, toolCalls: Int, sessionID: String?) {
        let lines = stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for line in lines.reversed() {
            guard line.hasPrefix("{"), line.hasSuffix("}"),
                  let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            let exitCode = json["exit_code"] as? Int ?? Int(processExitCode)
            let errText = (json["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let stopReason = json["stop_reason"] as? String ?? ""
            let sessionID = (json["session_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resultText = (json["result"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let elapsedMs = json["elapsed_ms"] as? Int ?? 0
            let toolCalls = json["tool_calls"] as? Int ?? 0

            if stopReason == "max_iterations" || stopReason == "timeout" {
                let partial = resultText.isEmpty
                    ? L10n.t("ทำงานถึงขีดจำกัด (\(stopReason) • \(toolCalls) tools) — สามารถสั่งให้ทำต่อจากเดิมได้ทันที", "Reached \(stopReason) limit (\(toolCalls) tools) — send a follow-up to continue")
                    : resultText
                return (partial, elapsedMs, toolCalls, sessionID)
            }

            if exitCode != 0 || !errText.isEmpty || stopReason == "error" {
                let message = errText.isEmpty ? "thClaws failed (exit_code=\(exitCode), stop_reason=\(stopReason))" : errText
                throw NSError(domain: "Wipa.thClawsCLI", code: exitCode == 0 ? 3 : exitCode, userInfo: [
                    NSLocalizedDescriptionKey: Self.extractConciseCLIError(message)
                ])
            }

            guard !resultText.isEmpty else {
                throw NSError(domain: "Wipa.thClawsCLI", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: L10n.t("thClaws CLI ไม่ได้ส่งข้อความตอบกลับ", "thClaws CLI returned an empty response.")
                ])
            }
            return (resultText, elapsedMs, toolCalls, sessionID)
        }

        if processExitCode != 0 {
            let rawMsg = stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                : stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(domain: "Wipa.thClawsCLI", code: Int(processExitCode), userInfo: [
                NSLocalizedDescriptionKey: Self.extractConciseCLIError(rawMsg)
            ])
        }

        let fallback = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fallback.isEmpty else {
            throw NSError(domain: "Wipa.thClawsCLI", code: 2, userInfo: [
                NSLocalizedDescriptionKey: L10n.t("thClaws CLI ไม่ได้ส่งข้อความตอบกลับ", "thClaws CLI returned an empty response.")
            ])
        }
        return (fallback, 0, 0, nil)
    }

    // MARK: - thClaws Bots & Agent Lifecycle

    func resolveWorkspaceURL(_ workspacePath: String?, settings: AppSettings) -> URL {
        let candidate = [workspacePath, settings.thClawsWorkspacePath]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if let candidate {
            let expanded = NSString(string: candidate).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/WipaBots", isDirectory: true)
    }

    func resolveThClawsBotDirectory(botSlug: String, workspacePath: String?, settings: AppSettings) -> String? {
        let slug = botSlug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !slug.isEmpty else { return nil }
        let fm = FileManager.default

        let directExpanded = NSString(string: slug).expandingTildeInPath
        var isDir: ObjCBool = false
        if slug.contains("/"), fm.fileExists(atPath: directExpanded, isDirectory: &isDir), isDir.boolValue {
            return directExpanded
        }

        let workspaceURL = resolveWorkspaceURL(workspacePath, settings: settings)
        let botsDotDir = workspaceURL.appendingPathComponent(".thclaws/bots/\(slug)", isDirectory: true)
        if fm.fileExists(atPath: botsDotDir.path, isDirectory: &isDir), isDir.boolValue {
            return botsDotDir.path
        }

        let directChild = workspaceURL.appendingPathComponent(slug, isDirectory: true)
        if fm.fileExists(atPath: directChild.path, isDirectory: &isDir), isDir.boolValue {
            return directChild.path
        }

        let defaultBotsRoot = fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents/WipaBots/\(slug)", isDirectory: true)
        if fm.fileExists(atPath: defaultBotsRoot.path, isDirectory: &isDir), isDir.boolValue {
            return defaultBotsRoot.path
        }

        return nil
    }

    func manageThClawsBot(
        action: String,
        slug: String,
        workspacePath: String?,
        pattern: String?,
        workflowArgs: String?,
        settings: AppSettings
    ) async throws -> String {
        guard let execPath = resolveExecutable(name: "thclaws", customPath: settings.thClawsCLIPath) else {
            throw NSError(
                domain: "Wipa.thClawsCLI",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่พบคำสั่ง thclaws บนเครื่อง กรุณาติดตั้ง thClaws CLI หรือระบุพาธในหน้าตั้งค่า", "thclaws binary not found on this Mac. Install thClaws CLI or set its path in Settings.")]
            )
        }

        let workspaceURL = resolveWorkspaceURL(workspacePath, settings: settings)
        try? FileManager.default.createDirectory(at: workspaceURL, withIntermediateDirectories: true)
        let cleanSlug = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedAction = action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        switch normalizedAction {
        case "create", "new":
            let botName = cleanSlug.isEmpty ? "wipa-bot-\(Int(Date().timeIntervalSince1970))" : cleanSlug
            let targetDir = workspaceURL.appendingPathComponent(".thclaws/bots/\(botName)", isDirectory: true)
            var args = ["agent", "new", targetDir.path, "--name", botName]
            if let pattern = pattern?.trimmingCharacters(in: .whitespacesAndNewlines), !pattern.isEmpty {
                args.append(contentsOf: ["--pattern", pattern])
            }
            let out = try await runProcess(executable: execPath, arguments: args, stdinText: nil, workingDirectory: workspaceURL)
            let summary = out.trimmingCharacters(in: .whitespacesAndNewlines)
            return summary.isEmpty
                ? L10n.t("สร้าง Bot \"\(botName)\" ที่ \(targetDir.path) เรียบร้อยแล้ว", "Created bot \"\(botName)\" at \(targetDir.path)")
                : summary

        case "add_template", "add":
            guard !cleanSlug.isEmpty else {
                throw NSError(domain: "Wipa.thClawsCLI", code: 4, userInfo: [NSLocalizedDescriptionKey: L10n.t("กรุณาระบุชื่อ template (slug) ที่ต้องการเพิ่ม", "Please provide a template slug to add.")])
            }
            let out = try await runProcess(executable: execPath, arguments: ["bots", "add", cleanSlug, "--path", workspaceURL.path], stdinText: nil, workingDirectory: workspaceURL)
            let summary = out.trimmingCharacters(in: .whitespacesAndNewlines)
            return summary.isEmpty
                ? L10n.t("เพิ่ม Bot จาก template \"\(cleanSlug)\" เข้า \(workspaceURL.path) เรียบร้อยแล้ว", "Added bot from template \"\(cleanSlug)\" into \(workspaceURL.path)")
                : summary

        case "list", "status":
            let out = try await runProcess(executable: execPath, arguments: ["bots", "status"], stdinText: nil, workingDirectory: workspaceURL)
            let summary = out.trimmingCharacters(in: .whitespacesAndNewlines)
            return summary.isEmpty ? L10n.t("ยังไม่มี Bot ใน \(workspaceURL.path)", "No bots found in \(workspaceURL.path)") : summary

        case "validate":
            let botDir = resolveThClawsBotDirectory(botSlug: cleanSlug, workspacePath: workspacePath, settings: settings) ?? workspaceURL.path
            let out = try await runProcess(executable: execPath, arguments: ["agent", "validate", botDir], stdinText: nil, workingDirectory: workspaceURL)
            let summary = out.trimmingCharacters(in: .whitespacesAndNewlines)
            return summary.isEmpty ? L10n.t("ตรวจสอบ Bot ผ่านเรียบร้อย (\(botDir))", "Bot validation passed (\(botDir))") : summary

        case "run_workflow", "run":
            let botDir = resolveThClawsBotDirectory(botSlug: cleanSlug, workspacePath: workspacePath, settings: settings) ?? workspaceURL.path
            var args = ["agent", "run", botDir]
            if let workflowArgs = workflowArgs?.trimmingCharacters(in: .whitespacesAndNewlines), !workflowArgs.isEmpty {
                args.append(contentsOf: ["--args", workflowArgs])
            }
            let out = try await runProcess(executable: execPath, arguments: args, stdinText: nil, workingDirectory: URL(fileURLWithPath: botDir, isDirectory: true))
            let summary = out.trimmingCharacters(in: .whitespacesAndNewlines)
            return summary.isEmpty ? L10n.t("รัน workflow ของ Bot เรียบร้อยแล้ว", "Bot workflow completed") : summary

        default:
            throw NSError(domain: "Wipa.thClawsCLI", code: 5, userInfo: [NSLocalizedDescriptionKey: L10n.t("ไม่รู้จักคำสั่งจัดการ Bot: \(action)", "Unknown bot action: \(action)")])
        }
    }

    // MARK: - Test Helper

    func testCLI(provider: AIProvider, settings: AppSettings) async {
        isTesting = true
        lastTestMessage = L10n.t("กำลังทดสอบเรียก CLI...", "Testing CLI connection...")
        do {
            let reply: String
            switch provider {
            case .claudeCLI:
                reply = try await runClaude(
                    system: "Reply with OK only.",
                    user: "Ping from Wipa",
                    settings: settings
                )
            case .codexCLI:
                reply = try await runCodex(
                    system: "Reply with OK only.",
                    user: "Ping from Wipa",
                    settings: settings
                )
            case .agyCLI:
                reply = try await runAgy(
                    system: "Reply with OK only.",
                    user: "Ping from Wipa",
                    settings: settings
                )
            default:
                reply = L10n.t("ไม่รองรับการทดสอบ CLI สำหรับโหมดนี้", "CLI test is not supported for this provider.")
            }
            lastTestMessage = L10n.t("เชื่อมต่อสำเร็จ: \(reply)", "Connected: \(reply)")
        } catch {
            lastTestMessage = L10n.t("ทดสอบไม่สำเร็จ: \(error.localizedDescription)", "Test failed: \(error.localizedDescription)")
        }
        isTesting = false
    }

    // MARK: - Subprocess Execution

    private nonisolated static func extractConciseCLIError(_ raw: String) -> String {
        let logHint = L10n.t(
            "(ดูรายละเอียด Log เต็มได้ที่หน้า ตั้งค่า > บันทึกระบบ)",
            "(See full output in Settings > Diagnostics)"
        )
        let lines = raw.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        // Look for JSON API error lines like: ERROR: {"type":"error",...,"message":"..."}
        for line in lines.reversed() {
            if let range = line.range(of: #"\"message\"\s*:\s*\"([^\"]+)\""#, options: .regularExpression) {
                let match = String(line[range])
                if let colonIdx = match.firstIndex(of: ":") {
                    let msg = match[match.index(after: colonIdx)...]
                        .trimmingCharacters(in: CharacterSet(charactersIn: " \""))
                    if !msg.isEmpty {
                        return "\(msg)\n\n\(logHint)"
                    }
                }
            }
        }
        if let errLine = lines.reversed().first(where: { $0.hasPrefix("ERROR:") || $0.contains("Not logged in") || $0.contains("error:") }) {
            return "\(errLine.prefix(260))\n\n\(logHint)"
        }
        return String(raw.prefix(300))
    }

    private func quickVersion(executable: String) async -> String {
        (try? await runProcess(executable: executable, arguments: ["--version"], stdinText: nil))?
            .components(separatedBy: .newlines)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func runProcess(
        executable: String,
        arguments: [String],
        stdinText: String?,
        workingDirectory: URL? = nil
    ) async throws -> String {
        let (stdout, stderr, status) = try await runProcessRaw(
            executable: executable,
            arguments: arguments,
            stdinText: stdinText,
            workingDirectory: workingDirectory
        )
        if status == 0 {
            return stdout
        }
        let rawMsg = stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            : stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanMsg = Self.extractConciseCLIError(rawMsg)
        Task { @MainActor in
            WipaLogger.shared.error("CLI", "Full CLI failure output:\n\(rawMsg.prefix(2000))")
        }
        throw NSError(
            domain: "Wipa.CLI",
            code: Int(status),
            userInfo: [NSLocalizedDescriptionKey: cleanMsg.isEmpty ? "CLI exited with status \(status)" : cleanMsg]
        )
    }

    private func runProcessRaw(
        executable: String,
        arguments: [String],
        stdinText: String?,
        workingDirectory: URL? = nil
    ) async throws -> (stdout: String, stderr: String, exitCode: Int32) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                if let workingDirectory {
                    process.currentDirectoryURL = workingDirectory
                }

                // Ensure standard user PATH when launched from Finder/Dock
                var env = ProcessInfo.processInfo.environment
                let home = FileManager.default.homeDirectoryForCurrentUser.path
                let extraPaths = [
                    "\(home)/.local/bin",
                    "/opt/homebrew/bin",
                    "/usr/local/bin",
                    "/usr/bin",
                    "/bin"
                ]
                let currentPath = env["PATH"] ?? ""
                env["PATH"] = (extraPaths + [currentPath]).filter { !$0.isEmpty }.joined(separator: ":")
                process.environment = env

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                if let stdinText {
                    let inPipe = Pipe()
                    process.standardInput = inPipe
                    if let data = stdinText.data(using: .utf8) {
                        inPipe.fileHandleForWriting.write(data)
                    }
                    try? inPipe.fileHandleForWriting.close()
                }

                do {
                    try process.run()
                    let group = DispatchGroup()
                    var outData = Data()
                    var errData = Data()

                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }

                    process.waitUntilExit()
                    group.wait()

                    let stdout = String(data: outData, encoding: .utf8) ?? ""
                    let stderr = String(data: errData, encoding: .utf8) ?? ""
                    continuation.resume(returning: (stdout, stderr, process.terminationStatus))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
