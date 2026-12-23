import Foundation
import Combine
import AppKit

/// Thin backward-compatible Facade over independent feature runners during Modular Redesign (Phase 1–2).
///
/// Orchestration now lives in dedicated runners:
/// - `DictationRunner` (`Features/Dictation/DictationRunner.swift`)
/// - `AssistantRunner` (`Features/Assistant/AssistantRunner.swift`)
/// - `MeetingCaptureRunner` (`Features/Meetings/MeetingCaptureRunner.swift`)
/// - `MeetingPostProcessRunner` (`Features/Meetings/MeetingPostProcessRunner.swift`)
///
/// New views should observe the dedicated feature runner and feature store directly
/// rather than going through `WipaCoordinator.shared`.
@MainActor
final class WipaCoordinator: ObservableObject {
    static let shared = WipaCoordinator()

    let dictationRunner: DictationRunner
    let assistantRunner: AssistantRunner
    let meetingCaptureRunner: MeetingCaptureRunner
    let meetingPostProcessRunner: MeetingPostProcessRunner

    let store = WipaStore.shared
    let recorder = AudioRecorderService.shared
    let openThaiStream = OpenThaiStreamingService.shared
    let systemCapture = SystemMeetingCaptureService.shared
    let contextService = ActiveContextService.shared
    let ai = AIService.shared
    let hotkeys = HotkeyAndPasteService.shared
    let executor = AgentExecutorService.shared
    let hud = HUDStatusController.shared

    @Published private var localErrorMessage: String?
    private var cancellables: Set<AnyCancellable> = []

    // MARK: - Facade State Properties (Single Source of Truth in Feature Runners)

    /// Legacy aggregate busy flag. Feature views should observe `dictationRunner.isBusy`
    /// or `assistantRunner.isBusy` directly so features never block each other.
    var isBusy: Bool {
        dictationRunner.isBusy || assistantRunner.isBusy
    }

    var errorMessage: String? {
        get {
            localErrorMessage
                ?? dictationRunner.errorMessage
                ?? assistantRunner.errorMessage
                ?? meetingCaptureRunner.errorMessage
                ?? meetingPostProcessRunner.errorMessage
        }
        set {
            localErrorMessage = newValue
            if newValue == nil {
                dictationRunner.errorMessage = nil
                assistantRunner.errorMessage = nil
                meetingCaptureRunner.errorMessage = nil
                meetingPostProcessRunner.errorMessage = nil
            }
        }
    }

    var draftMeetingTitle: String {
        get { meetingCaptureRunner.draftMeetingTitle }
        set { meetingCaptureRunner.draftMeetingTitle = newValue }
    }

    var draftMeetingTemplate: SummaryTemplate {
        get { meetingCaptureRunner.draftMeetingTemplate }
        set { meetingCaptureRunner.draftMeetingTemplate = newValue }
    }

    var isConfirmingCancelMeeting: Bool {
        get { meetingCaptureRunner.isConfirmingCancelMeeting }
        set { meetingCaptureRunner.isConfirmingCancelMeeting = newValue }
    }

    var isShowingSilenceGuardPrompt: Bool {
        get { meetingCaptureRunner.isShowingSilenceGuardPrompt }
        set { meetingCaptureRunner.isShowingSilenceGuardPrompt = newValue }
    }

    var silenceGuardCountdownSeconds: Int? {
        get { meetingCaptureRunner.silenceGuardCountdownSeconds }
        set { meetingCaptureRunner.silenceGuardCountdownSeconds = newValue }
    }

    var pendingAccidentalMeetingStop: PendingAccidentalMeetingStop? {
        get { meetingCaptureRunner.pendingAccidentalMeetingStop }
        set { meetingCaptureRunner.pendingAccidentalMeetingStop = newValue }
    }

    var continuousSilenceSeconds: Int {
        get { meetingCaptureRunner.continuousSilenceSeconds }
        set { meetingCaptureRunner.continuousSilenceSeconds = newValue }
    }

    var isFinishingMeetingRecording: Bool {
        get { meetingCaptureRunner.isFinishingMeetingRecording }
        set { meetingCaptureRunner.isFinishingMeetingRecording = newValue }
    }

    var activeDictationContext: DictationContextSnapshot {
        get { dictationRunner.activeDictationContext }
        set { dictationRunner.activeDictationContext = newValue }
    }

    var activeDictationTriggerIsHold: Bool {
        get { dictationRunner.activeDictationTriggerIsHold }
        set { dictationRunner.activeDictationTriggerIsHold = newValue }
    }

    var activeDictationIsHandsFreeLocked: Bool {
        get { dictationRunner.activeDictationIsHandsFreeLocked }
        set { dictationRunner.activeDictationIsHandsFreeLocked = newValue }
    }

    var activeStreamingPurpose: AudioRecorderService.RecordingPurpose? {
        if dictationRunner.isStreamingActive { return .dictation }
        if assistantRunner.isStreamingActive { return .agentCommand }
        return nil
    }

    var activeProcessingMeetingIDs: Set<UUID> {
        meetingPostProcessRunner.activeProcessingMeetingIDs
    }

    var processingStatusByMeeting: [UUID: String] {
        meetingPostProcessRunner.processingStatusByMeeting
    }

    var translatingMeetingIDs: Set<UUID> {
        meetingPostProcessRunner.translatingMeetingIDs
    }

    var retranscribingSegmentIDs: Set<UUID> {
        meetingPostProcessRunner.retranscribingSegmentIDs
    }

    var retranscribingRangeMeetingIDs: Set<UUID> {
        meetingPostProcessRunner.retranscribingRangeMeetingIDs
    }

    var runningActionStartTimes: [UUID: Date] {
        assistantRunner.runningActionStartTimes
    }

    var activeMeetingAudioSource: MeetingAudioSource {
        meetingCaptureRunner.activeMeetingAudioSource
    }

    var isDictationRecordingActive: Bool {
        dictationRunner.isRecordingActive
    }

    var isAgentVoiceRecordingActive: Bool {
        assistantRunner.isVoiceRecordingActive
    }

    var isVoiceCommandEditActive: Bool {
        dictationRunner.isVoiceCommandEditActive
    }

    var isMeetingRecordingActive: Bool {
        meetingCaptureRunner.isMeetingRecordingActive
    }

    var isMeetingPaused: Bool {
        meetingCaptureRunner.isMeetingPaused
    }

    var activeMeetingElapsedTime: TimeInterval {
        meetingCaptureRunner.activeMeetingElapsedTime
    }

    var activeMeetingWaveform: [Float] {
        meetingCaptureRunner.activeMeetingWaveform
    }

    var activeMeetingHighlightCount: Int {
        meetingCaptureRunner.activeMeetingHighlightCount
    }

    // MARK: - Init & Setup

    private convenience init() {
        self.init(
            dictationRunner: .shared,
            assistantRunner: .shared,
            meetingCaptureRunner: .shared,
            meetingPostProcessRunner: .shared
        )
    }

    init(
        dictationRunner: DictationRunner,
        assistantRunner: AssistantRunner,
        meetingCaptureRunner: MeetingCaptureRunner,
        meetingPostProcessRunner: MeetingPostProcessRunner
    ) {
        self.dictationRunner = dictationRunner
        self.assistantRunner = assistantRunner
        self.meetingCaptureRunner = meetingCaptureRunner
        self.meetingPostProcessRunner = meetingPostProcessRunner

        dictationRunner.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        assistantRunner.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        meetingCaptureRunner.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        meetingPostProcessRunner.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    func setup() {
        WipaLogger.shared.info("App", "WipaCoordinator setup started (provider=\(store.settings.provider.rawValue), asr=\(store.settings.asrEngine.rawValue))")
        hotkeys.onDictationHotkey = { [weak self] in
            Task { @MainActor in
                await self?.toggleDictationRecording()
            }
        }
        hotkeys.onAgentHotkey = { [weak self] in
            Task { @MainActor in
                await self?.toggleAgentVoiceRecording()
            }
        }
        hotkeys.onSlideCaptureHotkey = { [weak self] in
            Task { @MainActor in
                await self?.handleSlideHotkeyTriggered()
            }
        }
        hotkeys.onHoldToTalkStart = { [weak self] isHandsFree in
            Task { @MainActor in
                await self?.dictationRunner.startRecording(isHold: !isHandsFree, isHandsFree: isHandsFree)
            }
        }
        hotkeys.onHoldToTalkRelease = { [weak self] in
            Task { @MainActor in
                await self?.dictationRunner.handleHoldToTalkRelease()
            }
        }
        hotkeys.onHoldToTalkAbort = { [weak self] in
            Task { @MainActor in
                await self?.cancelActiveVoiceRecording()
            }
        }
        hotkeys.registerHotkeys(
            dictationPreset: store.settings.dictationHotkey,
            agentPreset: store.settings.agentHotkey,
            slidePreset: store.settings.slideCaptureHotkey
        )
        hotkeys.configureHoldToTalkMonitor(
            preset: store.settings.holdToTalkKey,
            doubleTapEnabled: store.settings.enableDoubleTapHandsFree
        )
    }

    private func handleSlideHotkeyTriggered() async {
        guard isMeetingRecordingActive else {
            showHUDTransient(.error(L10n.t("กดเริ่มบันทึกประชุมก่อนเพื่อเก็บสไลด์", "Start a meeting recording first to capture slides")))
            return
        }
        await meetingCaptureRunner.captureMeetingSlide(alsoAddHighlight: true, markStarred: true)
    }

    // MARK: - Dictation Delegation

    func toggleDictationRecording() async {
        if assistantRunner.isVoiceRecordingActive {
            await assistantRunner.finishVoiceRecording()
            return
        }
        await dictationRunner.toggleRecording()
    }

    func startDictationRecording(isHold: Bool, isHandsFree: Bool, styleOverride: DictationStyle? = nil) async {
        await dictationRunner.startRecording(isHold: isHold, isHandsFree: isHandsFree, styleOverride: styleOverride)
    }

    func finishDictationRecording() async {
        await dictationRunner.finishRecording()
    }

    func cancelActiveVoiceRecording() async {
        if dictationRunner.isRecordingActive {
            await dictationRunner.cancelRecording()
        }
        if assistantRunner.isVoiceRecordingActive {
            await assistantRunner.cancelVoiceRecording()
        }
    }

    func cancelActiveProcessing() async {
        await dictationRunner.cancelActiveProcessing()
    }

    // MARK: - Meeting Live Capture Delegation

    func startMeetingRecording(source: MeetingAudioSource = .micAndSystem) async {
        await meetingCaptureRunner.startMeetingRecording(source: source)
    }

    func snoozeSilenceGuard() {
        meetingCaptureRunner.snoozeSilenceGuard()
    }

    func toggleMeetingPause() {
        meetingCaptureRunner.toggleMeetingPause()
    }

    func toggleAutoSlideCaptureDuringMeeting() {
        meetingCaptureRunner.toggleAutoSlideCaptureDuringMeeting()
    }

    func addMeetingHighlight() {
        meetingCaptureRunner.addMeetingHighlight()
    }

    func captureMeetingSlide(
        overrideMode: SlideCaptureMode? = nil,
        alsoAddHighlight: Bool = false,
        markStarred: Bool = false
    ) async {
        await meetingCaptureRunner.captureMeetingSlide(
            overrideMode: overrideMode,
            alsoAddHighlight: alsoAddHighlight,
            markStarred: markStarred
        )
    }

    func cancelMeetingRecording() async {
        await meetingCaptureRunner.cancelMeetingRecording()
    }

    func finishMeetingRecording(
        title: String,
        template: SummaryTemplate,
        skipAutoSummarize: Bool = false,
        unattendedStopNote: String? = nil
    ) async {
        await meetingCaptureRunner.finishMeetingRecording(
            title: title,
            template: template,
            skipAutoSummarize: skipAutoSummarize,
            unattendedStopNote: unattendedStopNote
        )
    }

    func confirmKeepPendingMeeting() async {
        await meetingCaptureRunner.confirmKeepPendingMeeting()
    }

    func discardPendingMeeting() {
        meetingCaptureRunner.discardPendingMeeting()
    }

    func importMeetingAudio(from sourceURL: URL, template: SummaryTemplate) async {
        await meetingCaptureRunner.importMeetingAudio(from: sourceURL, template: template)
    }

    // MARK: - Meeting Post-Processing Delegation

    func runSlideOCR(meetingID: UUID, forceReprocess: Bool = false) async {
        await meetingPostProcessRunner.runSlideOCR(meetingID: meetingID, forceReprocess: forceReprocess)
    }

    func cancelMeetingProcessing(meetingID: UUID) {
        meetingPostProcessRunner.cancelMeetingProcessing(meetingID: meetingID)
    }

    func deleteTranscriptSegments(meetingID: UUID, segmentIDs: Set<UUID>) {
        meetingPostProcessRunner.deleteTranscriptSegments(meetingID: meetingID, segmentIDs: segmentIDs)
    }

    func retranscribeSelectedSegments(
        meetingID: UUID,
        segmentIDs: Set<UUID>,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool = false
    ) async {
        await meetingPostProcessRunner.retranscribeSelectedSegments(
            meetingID: meetingID,
            segmentIDs: segmentIDs,
            transcriptionMode: transcriptionMode,
            languageOverride: languageOverride,
            useVoiceIsolation: useVoiceIsolation
        )
    }

    func retranscribeMeetingRange(
        meetingID: UUID,
        targetSegmentID: UUID? = nil,
        startTime: TimeInterval,
        endTime: TimeInterval,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool = false
    ) async {
        await meetingPostProcessRunner.retranscribeMeetingRange(
            meetingID: meetingID,
            targetSegmentID: targetSegmentID,
            startTime: startTime,
            endTime: endTime,
            transcriptionMode: transcriptionMode,
            languageOverride: languageOverride,
            useVoiceIsolation: useVoiceIsolation
        )
    }

    func processMeeting(
        meetingID: UUID,
        template: SummaryTemplate,
        micOnlyURL: URL? = nil,
        transcriptionMode: MeetingTranscriptionMode = .auto,
        languageOverride: SpeechLanguage? = nil,
        useVoiceIsolation: Bool? = nil
    ) async {
        await meetingPostProcessRunner.processMeeting(
            meetingID: meetingID,
            template: template,
            micOnlyURL: micOnlyURL,
            transcriptionMode: transcriptionMode,
            languageOverride: languageOverride,
            useVoiceIsolation: useVoiceIsolation
        )
    }

    func translateMeetingTranscript(meetingID: UUID, targetLanguageCode: String) async {
        await meetingPostProcessRunner.translateMeetingTranscript(meetingID: meetingID, targetLanguageCode: targetLanguageCode)
    }

    func askWipa(question: String, meetingID: UUID, includeSlideOCR: Bool = true) async {
        await meetingPostProcessRunner.askWipa(question: question, meetingID: meetingID, includeSlideOCR: includeSlideOCR)
    }

    func clearAskHistory(meetingID: UUID) {
        meetingPostProcessRunner.clearAskHistory(meetingID: meetingID)
    }

    // MARK: - Assistant Delegation

    func toggleAgentVoiceRecording() async {
        if dictationRunner.isRecordingActive {
            await dictationRunner.finishRecording()
            return
        }
        await assistantRunner.toggleVoiceRecording()
    }

    func finishAgentVoiceRecording() async {
        await assistantRunner.finishVoiceRecording()
    }

    func runAgentCommand(_ command: String) async {
        await assistantRunner.runCommand(command)
    }

    func approveAndExecuteAction(logID: UUID, actionID: UUID) async {
        await assistantRunner.approveAndExecuteAction(logID: logID, actionID: actionID)
    }

    // MARK: - HUD Helpers

    func setHUD(_ mode: HUDMode) {
        hud.setHUD(mode)
    }

    func showHUDTransient(_ mode: HUDMode) {
        hud.showTransient(mode)
    }
}
