import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct WipaMenuCommands: Commands {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var coordinator = WipaCoordinator.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var slideOCR = SlideOCRService.shared
    @ObservedObject var toolbox = WipaToolboxService.shared

    private var selectedMeeting: MeetingRecording? {
        store.meetings.first { $0.id == store.selectedMeetingID }
    }

    private var selectedMeetingHasSummaryOrTranscript: Bool {
        guard let m = selectedMeeting else { return false }
        return m.summary != nil || !m.fullTranscriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some Commands {
        // MARK: - App Menu (Wipa -> Settings ⌘,)
        CommandGroup(replacing: .appSettings) {
            Button(L10n.t("ตั้งค่า…", "Settings…")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.selectedSection = .settings
            }
            .keyboardShortcut(",", modifiers: .command)

            Button(L10n.t("ตรวจสอบสิทธิ์ระบบ macOS…", "Check macOS Permissions…")) {
                HotkeyAndPasteService.shared.refreshAccessibilityStatus()
                AudioRecorderService.shared.refreshMicrophoneStatus()
                SpeechService.shared.refreshStatus()
                SystemMeetingCaptureService.shared.refreshPermissionStatus()
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.openSettings(tab: .permissionsHotkeys)
            }
        }

        // MARK: - File Menu (replaces duplicate New Window ⌘N with real Wipa actions)
        CommandGroup(replacing: .newItem) {
            Button(L10n.t("นำเข้าไฟล์เสียงประชุม…", "Import Meeting Audio…")) {
                importMeetingAudioFromMenu()
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(coordinator.isMeetingRecordingActive || !WipaReadinessService.shared.readiness(for: .importAudio).isReady)

            Divider()

            Button(L10n.t("ส่งออกสรุปประชุมเป็น Markdown…", "Export Meeting Markdown…")) {
                guard let meeting = selectedMeeting else { return }
                do {
                    let url = try MeetingExportService.shared.exportMarkdownToNotesFolder(meeting, store: store)
                    store.lastStatusBanner = L10n.t("บันทึกไฟล์ \(url.lastPathComponent) แล้ว", "Exported \(url.lastPathComponent)")
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } catch {
                    coordinator.errorMessage = error.localizedDescription
                }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(!selectedMeetingHasSummaryOrTranscript)

            Button(L10n.t("คัดลอกสรุปสำหรับ LINE / Slack", "Copy Summary for LINE / Slack")) {
                guard let meeting = selectedMeeting else { return }
                let text = MeetingExportService.shared.formatForChat(meeting)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            .disabled(!selectedMeetingHasSummaryOrTranscript)

            Button(L10n.t("สร้างร่างอีเมลติดตามผล (Mail)", "Draft Follow-Up Email (Mail)")) {
                guard let meeting = selectedMeeting else { return }
                MeetingExportService.shared.draftFollowUpEmail(meeting, store: store)
            }
            .disabled(!selectedMeetingHasSummaryOrTranscript)

            Divider()

            Button(L10n.t("เปิดโฟลเดอร์โน้ต (WipaNotes)", "Open WipaNotes Folder")) {
                let expanded = (store.settings.workspaceNotesPath as NSString).expandingTildeInPath
                let url = URL(fileURLWithPath: expanded, isDirectory: true)
                try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                NSWorkspace.shared.open(url)
            }

            Button(L10n.t("เปิดโฟลเดอร์ข้อมูล Wipa", "Open Wipa Data Folder")) {
                NSWorkspace.shared.open(store.baseDirectory)
            }
        }

        // MARK: - Voice & Meetings Menu
        CommandMenu(L10n.t("เสียง & ประชุม", "Voice & Meetings")) {
            Button(L10n.t("พิมพ์เสียงทันที (\(store.settings.dictationHotkey.symbolLabel))", "Quick Dictate (\(store.settings.dictationHotkey.symbolLabel))")) {
                Task { await coordinator.toggleDictationRecording() }
            }
            .disabled(!coordinator.isDictationRecordingActive && !WipaReadinessService.shared.dictationReadiness.isReady)

            Button(L10n.t("สั่งงานผู้ช่วยวิภา (\(store.settings.agentHotkey.symbolLabel))", "Wipa Assistant (\(store.settings.agentHotkey.symbolLabel))")) {
                Task { await coordinator.toggleAgentVoiceRecording() }
            }
            .disabled(!coordinator.isAgentVoiceRecordingActive && !WipaReadinessService.shared.agentVoiceReadiness.isReady)

            Divider()

            Button(L10n.t("เริ่มอัดประชุม (ไมค์ + ในเครื่อง)", "Start Meeting (Mic + System)")) {
                store.selectedSection = .meetings
                Task { await coordinator.startMeetingRecording(source: .micAndSystem) }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(coordinator.isMeetingRecordingActive || recorder.isRecording || !WipaReadinessService.shared.meetingRecordReadiness(for: .micAndSystem).isReady)

            Button(L10n.t("เริ่มอัดประชุม (เสียงในเครื่องเท่านั้น)", "Start Meeting (System Audio Only)")) {
                store.selectedSection = .meetings
                Task { await coordinator.startMeetingRecording(source: .systemOnly) }
            }
            .disabled(coordinator.isMeetingRecordingActive || recorder.isRecording || !WipaReadinessService.shared.meetingRecordReadiness(for: .systemOnly).isReady)

            Divider()

            Button(coordinator.isMeetingPaused
                   ? L10n.t("อัดเสียงประชุมต่อ", "Resume Recording")
                   : L10n.t("พักการอัดเสียงประชุม", "Pause Recording")) {
                coordinator.toggleMeetingPause()
            }
            .disabled(!coordinator.isMeetingRecordingActive)

            Button(L10n.t("ปักหมุดไฮไลต์ช่วงนี้", "Add Highlight")) {
                coordinator.addMeetingHighlight()
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])
            .disabled(!coordinator.isMeetingRecordingActive)

            Button(L10n.t("เก็บสไลด์ (\(store.settings.slideCaptureHotkey.symbolLabel))", "Capture Slide (\(store.settings.slideCaptureHotkey.symbolLabel))")) {
                Task { await coordinator.captureMeetingSlide() }
            }
            .disabled(!coordinator.isMeetingRecordingActive)

            Button(L10n.t("สลับแถบลอย / หน้าต่างหลัก", "Toggle Floating Mini-Bar / Main Window")) {
                FloatingMeetingBarController.shared.toggleMainWindow()
            }
            .disabled(!coordinator.isMeetingRecordingActive)

            Divider()

            Button(L10n.t("หยุดอัด & สรุปการประชุม", "Stop & Summarize Meeting")) {
                let title = coordinator.draftMeetingTitle
                let tpl = coordinator.draftMeetingTemplate
                coordinator.draftMeetingTitle = ""
                Task { await coordinator.finishMeetingRecording(title: title, template: tpl) }
            }
            .disabled(!coordinator.isMeetingRecordingActive)

            Divider()

            Button(L10n.t("อ่านข้อความบนหน้าจอ (Screen OCR)", "Recognize Text (Screen OCR)")) {
                toolbox.launch(.recognizeTextOCR)
            }
            .disabled(!WipaReadinessService.shared.readiness(for: .recognizeTextOCR).isReady)

            Button(L10n.t("แปลข้อความในคลิปบอร์ด (ไทย ↔ อังกฤษ)", "Quick Translate Clipboard (TH ↔ EN)")) {
                toolbox.launch(.quickTranslate)
            }
            .disabled(!WipaReadinessService.shared.readiness(for: .quickTranslate).isReady)

            Button(toolbox.isMicrophoneMuted
                   ? L10n.t("เปิดเสียงไมโครโฟน", "Unmute Microphone")
                   : L10n.t("ปิดเสียงไมโครโฟน", "Mute Microphone")) {
                toolbox.launch(.muteMicrophone)
            }

            Button(toolbox.isKeepAwakeActive
                   ? L10n.t("ปิดโหมดกันหน้าจอหลับ", "Turn Off Keep Awake")
                   : L10n.t("กันหน้าจอหลับ (Keep Awake)", "Keep Awake")) {
                toolbox.launch(.keepAwake)
            }
        }

        // MARK: - View Menu (⌘1-⌘5 Navigation + Language / Appearance / Glass)
        CommandGroup(replacing: .toolbar) {
            Button(L10n.t("พิมพ์เสียง", "Quick Dictate")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.selectedSection = .dictation
            }
            .keyboardShortcut("1", modifiers: .command)

            Button(L10n.t("บันทึก & สรุป", "Voice Notes")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.selectedSection = .meetings
            }
            .keyboardShortcut("2", modifiers: .command)

            Button(L10n.t("ผู้ช่วยวิภา", "Wipa Assistant")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.selectedSection = .agent
            }
            .keyboardShortcut("3", modifiers: .command)

            Button(L10n.t("คลังข้อมูล (คำศัพท์ / Snippets / Voiceprints)", "Library (Dictionary / Snippets / Voiceprints)")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.openLibrary()
            }
            .keyboardShortcut("4", modifiers: .command)

            Button(L10n.t("ตั้งค่า", "Settings")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.selectedSection = .settings
            }
            .keyboardShortcut("5", modifiers: .command)

            Divider()

            Button(WipaWindowModeController.shared.isCompact
                   ? L10n.t("ขยายหน้าต่างเต็มจอ (Full Workspace)", "Expand to Full Workspace")
                   : L10n.t("ย่อเป็นโหมดข้างจอ (Companion Mode)", "Shrink to Companion Mode")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                WipaWindowModeController.shared.toggleCompactMode()
            }
            .keyboardShortcut("\\", modifiers: .command)

            Divider()

            Menu(L10n.t("ภาษา", "Language")) {
                ForEach(AppLanguage.allCases) { lang in
                    Button {
                        store.settings.appLanguage = lang
                    } label: {
                        if store.settings.appLanguage == lang {
                            Label(lang.displayName, systemImage: "checkmark")
                        } else {
                            Text(lang.displayName)
                        }
                    }
                }
            }

            Menu(L10n.t("ธีมสี", "Appearance")) {
                ForEach(AppAppearance.allCases) { mode in
                    Button {
                        store.settings.appearance = mode
                    } label: {
                        if store.settings.appearance == mode {
                            Label(mode.displayName, systemImage: "checkmark")
                        } else {
                            Text(mode.displayName)
                        }
                    }
                }
            }

            Menu(L10n.t("ผิวกระจก", "Glass Finish")) {
                ForEach(GlassFinish.allCases) { finish in
                    Button {
                        store.settings.glassFinish = finish
                    } label: {
                        if store.settings.glassFinish == finish {
                            Label(finish.displayName, systemImage: "checkmark")
                        } else {
                            Text(finish.displayName)
                        }
                    }
                }
            }
        }

        // MARK: - Help Menu (replaces empty default Help item)
        CommandGroup(replacing: .help) {
            Button(L10n.t("คู่มือการใช้งานและคีย์ลัด Wipa", "Wipa Quick Guide & Shortcuts")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.showQuickGuideSheet = true
            }
            .keyboardShortcut("?", modifiers: .command)

            Button(L10n.t("ตัวช่วยตั้งค่าเริ่มต้น (Setup Wizard)", "First-Run Setup Wizard")) {
                FloatingMeetingBarController.shared.restoreMainWindow()
                store.showOnboardingSheet = true
            }

            Button(L10n.t("คู่มือฉบับเต็มออนไลน์ (ภาษาไทย)", "Full Online User Guide (English)")) {
                let guideURL = L10n.isEnglish
                    ? "https://github.com/BBM-Co-ORG/wipa-public/blob/main/docs/USER_GUIDE.md"
                    : "https://github.com/BBM-Co-ORG/wipa-public/blob/main/docs/USER_GUIDE.th.md"
                if let url = URL(string: guideURL) {
                    NSWorkspace.shared.open(url)
                }
            }

            Divider()

            Button(L10n.t("เปิดไฟล์บันทึกการทำงาน (Diagnostic Log)", "Open Diagnostic Log (wipa.log)")) {
                NSWorkspace.shared.open(WipaLogger.shared.logFileURL)
            }

            Button(L10n.t("เปิดโฟลเดอร์โมเดลภายนอก", "Open External Models Folder")) {
                NSWorkspace.shared.open(OpenThaiStreamingService.shared.externalModelsDirectory)
            }

            Divider()

            Button(L10n.t("Wipa บน GitHub", "Wipa on GitHub")) {
                if let url = URL(string: "https://github.com/BBM-Co-ORG/wipa-public") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private func importMeetingAudioFromMenu() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            FloatingMeetingBarController.shared.restoreMainWindow()
            store.selectedSection = .meetings
            Task {
                await coordinator.importMeetingAudio(from: url, template: coordinator.draftMeetingTemplate)
            }
        }
    }
}
