import Foundation
import AVFoundation
import CoreMedia

extension SystemMeetingCaptureService {
    // MARK: - Merge Mic + System Audio into a single playback M4A

    func mergeAudioTracks(micURL: URL, systemURL: URL, outputURL: URL) async -> URL? {
        let composition = AVMutableComposition()
        let micAsset = AVURLAsset(url: micURL)
        let sysAsset = AVURLAsset(url: systemURL)

        do {
            if let micTrack = try await micAsset.loadTracks(withMediaType: .audio).first,
               let compMic = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let dur = try await micAsset.load(.duration)
                try compMic.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: micTrack, at: .zero)
            }
            if let sysTrack = try await sysAsset.loadTracks(withMediaType: .audio).first,
               let compSys = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let dur = try await sysAsset.load(.duration)
                try compSys.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: sysTrack, at: .zero)
            }
        } catch {
            return nil
        }

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            return nil
        }
        exporter.outputURL = outputURL
        exporter.outputFileType = .m4a

        await exporter.export()
        return exporter.status == .completed ? outputURL : nil
    }

    func formatTime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
