import Foundation
import AVFoundation

enum LocalASRModelKind: String, CaseIterable, Identifiable {
    case openThaiStreaming = "openthai_streaming"
    case whisperMultilingual = "whisper_multilingual"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openThaiStreaming:
            return L10n.t("OpenThai 2.0 ASR Streaming (ไทยล้วน + แยกผู้พูด)", "OpenThai 2.0 ASR Streaming (Thai + Diarization)")
        case .whisperMultilingual:
            return L10n.t("Local Whisper Multilingual (ไทย+อังกฤษ ออฟไลน์)", "Local Whisper Multilingual (Offline TH + EN)")
        }
    }

    var directoryName: String {
        switch self {
        case .openThaiStreaming: return "openthai2.0-asr-streaming"
        case .whisperMultilingual: return "whisper-multilingual"
        }
    }

    var setupScriptName: String {
        switch self {
        case .openThaiStreaming: return "setup-openthai-asr.sh"
        case .whisperMultilingual: return "setup-local-whisper.sh"
        }
    }

    var approxSizeHint: String {
        switch self {
        case .openThaiStreaming: return "~650 MB"
        case .whisperMultilingual: return "~550 MB"
        }
    }
}

@MainActor
final class OpenThaiStreamingService: ObservableObject {
    static let shared = OpenThaiStreamingService()

    @Published var isStreaming: Bool = false
    @Published var liveTranscript: String = ""
    @Published var serverReachable: Bool = false
    @Published var whisperReady: Bool = false
    @Published var diarizationReady: Bool = false
    @Published var voiceprintsReady: Bool = false
    @Published var voiceprints: [VoiceprintProfile] = []
    @Published var llmReachable: Bool = false
    @Published var availableLLMModels: [String] = []
    @Published var statusNote: String = ""
    @Published var isLocalServerManaged: Bool = false
    @Published var activeModelOperation: LocalASRModelKind? = nil
    @Published var modelOperationStatus: String = ""
    @Published var modelOperationError: String? = nil
    @Published var modelInventoryRevision: Int = 0

    private var audioEngine: AVAudioEngine?
    private var webSocketTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var streamStartDate: Date?
    private var sidecarProcess: Process?
    private var modelOperationProcess: Process?

    private init() {}

    // MARK: - Models Directory (External to .app bundle)

    var externalModelsDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Wipa/Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    var isLocalASRModelDownloaded: Bool {
        let modelDir = externalModelsDirectory.appendingPathComponent("openthai2.0-asr-streaming", isDirectory: true)
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: modelDir.path)) ?? []
        return contents.contains { $0.hasSuffix(".onnx") || $0.hasSuffix(".nemo") }
    }

    var isLocalWhisperModelDownloaded: Bool {
        let whisperDir = externalModelsDirectory.appendingPathComponent("whisper-multilingual", isDirectory: true)
        guard let items = try? FileManager.default.contentsOfDirectory(at: whisperDir, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return false
        }
        let dirs = [whisperDir] + items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        for dir in dirs {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            let hasEncoder = names.contains { $0.contains("encoder") && $0.hasSuffix(".onnx") }
            let hasDecoder = names.contains { $0.contains("decoder") && $0.hasSuffix(".onnx") }
            if hasEncoder && hasDecoder { return true }
        }
        return false
    }

    // MARK: - Health Checks

    func checkEndpoints(settings: AppSettings) async {
        serverReachable = await pingASRServer(baseURL: settings.openThaiASRBaseURL)
        let (ok, models) = await fetchOpenAICompatibleModels(baseURL: settings.openThaiLLMBaseURL, apiKey: settings.openThaiLLMAPIKey)
        llmReachable = ok
        availableLLMModels = models
    }

    func testASREngine(settings: AppSettings) async -> EngineTestResult {
        let start = Date()
        func elapsedMs() -> Int { max(1, Int(Date().timeIntervalSince(start) * 1000)) }

        switch settings.asrEngine {
        case .appleSpeech:
            let auth = SpeechService.shared.authorizationStatus == .authorized
            if auth {
                return EngineTestResult(
                    success: true,
                    title: L10n.t("Apple Speech On-Device พร้อมใช้งาน", "Apple Speech On-Device Ready"),
                    detail: L10n.t("ได้รับสิทธิ์ Speech Recognition แล้ว — ถอดเสียงออฟไลน์ได้ทันที", "Speech Recognition authorized — ready for offline transcription."),
                    latencyMs: elapsedMs()
                )
            } else {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ยังไม่ได้อนุญาตสิทธิ์ Apple Speech", "Apple Speech Permission Required"),
                    detail: L10n.t("กรุณากดขอสิทธิ์ Apple Speech Recognition ในส่วนสิทธิ์ระบบด้านล่าง", "Grant Apple Speech Recognition permission in macOS Permissions below."),
                    latencyMs: elapsedMs()
                )
            }

        case .openThaiStreaming:
            let ok = await pingASRServer(baseURL: settings.openThaiASRBaseURL)
            serverReachable = ok
            if ok {
                let diar = diarizationReady
                    ? L10n.t("พร้อมแยกผู้พูดออฟไลน์ (Diarization)", "Offline Speaker Diarization ready")
                    : L10n.t("ยังไม่พบโมเดล Diarization", "Diarization models not installed")
                return EngineTestResult(
                    success: true,
                    title: L10n.t("OpenThai 2.0 ASR Streaming พร้อมใช้งาน", "OpenThai 2.0 ASR Streaming Ready"),
                    detail: "\(settings.openThaiASRBaseURL) • \(diar)",
                    latencyMs: elapsedMs()
                )
            } else {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ไม่พบ OpenThai ASR Server", "OpenThai ASR Server Unreachable"),
                    detail: L10n.t("เชื่อมต่อ \(settings.openThaiASRBaseURL)/health ไม่สำเร็จ กรุณากด \"เปิด Local ASR\" หรือตรวจสอบ URL", "Could not reach \(settings.openThaiASRBaseURL)/health. Click Start Local ASR or check URL."),
                    latencyMs: elapsedMs()
                )
            }

        case .localWhisper:
            let serverUp = await pingASRServer(baseURL: settings.openThaiASRBaseURL) || whisperReady
            if serverUp && whisperReady {
                return EngineTestResult(
                    success: true,
                    title: L10n.t("Local Whisper Multilingual พร้อมใช้งาน", "Local Whisper Multilingual Ready"),
                    detail: L10n.t("\(settings.openThaiASRBaseURL) • รองรับไทยปนอังกฤษออฟไลน์ 100%", "\(settings.openThaiASRBaseURL) • Offline Thai + English code-switching ready."),
                    latencyMs: elapsedMs()
                )
            } else if serverUp && !whisperReady {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("Local ASR Server เปิดอยู่ แต่ยังไม่พบโมเดล Whisper", "Local ASR Server Running — Whisper Model Missing"),
                    detail: L10n.t("รัน ./scripts/setup-local-whisper.sh เพื่อดาวน์โหลดโมเดล Whisper Multilingual แล้วลองอีกครั้ง", "Run ./scripts/setup-local-whisper.sh to install Whisper Multilingual weights, then retry."),
                    latencyMs: elapsedMs()
                )
            } else {
                return EngineTestResult(
                    success: false,
                    title: L10n.t("ไม่พบ Local ASR Server", "Local ASR Server Unreachable"),
                    detail: L10n.t("เชื่อมต่อ \(settings.openThaiASRBaseURL)/health ไม่สำเร็จ กรุณากด \"เปิด Local ASR\" หรือรัน ./scripts/setup-local-whisper.sh", "Could not reach \(settings.openThaiASRBaseURL)/health. Click Start Local ASR or run ./scripts/setup-local-whisper.sh."),
                    latencyMs: elapsedMs()
                )
            }

        case .geminiAudio:
            let hasKey = !settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return EngineTestResult(
                success: hasKey,
                title: hasKey
                    ? L10n.t("Gemini Audio API พร้อมใช้งาน", "Gemini Audio API Ready")
                    : L10n.t("ยังไม่ได้ใส่ Gemini API Key", "Gemini API Key Required"),
                detail: hasKey
                    ? L10n.t("ใช้ Gemini API Key ที่ตั้งค่าไว้ — เหมาะกับไทยปนอังกฤษและไฟล์ไม่เกิน ~15 MB", "Uses your configured Gemini API Key — best for Thai/EN and files under ~15 MB.")
                    : L10n.t("กรุณากรอก Gemini API Key ในแท็บ LLM & Connections ก่อนใช้งาน", "Enter your Gemini API Key in the LLM & Connections tab first."),
                latencyMs: elapsedMs()
            )

        case .openAIWhisper:
            let hasKey = !settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return EngineTestResult(
                success: hasKey,
                title: hasKey
                    ? L10n.t("OpenAI Whisper API พร้อมใช้งาน", "OpenAI Whisper API Ready")
                    : L10n.t("ยังไม่ได้ใส่ OpenAI API Key", "OpenAI API Key Required"),
                detail: hasKey
                    ? L10n.t("ใช้ OpenAI API Key ที่ตั้งค่าไว้ — รองรับไฟล์ไม่เกิน 25 MB", "Uses your configured OpenAI API Key — supports files up to 25 MB.")
                    : L10n.t("กรุณากรอก OpenAI API Key ในแท็บ LLM & Connections ก่อนใช้งาน", "Enter your OpenAI API Key in the LLM & Connections tab first."),
                latencyMs: elapsedMs()
            )

        case .auto:
            let ok = await pingASRServer(baseURL: settings.openThaiASRBaseURL)
            serverReachable = ok
            if ok {
                let diar = diarizationReady
                    ? L10n.t("พร้อมแยกผู้พูดออฟไลน์", "Offline Diarization ready")
                    : L10n.t("ไม่มีโมเดล Diarization", "No Diarization models")
                return EngineTestResult(
                    success: true,
                    title: L10n.t("โหมดอัตโนมัติ: ใช้ OpenThai 2.0 ASR Streaming", "Auto Mode: Using OpenThai 2.0 Streaming"),
                    detail: "\(settings.openThaiASRBaseURL) • \(diar)",
                    latencyMs: elapsedMs()
                )
            } else {
                let appleOK = SpeechService.shared.authorizationStatus == .authorized
                return EngineTestResult(
                    success: appleOK,
                    title: appleOK
                        ? L10n.t("โหมดอัตโนมัติ: จะใช้ Apple Speech (OpenThai ปิดอยู่)", "Auto Mode: Fallback to Apple Speech (OpenThai Offline)")
                        : L10n.t("ไม่พบ OpenThai ASR และยังไม่ได้อนุญาต Apple Speech", "OpenThai Offline & Apple Speech Not Authorized"),
                    detail: appleOK
                        ? L10n.t("ไม่พบเซิร์ฟเวอร์ที่ \(settings.openThaiASRBaseURL) ระบบจะใช้ Apple Speech ออฟไลน์แทนโดยอัตโนมัติ", "No server at \(settings.openThaiASRBaseURL); Wipa will fall back to offline Apple Speech.")
                        : L10n.t("กรุณาเปิด Local ASR หรือขอสิทธิ์ Apple Speech Recognition ด้านล่าง", "Start Local ASR or grant Apple Speech Recognition permission below."),
                    latencyMs: elapsedMs()
                )
            }
        }
    }

    func pingASRServer(baseURL: String) async -> Bool {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + "/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 2.0
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return false
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let ready = json["ready"] as? Bool {
            whisperReady = (json["whisper_ready"] as? Bool) ?? false
            diarizationReady = (json["diarization_ready"] as? Bool) ?? false
            voiceprintsReady = (json["voiceprints_ready"] as? Bool) ?? diarizationReady
            if !ready {
                let err = (json["error"] as? String) ?? "กำลังโหลดโมเดล OpenThai ASR..."
                WipaLogger.shared.warning("OpenThaiASR", "Health check not ready: \(err)")
            }
            return ready
        }
        return true
    }

    func fetchOpenAICompatibleModels(baseURL: String, apiKey: String) async -> (Bool, [String]) {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + "/models") else { return (false, []) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3.0
        if !apiKey.isEmpty {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return (false, [])
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = json["data"] as? [[String: Any]] {
            let ids = list.compactMap { $0["id"] as? String }
            return (true, ids)
        }
        return (true, [])
    }

    // MARK: - Real-time WebSocket Streaming (16kHz 16-bit Mono PCM -> ws://.../v1/live)

    func startLiveStreaming(baseURL: String) async throws {
        let granted = await AudioRecorderService.shared.requestMicrophonePermission()
        guard granted else {
            throw NSError(domain: "Wipa.OpenThai", code: 1, userInfo: [NSLocalizedDescriptionKey: "ไม่ได้รับสิทธิ์ไมโครโฟน"])
        }

        let wsURL = try makeWebSocketURL(from: baseURL, path: "/v1/live")
        stopLiveStreamingInternal()

        WipaLogger.shared.info("OpenThaiASR", "Connecting live WebSocket -> \(wsURL.absoluteString)")
        let task = URLSession.shared.webSocketTask(with: wsURL)
        task.resume()
        self.webSocketTask = task
        self.liveTranscript = ""
        self.isStreaming = true
        self.streamStartDate = Date()

        startReceiveLoop(task: task)

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16000,
            channels: 1,
            interleaved: true
        ), let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            stopLiveStreamingInternal()
            throw NSError(domain: "Wipa.OpenThai", code: 2, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถตั้งค่าตัวแปลงเสียง 16kHz PCM ได้"])
        }

        let wsRef = task
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { buffer, _ in
            // Compute visual meter level
            let level = Self.computeLevel(from: buffer)
            Task { @MainActor in
                AudioRecorderService.shared.audioLevel = level
                HUDStateStore.shared.level = level
                var samples = AudioRecorderService.shared.waveformSamples
                if samples.count >= 36 { samples.removeFirst() }
                samples.append(level)
                AudioRecorderService.shared.waveformSamples = samples
            }

            // Convert to 16kHz Int16 mono PCM
            let ratio = targetFormat.sampleRate / inputFormat.sampleRate
            let outCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else { return }

            var error: NSError?
            var consumed = false
            converter.convert(to: pcmBuffer, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }

            if error == nil, pcmBuffer.frameLength > 0, let int16Ptr = pcmBuffer.int16ChannelData {
                let byteCount = Int(pcmBuffer.frameLength) * MemoryLayout<Int16>.size
                let data = Data(bytes: int16Ptr[0], count: byteCount)
                wsRef.send(.data(data)) { _ in }
            }
        }

        engine.prepare()
        try engine.start()
        self.audioEngine = engine
    }

    func stopLiveStreaming() async -> (text: String, duration: TimeInterval) {
        let duration = Date().timeIntervalSince(streamStartDate ?? Date())

        // Stop mic capture immediately so UI responds and no more PCM chunks queue on the socket
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil

        defer {
            stopLiveStreamingInternal()
        }

        // Send EOF non-blocking so a stalled socket can never freeze the Stop button
        if let ws = webSocketTask {
            ws.send(.string("{\"type\":\"eof\"}")) { _ in }
            try? await Task.sleep(nanoseconds: 380_000_000)
        }
        let finalText = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        WipaLogger.shared.info("OpenThaiASR", "Stopped live stream (duration=\(String(format: "%.1f", duration))s, chars=\(finalText.count))")
        return (finalText, duration)
    }

    private func stopLiveStreamingInternal() {
        receiveTask?.cancel()
        receiveTask = nil
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        isStreaming = false
        streamStartDate = nil
        HUDStateStore.shared.level = 0
    }

    private func startReceiveLoop(task: URLSessionWebSocketTask) {
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    let rawString: String?
                    switch message {
                    case .string(let s): rawString = s
                    case .data(let d): rawString = String(data: d, encoding: .utf8)
                    @unknown default: rawString = nil
                    }
                    guard let rawString, let data = rawString.data(using: .utf8) else { continue }
                    if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        let text = (obj["text"] as? String)
                            ?? (obj["transcript"] as? String)
                            ?? (obj["partial"] as? String)
                            ?? ""
                        if !text.isEmpty {
                            await MainActor.run {
                                self?.liveTranscript = text
                            }
                        }
                    } else if !rawString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        await MainActor.run {
                            self?.liveTranscript = rawString
                        }
                    }
                } catch {
                    break
                }
            }
        }
    }

    // MARK: - HTTP Batch Transcription (POST /v1/transcribe)

    func transcribeFile(
        audioURL: URL,
        baseURL: String,
        engine: String = "openthai",
        language: String = "auto"
    ) async throws -> String {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + "/v1/transcribe") else {
            throw NSError(domain: "Wipa.OpenThai", code: 3, userInfo: [NSLocalizedDescriptionKey: "URL ของ Local ASR Server ไม่ถูกต้อง"])
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 180

        let audioData = try Data(contentsOf: audioURL)
        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }
        appendField("engine", engine)
        appendField("language", language)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/mp4\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw NSError(domain: "Wipa.OpenThai", code: 4, userInfo: [NSLocalizedDescriptionKey: "OpenThai ASR Server error: \(errText)"])
        }

        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let text = (obj["text"] as? String) ?? (obj["transcript"] as? String) {
            return text
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    // MARK: - Voiceprint Speaker Diarization + Thai ASR (POST /v1/transcribe_diarized)

    struct DiarizedResponse {
        let segments: [TranscriptSegment]
        let fullText: String
        let speakerCount: Int
        let diarized: Bool
    }

    func transcribeFileDiarized(
        audioURL: URL,
        baseURL: String,
        numSpeakers: Int = 0,
        speakerPrefix: String = "Speaker",
        matchVoiceprints: Bool = true,
        voiceprintThreshold: Double = 0.58,
        onProgress: (@MainActor (String) -> Void)? = nil
    ) async throws -> DiarizedResponse {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let jobCreateURL = URL(string: trimmed + "/v1/transcribe_diarized/jobs"),
              let legacyURL = URL(string: trimmed + "/v1/transcribe_diarized") else {
            throw NSError(domain: "Wipa.OpenThai", code: 6, userInfo: [NSLocalizedDescriptionKey: "URL ของ OpenThai Diarization ไม่ถูกต้อง"])
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        let audioData = try Data(contentsOf: audioURL)
        var body = Data()

        func addField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        addField("num_speakers", "\(numSpeakers > 0 ? numSpeakers : -1)")
        addField("threshold", "0.5")
        addField("speaker_prefix", speakerPrefix)
        addField("match_voiceprints", matchVoiceprints ? "true" : "false")
        addField("voiceprint_threshold", String(format: "%.2f", voiceprintThreshold))

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/mp4\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        // Prefer async job endpoint so long recordings never hit HTTP timeouts
        var createReq = URLRequest(url: jobCreateURL)
        createReq.httpMethod = "POST"
        createReq.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        createReq.timeoutInterval = 120
        createReq.httpBody = body

        WipaLogger.shared.info("Diarization", "POST /v1/transcribe_diarized/jobs (file=\(audioURL.lastPathComponent), expectedSpeakers=\(numSpeakers))")
        let (createData, createResp) = try await URLSession.shared.data(for: createReq)

        if let http = createResp as? HTTPURLResponse, http.statusCode == 404 {
            // Backward compatibility with older ASR server without async jobs
            WipaLogger.shared.warning("Diarization", "Server does not support async jobs (404) — falling back to sync /v1/transcribe_diarized")
            var legacyReq = URLRequest(url: legacyURL)
            legacyReq.httpMethod = "POST"
            legacyReq.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            legacyReq.timeoutInterval = 900
            legacyReq.httpBody = body

            let (data, response) = try await URLSession.shared.data(for: legacyReq)
            guard let legacyHTTP = response as? HTTPURLResponse, (200...299).contains(legacyHTTP.statusCode) else {
                let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
                throw NSError(domain: "Wipa.Diarization", code: 7, userInfo: [NSLocalizedDescriptionKey: "Speaker Diarization error: \(errText)"])
            }
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw NSError(domain: "Wipa.Diarization", code: 8, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่าน JSON จาก Speaker Diarization ได้"])
            }
            return parseDiarizedResultObject(obj)
        }

        guard let createHTTP = createResp as? HTTPURLResponse, (200...299).contains(createHTTP.statusCode),
              let createObj = try? JSONSerialization.jsonObject(with: createData) as? [String: Any],
              let jobID = createObj["job_id"] as? String, !jobID.isEmpty else {
            let errText = String(data: createData, encoding: .utf8) ?? "HTTP error"
            throw NSError(domain: "Wipa.Diarization", code: 7, userInfo: [NSLocalizedDescriptionKey: "Speaker Diarization job error: \(errText)"])
        }

        WipaLogger.shared.info("Diarization", "Created async job \(jobID) — polling for progress")
        onProgress?(L10n.t("กำลังเตรียมไฟล์เสียงและแยกผู้พูด...", "Preparing audio & separating speakers..."))

        guard let pollURL = URL(string: trimmed + "/v1/jobs/\(jobID)") else {
            throw NSError(domain: "Wipa.Diarization", code: 9, userInfo: [NSLocalizedDescriptionKey: "URL ของ Job Status ไม่ถูกต้อง"])
        }

        var lastLoggedStage = ""
        var lastLoggedBucket = -1
        var consecutiveErrors = 0
        let deadline = Date().addingTimeInterval(3600) // up to 60 min for multi-hour recordings

        while Date() < deadline {
            if Task.isCancelled {
                await cancelDiarizationJob(pollURL: pollURL)
                throw CancellationError()
            }

            do {
                try await Task.sleep(nanoseconds: 2_000_000_000)
            } catch {
                await cancelDiarizationJob(pollURL: pollURL)
                throw error
            }

            var pollReq = URLRequest(url: pollURL)
            pollReq.httpMethod = "GET"
            pollReq.timeoutInterval = 15

            do {
                let (pollData, pollResp) = try await URLSession.shared.data(for: pollReq)
                guard let pollHTTP = pollResp as? HTTPURLResponse, (200...299).contains(pollHTTP.statusCode),
                      let obj = try? JSONSerialization.jsonObject(with: pollData) as? [String: Any] else {
                    consecutiveErrors += 1
                    if consecutiveErrors >= 6 {
                        let errText = String(data: pollData, encoding: .utf8) ?? "HTTP error"
                        throw NSError(domain: "Wipa.Diarization", code: 10, userInfo: [NSLocalizedDescriptionKey: "ตรวจสอบสถานะ Diarization ไม่สำเร็จ: \(errText)"])
                    }
                    continue
                }
                consecutiveErrors = 0

                let status = obj["status"] as? String ?? ""
                let stage = obj["stage"] as? String ?? status
                let progress = obj["progress"] as? Double ?? 0.0
                let completedSegs = obj["completed_segments"] as? Int ?? 0
                let totalSegs = obj["total_segments"] as? Int ?? 0
                let pct = Int((progress * 100.0).rounded())

                let bucket = pct / 20
                if stage != lastLoggedStage || (stage == "transcribing" && bucket > lastLoggedBucket) {
                    lastLoggedStage = stage
                    lastLoggedBucket = bucket
                    if totalSegs > 0 {
                        WipaLogger.shared.info("Diarization", "Job \(jobID): \(stage) \(completedSegs)/\(totalSegs) (\(pct)%)")
                    } else {
                        WipaLogger.shared.info("Diarization", "Job \(jobID): \(stage) (\(pct)%)")
                    }
                }

                switch status {
                case "queued", "decoding":
                    onProgress?(L10n.t("กำลังถอดรหัสไฟล์เสียง...", "Decoding meeting audio..."))
                case "diarizing":
                    if stage == "matching_voiceprints" {
                        onProgress?(L10n.t("กำลังเทียบลายนิ้วมือเสียง (Voiceprint Profiles)...", "Matching Voiceprint Profiles..."))
                    } else {
                        onProgress?(L10n.t("กำลังวิเคราะห์และแยกผู้พูด (Diarization)...", "Analyzing & separating speakers..."))
                    }
                case "transcribing":
                    if totalSegs > 0 {
                        onProgress?(L10n.t(
                            "กำลังถอดเสียง \(completedSegs)/\(totalSegs) ท่อน (\(pct)%)",
                            "Transcribing \(completedSegs)/\(totalSegs) segments (\(pct)%)"
                        ))
                    } else {
                        onProgress?(L10n.t("กำลังถอดเสียง (\(pct)%)", "Transcribing (\(pct)%)"))
                    }
                case "completed":
                    guard let resultObj = obj["result"] as? [String: Any] else {
                        throw NSError(domain: "Wipa.Diarization", code: 8, userInfo: [NSLocalizedDescriptionKey: "ไม่พบผลลัพธ์จาก Speaker Diarization"])
                    }
                    return parseDiarizedResultObject(resultObj)
                case "cancelled":
                    throw CancellationError()
                case "failed":
                    let errMsg = obj["error"] as? String ?? "Unknown diarization error"
                    throw NSError(domain: "Wipa.Diarization", code: 11, userInfo: [NSLocalizedDescriptionKey: "Speaker Diarization ล้มเหลว: \(errMsg)"])
                default:
                    break
                }
            } catch is CancellationError {
                await cancelDiarizationJob(pollURL: pollURL)
                throw CancellationError()
            } catch {
                consecutiveErrors += 1
                if consecutiveErrors >= 6 {
                    throw error
                }
            }
        }

        await cancelDiarizationJob(pollURL: pollURL)
        throw NSError(domain: "Wipa.Diarization", code: 12, userInfo: [NSLocalizedDescriptionKey: "Speaker Diarization ใช้เวลานานเกินกำหนด"])
    }

    private func cancelDiarizationJob(pollURL: URL) async {
        var req = URLRequest(url: pollURL)
        req.httpMethod = "DELETE"
        req.timeoutInterval = 5
        _ = try? await URLSession.shared.data(for: req)
        WipaLogger.shared.info("Diarization", "Sent DELETE cancel for job \(pollURL.lastPathComponent)")
    }

    private func parseDiarizedResultObject(_ obj: [String: Any]) -> DiarizedResponse {
        let rawSegs = obj["segments"] as? [[String: Any]] ?? []
        let segments: [TranscriptSegment] = rawSegs.compactMap { item in
            let text = (item["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return TranscriptSegment(
                speaker: item["speaker"] as? String ?? "Speaker 1",
                timestamp: item["timestamp"] as? String ?? "00:00",
                text: text,
                isHighlighted: false,
                startTime: item["start"] as? Double,
                endTime: item["end"] as? Double,
                isVoiceprintMatched: item["voiceprint_matched"] as? Bool
            )
        }

        let fullText = (obj["text"] as? String) ?? segments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
        let count = obj["speaker_count"] as? Int ?? Set(segments.map(\.speaker)).count
        let diarized = obj["diarized"] as? Bool ?? true

        WipaLogger.shared.info("Diarization", "Completed: \(count) speakers, \(segments.count) segments")
        return DiarizedResponse(segments: segments, fullText: fullText, speakerCount: count, diarized: diarized)
    }

    struct DiarizedSpan {
        let speaker: String
        let start: Double
        let end: Double
        let voiceprintMatched: Bool
    }

    func diarizeOnly(
        audioURL: URL,
        baseURL: String,
        expectedSpeakers: Int = 0,
        speakerPrefix: String = "ผู้พูด",
        matchVoiceprints: Bool = true,
        voiceprintThreshold: Double = 0.58
    ) async throws -> [DiarizedSpan] {
        let base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + "/v1/diarize_only") else {
            throw NSError(domain: "Wipa.Diarization", code: 20, userInfo: [NSLocalizedDescriptionKey: "URL ของ OpenThai ASR Server ไม่ถูกต้อง"])
        }

        let audioData = try Data(contentsOf: audioURL)
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()

        func addField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        addField("num_speakers", "\(expectedSpeakers > 0 ? expectedSpeakers : -1)")
        addField("threshold", "0.5")
        addField("speaker_prefix", speakerPrefix)
        addField("match_voiceprints", matchVoiceprints ? "true" : "false")
        addField("voiceprint_threshold", String(format: "%.2f", voiceprintThreshold))

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/mp4\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        req.timeoutInterval = 300

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "Diarize-only failed"
            throw NSError(domain: "Wipa.Diarization", code: 21, userInfo: [NSLocalizedDescriptionKey: errText])
        }

        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawSegs = obj["segments"] as? [[String: Any]] else {
            return []
        }

        return rawSegs.compactMap { item in
            guard let start = item["start"] as? Double,
                  let end = item["end"] as? Double else { return nil }
            return DiarizedSpan(
                speaker: item["speaker"] as? String ?? "\(speakerPrefix) 1",
                start: start,
                end: end,
                voiceprintMatched: item["voiceprint_matched"] as? Bool ?? false
            )
        }
    }

    // MARK: - Voiceprint Profiles API (/v1/voiceprints)

    @discardableResult
    func fetchVoiceprints(baseURL: String) async -> [VoiceprintProfile] {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + "/v1/voiceprints") else { return voiceprints }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5.0
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return voiceprints
        }
        struct ListResponse: Decodable {
            let profiles: [VoiceprintProfile]
        }
        if let decoded = try? JSONDecoder().decode(ListResponse.self, from: data) {
            self.voiceprints = decoded.profiles.sorted { $0.updatedAt > $1.updatedAt }
            return self.voiceprints
        }
        return voiceprints
    }

    struct VoiceprintTimeSpan: Encodable {
        let start: Double
        let end: Double
    }

    @discardableResult
    func enrollVoiceprint(
        audioURL: URL,
        name: String,
        profileID: String? = nil,
        segments: [VoiceprintTimeSpan] = [],
        baseURL: String
    ) async throws -> VoiceprintProfile {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + "/v1/voiceprints/enroll") else {
            throw NSError(domain: "Wipa.Voiceprint", code: 1, userInfo: [NSLocalizedDescriptionKey: "URL ของ OpenThai ASR ไม่ถูกต้อง"])
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        let audioData = try Data(contentsOf: audioURL)
        var body = Data()

        func addField(_ fieldName: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(fieldName)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        addField("name", name)
        if let profileID, !profileID.isEmpty {
            addField("profile_id", profileID)
        }
        if !segments.isEmpty,
           let segData = try? JSONEncoder().encode(segments),
           let segJSON = String(data: segData, encoding: .utf8) {
            addField("segments_json", segJSON)
        }

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(audioURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 120
        req.httpBody = body

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText: String = {
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let err = obj["error"] as? String {
                    return err
                }
                return String(data: data, encoding: .utf8) ?? "HTTP error"
            }()
            throw NSError(domain: "Wipa.Voiceprint", code: 2, userInfo: [NSLocalizedDescriptionKey: errText])
        }

        struct EnrollResponse: Decodable {
            let profile: VoiceprintProfile
        }
        let decoded = try JSONDecoder().decode(EnrollResponse.self, from: data)
        await fetchVoiceprints(baseURL: baseURL)
        WipaLogger.shared.info("Voiceprint", "Enrolled '\(decoded.profile.name)' (samples=\(decoded.profile.sampleCount))")
        return decoded.profile
    }

    func renameVoiceprint(id: String, newName: String, baseURL: String) async throws {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + "/v1/voiceprints/\(id)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 10
        req.httpBody = try JSONSerialization.data(withJSONObject: ["name": newName])

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw NSError(domain: "Wipa.Voiceprint", code: 3, userInfo: [NSLocalizedDescriptionKey: errText])
        }
        await fetchVoiceprints(baseURL: baseURL)
    }

    func deleteVoiceprint(id: String, baseURL: String) async throws {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + "/v1/voiceprints/\(id)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.timeoutInterval = 10

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP error"
            throw NSError(domain: "Wipa.Voiceprint", code: 4, userInfo: [NSLocalizedDescriptionKey: errText])
        }
        await fetchVoiceprints(baseURL: baseURL)
    }

    // MARK: - Local Sidecar Management (Auto-Start & Clean Shutdown with Wipa.app)

    var localVenvPythonURL: URL {
        externalModelsDirectory.appendingPathComponent(".venv/bin/python")
    }

    var isLocalSidecarInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: localVenvPythonURL.path)
            && resolveServerScriptDirectory() != nil
            && isLocalASRModelDownloaded
    }

    private func resolveServerScriptDirectory() -> URL? {
        if let resDir = Bundle.main.resourceURL {
            let bundled = resDir.appendingPathComponent("openthai_asr_server.py")
            if FileManager.default.fileExists(atPath: bundled.path) {
                return resDir
            }
        }
        let devScripts = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("projects/Wipa/scripts", isDirectory: true)
        if FileManager.default.fileExists(atPath: devScripts.appendingPathComponent("openthai_asr_server.py").path) {
            return devScripts
        }
        return nil
    }

    private func isLocalhostURL(_ baseURL: String) -> Bool {
        guard let url = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host?.lowercased() else {
            return baseURL.contains("127.0.0.1") || baseURL.contains("localhost")
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    private func parsedPort(from baseURL: String) -> Int {
        URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.port ?? 18081
    }

    func autoStartLocalSidecarIfNeeded(settings: AppSettings) async {
        guard settings.autoStartLocalASR,
              settings.asrEngine != .appleSpeech,
              isLocalhostURL(settings.openThaiASRBaseURL),
              isLocalSidecarInstalled else {
            return
        }

        // If an instance is already serving on the target port, reuse it without spawning a duplicate
        if await pingASRServer(baseURL: settings.openThaiASRBaseURL) {
            serverReachable = true
            WipaLogger.shared.info("OpenThaiASR", "Reusing already-running OpenThai ASR server at \(settings.openThaiASRBaseURL)")
            return
        }

        startLocalSidecarIfAvailable(baseURL: settings.openThaiASRBaseURL)
        await waitUntilSidecarReady(baseURL: settings.openThaiASRBaseURL)
    }

    func startLocalSidecarIfAvailable(baseURL: String? = nil) {
        let targetBaseURL = baseURL ?? WipaStore.shared.settings.openThaiASRBaseURL
        guard FileManager.default.isExecutableFile(atPath: localVenvPythonURL.path) else {
            statusNote = L10n.t("ยังไม่พบสภาพแวดล้อม Python (.venv) กรุณารัน scripts/setup-openthai-asr.sh", "Python .venv not found — run scripts/setup-openthai-asr.sh")
            return
        }
        guard let appDir = resolveServerScriptDirectory() else {
            statusNote = L10n.t("ไม่พบไฟล์ openthai_asr_server.py", "openthai_asr_server.py not found")
            return
        }

        stopLocalSidecar()

        let port = parsedPort(from: targetBaseURL)
        let proc = Process()
        proc.executableURL = localVenvPythonURL
        proc.arguments = [
            "-m", "uvicorn", "openthai_asr_server:app",
            "--app-dir", appDir.path,
            "--host", "127.0.0.1",
            "--port", "\(port)"
        ]

        // Route stdout/stderr to a log file so pipe buffers never block uvicorn
        let logURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs/Wipa/openthai-asr.log")
        try? FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        if let fh = try? FileHandle(forWritingTo: logURL) {
            _ = try? fh.seekToEnd()
            proc.standardOutput = fh
            proc.standardError = fh
        } else {
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
        }

        proc.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.sidecarProcess === proc {
                    self.sidecarProcess = nil
                    self.isLocalServerManaged = false
                    self.serverReachable = false
                }
            }
        }

        do {
            try proc.run()
            self.sidecarProcess = proc
            self.isLocalServerManaged = true
            self.statusNote = L10n.t("กำลังเปิด OpenThai ASR Local Server (พอร์ต \(port))...", "Starting OpenThai ASR Local Server (port \(port))...")
            WipaLogger.shared.info("OpenThaiASR", "Started managed Local ASR sidecar (pid=\(proc.processIdentifier), port=\(port), appDir=\(appDir.path))")
        } catch {
            statusNote = L10n.t("ไม่สามารถเปิด Local Server ได้: \(error.localizedDescription)", "Failed to start Local Server: \(error.localizedDescription)")
            WipaLogger.shared.error("OpenThaiASR", "Failed to start managed sidecar: \(error.localizedDescription)")
        }
    }

    func waitUntilSidecarReady(baseURL: String, maxAttempts: Int = 18) async {
        for _ in 0..<maxAttempts {
            if await pingASRServer(baseURL: baseURL) {
                serverReachable = true
                statusNote = L10n.t("OpenThai ASR Local Server ทำงานพร้อมแล้ว", "OpenThai ASR Local Server is running and ready")
                WipaLogger.shared.info("OpenThaiASR", "Managed Local ASR sidecar is ready (diarization=\(diarizationReady))")
                return
            }
            try? await Task.sleep(nanoseconds: 750_000_000)
        }
        statusNote = L10n.t("กำลังโหลดโมเดล OpenThai ASR... (กดทดสอบ ASR อีกครั้งในไม่กี่วินาที)", "Still loading OpenThai ASR models... (click Test ASR in a moment)")
    }

    func stopLocalSidecar() {
        if let proc = sidecarProcess {
            if proc.isRunning {
                proc.terminate()
            }
            WipaLogger.shared.info("OpenThaiASR", "Stopped managed Local ASR sidecar")
        }
        sidecarProcess = nil
        isLocalServerManaged = false
        serverReachable = false
        whisperReady = false
        statusNote = ""
    }

    // MARK: - 1-Click Local ASR Model Management (Install / Update / Delete)

    func isModelInstalled(_ kind: LocalASRModelKind) -> Bool {
        switch kind {
        case .openThaiStreaming: return isLocalASRModelDownloaded
        case .whisperMultilingual: return isLocalWhisperModelDownloaded
        }
    }

    func modelDirectory(for kind: LocalASRModelKind) -> URL {
        externalModelsDirectory.appendingPathComponent(kind.directoryName, isDirectory: true)
    }

    func installedSizeLabel(for kind: LocalASRModelKind) -> String? {
        guard isModelInstalled(kind) else { return nil }
        let dir = modelDirectory(for: kind)
        let bytes = Self.directorySizeBytes(at: dir)
        guard bytes > 0 else { return kind.approxSizeHint }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    private func resolveSetupScriptURL(named scriptName: String) -> URL? {
        var candidates: [URL] = []
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent(scriptName))
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        candidates.append(cwd.appendingPathComponent("scripts/\(scriptName)"))
        candidates.append(cwd.deletingLastPathComponent().appendingPathComponent("scripts/\(scriptName)"))
        let home = FileManager.default.homeDirectoryForCurrentUser
        candidates.append(home.appendingPathComponent("projects/Wipa/scripts/\(scriptName)"))
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    func installOrUpdateModel(_ kind: LocalASRModelKind, baseURL: String) async {
        guard activeModelOperation == nil else { return }
        guard let scriptURL = resolveSetupScriptURL(named: kind.setupScriptName) else {
            modelOperationError = L10n.t(
                "ไม่พบสคริปต์ติดตั้ง \(kind.setupScriptName) กรุณาอัปเดตหรือบิลด์ Wipa.app ใหม่",
                "Setup script \(kind.setupScriptName) not found. Please rebuild or update Wipa.app."
            )
            return
        }

        let wasInstalled = isModelInstalled(kind)
        activeModelOperation = kind
        modelOperationError = nil
        modelOperationStatus = wasInstalled
            ? L10n.t("กำลังอัปเดต \(kind.displayName)...", "Updating \(kind.displayName)...")
            : L10n.t("กำลังดาวน์โหลดและติดตั้ง \(kind.displayName) (\(kind.approxSizeHint))...", "Downloading & installing \(kind.displayName) (\(kind.approxSizeHint))...")

        WipaLogger.shared.info("ASRModel", "Running \(scriptURL.path) for \(kind.rawValue)")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/bash")
        proc.arguments = [scriptURL.path]
        var env = ProcessInfo.processInfo.environment
        let extraPaths = ["/opt/homebrew/bin", "/usr/local/bin", "\(FileManager.default.homeDirectoryForCurrentUser.path)/.local/bin"]
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = (extraPaths + [existingPath]).joined(separator: ":")
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        modelOperationProcess = proc

        final class OutputCollector: @unchecked Sendable {
            private let lock = NSLock()
            private var lines: [String] = []
            func append(_ line: String) {
                lock.lock()
                lines.append(line)
                if lines.count > 80 { lines.removeFirst(lines.count - 80) }
                lock.unlock()
            }
            func tail(_ n: Int = 6) -> String {
                lock.lock()
                defer { lock.unlock() }
                return lines.suffix(n).joined(separator: "\n")
            }
        }
        let collector = OutputCollector()

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let rawLines = chunk
                .replacingOccurrences(of: "\r", with: "\n")
                .split(separator: "\n")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for line in rawLines {
                collector.append(line)
            }
            if let lastLine = rawLines.last {
                Task { @MainActor in
                    guard let self, self.activeModelOperation == kind else { return }
                    self.modelOperationStatus = String(lastLine.prefix(110))
                }
            }
        }

        let exitCode: Int32 = await withCheckedContinuation { continuation in
            proc.terminationHandler = { finished in
                pipe.fileHandleForReading.readabilityHandler = nil
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try proc.run()
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                collector.append(error.localizedDescription)
                continuation.resume(returning: -1)
            }
        }

        let wasCancelled = (modelOperationProcess == nil)
        modelOperationProcess = nil
        activeModelOperation = nil
        modelInventoryRevision += 1

        if wasCancelled {
            modelOperationStatus = L10n.t("ยกเลิกการติดตั้งแล้ว", "Model installation cancelled")
            return
        }

        if exitCode == 0 {
            WipaSoundService.shared.playSuccess()
            modelOperationError = nil
            modelOperationStatus = wasInstalled
                ? L10n.t("อัปเดต \(kind.displayName) สำเร็จแล้ว", "Updated \(kind.displayName)")
                : L10n.t("ติดตั้ง \(kind.displayName) สำเร็จแล้ว", "Installed \(kind.displayName)")
            WipaLogger.shared.info("ASRModel", "Install/update succeeded for \(kind.rawValue)")

            // Restart managed sidecar so newly downloaded weights are picked up immediately
            if isLocalServerManaged || WipaStore.shared.settings.autoStartLocalASR {
                startLocalSidecarIfAvailable(baseURL: baseURL)
                await waitUntilSidecarReady(baseURL: baseURL)
            } else {
                _ = await pingASRServer(baseURL: baseURL)
            }
        } else {
            let tail = collector.tail(5)
            WipaLogger.shared.error("ASRModel", "Install/update failed for \(kind.rawValue) (exit=\(exitCode)): \(tail)")
            modelOperationStatus = ""
            modelOperationError = L10n.t(
                "ติดตั้งไม่สำเร็จ (exit \(exitCode)): \(tail)",
                "Installation failed (exit \(exitCode)): \(tail)"
            )
        }
    }

    func cancelModelOperation() {
        if let proc = modelOperationProcess {
            if proc.isRunning {
                proc.terminate()
            }
        }
        modelOperationProcess = nil
        activeModelOperation = nil
        modelOperationStatus = L10n.t("ยกเลิกการติดตั้งแล้ว", "Installation cancelled")
    }

    func deleteModel(_ kind: LocalASRModelKind, baseURL: String) async {
        guard activeModelOperation == nil else { return }
        let wasManaged = isLocalServerManaged
        if wasManaged {
            stopLocalSidecar()
        }

        let dir = modelDirectory(for: kind)
        do {
            if FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.removeItem(at: dir)
            }
            modelOperationError = nil
            modelOperationStatus = L10n.t("ลบโมเดล \(kind.displayName) แล้ว", "Deleted \(kind.displayName)")
            modelInventoryRevision += 1
            WipaLogger.shared.info("ASRModel", "Deleted local model directory: \(dir.path)")

            if wasManaged && (isLocalASRModelDownloaded || isLocalWhisperModelDownloaded) {
                startLocalSidecarIfAvailable(baseURL: baseURL)
                await waitUntilSidecarReady(baseURL: baseURL)
            } else {
                _ = await pingASRServer(baseURL: baseURL)
            }
        } catch {
            modelOperationError = L10n.t("ลบโมเดลไม่สำเร็จ: \(error.localizedDescription)", "Failed to delete model: \(error.localizedDescription)")
            WipaLogger.shared.error("ASRModel", "Failed to delete \(dir.path): \(error.localizedDescription)")
        }
    }

    private static func directorySizeBytes(at url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            total += Int64(size)
        }
        return total
    }

    /// Fast (~20-40ms) 192-dim TitaNet speaker embedding extraction from raw 16kHz mono Float32 PCM
    /// for real-time speaker-change detection during Live Video & Meeting Subtitles.
    func extractSpeakerEmbedding(pcm16k: [Float], baseURL: String) async -> [Float]? {
        guard serverReachable, pcm16k.count >= 12_800 else { return nil }
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmedBase)/v1/speaker_embedding") else { return nil }

        // Cap at 4.0s (64,000 samples) to keep latency ~20-40ms
        let slice = pcm16k.count > 64_000 ? Array(pcm16k.suffix(64_000)) : pcm16k
        let body = slice.withUnsafeBufferPointer { Data(buffer: $0) }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 1.5
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            struct EmbeddingResp: Decodable { let embedding: [Float]? }
            let decoded = try JSONDecoder().decode(EmbeddingResp.self, from: data)
            return decoded.embedding
        } catch {
            return nil
        }
    }

    // MARK: - Helpers

    private func makeWebSocketURL(from baseURL: String, path: String) throws -> URL {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.hasPrefix("https://") {
            trimmed = "wss://" + trimmed.dropFirst(8)
        } else if trimmed.hasPrefix("http://") {
            trimmed = "ws://" + trimmed.dropFirst(7)
        } else if !trimmed.hasPrefix("ws://") && !trimmed.hasPrefix("wss://") {
            trimmed = "ws://" + trimmed
        }
        guard let url = URL(string: trimmed + path) else {
            throw NSError(domain: "Wipa.OpenThai", code: 5, userInfo: [NSLocalizedDescriptionKey: "WebSocket URL ไม่ถูกต้อง"])
        }
        return url
    }

    private static func computeLevel(from buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0.1 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0.1 }
        var sum: Float = 0
        for i in 0..<frameLength {
            let s = channelData[i]
            sum += s * s
        }
        let rms = sqrt(sum / Float(frameLength))
        return max(0.06, min(1.0, rms * 14.0))
    }
}
