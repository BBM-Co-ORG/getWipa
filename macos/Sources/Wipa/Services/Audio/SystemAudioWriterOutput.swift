import Foundation
import AVFoundation
import ScreenCaptureKit
import CoreMedia

final class SystemAudioWriterOutput: NSObject, SCStreamOutput, SCStreamDelegate {
    private let assetWriter: AVAssetWriter?
    private let audioInput: AVAssetWriterInput?
    private var hasStartedSession = false
    private var lastAppendedPTS: CMTime = .invalid
    private var hasReportedWriterFailure = false
    private(set) var sampleCount = 0
    var isPaused = false {
        didSet {
            if isPaused && !pcmBatch.isEmpty {
                let batch = pcmBatch
                pcmBatch.removeAll(keepingCapacity: true)
                onPCMMono16k?(batch)
            }
        }
    }
    var onAudioLevel: ((Float) -> Void)?
    var onPCMMono16k: (([Float]) -> Void)?
    var onStreamStoppedWithError: ((SCStream, Error) -> Void)?
    var onWriterError: ((Error) -> Void)?
    private var lastLevelDispatchTime: CFAbsoluteTime = 0
    private var pcmBatch: [Float] = []
    private let pcmBatchTargetSamples = 2400 // ~150ms at 16kHz to avoid ~100+ MainActor hops/sec

    init(outputURL: URL?) throws {
        if let outputURL {
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try? FileManager.default.removeItem(at: outputURL)
            }
            let writer = try AVAssetWriter(outputURL: outputURL, fileType: .m4a)
            // Flush fragmented MP4 headers periodically so recorded audio remains playable
            // even if writing is interrupted (e.g. Disk Full or unexpected app termination).
            writer.movieFragmentInterval = CMTime(seconds: 10, preferredTimescale: 600)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128000
            ]
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
            input.expectsMediaDataInRealTime = true
            if writer.canAdd(input) {
                writer.add(input)
            }
            self.assetWriter = writer
            self.audioInput = input
        } else {
            // Stream-only mode (e.g. standalone Live Video Subtitles): zero disk writes, never hits Disk Full
            self.assetWriter = nil
            self.audioInput = nil
        }
        super.init()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, !isPaused else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer),
              CMSampleBufferIsValid(sampleBuffer) else { return }

        if let level = Self.computeRMSLevel(from: sampleBuffer) {
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastLevelDispatchTime >= 0.10 {
                lastLevelDispatchTime = now
                onAudioLevel?(level)
            }
        }
        if let onPCMMono16k, let mono16k = Self.extractMono16k(from: sampleBuffer) {
            pcmBatch.append(contentsOf: mono16k)
            if pcmBatch.count >= pcmBatchTargetSamples {
                let batch = pcmBatch
                pcmBatch.removeAll(keepingCapacity: true)
                onPCMMono16k(batch)
            }
        }

        guard let assetWriter, let audioInput else {
            sampleCount += 1
            return
        }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if !hasStartedSession {
            guard assetWriter.startWriting() else {
                if !hasReportedWriterFailure, let err = assetWriter.error {
                    hasReportedWriterFailure = true
                    onWriterError?(err)
                }
                return
            }
            assetWriter.startSession(atSourceTime: pts)
            hasStartedSession = true
        }

        if audioInput.isReadyForMoreMediaData && assetWriter.status == .writing {
            if !lastAppendedPTS.isValid || CMTimeCompare(pts, lastAppendedPTS) > 0 {
                if audioInput.append(sampleBuffer) {
                    sampleCount += 1
                    lastAppendedPTS = pts
                } else if !hasReportedWriterFailure {
                    hasReportedWriterFailure = true
                    let err = assetWriter.error ?? NSError(
                        domain: "Wipa.SystemAudioWriter",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to append system audio buffer (status=\(assetWriter.status.rawValue))"]
                    )
                    onWriterError?(err)
                }
            }
        } else if assetWriter.status == .failed && !hasReportedWriterFailure {
            hasReportedWriterFailure = true
            let err = assetWriter.error ?? NSError(
                domain: "Wipa.SystemAudioWriter",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter entered failed state"]
            )
            onWriterError?(err)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onStreamStoppedWithError?(stream, error)
    }

    private static func computeRMSLevel(from sampleBuffer: CMSampleBuffer) -> Float? {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return nil }
        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
        guard status == kCMBlockBufferNoErr, let ptr = dataPointer, length >= MemoryLayout<Float>.size else { return nil }

        let floatCount = min(length / MemoryLayout<Float>.size, 1024)
        let floatPtr = UnsafeRawPointer(ptr).bindMemory(to: Float.self, capacity: floatCount)
        var sum: Float = 0
        for i in 0..<floatCount {
            let v = floatPtr[i]
            if v.isFinite {
                sum += v * v
            }
        }
        let rms = sqrt(sum / Float(max(floatCount, 1)))
        return min(1.0, rms * 8.0)
    }

    /// Extracts Float32 PCM samples from ScreenCaptureKit's CMSampleBuffer (handles both interleaved & non-interleaved AudioBufferList) and downsamples to 16kHz mono.
    private static func extractMono16k(from sampleBuffer: CMSampleBuffer) -> [Float]? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return nil
        }
        let asbd = asbdPtr.pointee
        guard asbd.mFormatID == kAudioFormatLinearPCM,
              (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0 else {
            return nil
        }

        let numSamples = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numSamples > 0 else { return nil }

        var blockBuffer: CMBlockBuffer?
        let maxBuffers = 2
        let listSize = MemoryLayout<AudioBufferList>.size + max(0, maxBuffers - 1) * MemoryLayout<AudioBuffer>.size
        let rawList = UnsafeMutableRawPointer.allocate(byteCount: listSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawList.deallocate() }
        let ablPtr = rawList.bindMemory(to: AudioBufferList.self, capacity: 1)

        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: listSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }

        let buffers = UnsafeMutableAudioBufferListPointer(ablPtr)
        guard let firstBuf = buffers.first, let firstData = firstBuf.mData else { return nil }

        let sampleRate = max(8000.0, asbd.mSampleRate)
        let step = max(1.0, sampleRate / 16000.0)
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0

        if isNonInterleaved {
            let framesPerBuf = Int(firstBuf.mDataByteSize) / MemoryLayout<Float>.size
            guard framesPerBuf > 0 else { return nil }
            let outCount = max(1, Int(Double(framesPerBuf) / step))
            var mono = [Float]()
            mono.reserveCapacity(outCount)
            let bufCount = buffers.count
            // Boxcar anti-aliasing average across each decimation window (e.g. 3 frames for 48kHz -> 16kHz)
            // so high-frequency BGM/sibilants do not alias into the 0-8kHz speech band.
            for outIdx in 0..<outCount {
                let startFrame = min(framesPerBuf - 1, Int(Double(outIdx) * step))
                let endFrame = min(framesPerBuf, max(startFrame + 1, Int(Double(outIdx + 1) * step)))
                var windowSum: Float = 0
                var windowCount = 0
                for f in startFrame..<endFrame {
                    var chSum: Float = 0
                    var validCh = 0
                    for bIdx in 0..<bufCount {
                        guard let mData = buffers[bIdx].mData else { continue }
                        let bFrames = Int(buffers[bIdx].mDataByteSize) / MemoryLayout<Float>.size
                        guard f < bFrames else { continue }
                        let v = mData.assumingMemoryBound(to: Float.self)[f]
                        if v.isFinite {
                            chSum += v
                            validCh += 1
                        }
                    }
                    if validCh > 0 {
                        windowSum += chSum / Float(validCh)
                        windowCount += 1
                    }
                }
                mono.append(windowCount > 0 ? (windowSum / Float(windowCount)) : 0)
            }
            return mono
        } else {
            let channels = max(1, Int(asbd.mChannelsPerFrame))
            let totalFloats = Int(firstBuf.mDataByteSize) / MemoryLayout<Float>.size
            let frameCount = totalFloats / channels
            guard frameCount > 0 else { return nil }
            let floatPtr = firstData.assumingMemoryBound(to: Float.self)
            let outCount = max(1, Int(Double(frameCount) / step))
            var mono = [Float]()
            mono.reserveCapacity(outCount)
            for outIdx in 0..<outCount {
                let startFrame = min(frameCount - 1, Int(Double(outIdx) * step))
                let endFrame = min(frameCount, max(startFrame + 1, Int(Double(outIdx + 1) * step)))
                var windowSum: Float = 0
                var windowCount = 0
                for f in startFrame..<endFrame {
                    var chSum: Float = 0
                    for ch in 0..<channels {
                        let v = floatPtr[f * channels + ch]
                        if v.isFinite { chSum += v }
                    }
                    windowSum += chSum / Float(channels)
                    windowCount += 1
                }
                mono.append(windowCount > 0 ? (windowSum / Float(windowCount)) : 0)
            }
            return mono
        }
    }

    func finish() async -> (completed: Bool, sampleCount: Int) {
        if !pcmBatch.isEmpty {
            let batch = pcmBatch
            pcmBatch.removeAll(keepingCapacity: false)
            onPCMMono16k?(batch)
        }
        guard let assetWriter, let audioInput else {
            return (false, sampleCount)
        }
        guard hasStartedSession, assetWriter.status == .writing else {
            // Only cancelWriting() (which deletes the output file) when no audio was written.
            // If writer failed mid-recording after flushing fragments, keep the partial file intact.
            if !hasStartedSession || sampleCount == 0 {
                assetWriter.cancelWriting()
            }
            return (false, sampleCount)
        }
        audioInput.markAsFinished()
        await withCheckedContinuation { continuation in
            assetWriter.finishWriting {
                continuation.resume()
            }
        }
        return (assetWriter.status == .completed && sampleCount > 0, sampleCount)
    }
}
