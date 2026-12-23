import Foundation
import AppKit

struct PendingAccidentalMeetingStop {
    let title: String
    let template: SummaryTemplate
    let audioSource: MeetingAudioSource
    let durationSeconds: TimeInterval
    let audioFileName: String
    let micAudioFileName: String?
    let systemAudioFileName: String?
    let micOnlyURL: URL?
    let highlightTimestamps: [TimeInterval]
    let slides: [MeetingSlideSnapshot]
    let slideTimeline: [SlideTimelineEvent]
    let transcript: [TranscriptSegment]
    let liveDigests: [LiveMeetingBlockDigest]
    let filesToDeleteOnDiscard: [URL]
}

enum TranscriptRangeHelper {
    /// Parses `"MM:SS"`, `"HH:MM:SS"`, or plain seconds into `TimeInterval`. Returns `nil` if invalid.
    static func parseTimestamp(_ raw: String) -> TimeInterval? {
        let cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: "[] \t\n"))
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ":", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var nums: [Double] = []
        nums.reserveCapacity(parts.count)
        for part in parts {
            guard let val = Double(part), val.isFinite, val >= 0 else { return nil }
            nums.append(val)
        }
        switch nums.count {
        case 1:
            return nums[0]
        case 2:
            guard nums[1] < 60 else { return nil }
            return nums[0] * 60 + nums[1]
        case 3:
            guard nums[1] < 60, nums[2] < 60 else { return nil }
            return nums[0] * 3600 + nums[1] * 60 + nums[2]
        default:
            return nil
        }
    }

    static func formatTimestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    static func segmentStartTime(_ segment: TranscriptSegment) -> TimeInterval {
        if let start = segment.startTime, start.isFinite, start >= 0 {
            return start
        }
        return parseTimestamp(segment.timestamp) ?? 0
    }

    static func segmentTimeRange(
        for segment: TranscriptSegment,
        in segments: [TranscriptSegment],
        totalDuration: TimeInterval
    ) -> (start: TimeInterval, end: TimeInterval) {
        let start = max(0, segmentStartTime(segment))
        let maxEnd = totalDuration > start ? totalDuration : (start + 15.0)

        if let explicitEnd = segment.endTime, explicitEnd.isFinite, explicitEnd > start + 0.1 {
            return (start, min(explicitEnd, maxEnd))
        }

        if let idx = segments.firstIndex(where: { $0.id == segment.id }), idx + 1 < segments.count {
            let nextStart = segmentStartTime(segments[idx + 1])
            if nextStart > start + 0.2 {
                return (start, min(nextStart, maxEnd))
            }
        }

        return (start, min(start + 15.0, maxEnd))
    }

    static func replacingRange(
        in segments: [TranscriptSegment],
        targetSegmentID: UUID?,
        startTime: TimeInterval,
        endTime: TimeInterval,
        replacementText: String,
        diarizedSegments: [TranscriptSegment]?,
        defaultSpeaker: String = L10n.t("ผู้พูด", "Speaker")
    ) -> [TranscriptSegment] {
        let cleanText = replacementText.trimmingCharacters(in: .whitespacesAndNewlines)

        // Single-segment replacement: preserve ID, speaker, highlight, and track metadata
        if let targetID = targetSegmentID, let idx = segments.firstIndex(where: { $0.id == targetID }) {
            var updated = segments
            var seg = updated[idx]
            if let diarized = diarizedSegments, !diarized.isEmpty {
                let mergedText = diarized.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                if !mergedText.isEmpty {
                    seg.text = mergedText
                }
            } else if !cleanText.isEmpty {
                seg.text = cleanText
            }
            seg.translatedText = nil
            seg.startTime = startTime
            seg.endTime = endTime
            seg.timestamp = formatTimestamp(startTime)
            seg.refinementState = .final
            updated[idx] = seg
            return updated
        }

        // Time-range replacement: replace all segments whose start falls within [startTime, endTime)
        let matchingIndices = segments.indices.filter { idx in
            let s = segmentStartTime(segments[idx])
            return s >= startTime - 0.05 && s < endTime + 0.05
        }

        let inheritedSpeaker = matchingIndices.first.map { segments[$0].speaker } ?? defaultSpeaker
        let inheritedHighlighted = matchingIndices.contains { segments[$0].isHighlighted }
        let inheritedTrack = matchingIndices.first.flatMap { segments[$0].sourceTrack }

        let inserted: [TranscriptSegment]
        if let diarized = diarizedSegments, !diarized.isEmpty {
            inserted = diarized
        } else if !cleanText.isEmpty {
            inserted = [
                TranscriptSegment(
                    speaker: inheritedSpeaker,
                    timestamp: formatTimestamp(startTime),
                    text: cleanText,
                    isHighlighted: inheritedHighlighted,
                    translatedText: nil,
                    startTime: startTime,
                    endTime: endTime,
                    sourceTrack: inheritedTrack,
                    refinementState: .final
                )
            ]
        } else {
            return segments
        }

        let matchingSet = Set(matchingIndices)
        var result: [TranscriptSegment] = []
        result.reserveCapacity(segments.count - matchingIndices.count + inserted.count)

        var didInsert = false
        for (idx, seg) in segments.enumerated() {
            if matchingSet.contains(idx) {
                if !didInsert {
                    result.append(contentsOf: inserted)
                    didInsert = true
                }
                continue
            }
            if !didInsert && segmentStartTime(seg) > startTime {
                result.append(contentsOf: inserted)
                didInsert = true
            }
            result.append(seg)
        }
        if !didInsert {
            result.append(contentsOf: inserted)
        }
        return result
    }

    static func buildFullTranscriptText(from segments: [TranscriptSegment]) -> String {
        segments.map { "[\($0.timestamp)] \($0.speaker): \($0.text)" }.joined(separator: "\n")
    }

    static func removingSegments(in segments: [TranscriptSegment], ids: Set<UUID>) -> [TranscriptSegment] {
        guard !ids.isEmpty else { return segments }
        return segments.filter { !ids.contains($0.id) }
    }

    /// Groups selected segment IDs into ordered contiguous index runs so batch re-transcribe
    /// can process each contiguous block as a single audio slice sequentially.
    static func contiguousRuns(
        for selectedIDs: Set<UUID>,
        in segments: [TranscriptSegment]
    ) -> [[TranscriptSegment]] {
        guard !selectedIDs.isEmpty else { return [] }
        var runs: [[TranscriptSegment]] = []
        var currentRun: [TranscriptSegment] = []
        for seg in segments {
            if selectedIDs.contains(seg.id) {
                currentRun.append(seg)
            } else if !currentRun.isEmpty {
                runs.append(currentRun)
                currentRun = []
            }
        }
        if !currentRun.isEmpty {
            runs.append(currentRun)
        }
        return runs
    }

    /// Standard macOS Shift+Click range selection:
    /// - Normal click toggles `clickedID`, sets it as the new `anchorID`, and snapshots `baseSelection`.
    /// - Shift+Click keeps `anchorID` fixed and replaces the active range with `baseSelection ∪ [anchor...clicked]`,
    ///   allowing the user to both expand and shrink the selected range freely while holding Shift.
    static func applySelection(
        clickedID: UUID,
        isShiftPressed: Bool,
        in segments: [TranscriptSegment],
        selectedIDs: inout Set<UUID>,
        anchorID: inout UUID?,
        baseSelection: inout Set<UUID>
    ) {
        if isShiftPressed,
           let targetIdx = segments.firstIndex(where: { $0.id == clickedID }) {
            let resolvedAnchorIdx: Int? = {
                if let a = anchorID, let idx = segments.firstIndex(where: { $0.id == a }) {
                    return idx
                }
                if let firstSelectedIdx = segments.firstIndex(where: { selectedIDs.contains($0.id) }) {
                    anchorID = segments[firstSelectedIdx].id
                    baseSelection = selectedIDs
                    return firstSelectedIdx
                }
                return nil
            }()

            if let anchorIdx = resolvedAnchorIdx {
                let low = min(anchorIdx, targetIdx)
                let high = max(anchorIdx, targetIdx)
                var next = baseSelection
                for idx in low...high {
                    next.insert(segments[idx].id)
                }
                selectedIDs = next
                return
            }
        }

        if selectedIDs.contains(clickedID) {
            selectedIDs.remove(clickedID)
        } else {
            selectedIDs.insert(clickedID)
        }
        anchorID = clickedID
        baseSelection = selectedIDs
    }
}

struct SilenceGuardState: Equatable {
    static let autoStopCountdownDuration: Int = 10
    static let silenceThreshold: Float = 0.03
    static let hallucinationTriggerCount: Int = 6

    private static let silenceHallucinationTokens: Set<String> = [
        "so", "you", "thank you", "thanks", "thanks for watching", "thank you for watching",
        "okay", "ok", "hmm", "hm", "uh", "um", "ah", "oh", "yeah", "yes", "bye", "bye bye",
        "subtitles by", "amara.org", "ครับ", "ค่ะ", "อืม", "เอ่อ"
    ]

    var continuousSilenceSeconds: Int = 0
    var consecutiveHallucinationSegments: Int = 0
    var isShowingPrompt: Bool = false
    var countdownSeconds: Int? = nil

    enum Action: Equatable {
        case none
        case showPrompt
        case autoStop
        case maxDurationStop
    }

    /// Detects classic Whisper hallucinations produced on faint background noise / silence
    /// (e.g. "...", "so", "thank you", or the same phrase looped 3+ times).
    static func isLikelySilenceHallucination(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }

        let stripped = trimmed
            .trimmingCharacters(in: .punctuationCharacters.union(.symbols).union(.whitespacesAndNewlines))
            .lowercased()
        if stripped.isEmpty { return true }
        if silenceHallucinationTokens.contains(stripped) { return true }

        // Detect repetitive phrase loops (e.g. Japanese/Thai/English phrase repeated 3+ times)
        if stripped.count >= 24 {
            let parts = stripped
                .components(separatedBy: CharacterSet(charactersIn: " ,.、。!?"))
                .filter { $0.count >= 2 }
            if parts.count >= 6 {
                let uniqueCount = Set(parts).count
                if Double(uniqueCount) / Double(parts.count) <= 0.50 {
                    return true
                }
            }
        }
        return false
    }

    mutating func recordLiveSegment(text: String) {
        if Self.isLikelySilenceHallucination(text) {
            consecutiveHallucinationSegments += 1
        } else {
            consecutiveHallucinationSegments = 0
        }
    }

    mutating func tick(
        audioLevel: Float,
        enabled: Bool,
        thresholdMinutes: Int,
        autoStopEnabled: Bool,
        elapsedSeconds: TimeInterval = 0,
        maxRecordingHours: Int = 0,
        suppressSilence: Bool = false
    ) -> Action {
        if maxRecordingHours > 0 && elapsedSeconds >= Double(maxRecordingHours * 3600) {
            return .maxDurationStop
        }

        guard enabled else {
            reset()
            return .none
        }

        if suppressSilence {
            return .none
        }

        let isHallucinationLoop = consecutiveHallucinationSegments >= Self.hallucinationTriggerCount
        let isSilentTick = audioLevel < Self.silenceThreshold || isHallucinationLoop

        if isSilentTick {
            continuousSilenceSeconds += 1
            let thresholdSeconds = max(60, thresholdMinutes * 60)

            if continuousSilenceSeconds >= thresholdSeconds || isHallucinationLoop {
                if !isShowingPrompt {
                    isShowingPrompt = true
                    countdownSeconds = autoStopEnabled ? Self.autoStopCountdownDuration : nil
                    return .showPrompt
                }

                if autoStopEnabled {
                    if let remaining = countdownSeconds {
                        if remaining > 1 {
                            countdownSeconds = remaining - 1
                            return .none
                        } else {
                            countdownSeconds = 0
                            return .autoStop
                        }
                    } else {
                        countdownSeconds = Self.autoStopCountdownDuration
                        return .none
                    }
                } else {
                    countdownSeconds = nil
                    return .none
                }
            }
            return .none
        } else {
            reset()
            return .none
        }
    }

    mutating func reset() {
        continuousSilenceSeconds = 0
        consecutiveHallucinationSegments = 0
        isShowingPrompt = false
        countdownSeconds = nil
    }
}
