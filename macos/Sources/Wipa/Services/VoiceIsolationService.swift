import Foundation
import AVFoundation
import AudioToolbox

/// Offline speech-isolation preprocessor powered by macOS native `AUSoundIsolation` (`kAudioUnitSubType_AUSoundIsolation`).
/// Strips background music, crowd noise, and room ambience into a temporary M4A without altering the original recording.
final class VoiceIsolationService {
    static let shared = VoiceIsolationService()

    private init() {}

    /// Returns the actual playable duration of an audio file in seconds, or 0 if unreadable.
    func audioDuration(of url: URL) -> TimeInterval {
        guard let file = try? AVAudioFile(forReading: url) else { return 0 }
        let sampleRate = file.processingFormat.sampleRate
        guard sampleRate > 0 else { return 0 }
        return Double(file.length) / sampleRate
    }

    /// Slices `[startTime, endTime]` (in seconds) from an audio file into a temporary `.m4a` clip.
    /// Caller is responsible for removing the returned temporary URL when finished.
    func extractAudioClip(from inputURL: URL, startTime: TimeInterval, endTime: TimeInterval) async -> URL? {
        let result = await Task.detached(priority: .userInitiated) { [self] in
            extractAudioClipSync(from: inputURL, startTime: startTime, endTime: endTime)
        }.value

        if let err = result.errorMessage {
            await WipaLogger.shared.warning("AudioSlice", "Failed to slice clip [\(String(format: "%.1f", startTime))..\(String(format: "%.1f", endTime))]s: \(err)")
        } else if let url = result.url {
            await WipaLogger.shared.info("AudioSlice", "Extracted clip [\(String(format: "%.1f", startTime))..\(String(format: "%.1f", endTime))]s -> \(url.lastPathComponent) (\(result.bytes) bytes)")
        }
        return result.url
    }

    private func extractAudioClipSync(
        from inputURL: URL,
        startTime: TimeInterval,
        endTime: TimeInterval
    ) -> (url: URL?, bytes: Int, errorMessage: String?) {
        do {
            let inFile = try AVAudioFile(forReading: inputURL)
            let format = inFile.processingFormat
            let sampleRate = format.sampleRate
            guard inFile.length > 0, sampleRate > 0 else {
                return (nil, 0, "Empty or unreadable audio file")
            }

            let totalDuration = Double(inFile.length) / sampleRate
            let clampedStart = max(0, min(startTime, totalDuration))
            let clampedEnd = max(clampedStart, min(endTime, totalDuration))
            guard clampedEnd - clampedStart >= 0.2 else {
                return (nil, 0, "Selected audio range is shorter than 0.2s")
            }

            let startFrame = AVAudioFramePosition(clampedStart * sampleRate)
            let endFrame = min(inFile.length, AVAudioFramePosition(clampedEnd * sampleRate))
            guard endFrame > startFrame else {
                return (nil, 0, "Invalid frame bounds")
            }

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("wipa-clip-\(UUID().uuidString).m4a")
            let aacSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVEncoderBitRateKey: 96_000
            ]
            let outFile = try AVAudioFile(forWriting: outputURL, settings: aacSettings)

            let chunkSize: AVAudioFrameCount = 4096
            guard let readBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize) else {
                try? FileManager.default.removeItem(at: outputURL)
                return (nil, 0, "Failed to allocate PCM buffer")
            }

            inFile.framePosition = startFrame
            var remainingFrames = endFrame - startFrame
            while remainingFrames > 0 {
                let toRead = AVAudioFrameCount(min(AVAudioFramePosition(chunkSize), remainingFrames))
                try inFile.read(into: readBuf, frameCount: toRead)
                if readBuf.frameLength == 0 { break }
                try outFile.write(from: readBuf)
                remainingFrames -= AVAudioFramePosition(readBuf.frameLength)
            }

            let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int) ?? 0
            guard size > 0 else {
                try? FileManager.default.removeItem(at: outputURL)
                return (nil, 0, "Extracted clip is empty")
            }
            return (outputURL, size, nil)
        } catch {
            return (nil, 0, error.localizedDescription)
        }
    }

    /// Runs native macOS Voice Isolation offline and writes the isolated speech to a temporary `.m4a` file.
    /// Caller is responsible for removing the returned temporary URL when finished.
    func isolateSpeech(from inputURL: URL) async -> URL? {
        let result = await Task.detached(priority: .userInitiated) { [self] in
            renderIsolatedSpeechSync(from: inputURL)
        }.value

        if let err = result.errorMessage {
            await WipaLogger.shared.warning("VoiceIsolation", "Voice isolation failed, using original audio: \(err)")
        } else if let url = result.url {
            await WipaLogger.shared.info("VoiceIsolation", "Isolated speech from \(inputURL.lastPathComponent) -> \(url.lastPathComponent) (\(result.bytes) bytes)")
        }
        return result.url
    }

    private func renderIsolatedSpeechSync(from inputURL: URL) -> (url: URL?, bytes: Int, errorMessage: String?) {
        do {
            let inFile = try AVAudioFile(forReading: inputURL)
            let format = inFile.processingFormat
            guard inFile.length > 0, format.sampleRate > 0 else { return (nil, 0, nil) }

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            let desc = AudioComponentDescription(
                componentType: kAudioUnitType_Effect,
                componentSubType: kAudioUnitSubType_AUSoundIsolation,
                componentManufacturer: kAudioUnitManufacturer_Apple,
                componentFlags: 0,
                componentFlagsMask: 0
            )
            let isolationUnit = AVAudioUnitEffect(audioComponentDescription: desc)

            if let tree = isolationUnit.auAudioUnit.parameterTree {
                tree.parameter(withAddress: AUParameterAddress(kAUSoundIsolationParam_WetDryMixPercent))?.value = 100.0
                tree.parameter(withAddress: AUParameterAddress(kAUSoundIsolationParam_SoundToIsolate))?.value = 1.0
            }

            engine.attach(player)
            engine.attach(isolationUnit)
            engine.connect(player, to: isolationUnit, format: format)
            engine.connect(isolationUnit, to: engine.mainMixerNode, format: format)

            let chunkSize: AVAudioFrameCount = 4096
            try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: chunkSize)
            try engine.start()

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("wipa-isolated-\(UUID().uuidString).m4a")
            let aacSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVEncoderBitRateKey: 96_000
            ]
            let outFile = try AVAudioFile(forWriting: outputURL, settings: aacSettings)

            guard let readBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize),
                  let renderBuf = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: chunkSize) else {
                return (nil, 0, nil)
            }

            player.play()
            while inFile.framePosition < inFile.length {
                let remaining = AVAudioFrameCount(min(AVAudioFramePosition(chunkSize), inFile.length - inFile.framePosition))
                try inFile.read(into: readBuf, frameCount: remaining)
                player.scheduleBuffer(readBuf, at: nil, options: [], completionHandler: nil)
                let status = try engine.renderOffline(remaining, to: renderBuf)
                if status == .success {
                    try outFile.write(from: renderBuf)
                } else if status == .cannotDoInCurrentContext {
                    continue
                } else {
                    break
                }
            }
            player.stop()
            engine.stop()

            let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int) ?? 0
            guard size > 0 else {
                try? FileManager.default.removeItem(at: outputURL)
                return (nil, 0, nil)
            }
            return (outputURL, size, nil)
        } catch {
            return (nil, 0, error.localizedDescription)
        }
    }
}
