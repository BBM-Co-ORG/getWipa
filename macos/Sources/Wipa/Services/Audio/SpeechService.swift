import Foundation
import Speech
import AVFoundation

@MainActor
final class SpeechService: ObservableObject {
    static let shared = SpeechService()

    @Published var authorizationStatus: SFSpeechRecognizerAuthorizationStatus = SFSpeechRecognizer.authorizationStatus()

    private init() {}

    func refreshStatus() {
        authorizationStatus = SFSpeechRecognizer.authorizationStatus()
    }

    func requestPermission() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized {
            authorizationStatus = current
            return true
        }
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { newStatus in
                continuation.resume(returning: newStatus)
            }
        }
        authorizationStatus = status
        return status == .authorized
    }

    /// Transcribes audio locally with Apple Speech. Automatically splits files >45s into 45-second chunks
    /// on a background thread so long dictations/meetings never block the UI or hit Apple's ~60-second recognition limit.
    func transcribeAudioFile(
        url: URL,
        language: SpeechLanguage,
        localeIdentifierOverride: String? = nil,
        treatNoSpeechAsEmpty: Bool = false,
        onProgress: (@MainActor (Int, Int) -> Void)? = nil
    ) async throws -> String {
        try Task.checkCancellation()
        let authorized = await requestPermission()
        guard authorized else {
            throw NSError(
                domain: "Wipa.Speech",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "ไม่ได้รับสิทธิ์ Apple Speech Recognition กรุณาอนุญาตใน System Settings > Privacy & Security > Speech Recognition หรือเลือกใช้ OpenThai 2.0 ASR Streaming"]
            )
        }

        let localeID = localeIdentifierOverride ?? language.appleLocaleIdentifier
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)), recognizer.isAvailable else {
            throw NSError(
                domain: "Wipa.Speech",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "ตัวรู้จำเสียง Apple Speech สำหรับ \(localeID) ยังไม่พร้อมใช้งานบนเครื่องนี้"]
            )
        }

        let chunkURLs = try await Task.detached(priority: .userInitiated) {
            try Self.splitAudioIntoChunksIfNeeded(url: url, chunkDurationSeconds: 45.0)
        }.value
        defer {
            for chunk in chunkURLs where chunk != url {
                try? FileManager.default.removeItem(at: chunk)
            }
        }

        WipaLogger.shared.info("AppleSpeech", "Transcribing \(chunkURLs.count) chunk(s) with locale \(localeID)")
        var transcripts: [String] = []

        for (index, chunkURL) in chunkURLs.enumerated() {
            try Task.checkCancellation()
            onProgress?(index + 1, chunkURLs.count)
            do {
                let piece = try await transcribeSingleChunk(url: chunkURL, recognizer: recognizer)
                let cleaned = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                WipaLogger.shared.info("AppleSpeech", "Chunk \(index + 1)/\(chunkURLs.count) -> \(cleaned.count) chars")
                if !cleaned.isEmpty {
                    transcripts.append(cleaned)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Self.isNoSpeechError(error) {
                    if treatNoSpeechAsEmpty || chunkURLs.count > 1 {
                        continue
                    }
                    throw error
                }
                WipaLogger.shared.warning("AppleSpeech", "Chunk \(index + 1)/\(chunkURLs.count) failed: \(error.localizedDescription)")
                if chunkURLs.count == 1 {
                    throw error
                }
            }
        }

        return transcripts.joined(separator: " ")
    }

    private nonisolated static func isNoSpeechError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == "kAFAssistantErrorDomain" && nsError.code == 1110 {
            return true
        }
        return error.localizedDescription.lowercased().contains("no speech detected")
    }

    private func transcribeSingleChunk(
        url: URL,
        recognizer: SFSpeechRecognizer,
        timeoutSeconds: TimeInterval = 45.0
    ) async throws -> String {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        if #available(macOS 13.0, *) {
            request.addsPunctuation = true
        }

        final class TaskBox: @unchecked Sendable {
            private let lock = NSLock()
            var didResume = false
            var recognitionTask: SFSpeechRecognitionTask?
            var timeoutTask: Task<Void, Never>?

            func tryClaimResume() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if didResume { return false }
                didResume = true
                return true
            }
        }
        let box = TaskBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let finish: @Sendable (Result<String, Error>) -> Void = { result in
                    guard box.tryClaimResume() else { return }
                    box.timeoutTask?.cancel()
                    box.timeoutTask = nil
                    switch result {
                    case .success(let text):
                        continuation.resume(returning: text)
                    case .failure(let error):
                        continuation.resume(throwing: error)
                    }
                }

                box.timeoutTask = Task {
                    try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                    box.recognitionTask?.cancel()
                    finish(.failure(NSError(
                        domain: "Wipa.Speech",
                        code: 3,
                        userInfo: [NSLocalizedDescriptionKey: "Apple Speech chunk timed out after \(Int(timeoutSeconds))s"]
                    )))
                }

                box.recognitionTask = recognizer.recognitionTask(with: request) { result, error in
                    if let error {
                        finish(.failure(error))
                        return
                    }
                    if let result, result.isFinal {
                        finish(.success(result.bestTranscription.formattedString))
                    }
                }
            }
        } onCancel: {
            box.timeoutTask?.cancel()
            box.recognitionTask?.cancel()
        }
    }

    /// Slices audio files longer than `chunkDurationSeconds` into sequential CAF chunks using AVAudioFile
    private nonisolated static func splitAudioIntoChunksIfNeeded(url: URL, chunkDurationSeconds: Double) throws -> [URL] {
        let sourceFile = try AVAudioFile(forReading: url)
        let format = sourceFile.processingFormat
        let sampleRate = format.sampleRate
        let totalFrames = sourceFile.length
        let totalSeconds = Double(totalFrames) / max(sampleRate, 1.0)

        if totalSeconds <= chunkDurationSeconds {
            return [url]
        }

        Task { @MainActor in
            WipaLogger.shared.info("AppleSpeech", "Audio length \(String(format: "%.1f", totalSeconds))s exceeds \(Int(chunkDurationSeconds))s — slicing into chunks")
        }
        let framesPerChunk = AVAudioFramePosition(sampleRate * chunkDurationSeconds)
        var results: [URL] = []
        var offset: AVAudioFramePosition = 0
        var idx = 0

        while offset < totalFrames {
            try Task.checkCancellation()
            let remaining = totalFrames - offset
            let framesToRead = AVAudioFrameCount(min(framesPerChunk, remaining))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesToRead) else { break }

            sourceFile.framePosition = offset
            try sourceFile.read(into: buffer, frameCount: framesToRead)

            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("wipa-chunk-\(UUID().uuidString)-\(idx).caf")
            let outFile = try AVAudioFile(forWriting: tempURL, settings: format.settings)
            try outFile.write(from: buffer)

            results.append(tempURL)
            offset += AVAudioFramePosition(framesToRead)
            idx += 1
        }

        return results.isEmpty ? [url] : results
    }
}
