import XCTest
@testable import Wipa

@MainActor
final class Phase0ArchitectureTests: XCTestCase {

    // MARK: - Phase 0.1: AudioSessionArbiter

    func testArbiterGrantsIdleResourceAndReleasesCleanly() {
        let arbiter = AudioSessionArbiter()

        let result = arbiter.acquire([.microphone], owner: .dictation)
        guard case .acquired(let lease) = result else {
            return XCTFail("Expected .acquired, got \(result)")
        }

        XCTAssertTrue(arbiter.isResourceInUse(.microphone))
        XCTAssertEqual(arbiter.activeOwner(for: .microphone), .dictation)
        XCTAssertFalse(arbiter.isResourceInUse(.systemAudio))

        arbiter.release(lease)
        XCTAssertFalse(arbiter.isResourceInUse(.microphone))
        XCTAssertNil(arbiter.activeOwner(for: .microphone))
    }

    func testArbiterProtectsMeetingCaptureFromDictationAndAssistantVoice() {
        let arbiter = AudioSessionArbiter()

        let meetingResult = arbiter.acquire([.microphone, .systemAudio], owner: .meetingCapture)
        XCTAssertTrue(meetingResult.isGranted)

        let dictationResult = arbiter.acquire([.microphone], owner: .dictation)
        guard case .rejected(let owners, let conflicting, let reason) = dictationResult else {
            return XCTFail("Expected .rejected when meetingCapture holds microphone, got \(dictationResult)")
        }
        XCTAssertEqual(owners, [.meetingCapture])
        XCTAssertEqual(conflicting, [.microphone])
        XCTAssertFalse(reason.isEmpty)

        let assistantResult = arbiter.acquire([.microphone], owner: .assistantVoice)
        guard case .rejected(let owners2, _, _) = assistantResult else {
            return XCTFail("Expected .rejected for assistantVoice while meetingCapture active")
        }
        XCTAssertEqual(owners2, [.meetingCapture])

        // Meeting lease must remain untouched
        XCTAssertEqual(arbiter.activeOwner(for: .microphone), .meetingCapture)
        XCTAssertEqual(arbiter.activeOwner(for: .systemAudio), .meetingCapture)
    }

    func testArbiterMeetingCapturePreemptsShortLivedDictation() {
        let arbiter = AudioSessionArbiter()
        var dictationPreempted = false

        let dictationResult = arbiter.acquire([.microphone, .localASRStream], owner: .dictation) {
            dictationPreempted = true
        }
        XCTAssertTrue(dictationResult.isGranted)

        let meetingResult = arbiter.acquire([.microphone, .systemAudio], owner: .meetingCapture)
        guard case .preemptedAndAcquired(let meetingLease, let preemptedLeases) = meetingResult else {
            return XCTFail("Expected .preemptedAndAcquired, got \(meetingResult)")
        }

        XCTAssertTrue(dictationPreempted)
        XCTAssertEqual(preemptedLeases.count, 1)
        XCTAssertEqual(preemptedLeases.first?.owner, .dictation)
        XCTAssertEqual(meetingLease.owner, .meetingCapture)
        XCTAssertEqual(arbiter.activeOwner(for: .microphone), .meetingCapture)
        XCTAssertEqual(arbiter.activeOwner(for: .systemAudio), .meetingCapture)
        XCTAssertFalse(arbiter.isResourceInUse(.localASRStream))
    }

    func testArbiterShortLivedOwnersPreemptEachOther() {
        let arbiter = AudioSessionArbiter()
        var dictationPreempted = false

        _ = arbiter.acquire([.microphone], owner: .dictation) {
            dictationPreempted = true
        }

        let assistantResult = arbiter.acquire([.microphone], owner: .assistantVoice)
        guard case .preemptedAndAcquired(let lease, let preempted) = assistantResult else {
            return XCTFail("Expected .preemptedAndAcquired, got \(assistantResult)")
        }

        XCTAssertTrue(dictationPreempted)
        XCTAssertEqual(preempted.map(\.owner), [.dictation])
        XCTAssertEqual(lease.owner, .assistantVoice)
        XCTAssertEqual(arbiter.activeOwner(for: .microphone), .assistantVoice)
    }

    func testArbiterAllowsNonOverlappingResourcesConcurrently() {
        let arbiter = AudioSessionArbiter()

        let sysResult = arbiter.acquire([.systemAudio, .screenCapture], owner: .meetingCapture)
        XCTAssertTrue(sysResult.isGranted)

        let micResult = arbiter.acquire([.microphone], owner: .dictation)
        guard case .acquired = micResult else {
            return XCTFail("Expected non-overlapping microphone lease to succeed, got \(micResult)")
        }

        XCTAssertEqual(arbiter.activeOwner(for: .systemAudio), .meetingCapture)
        XCTAssertEqual(arbiter.activeOwner(for: .microphone), .dictation)
    }

    func testArbiterSameOwnerReacquireDoesNotTriggerPreemptCallback() {
        let arbiter = AudioSessionArbiter()
        var preemptCalled = false

        _ = arbiter.acquire([.microphone], owner: .dictation) {
            preemptCalled = true
        }

        let second = arbiter.acquire([.microphone, .localASRStream], owner: .dictation)
        guard case .acquired = second else {
            return XCTFail("Expected .acquired on same-owner re-acquire, got \(second)")
        }
        XCTAssertFalse(preemptCalled)
        XCTAssertEqual(arbiter.leases(for: .dictation).count, 1)
    }

    // MARK: - Phase 0.2: Platform Hardware Ports

    func testMacOSDefaultHardwarePortsResolve() {
        let ports = PlatformHardwarePorts.macOSDefault
        XCTAssertTrue(ports.audioCapture === AudioRecorderService.shared)
        XCTAssertTrue(ports.audioPlayback === AudioRecorderService.shared)
        XCTAssertTrue(ports.systemAudio === SystemMeetingCaptureService.shared)
        XCTAssertTrue(ports.slideCapture === SystemMeetingCaptureService.shared)
        XCTAssertTrue(ports.textInjection === HotkeyAndPasteService.shared)
        XCTAssertTrue(ports.hotkeys === HotkeyAndPasteService.shared)
        XCTAssertTrue(ports.localActions === AgentExecutorService.shared)
        XCTAssertTrue(ports.arbiter === AudioSessionArbiter.shared)
    }

    // MARK: - Phase 0.3: Independent Feature Stores & Persistence

    private func makeTempStoreDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WipaPhase0Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testDictationHistoryStoreIsolationAndPersistence() throws {
        let dir = try makeTempStoreDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store1 = DictationHistoryStore(baseDirectory: dir)
        XCTAssertTrue(store1.entries.isEmpty)

        let entry = DictationEntry(
            rawText: "เอ่อ ทดสอบ",
            polishedText: "ทดสอบ",
            style: .casual,
            language: .thai,
            durationSeconds: 2.5,
            pastedAutomatically: true,
            providerUsed: .gemini,
            targetAppName: "Notes"
        )
        store1.append(entry)
        store1.flushPendingSaves()

        let store2 = DictationHistoryStore(baseDirectory: dir)
        XCTAssertEqual(store2.entries.count, 1)
        XCTAssertEqual(store2.entries.first?.polishedText, "ทดสอบ")
    }

    func testMeetingHistoryStoreHealsStaleProcessingAndDeletesFiles() throws {
        let dir = try makeTempStoreDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store1 = MeetingHistoryStore(baseDirectory: dir)
        let audioFile = "test-meeting.m4a"
        let slideFile = "test-slide.png"
        FileManager.default.createFile(atPath: store1.audioURL(for: audioFile).path, contents: Data([0x01]))
        FileManager.default.createFile(atPath: store1.slideURL(for: slideFile).path, contents: Data([0x02]))

        let slide = MeetingSlideSnapshot(timestamp: 10, imageFileName: slideFile, caption: "Intro", ocrText: "Slide 1")
        let meeting = MeetingRecording(
            title: "Weekly Sync",
            durationSeconds: 120,
            audioFileName: audioFile,
            slides: [slide],
            transcript: [TranscriptSegment(speaker: "Speaker 1", timestamp: "00:05", text: "Hello")],
            fullTranscriptText: "[00:05] Speaker 1: Hello",
            isProcessing: true
        )
        store1.upsert(meeting)
        store1.flushPendingSaves()

        // Reload should automatically heal stale isProcessing flag
        let store2 = MeetingHistoryStore(baseDirectory: dir)
        XCTAssertEqual(store2.meetings.count, 1)
        XCTAssertEqual(store2.meetings.first?.isProcessing, false)

        // Rename meeting & speaker
        store2.renameMeeting(id: meeting.id, to: "Q4 Planning")
        store2.renameSpeaker(in: meeting.id, from: "Speaker 1", to: "Alice")
        XCTAssertEqual(store2.meetings.first?.title, "Q4 Planning")
        XCTAssertEqual(store2.meetings.first?.transcript.first?.speaker, "Alice")

        // Delete meeting cleans up audio & slide files
        if let updated = store2.meetings.first {
            store2.deleteMeeting(updated)
        }
        XCTAssertTrue(store2.meetings.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store2.audioURL(for: audioFile).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store2.slideURL(for: slideFile).path))
    }

    func testLibraryAssistantAndTaskStoresWorkIndependently() throws {
        let dir = try makeTempStoreDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let library = LibraryStore(baseDirectory: dir)
        XCTAssertEqual(library.applyDictionary(to: "ทดสอบ วิภา เอไอ"), "ทดสอบ Wipa AI")

        let assistantHistory = AssistantHistoryStore(baseDirectory: dir)
        let log = AgentRunLog(userCommand: "สร้างงาน", assistantReply: "เรียบร้อย", actions: [])
        assistantHistory.append(log)
        assistantHistory.flushPendingSaves()

        let taskStore = TaskStore(baseDirectory: dir)
        taskStore.addTaskFromActionItem(ActionItem(title: "ส่งรายงาน", owner: "นัท", dueDate: "ศุกร์"), meetingTitle: "Weekly Sync")
        taskStore.flushPendingSaves()

        let reloadedAssistant = AssistantHistoryStore(baseDirectory: dir)
        let reloadedTasks = TaskStore(baseDirectory: dir)
        XCTAssertEqual(reloadedAssistant.logs.count, 1)
        XCTAssertEqual(reloadedTasks.tasks.count, 1)
        XCTAssertEqual(reloadedTasks.tasks.first?.title, "ส่งรายงาน")
    }
}
