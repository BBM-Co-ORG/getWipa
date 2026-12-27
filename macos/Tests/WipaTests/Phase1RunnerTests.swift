import XCTest
import AVFoundation
import ScreenCaptureKit
@testable import Wipa

@MainActor
final class Phase1RunnerTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WipaPhase1Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testFeatureRunnersHaveIndependentBusyAndErrorState() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let settingsStore = SettingsStore(baseDirectory: dir, enableSystemSideEffects: false)
        let libraryStore = LibraryStore(baseDirectory: dir)
        let dictationHistory = DictationHistoryStore(baseDirectory: dir)
        let meetingHistory = MeetingHistoryStore(baseDirectory: dir)
        let assistantHistory = AssistantHistoryStore(baseDirectory: dir)
        let taskStore = TaskStore(baseDirectory: dir)

        let arbiter = AudioSessionArbiter()
        let ports = PlatformHardwarePorts(
            audioCapture: AudioRecorderService.shared,
            audioPlayback: AudioRecorderService.shared,
            systemAudio: SystemMeetingCaptureService.shared,
            slideCapture: SystemMeetingCaptureService.shared,
            textInjection: HotkeyAndPasteService.shared,
            hotkeys: HotkeyAndPasteService.shared,
            localActions: AgentExecutorService.shared,
            soundFeedback: WipaSoundService.shared,
            floatingBar: FloatingMeetingBarController.shared,
            arbiter: arbiter
        )

        let dictationRunner = DictationRunner(
            settingsStore: settingsStore,
            libraryStore: libraryStore,
            historyStore: dictationHistory,
            meetingHistory: meetingHistory,
            ports: ports,
            openThaiStream: .shared,
            contextService: .shared,
            ai: .shared,
            hud: .shared
        )
        let assistantRunner = AssistantRunner(
            settingsStore: settingsStore,
            historyStore: assistantHistory,
            taskStore: taskStore,
            meetingHistory: meetingHistory,
            ports: ports,
            openThaiStream: .shared,
            ai: .shared,
            hud: .shared
        )
        let postProcessRunner = MeetingPostProcessRunner(
            settingsStore: settingsStore,
            libraryStore: libraryStore,
            meetingHistory: meetingHistory,
            ai: .shared
        )
        let meetingCaptureRunner = MeetingCaptureRunner(
            settingsStore: settingsStore,
            meetingHistory: meetingHistory,
            postProcessRunner: postProcessRunner,
            ports: ports,
            systemCapture: .shared,
            ai: .shared,
            hud: .shared
        )

        // Independent busy state: Dictation busy must NOT block Assistant
        dictationRunner.isBusy = true
        XCTAssertTrue(dictationRunner.isBusy)
        XCTAssertFalse(assistantRunner.isBusy)

        assistantRunner.isBusy = true
        dictationRunner.isBusy = false
        XCTAssertFalse(dictationRunner.isBusy)
        XCTAssertTrue(assistantRunner.isBusy)

        // Coordinator facade aggregates & clears runner error messages cleanly
        let facade = WipaCoordinator(
            dictationRunner: dictationRunner,
            assistantRunner: assistantRunner,
            meetingCaptureRunner: meetingCaptureRunner,
            meetingPostProcessRunner: postProcessRunner
        )
        assistantRunner.errorMessage = "Assistant error"
        XCTAssertEqual(facade.errorMessage, "Assistant error")
        facade.errorMessage = nil
        XCTAssertNil(assistantRunner.errorMessage)
        XCTAssertNil(facade.errorMessage)
    }

    func testMeetingPostProcessRunnerEditsHistoryWithoutHardwareLease() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let settingsStore = SettingsStore(baseDirectory: dir, enableSystemSideEffects: false)
        let libraryStore = LibraryStore(baseDirectory: dir)
        let meetingHistory = MeetingHistoryStore(baseDirectory: dir)

        let seg1 = TranscriptSegment(speaker: "A", timestamp: "00:00", text: "First")
        let seg2 = TranscriptSegment(speaker: "B", timestamp: "00:10", text: "Second")
        var meeting = MeetingRecording(
            title: "Design Review",
            durationSeconds: 60,
            audioFileName: "dummy.m4a",
            transcript: [seg1, seg2],
            fullTranscriptText: "[00:00] A: First\n[00:10] B: Second"
        )
        meeting.askHistory = [ChatMessage(role: "user", content: "Q?")]
        meetingHistory.upsert(meeting)

        let runner = MeetingPostProcessRunner(
            settingsStore: settingsStore,
            libraryStore: libraryStore,
            meetingHistory: meetingHistory,
            ai: .shared
        )

        runner.deleteTranscriptSegments(meetingID: meeting.id, segmentIDs: [seg1.id])
        XCTAssertEqual(meetingHistory.meetings.first?.transcript.count, 1)
        XCTAssertEqual(meetingHistory.meetings.first?.transcript.first?.text, "Second")

        runner.clearAskHistory(meetingID: meeting.id)
        XCTAssertTrue(meetingHistory.meetings.first?.askHistory.isEmpty == true)
    }

    func testDictationRunnerVoiceSubmitIntentExtraction() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let settingsStore = SettingsStore(baseDirectory: dir, enableSystemSideEffects: false)
        settingsStore.settings.enableVoiceAutoSubmit = true
        let runner = DictationRunner(
            settingsStore: settingsStore,
            libraryStore: LibraryStore(baseDirectory: dir),
            historyStore: DictationHistoryStore(baseDirectory: dir),
            meetingHistory: MeetingHistoryStore(baseDirectory: dir),
            ports: .macOSDefault,
            openThaiStream: .shared,
            contextService: .shared,
            ai: .shared,
            hud: .shared
        )

        let result = runner.extractVoiceSubmitIntent(from: "พรุ่งนี้เจอกันสิบโมง ส่งเลยครับ")
        XCTAssertTrue(result.shouldSubmit)
        XCTAssertEqual(result.cleanedText, "พรุ่งนี้เจอกันสิบโมง")
    }

    func testSystemAudioErrorClassificationAndRecoveryMessages() {
        let declinedErr = NSError(domain: SCStreamErrorDomain, code: SCStreamError.userDeclined.rawValue, userInfo: nil)
        let otherSCErr = NSError(domain: SCStreamErrorDomain, code: SCStreamError.failedToStart.rawValue, userInfo: nil)
        XCTAssertTrue(SystemMeetingCaptureService.isScreenCaptureUserDeclinedError(declinedErr))
        XCTAssertFalse(SystemMeetingCaptureService.isScreenCaptureUserDeclinedError(otherSCErr))

        let diskFullErr = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.diskFull.rawValue, userInfo: [NSLocalizedDescriptionKey: "Disk Full"])
        let genericErr = NSError(domain: "Wipa.Test", code: 99, userInfo: [NSLocalizedDescriptionKey: "Encoder reset"])
        XCTAssertTrue(SystemMeetingCaptureService.isDiskFullError(diskFullErr))
        XCTAssertFalse(SystemMeetingCaptureService.isDiskFullError(genericErr))

        let diskBanner = SystemMeetingCaptureService.writerFailureBanner(for: diskFullErr)
        XCTAssertTrue(diskBanner.contains("Disk Full"))

        let genericBanner = SystemMeetingCaptureService.writerFailureBanner(for: genericErr)
        XCTAssertTrue(genericBanner.contains("Encoder reset"))

        let realReasonMsg = MeetingCaptureRunner.systemAudioUnavailableMessage(detail: "Disk Full")
        XCTAssertTrue(realReasonMsg.contains("Disk Full"))
        XCTAssertFalse(realReasonMsg.contains("Screen & System Audio Recording"))

        let fallbackMsg = MeetingCaptureRunner.systemAudioUnavailableMessage(detail: nil)
        XCTAssertTrue(fallbackMsg.contains("Screen & System Audio Recording"))

        let preservedNotice = MeetingCaptureRunner.systemAudioMissingButPreservedNotice(
            detail: "Disk Full",
            slideCount: 158,
            transcriptCount: 705
        )
        XCTAssertTrue(preservedNotice.contains("Disk Full"))
        XCTAssertTrue(preservedNotice.contains("158"))
        XCTAssertTrue(preservedNotice.contains("705"))
    }
}
