import Foundation

/// Manages a local `ollama serve` background process for Wipa's OpenThai Local / Ollama LLM & OCR workflows.
/// Supports both automatic launch/shutdown with Wipa and manual Start/Stop controls from Settings or banners.
@MainActor
final class LocalOllamaService: ObservableObject {
    static let shared = LocalOllamaService()

    @Published private(set) var isRunning: Bool = false
    @Published private(set) var isManagedByWipa: Bool = false
    @Published private(set) var isStarting: Bool = false
    @Published private(set) var installedBinaryPath: String? = nil
    @Published private(set) var statusMessage: String = ""

    private var managedProcess: Process?
    private init() {
        refreshBinaryDetection()
    }

    // MARK: - Discovery & Helpers

    func refreshBinaryDetection() {
        let candidates = [
            "/opt/homebrew/bin/ollama",
            "/usr/local/bin/ollama",
            "/Applications/Ollama.app/Contents/Resources/ollama",
            NSHomeDirectory() + "/.local/bin/ollama"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            installedBinaryPath = path
            return
        }

        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        probe.arguments = ["ollama"]
        let pipe = Pipe()
        probe.standardOutput = pipe
        probe.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        probe.environment = env

        do {
            try probe.run()
            probe.waitUntilExit()
            if probe.terminationStatus == 0 {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let resolved = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !resolved.isEmpty && FileManager.default.isExecutableFile(atPath: resolved) {
                    installedBinaryPath = resolved
                    return
                }
            }
        } catch {}

        installedBinaryPath = nil
    }

    func isLocalOllamaURL(_ urlString: String) -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            return trimmed.contains("127.0.0.1") || trimmed.contains("localhost")
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    private func ollamaHostEnv(from baseURL: String) -> String? {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host else { return nil }
        let port = url.port ?? 11434
        return "\(host):\(port)"
    }

    func needsOllama(settings: AppSettings) -> Bool {
        let llmUsesOpenThai = settings.provider == .openThai
            || (!settings.quickTextRoute.useDefault && settings.quickTextRoute.provider == .openThai)
            || (!settings.meetingSummaryRoute.useDefault && settings.meetingSummaryRoute.provider == .openThai)
            || (!settings.agentRoute.useDefault && settings.agentRoute.provider == .openThai)
        let ocrUsesLocalOllama = settings.slideOCREngine == .openThaiOCR
            && isLocalOllamaURL(settings.openThaiOCRBaseURL)
        return (llmUsesOpenThai && isLocalOllamaURL(settings.openThaiLLMBaseURL)) || ocrUsesLocalOllama
    }

    // MARK: - Lifecycle (Auto & Manual)

    func checkReachable(settings: AppSettings) async -> Bool {
        let (ok, models) = await OpenThaiStreamingService.shared.fetchOpenAICompatibleModels(
            baseURL: settings.openThaiLLMBaseURL,
            apiKey: settings.openThaiLLMAPIKey
        )
        OpenThaiStreamingService.shared.llmReachable = ok
        if !models.isEmpty {
            OpenThaiStreamingService.shared.availableLLMModels = models
        }
        isRunning = ok
        if !ok && managedProcess?.isRunning != true {
            isManagedByWipa = false
        }
        return ok
    }

    func autoStartIfNeeded(settings: AppSettings) async {
        refreshBinaryDetection()
        guard settings.autoStartLocalOllama, needsOllama(settings: settings) else {
            _ = await checkReachable(settings: settings)
            return
        }
        if await checkReachable(settings: settings) {
            return
        }
        _ = await startOllama(settings: settings)
    }

    @discardableResult
    func startOllama(settings: AppSettings) async -> Bool {
        guard !isStarting else { return isRunning }
        refreshBinaryDetection()

        if await checkReachable(settings: settings) {
            statusMessage = L10n.t("Ollama กำลังทำงานอยู่แล้ว", "Ollama is already running")
            return true
        }

        guard let binary = installedBinaryPath else {
            statusMessage = L10n.t(
                "ไม่พบคำสั่ง `ollama` บนเครื่อง — ติดตั้งจาก ollama.com หรือ `brew install ollama`",
                "`ollama` binary not found — install from ollama.com or `brew install ollama`"
            )
            WipaLogger.shared.info("Ollama", "ollama binary not found")
            return false
        }

        isStarting = true
        statusMessage = L10n.t("กำลังเปิด Ollama ในพื้นหลัง...", "Starting Ollama in background...")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binary)
        proc.arguments = ["serve"]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        var env = ProcessInfo.processInfo.environment
        if let hostEnv = ollamaHostEnv(from: settings.openThaiLLMBaseURL) {
            env["OLLAMA_HOST"] = hostEnv
        }
        proc.environment = env

        proc.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.managedProcess = nil
                self.isManagedByWipa = false
                self.isRunning = false
                OpenThaiStreamingService.shared.llmReachable = false
            }
        }

        do {
            try proc.run()
            managedProcess = proc
            isManagedByWipa = true
            WipaLogger.shared.info("Ollama", "Started managed `ollama serve` (pid \(proc.processIdentifier))")
        } catch {
            isStarting = false
            isManagedByWipa = false
            statusMessage = L10n.t("เปิด Ollama ไม่สำเร็จ: \(error.localizedDescription)", "Failed to start Ollama: \(error.localizedDescription)")
            WipaLogger.shared.error("Ollama", "Failed to launch ollama serve: \(error.localizedDescription)")
            return false
        }

        // Poll reachability up to ~10 seconds (25 × 400ms)
        for _ in 0..<25 {
            try? await Task.sleep(nanoseconds: 400_000_000)
            if await checkReachable(settings: settings) {
                isStarting = false
                statusMessage = L10n.t("เปิด Ollama สำเร็จ (จัดการโดย Wipa)", "Ollama running (managed by Wipa)")
                WipaReadinessService.shared.refreshAllChecks()
                return true
            }
            if proc.isRunning == false {
                break
            }
        }

        isStarting = false
        statusMessage = L10n.t("เปิด Ollama แล้วแต่ยังไม่ตอบสนองที่ \(settings.openThaiLLMBaseURL)", "Launched Ollama, but \(settings.openThaiLLMBaseURL) did not respond in time")
        return false
    }

    func stopOllama(forceExternal: Bool = false) {
        if let proc = managedProcess {
            if proc.isRunning {
                proc.terminate()
            }
            managedProcess = nil
            isManagedByWipa = false
            isRunning = false
            OpenThaiStreamingService.shared.llmReachable = false
            statusMessage = L10n.t("หยุด Ollama แล้ว", "Stopped Ollama")
            WipaLogger.shared.info("Ollama", "Stopped managed ollama serve")
            return
        }

        guard forceExternal else { return }

        // User explicitly clicked Stop on an externally-started `ollama serve`
        let killProc = Process()
        killProc.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        killProc.arguments = ["-f", "ollama serve"]
        killProc.standardOutput = FileHandle.nullDevice
        killProc.standardError = FileHandle.nullDevice
        try? killProc.run()
        killProc.waitUntilExit()

        isRunning = false
        isManagedByWipa = false
        OpenThaiStreamingService.shared.llmReachable = false
        statusMessage = L10n.t("ส่งคำสั่งหยุด Ollama แล้ว", "Stopped local Ollama process")
        WipaLogger.shared.info("Ollama", "Stopped external ollama serve on user request")
    }
}
