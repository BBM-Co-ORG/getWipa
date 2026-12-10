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
    /// so long dictations/meetings never hit Apple's ~60-second recognition limit.
    func transcribeAudioFile(url: URL, language: SpeechLanguage) async throws -> String {
        let authorized = await requestPermission()
        guard authorized else {
            throw NSError(
                domain: "Wipa.Speech",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "ไม่ได้รับสิทธิ์ Apple Speech Recognition กรุณาอนุญาตใน System Settings > Privacy & Security > Speech Recognition หรือเลือกใช้ OpenThai 2.0 ASR Streaming"]
            )
        }

        let localeID = language.appleLocaleIdentifier
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)), recognizer.isAvailable else {
            throw NSError(
                domain: "Wipa.Speech",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "ตัวรู้จำเสียง Apple Speech สำหรับ \(localeID) ยังไม่พร้อมใช้งานบนเครื่องนี้"]
            )
        }

        let chunkURLs = try splitAudioIntoChunksIfNeeded(url: url, chunkDurationSeconds: 45.0)
        defer {
            for chunk in chunkURLs where chunk != url {
                try? FileManager.default.removeItem(at: chunk)
            }
        }

        WipaLogger.shared.info("AppleSpeech", "Transcribing \(chunkURLs.count) chunk(s) with locale \(localeID)")
        var transcripts: [String] = []

        for (index, chunkURL) in chunkURLs.enumerated() {
            do {
                let piece = try await transcribeSingleChunk(url: chunkURL, recognizer: recognizer)
                let cleaned = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                WipaLogger.shared.info("AppleSpeech", "Chunk \(index + 1)/\(chunkURLs.count) -> \(cleaned.count) chars")
                if !cleaned.isEmpty {
                    transcripts.append(cleaned)
                }
            } catch {
                WipaLogger.shared.warning("AppleSpeech", "Chunk \(index + 1)/\(chunkURLs.count) failed: \(error.localizedDescription)")
                if chunkURLs.count == 1 {
                    throw error
                }
            }
        }

        return transcripts.joined(separator: " ")
    }

    private func transcribeSingleChunk(url: URL, recognizer: SFSpeechRecognizer) async throws -> String {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        if #available(macOS 13.0, *) {
            request.addsPunctuation = true
        }

        return try await withCheckedThrowingContinuation { continuation in
            var didResume = false
            recognizer.recognitionTask(with: request) { result, error in
                if didResume { return }
                if let error {
                    didResume = true
                    continuation.resume(throwing: error)
                    return
                }
                if let result, result.isFinal {
                    didResume = true
                    continuation.resume(returning: result.bestTranscription.formattedString)
                }
            }
        }
    }

    /// Slices audio files longer than `chunkDurationSeconds` into sequential WAV chunks using AVAudioFile
    private func splitAudioIntoChunksIfNeeded(url: URL, chunkDurationSeconds: Double) throws -> [URL] {
        let sourceFile = try AVAudioFile(forReading: url)
        let format = sourceFile.processingFormat
        let sampleRate = format.sampleRate
        let totalFrames = sourceFile.length
        let totalSeconds = Double(totalFrames) / max(sampleRate, 1.0)

        if totalSeconds <= chunkDurationSeconds {
            return [url]
        }

        WipaLogger.shared.info("AppleSpeech", "Audio length \(String(format: "%.1f", totalSeconds))s exceeds \(Int(chunkDurationSeconds))s — slicing into chunks")
        let framesPerChunk = AVAudioFramePosition(sampleRate * chunkDurationSeconds)
        var results: [URL] = []
        var offset: AVAudioFramePosition = 0
        var idx = 0

        while offset < totalFrames {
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
