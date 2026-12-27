import SwiftUI
import AppKit

extension SettingsView {
    var asrEngineCard: some View {
        settingsCard(
            title: L10n.t("เครื่องยนต์ถอดเสียง (ASR) — แยกอิสระจาก LLM", "Speech-to-Text Engine (ASR) — Independent from LLM"),
            icon: "waveform",
            hasUnsavedChanges: hasUnsavedASR
        ) {
            settingsPickerRow(title: L10n.t("ตัวถอดเสียง (Speech-to-Text)", "Speech-to-Text Engine")) {
                Picker(L10n.t("ตัวถอดเสียง (Speech-to-Text)", "Speech-to-Text Engine"), selection: $draft.asrEngine) {
                    ForEach(ASREngine.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
            }

            settingsPickerRow(title: L10n.t("ภาษาของเสียงหลัก (Audio Language)", "Default Audio Language")) {
                Picker(L10n.t("ภาษาของเสียงหลัก (Audio Language)", "Default Audio Language"), selection: $draft.language) {
                    ForEach(SpeechLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
            }

            if draft.asrEngine == .appleSpeech && draft.language == .auto {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(L10n.t(
                        "ข้อควรระวัง: Apple Speech ในโหมด Auto จะใช้ภาษาไทย (th-TH) เสมอ หากประชุมเป็นภาษาอังกฤษกรุณาเปลี่ยนภาษาของเสียงเป็น English (en-US)",
                        "Note: Apple Speech maps Auto to Thai (th-TH). For English meetings, set Audio Language to English (en-US)."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(8)
                .background(Color.orange.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else if draft.asrEngine == .openThaiStreaming && draft.language == .english {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.orange)
                    Text(L10n.t(
                        "หมายเหตุ: OpenThai 2.0 ASR โฟกัสภาษาไทย — เมื่อตั้งภาษาของเสียงเป็น English (en-US) ระบบจะสลับไปใช้ Apple Speech (en-US) ให้อัตโนมัติตอนถอดเสียงประชุม",
                        "Note: OpenThai 2.0 ASR is Thai-focused — with Audio Language set to English (en-US), Wipa automatically uses Apple Speech (en-US) for meetings."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(8)
                .background(Color.orange.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if draft.asrEngine == .openThaiStreaming || draft.asrEngine == .auto {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle()
                            .fill(openThai.serverReachable ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(openThai.serverReachable
                             ? L10n.t("OpenThai 2.0 ASR Streaming พร้อมใช้งาน (WebSocket /v1/live & /v1/transcribe)", "OpenThai 2.0 ASR Streaming ready (WebSocket /v1/live & /v1/transcribe)")
                             : L10n.t("ยังไม่ได้เปิด OpenThai ASR Server (หรือชี้ไปที่ Server ภายนอก)", "OpenThai ASR Server not running (or pointing to remote server)"))
                            .font(.caption.bold())
                        Spacer()
                    }

                    TextField(L10n.t("OpenThai ASR Server URL (Local: http://127.0.0.1:18081 หรือ Remote Server)", "OpenThai ASR Server URL (Local: http://127.0.0.1:18081 or remote)"), text: $draft.openThaiASRBaseURL)
                        .textFieldStyle(.roundedBorder)

                    settingsPickerRow(title: L10n.t("ระดับความหน่วง (Latency Profile)", "Latency Profile")) {
                        Picker(L10n.t("ระดับความหน่วง (Latency Profile)", "Latency Profile"), selection: $draft.openThaiASRLatency) {
                            ForEach(OpenThaiLatencyProfile.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                    }

                    Toggle(L10n.t("เปิด Local ASR อัตโนมัติเมื่อเปิด Wipa (และปิดให้อัตโนมัติเมื่อออกจากแอป)", "Auto-start Local ASR when Wipa launches (stops cleanly on Quit)"), isOn: $draft.autoStartLocalASR)
                        .font(.caption.bold())

                    Divider()

                    Toggle(L10n.t("แยกผู้พูดอัตโนมัติด้วยโทนเสียง (Local Speaker Diarization — Pyannote + TitaNet)", "Offline Voiceprint Speaker Diarization (Pyannote 3.0 + TitaNet)"), isOn: $draft.enableSpeakerDiarization)
                        .font(.caption.bold())

                    let diarizationStatus = HStack(spacing: 6) {
                        Circle()
                            .fill(openThai.diarizationReady ? WipaTheme.statusReady : WipaTheme.agentIcon)
                            .frame(width: 7, height: 7)
                        Text(openThai.diarizationReady
                             ? L10n.t("Speaker Diarization พร้อมใช้งาน (แยก Speaker 1, 2, 3... จากโทนเสียงจริงออฟไลน์)", "Speaker Diarization ready (offline voiceprint separation)")
                             : L10n.t("ยังไม่พบโมเดล Diarization (รัน scripts/setup-openthai-asr.sh)", "Diarization models not installed (run scripts/setup-openthai-asr.sh)"))
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    let speakerCountPicker = Picker(L10n.t("จำนวนผู้พูด", "Speakers"), selection: $draft.diarizationExpectedSpeakers) {
                        Text(L10n.t("อัตโนมัติ", "Auto")).tag(0)
                        Text(L10n.t("2 คน", "2 speakers")).tag(2)
                        Text(L10n.t("3 คน", "3 speakers")).tag(3)
                        Text(L10n.t("4 คน", "4 speakers")).tag(4)
                        Text(L10n.t("5 คน", "5 speakers")).tag(5)
                    }
                    .disabled(!draft.enableSpeakerDiarization)

                    if isCompactWindow {
                        VStack(alignment: .leading, spacing: 6) {
                            diarizationStatus
                            speakerCountPicker
                        }
                    } else {
                        HStack {
                            diarizationStatus
                            Spacer()
                            speakerCountPicker
                                .frame(width: 155)
                        }
                    }

                    Divider()

                    let vpInfo = HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "person.wave.2.fill")
                            .font(.caption)
                            .foregroundStyle(WipaTheme.aiInk)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("จำเสียงผู้พูดข้ามประชุม (Voiceprint Profiles)", "Cross-Meeting Speaker Recognition (Voiceprint Profiles)"))
                                .font(.caption.bold())
                                .fixedSize(horizontal: false, vertical: true)
                            Text(
                                store.settings.enableVoiceprintMatching
                                    ? L10n.t("เปิดใช้งานอยู่ • จำเสียงแล้ว \(openThai.voiceprints.count) คน (Threshold \(Int((store.settings.voiceprintMatchThreshold * 100).rounded()))%)", "Enabled • \(openThai.voiceprints.count) profile(s) saved (Threshold \(Int((store.settings.voiceprintMatchThreshold * 100).rounded()))%)")
                                    : L10n.t("ปิดใช้งานอยู่ • จัดการเสียงและตั้งค่าได้ที่แท็บ คลังข้อมูล (Library)", "Disabled • Manage profiles and threshold in Library")
                            )
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    let vpManageButton = Button {
                        store.openSettings(tab: .library, librarySubTab: .voiceprints)
                    } label: {
                        Label(L10n.t("จัดการใน คลังข้อมูล", "Manage in Library"), systemImage: "books.vertical.fill")
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize(horizontal: true, vertical: false)

                    Group {
                        if isCompactWindow {
                            VStack(alignment: .leading, spacing: 8) {
                                vpInfo
                                HStack {
                                    Spacer()
                                    vpManageButton
                                }
                            }
                        } else {
                            HStack(spacing: 10) {
                                vpInfo
                                Spacer()
                                vpManageButton
                            }
                        }
                    }
                    .task {
                        _ = await openThai.fetchVoiceprints(baseURL: draft.openThaiASRBaseURL)
                    }

                    Divider()

                    localASRModelsManagerSection

                    HStack(spacing: 10) {
                        Button(openThai.isLocalServerManaged ? L10n.t("หยุด Local ASR", "Stop Local ASR") : L10n.t("เปิด Local ASR", "Start Local ASR")) {
                            if openThai.isLocalServerManaged {
                                openThai.stopLocalSidecar()
                            } else {
                                openThai.startLocalSidecarIfAvailable(baseURL: draft.openThaiASRBaseURL)
                                Task {
                                    await openThai.waitUntilSidecarReady(baseURL: draft.openThaiASRBaseURL)
                                    runASRTest()
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(L10n.t("เปิดโฟลเดอร์โมเดล", "Open Models Folder")) {
                            NSWorkspace.shared.open(openThai.externalModelsDirectory)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()
                    }

                    if !openThai.statusNote.isEmpty {
                        Text(openThai.statusNote)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Text(L10n.t("ไฟล์โมเดลทั้งหมดเก็บแยกไว้ที่ ~/Library/Application Support/Wipa/Models/ ไม่ได้ฝังใน Wipa.app", "External model weights live in ~/Library/Application Support/Wipa/Models/ (never bundled inside Wipa.app)."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if draft.asrEngine == .localWhisper {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle()
                            .fill(openThai.whisperReady ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(openThai.whisperReady
                             ? L10n.t("Local Whisper Multilingual พร้อมใช้งาน (ไทย+อังกฤษ ออฟไลน์ 100%)", "Local Whisper Multilingual Ready (Offline Thai + English)")
                             : L10n.t("ยังไม่พบโมเดล Local Whisper หรือ Local ASR Server ปิดอยู่", "Local Whisper model missing or Local ASR Server not running"))
                            .font(.caption.bold())
                        Spacer()
                    }

                    TextField(L10n.t("Local ASR Server URL (http://127.0.0.1:18081)", "Local ASR Server URL (http://127.0.0.1:18081)"), text: $draft.openThaiASRBaseURL)
                        .textFieldStyle(.roundedBorder)

                    Toggle(L10n.t("เปิด Local ASR อัตโนมัติเมื่อเปิด Wipa (และปิดให้อัตโนมัติเมื่อออกจากแอป)", "Auto-start Local ASR when Wipa launches (stops cleanly on Quit)"), isOn: $draft.autoStartLocalASR)
                        .font(.caption.bold())

                    Divider()

                    localASRModelsManagerSection

                    HStack(spacing: 10) {
                        Button(openThai.isLocalServerManaged ? L10n.t("หยุด Local ASR", "Stop Local ASR") : L10n.t("เปิด Local ASR", "Start Local ASR")) {
                            if openThai.isLocalServerManaged {
                                openThai.stopLocalSidecar()
                            } else {
                                openThai.startLocalSidecarIfAvailable(baseURL: draft.openThaiASRBaseURL)
                                Task {
                                    await openThai.waitUntilSidecarReady(baseURL: draft.openThaiASRBaseURL)
                                    runASRTest()
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(L10n.t("เปิดโฟลเดอร์โมเดล", "Open Models Folder")) {
                            NSWorkspace.shared.open(openThai.externalModelsDirectory)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()
                    }

                    Text(L10n.t("เหมาะกับคนที่พูดไทยปนอังกฤษหรืออังกฤษล้วนแบบออฟไลน์ 100% — เก็บไฟล์โมเดลไว้ที่ ~/Library/Application Support/Wipa/Models/whisper-multilingual/", "Best for offline mixed Thai + English dictation — weights live in ~/Library/Application Support/Wipa/Models/whisper-multilingual/."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if draft.asrEngine == .appleSpeech {
                let speechAuthorized = SpeechService.shared.authorizationStatus == .authorized
                HStack(spacing: 10) {
                    Circle()
                        .fill(speechAuthorized ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(speechAuthorized
                             ? L10n.t("Apple Speech On-Device พร้อมใช้งาน (ออฟไลน์ 100%)", "Apple Speech On-Device Ready (100% Offline)")
                             : L10n.t("ยังไม่ได้อนุญาตสิทธิ์ Apple Speech Recognition", "Apple Speech Recognition permission required"))
                            .font(.caption.bold())
                        Text(L10n.t("แบ่งไฟล์เสียงยาวเป็นช่วงละ 45 วินาทีอัตโนมัติ รองรับการประชุมยาว 1–2 ชม. โดยไม่ติดลิมิตขนาดไฟล์", "Automatically slices long recordings into 45s chunks — handles 1–2+ hour meetings without file-size limits."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !speechAuthorized {
                        Button(L10n.t("ตั้งค่าสิทธิ์", "Permissions")) {
                            store.openSettings(tab: .permissionsHotkeys)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if draft.asrEngine == .geminiAudio {
                let hasGeminiKey = !draft.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let isLiteModel = draft.geminiModel.lowercased().contains("lite")
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(hasGeminiKey ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hasGeminiKey
                                 ? L10n.t("Gemini Audio API พร้อมใช้งาน (โมเดล: \(draft.geminiModel.isEmpty ? "gemini-2.5-flash" : draft.geminiModel))", "Gemini Audio API Ready (model: \(draft.geminiModel.isEmpty ? "gemini-2.5-flash" : draft.geminiModel))")
                                 : L10n.t("ยังไม่ได้ใส่ Gemini API Key", "Gemini API Key missing"))
                                .font(.caption.bold())
                            Text(L10n.t("เหมาะกับเสียงไทยปนอังกฤษหรือมีเสียงเพลงประกอบ • จำกัดขนาดไฟล์ไม่เกิน ~15 MB (~15–20 นาที)", "Great for mixed Thai/English or audio with music • Limited to files under ~15 MB (~15–20 min)."))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !hasGeminiKey {
                            Button(L10n.t("ใส่ Gemini Key", "Set Gemini Key")) {
                                editingConnectionProvider = .gemini
                                store.selectedSettingsAISubTab = .llm
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    if isLiteModel {
                        let warningBody = HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(L10n.t(
                                "รุ่น \(draft.geminiModel) อาจเกิดอาการวนคำซ้ำเวลาถอดเสียง แนะนำสลับเป็น gemini-2.5-flash",
                                "\(draft.geminiModel) may enter repetition loops on audio — gemini-2.5-flash is recommended."
                            ))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        let switchBtn = Button(L10n.t("สลับเป็น gemini-2.5-flash", "Switch to gemini-2.5-flash")) {
                            draft.geminiModel = "gemini-2.5-flash"
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)

                        Group {
                            if isCompactWindow {
                                VStack(alignment: .leading, spacing: 6) {
                                    warningBody
                                    HStack {
                                        Spacer()
                                        switchBtn
                                    }
                                }
                            } else {
                                HStack(alignment: .center, spacing: 8) {
                                    warningBody
                                    Spacer()
                                    switchBtn
                                }
                            }
                        }
                        .padding(8)
                        .background(Color.orange.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .padding(12)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if draft.asrEngine == .openAIWhisper {
                let hasOpenAIKey = !draft.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                HStack(spacing: 10) {
                    Circle()
                        .fill(hasOpenAIKey ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasOpenAIKey
                             ? L10n.t("OpenAI Whisper API พร้อมใช้งาน (ใช้ OpenAI API Key จากแท็บ LLM)", "OpenAI Whisper API Ready (uses OpenAI API Key from LLM tab)")
                             : L10n.t("ยังไม่ได้ใส่ OpenAI API Key", "OpenAI API Key missing"))
                            .font(.caption.bold())
                        Text(L10n.t("รองรับหลายภาษาแม่นยำ • จำกัดขนาดไฟล์ไม่เกิน 25 MB", "Accurate multilingual transcription • Limited to files under 25 MB."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !hasOpenAIKey {
                        Button(L10n.t("ใส่ OpenAI Key", "Set OpenAI Key")) {
                            editingConnectionProvider = .openAI
                            store.selectedSettingsAISubTab = .llm
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            // Shared Audio Pre-processing & Storage (applies to ALL ASR engines)
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.t("การจัดการเสียงประชุม (ใช้ได้กับทุกเครื่องยนต์ถอดเสียง)", "Meeting Audio Pre-processing & Storage (applies to all ASR engines)"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)

                Toggle(L10n.t("แยกเฉพาะเสียงพูดก่อนถอดเสียง (Apple Voice Isolation — ตัดเพลง/เสียงรบกวน)", "Isolate Speech Before Transcription (Apple Voice Isolation — strip music/noise)"), isOn: $draft.voiceIsolationForMeetings)
                    .font(.caption)

                Toggle(L10n.t("เก็บไฟล์เสียงไว้หลังสรุป (เพื่อเปิดฟังประกอบภาพ / ถอดเสียงใหม่)", "Keep Audio Files After Summary (for playback & re-transcription)"), isOn: $draft.saveMeetingAudio)
                    .font(.caption)
            }
            .padding(12)
            .background(Color.secondary.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if let result = asrTestResult {
                engineTestResultBanner(result, isStale: asrTestedSignature != asrDraftSignature)
            }

            engineActionBar(
                testTitle: L10n.t("ทดสอบเครื่องยนต์ ASR", "Test ASR Engine"),
                isTesting: isTestingASR,
                hasUnsavedChanges: hasUnsavedASR,
                onTest: { runASRTest() },
                onRevert: { revertASR() },
                onSave: { saveASR() }
            )
        }
    }

    var ocrEngineCard: some View {
        settingsCard(
            title: L10n.t("เครื่องยนต์อ่านข้อความบนสไลด์ (Slide OCR — OpenThai OCR / Apple Vision)", "Slide OCR Engine (OpenThai OCR / Typhoon OCR / Apple Vision)"),
            icon: "text.viewfinder",
            hasUnsavedChanges: hasUnsavedOCR
        ) {
            settingsPickerRow(title: L10n.t("ตัวอ่านสไลด์ (OCR Engine)", "Slide OCR Engine")) {
                Picker(L10n.t("ตัวอ่านสไลด์ (OCR Engine)", "Slide OCR Engine"), selection: $draft.slideOCREngine) {
                    ForEach(SlideOCREngine.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
            }

            settingsPickerRow(title: L10n.t("จังหวะการอ่านสไลด์ (OCR Timing)", "Slide OCR Timing")) {
                Picker(L10n.t("จังหวะการอ่านสไลด์ (OCR Timing)", "Slide OCR Timing"), selection: $draft.slideOCRTiming) {
                    ForEach(SlideOCRTiming.allCases) { timing in
                        Text(timing.displayName).tag(timing)
                    }
                }
            }
            Text(L10n.t("โหมด \"อ่านทันทีระหว่างประชุม\" จะทยอยอ่านสไลด์เบื้องหลังทีละใบโดยไม่จ่ายซ้ำตอนจบ ทำให้หลังกดหยุดประชุมสรุปเสร็จเร็วขึ้นมาก", "\"While Recording\" queues slides 1-by-1 in the background and reuses results after the meeting with zero duplicate work."))
                .font(.caption2)
                .foregroundStyle(.secondary)

            if (draft.slideOCREngine == .openThaiOCR || draft.slideOCREngine == .auto) && draft.slideOCRTiming == .whileRecording {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.orange)
                    Text(L10n.t(
                        "คำแนะนำ: หากใช้ Local Vision LLM (Ollama/vLLM) พร้อม Local ASR ระหว่างอัดประชุมอาจใช้ RAM/GPU สูง — หากเครื่องเริ่มหน่วงแนะนำเปลี่ยนจังหวะเป็น \"หลังหยุดอัด\" หรือใช้ Apple Vision / Cloud Vision",
                        "Tip: Running a local Vision LLM (Ollama/vLLM) alongside Local ASR during recording can use heavy RAM/GPU — switch timing to \"After Recording\" or use Apple/Cloud Vision if your Mac slows down."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .padding(8)
                .background(Color.orange.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if draft.slideOCREngine == .openThaiOCR || draft.slideOCREngine == .auto {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle()
                            .fill(slideOCR.isServerReachable ? WipaTheme.statusReady : WipaTheme.agentIcon)
                            .frame(width: 8, height: 8)
                        Text(slideOCR.lastStatusNote.isEmpty
                             ? L10n.t("รองรับ OpenThai2.0/2.1-OCR-Markdown หรือ Typhoon OCR ผ่าน Ollama / llama.cpp / vLLM (สลับไป Apple Vision อัตโนมัติหากปิดเซิร์ฟเวอร์)", "Supports OpenThai 2.0/2.1 OCR & Typhoon OCR via Ollama / llama.cpp / vLLM (auto-falls back to Apple Vision when offline)")
                             : slideOCR.lastStatusNote)
                            .font(.caption)
                            .foregroundStyle(WipaTheme.textSecondary)
                        Spacer()
                    }

                    TextField("OpenAI-Compatible Vision URL (Ollama: http://127.0.0.1:11434/v1)", text: $draft.openThaiOCRBaseURL)
                        .textFieldStyle(.roundedBorder)

                    compactResponsiveFieldRow {
                        TextField(L10n.t("ชื่อโมเดล OCR (เช่น iapp/openthai2.0-ocr-markdown)", "OCR Model (e.g. iapp/openthai2.0-ocr-markdown)"), text: $draft.openThaiOCRModel)
                            .textFieldStyle(.roundedBorder)
                    } actions: {
                        Menu(slideOCR.availableOCRModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(slideOCR.availableOCRModels.count))", "Pick (\(slideOCR.availableOCRModels.count))")) {
                            Button("iapp/openthai2.0-ocr-markdown (OpenThai OCR 2.0)") {
                                draft.openThaiOCRModel = "iapp/openthai2.0-ocr-markdown"
                            }
                            Button("iapp/openthai2.1-ocr-markdown (OpenThai OCR 2.1)") {
                                draft.openThaiOCRModel = "iapp/openthai2.1-ocr-markdown"
                            }
                            Button("scb10x/typhoon-ocr-7b (Typhoon OCR Ollama)") {
                                draft.openThaiOCRModel = "scb10x/typhoon-ocr-7b"
                            }
                            Button("typhoon-ai/typhoon-ocr1.5-2b (Typhoon OCR 1.5)") {
                                draft.openThaiOCRModel = "typhoon-ai/typhoon-ocr1.5-2b"
                            }
                            if !slideOCR.availableOCRModels.isEmpty {
                                Divider()
                                ForEach(slideOCR.availableOCRModels, id: \.self) { m in
                                    Button(m) { draft.openThaiOCRModel = m }
                                }
                            }
                        }
                        .controlSize(.small)

                        Button {
                            guard !isFetchingOCRModels else { return }
                            isFetchingOCRModels = true
                            let snapshot = draft
                            Task {
                                _ = await slideOCR.checkServer(settings: snapshot)
                                isFetchingOCRModels = false
                            }
                        } label: {
                            if isFetchingOCRModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก Server", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingOCRModels || draft.openThaiOCRBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    SecureField(L10n.t("API Key (เว้นว่างได้สำหรับ Local Ollama / llama-server)", "API Key (optional for Local Ollama / llama-server)"), text: $draft.openThaiOCRAPIKey)
                        .textFieldStyle(.roundedBorder)
                }
                .padding(12)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if draft.slideOCREngine == .geminiVision {
                let hasGeminiKey = !draft.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                HStack(spacing: 10) {
                    Circle()
                        .fill(hasGeminiKey ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasGeminiKey
                             ? L10n.t("Gemini Vision OCR พร้อมใช้งาน (โมเดล: \(draft.geminiModel.isEmpty ? "gemini-2.5-flash" : draft.geminiModel))", "Gemini Vision OCR Ready (model: \(draft.geminiModel.isEmpty ? "gemini-2.5-flash" : draft.geminiModel))")
                             : L10n.t("ยังไม่ได้ใส่ Gemini API Key", "Gemini API Key missing"))
                            .font(.caption.bold())
                        Text(L10n.t("อ่านข้อความ ตาราง กราฟ และภาษาไทย-อังกฤษบนสไลด์เป็น Markdown โดยใช้ Gemini API Key จากแท็บ LLM Connections", "Extracts slide text, tables, and charts to clean Markdown using your Gemini API Key from LLM Connections."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !hasGeminiKey {
                        Button(L10n.t("ใส่ Gemini Key", "Set Gemini Key")) {
                            editingConnectionProvider = .gemini
                            store.selectedSettingsAISubTab = .llm
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else if draft.slideOCREngine == .claudeVision {
                let hasClaudeKey = !draft.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                HStack(spacing: 10) {
                    Circle()
                        .fill(hasClaudeKey ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasClaudeKey
                             ? L10n.t("Claude Vision OCR พร้อมใช้งาน (โมเดล: \(draft.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : draft.claudeAPIModel))", "Claude Vision OCR Ready (model: \(draft.claudeAPIModel.isEmpty ? "claude-sonnet-4-5" : draft.claudeAPIModel))")
                             : L10n.t("ยังไม่ได้ใส่ Claude API Key", "Claude API Key missing"))
                            .font(.caption.bold())
                        Text(L10n.t("อ่านข้อความ ตาราง กราฟ และภาษาไทย-อังกฤษบนสไลด์เป็น Markdown โดยใช้ Anthropic Claude API Key จากแท็บ LLM Connections", "Extracts slide text, tables, and charts to clean Markdown using your Anthropic Claude API Key from LLM Connections."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !hasClaudeKey {
                        Button(L10n.t("ใส่ Claude Key", "Set Claude Key")) {
                            editingConnectionProvider = .claudeAPI
                            store.selectedSettingsAISubTab = .llm
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(Color.secondary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Text(L10n.t("Apple Vision On-Device ทำงานออฟไลน์ทันทีบน macOS รองรับภาษาไทยและอังกฤษโดยไม่ต้องติดตั้งโมเดลเพิ่ม", "Apple Vision On-Device runs offline natively on macOS for both Thai and English with zero downloads."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let result = ocrTestResult {
                engineTestResultBanner(result, isStale: ocrTestedSignature != ocrDraftSignature)
            }

            engineActionBar(
                testTitle: L10n.t("ทดสอบ OCR บนภาพตัวอย่าง", "Test OCR Sample"),
                isTesting: isTestingOCR,
                hasUnsavedChanges: hasUnsavedOCR,
                onTest: { runOCRTest() },
                onRevert: { revertOCR() },
                onSave: { saveOCR() }
            )
        }
    }

    var localASRModelsManagerSection: some View {
        let _ = openThai.modelInventoryRevision
        return VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("จัดการโมเดล Local ASR (1-Click Install / Update / Delete)", "Local ASR Models (1-Click Install / Update / Delete)"))
                .font(.caption.bold())
                .foregroundStyle(WipaTheme.textPrimary)

            ForEach(LocalASRModelKind.allCases, id: \.self) { kind in
                localASRModelRow(kind)
            }

            if !openThai.modelOperationStatus.isEmpty {
                HStack(spacing: 6) {
                    if openThai.activeModelOperation != nil {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "info.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.aiInk)
                    }
                    Text(openThai.modelOperationStatus)
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textSecondary)
                        .lineLimit(2)
                }
            }

            if let err = openThai.modelOperationError, !err.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.red)
                    Text(err)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(4)
                }
                .padding(8)
                .background(Color.red.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .alert(
            L10n.t("ลบโมเดล Local ASR?", "Delete Local ASR Model?"),
            isPresented: Binding(
                get: { pendingDeleteASRModel != nil },
                set: { if !$0 { pendingDeleteASRModel = nil } }
            ),
            presenting: pendingDeleteASRModel
        ) { target in
            Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) {
                pendingDeleteASRModel = nil
            }
            Button(L10n.t("ลบโมเดล", "Delete Model"), role: .destructive) {
                let baseURL = draft.openThaiASRBaseURL
                pendingDeleteASRModel = nil
                Task {
                    await openThai.deleteModel(target, baseURL: baseURL)
                }
            }
        } message: { target in
            Text(L10n.t(
                "จะลบไฟล์โมเดล \(target.displayName) ออกจาก ~/Library/Application Support/Wipa/Models/\(target.directoryName) คุณสามารถกดติดตั้งใหม่ได้ทุกเมื่อ",
                "This removes \(target.displayName) weights from ~/Library/Application Support/Wipa/Models/\(target.directoryName). You can re-install anytime."
            ))
        }
    }

    @ViewBuilder
    private func localASRModelRow(_ kind: LocalASRModelKind) -> some View {
        let installed = openThai.isModelInstalled(kind)
        let sizeText = openThai.installedSizeLabel(for: kind) ?? kind.approxSizeHint
        let isThisBusy = openThai.activeModelOperation == kind
        let isAnyBusy = openThai.activeModelOperation != nil

        let modelInfo = HStack(spacing: 10) {
            Image(systemName: installed ? "checkmark.circle.fill" : "arrow.down.circle")
                .font(.caption)
                .foregroundStyle(installed ? Color.green : Color.secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(kind.displayName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(installed
                     ? L10n.t("ติดตั้งแล้ว • \(sizeText)", "Installed • \(sizeText)")
                     : L10n.t("ยังไม่ได้ติดตั้ง • \(kind.approxSizeHint)", "Not installed • \(kind.approxSizeHint)"))
                    .font(.caption2)
                    .foregroundStyle(WipaTheme.textSecondary)
            }
        }

        let actionButtons = HStack(spacing: 6) {
            if isThisBusy {
                ProgressView()
                    .controlSize(.small)
                Button(L10n.t("ยกเลิก", "Cancel")) {
                    openThai.cancelModelOperation()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else if installed {
                Button(L10n.t("อัปเดต", "Update")) {
                    Task {
                        await openThai.installOrUpdateModel(kind, baseURL: draft.openThaiASRBaseURL)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isAnyBusy)

                Button(role: .destructive) {
                    pendingDeleteASRModel = kind
                } label: {
                    Text(L10n.t("ลบ", "Delete"))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isAnyBusy)
            } else {
                Button(L10n.t("ติดตั้ง", "Install")) {
                    Task {
                        await openThai.installOrUpdateModel(kind, baseURL: draft.openThaiASRBaseURL)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isAnyBusy)
            }
        }
        .fixedSize(horizontal: true, vertical: false)

        Group {
            if isCompactWindow {
                VStack(alignment: .leading, spacing: 8) {
                    modelInfo
                    HStack {
                        Spacer()
                        actionButtons
                    }
                }
            } else {
                HStack(spacing: 10) {
                    modelInfo
                    Spacer()
                    actionButtons
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
