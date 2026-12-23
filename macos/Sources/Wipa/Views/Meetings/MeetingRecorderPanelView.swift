import SwiftUI
import AppKit

extension MeetingsView {
    var recorderPanel: some View {
        let isMeetingRecording = coordinator.isMeetingRecordingActive

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(isMeetingRecording ? L10n.t("กำลังบันทึกเสียง", "Recording") : L10n.t("พร้อมบันทึกเสียง", "Ready to Record"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                Spacer()
                if isMeetingRecording {
                    Button {
                        FloatingMeetingBarController.shared.show(minimizeMainWindow: true)
                    } label: {
                        Label(L10n.t("ย่อเป็นแถบลอย", "Mini-Bar"), systemImage: "pip.enter")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .tint(WipaTheme.dictationInk)
                    .controlSize(.small)
                    .help(L10n.t("ซ่อนหน้าต่าง Wipa ใหญ่ เหลือแถบลอยเล็กๆ เพื่อมองเห็นสไลด์เต็มจอ", "Collapse Wipa into floating mini-bar"))
                } else {
                    Button {
                        showRecorderOptionsPopover.toggle()
                    } label: {
                        Label(L10n.t("ตัวเลือก", "Options"), systemImage: "slider.horizontal.3")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.t("ตั้งค่าเทมเพลตสรุป โหมดสด การเก็บสไลด์ และการย่อแถบลอย", "Summary template, live mode, auto-slide, and mini-bar options"))
                    .popover(isPresented: $showRecorderOptionsPopover, arrowEdge: .bottom) {
                        recorderOptionsPopoverContent
                    }

                    Button {
                        importAudioFile()
                    } label: {
                        Label(L10n.t("นำเข้า", "Import"), systemImage: "square.and.arrow.down")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!WipaReadinessService.shared.readiness(for: .importAudio).isReady)
                    .help(WipaReadinessService.shared.readiness(for: .importAudio).reason ?? L10n.t("นำเข้าไฟล์เสียงประชุม .m4a / .mp3 / .wav", "Import meeting audio .m4a / .mp3 / .wav"))
                }
            }

            TextField(L10n.t("ชื่อการประชุม / บันทึกเสียง (ไม่ใส่ก็ได้)", "Meeting / Note Title (optional)"), text: $coordinator.draftMeetingTitle)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 8) {
                Picker(L10n.t("แหล่งเสียง", "Audio Source"), selection: $selectedAudioSource) {
                    Text(L10n.t("ไมค์+ระบบ", "Mic+Sys")).tag(MeetingAudioSource.micAndSystem)
                    Text(L10n.t("ในเครื่อง", "System")).tag(MeetingAudioSource.systemOnly)
                    Text(L10n.t("ไมค์", "Mic")).tag(MeetingAudioSource.micOnly)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .disabled(isMeetingRecording)

                Picker(L10n.t("ภาษาถอดเสียง", "Language"), selection: $store.settings.language) {
                    Text(L10n.t("อัตโนมัติ", "Auto")).tag(SpeechLanguage.auto)
                    Text(L10n.t("ไทย", "TH")).tag(SpeechLanguage.thai)
                    Text("EN").tag(SpeechLanguage.english)
                }
                .labelsHidden()
                .frame(width: 90)
                .controlSize(.small)
                .disabled(isMeetingRecording)
                .help(L10n.t(
                    "เลือกภาษาพูดหลักของการประชุม (แนะนำเลือก EN สำหรับการประชุมภาษาอังกฤษล้วน)",
                    "Select primary spoken language (use EN for pure-English webinars)"
                ))
            }

            if selectedAudioSource != .micOnly && !systemCapture.isScreenCaptureAuthorized && !isMeetingRecording {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.dashed.badge.record")
                        .foregroundStyle(WipaTheme.agentIcon)
                    Text(L10n.t("ต้องเปิดสิทธิ์ Screen & System Audio เพื่ออัดเสียงในเครื่องและเก็บสไลด์", "Screen & System Audio permission is required for system audio and slide capture."))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textSecondary)
                    Spacer()
                    Button(L10n.t("เปิดสิทธิ์", "Grant")) {
                        systemCapture.requestScreenCapturePermission()
                        systemCapture.openScreenCaptureSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(8)
                .background(WipaTheme.agentSoft)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if isMeetingRecording {
                WaveformStrip(samples: coordinator.activeMeetingWaveform, tint: WipaTheme.meetingsInk)
                    .frame(height: 28)

                HStack {
                    Text(formatDuration(coordinator.activeMeetingElapsedTime))
                        .font(.system(size: 20, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(WipaTheme.statusRecording)
                    if selectedAudioSource == .systemOnly {
                        WipaPillBadge(
                            text: L10n.t("เสียงในเครื่อง", "System Audio"),
                            icon: "speaker.wave.2.fill",
                            ink: WipaTheme.aiInk,
                            tint: WipaTheme.aiSoft
                        )
                    } else if systemCapture.isCapturingSystemAudio {
                        WipaPillBadge(
                            text: L10n.t("ไมค์+ในเครื่อง", "Mic+System"),
                            icon: "waveform.badge.mic",
                            ink: WipaTheme.dictationInk,
                            tint: WipaTheme.dictationSoft
                        )
                    }
                    Spacer()
                    Text(L10n.t(
                        "ไฮไลต์: \(coordinator.activeMeetingHighlightCount) • สไลด์: \(systemCapture.capturedSlides.count)",
                        "Highlights: \(coordinator.activeMeetingHighlightCount) • Slides: \(systemCapture.capturedSlides.count)"
                    ))
                        .font(.system(size: 11))
                        .foregroundStyle(WipaTheme.textSecondary)
                }

                HStack(spacing: 6) {
                    Button {
                        coordinator.toggleMeetingPause()
                    } label: {
                        Label(
                            coordinator.isMeetingPaused ? L10n.t("ต่อ", "Resume") : L10n.t("พัก", "Pause"),
                            systemImage: coordinator.isMeetingPaused ? "play.fill" : "pause.fill"
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        coordinator.addMeetingHighlight()
                    } label: {
                        Label(L10n.t("ไฮไลต์", "Highlight"), systemImage: "star.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(.yellow)
                    .controlSize(.small)

                    Button {
                        Task { await coordinator.captureMeetingSlide() }
                    } label: {
                        Label(L10n.t("เก็บสไลด์", "Slide"), systemImage: store.settings.slideCaptureMode.icon)
                    }
                    .buttonStyle(.bordered)
                    .tint(.purple)
                    .controlSize(.small)
                    .disabled(systemCapture.isCapturingSlide)
                    .help(L10n.t(
                        "เก็บสไลด์ (\(store.settings.slideCaptureMode.displayName)) • กด \(store.settings.slideCaptureHotkey.symbolLabel) ได้จากทุกแอป",
                        "Capture slide (\(store.settings.slideCaptureMode.displayName)) • Press \(store.settings.slideCaptureHotkey.symbolLabel) from any app"
                    ))

                    Button {
                        showSlidePickerPopover.toggle()
                    } label: {
                        Image(systemName: showSlidePickerPopover ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(width: 26)
                    .help(L10n.t("เลือกวิธีเก็บสไลด์และหน้าต่างเป้าหมาย", "Choose slide capture mode & target window"))
                    .popover(isPresented: $showSlidePickerPopover, arrowEdge: .bottom) {
                        SlideCapturePopoverContent(
                            isDarkFloatingStyle: false,
                            onDismiss: { showSlidePickerPopover = false }
                        )
                    }
                }

                // Active slide mode hint + Live Auto Slide status + Live captured slides thumbnail strip
                HStack(spacing: 4) {
                    if autoSlide.isRunning {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text(L10n.t("Auto สไลด์ทำงาน", "Auto Slide ON") + (autoSlide.maskedTileCount > 0 ? " • " + L10n.t("เมินโซนขยับ \(autoSlide.maskedTileCount)", "Masked \(autoSlide.maskedTileCount)") : ""))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.dictationInk)
                            .lineLimit(1)
                    } else {
                        Image(systemName: store.settings.slideCaptureMode.icon)
                            .font(.system(size: 10))
                            .foregroundStyle(WipaTheme.aiInk)
                        Text(activeSlideModeSummary)
                            .font(.system(size: 10.5))
                            .foregroundStyle(WipaTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        coordinator.toggleAutoSlideCaptureDuringMeeting()
                    } label: {
                        Text(store.settings.autoCaptureSlidesEnabled ? L10n.t("Auto: เปิด", "Auto: ON") : L10n.t("Auto: ปิด", "Auto: OFF"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(store.settings.autoCaptureSlidesEnabled ? WipaTheme.dictationInk : WipaTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(store.settings.autoCaptureSlidesEnabled ? WipaTheme.dictationSoft : WipaTheme.subtle)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("เปิด/ปิดการตรวจจับและเก็บสไลด์อัตโนมัติ (เมิน PiP/Timer อัตโนมัติ)", "Toggle automatic unique slide capture (ignores PiP/timers)"))

                    Text(store.settings.slideCaptureHotkey.symbolLabel)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(WipaTheme.textTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(WipaTheme.subtle)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }

                if !systemCapture.capturedSlides.isEmpty {
                    liveCapturedSlidesStrip
                }

                if store.settings.meetingLiveMode != .postOnly {
                    liveMeetingFeedCard
                }

                HStack(spacing: 8) {
                    Button(role: .destructive) {
                        showCancelRecordingConfirm = true
                    } label: {
                        Label(L10n.t("ยกเลิก", "Cancel"), systemImage: "xmark")
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(L10n.t("ยกเลิกการอัดเสียงนี้โดยไม่บันทึก", "Discard this recording without saving"))

                    Button {
                        let title = coordinator.draftMeetingTitle
                        let template = coordinator.draftMeetingTemplate
                        coordinator.draftMeetingTitle = ""
                        Task { await coordinator.finishMeetingRecording(title: title, template: template) }
                    } label: {
                        HStack {
                            Image(systemName: "stop.circle.fill")
                            Text(L10n.t("หยุดอัด & สรุป", "Stop & Summarize"))
                                .bold()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WipaTheme.statusRecording)
                    .controlSize(.small)
                }
                .alert(L10n.t("ยกเลิกการอัดเสียงนี้?", "Discard This Recording?"), isPresented: $showCancelRecordingConfirm) {
                    Button(L10n.t("อัดต่อ", "Keep Recording"), role: .cancel) {}
                    Button(L10n.t("ยืนยันยกเลิก (ไม่บันทึก)", "Discard Recording"), role: .destructive) {
                        Task { await coordinator.cancelMeetingRecording() }
                    }
                } message: {
                    let elapsed = formatDuration(coordinator.activeMeetingElapsedTime)
                    let slides = systemCapture.capturedSlides.count
                    Text(slides > 0
                         ? L10n.t(
                            "เสียงที่อัดไป \(elapsed) และสไลด์ \(slides) ภาพจะถูกลบทิ้งทันทีโดยไม่สรุปผล",
                            "The \(elapsed) audio recording and \(slides) captured slides will be permanently discarded."
                         )
                         : L10n.t(
                            "เสียงที่อัดไป \(elapsed) จะถูกลบทิ้งทันทีโดยไม่บันทึกหรือสรุปผล",
                            "The \(elapsed) audio recording will be permanently discarded without saving."
                         ))
                }
            } else {
                let recordReadiness = WipaReadinessService.shared.meetingRecordReadiness(for: selectedAudioSource)
                if !recordReadiness.isReady, let reason = recordReadiness.reason, (selectedAudioSource == .micOnly || systemCapture.isScreenCaptureAuthorized) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(WipaTheme.agentIcon)
                        Text(reason)
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                        Spacer()
                        Button(L10n.t("ตั้งค่า", "Settings")) {
                            store.openSettings(tab: recordReadiness.kind == .needsPermission ? .permissionsHotkeys : .aiModels)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(8)
                    .background(WipaTheme.agentSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Button {
                    Task { await coordinator.startMeetingRecording(source: selectedAudioSource) }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: recordButtonIcon)
                        Text(recordButtonTitle)
                            .bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.statusRecording)
                .disabled(recorder.isRecording || systemCapture.isCapturingSystemAudio || !recordReadiness.isReady)
                .help(recordReadiness.reason ?? recordButtonTitle)

                HStack(spacing: 6) {
                    Text("\(coordinator.draftMeetingTemplate.displayName) • \(store.settings.meetingLiveMode.shortName)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(WipaTheme.textTertiary)
                        .lineLimit(1)
                    Spacer()
                    if store.settings.autoCaptureSlidesEnabled {
                        Text(L10n.t("Auto สไลด์", "Auto Slides"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WipaTheme.textTertiary)
                    }
                }
            }
        }
        .wipaCard(cornerRadius: 16, padding: 14, role: .hero)
        .padding(12)
    }

    var recorderOptionsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("ตัวเลือกการบันทึก & สรุป", "Recording & Summary Options"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(WipaTheme.textPrimary)

            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.t("เทมเพลตสรุป", "Summary Template"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WipaTheme.textSecondary)
                Picker(L10n.t("เทมเพลตสรุป", "Summary Template"), selection: $coordinator.draftMeetingTemplate) {
                    ForEach(SummaryTemplate.allCases) { tpl in
                        Text(tpl.displayName).tag(tpl)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.t("โหมดระหว่างอัด", "Live Mode"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(WipaTheme.textSecondary)
                Picker("", selection: $store.settings.meetingLiveMode) {
                    ForEach(MeetingLiveMode.allCases) { mode in
                        Text(mode.shortName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }

            Divider()

            Toggle(isOn: $store.settings.autoCaptureSlidesEnabled) {
                Text(L10n.t(
                    "เก็บสไลด์อัตโนมัติ (เฉพาะหน้าไม่ซ้ำ)",
                    "Auto-capture unique slides"
                ))
                .font(.system(size: 11.5))
            }
            .toggleStyle(.checkbox)

            Toggle(isOn: $store.settings.autoMinimizeOnMeetingRecord) {
                Text(L10n.t(
                    "ย่อเป็นแถบลอยอัตโนมัติตอนเริ่มอัด",
                    "Auto-collapse to Floating Mini-Bar when recording"
                ))
                .font(.system(size: 11.5))
            }
            .toggleStyle(.checkbox)
        }
        .padding(14)
        .frame(width: 280)
    }

    private var activeSlideModeSummary: String {
        switch store.settings.slideCaptureMode {
        case .fullScreen:
            return L10n.t("เก็บสไลด์: ทั้งหน้าจอ (ซ่อน Wipa)", "Slide Mode: Full Screen (Hide Wipa)")
        case .selectedWindow:
            return systemCapture.selectedWindowLabel.isEmpty
                ? L10n.t("เก็บสไลด์: เฉพาะหน้าต่าง (อัตโนมัติ)", "Slide Mode: Window (Auto)")
                : L10n.t("หน้าต่าง: \(systemCapture.selectedWindowLabel)", "Window: \(systemCapture.selectedWindowLabel)")
        case .cropRegion:
            return L10n.t("เก็บสไลด์: ลากครอบกรอบเอง", "Slide Mode: Drag to Crop")
        }
    }

    private var liveMeetingFeedCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(liveASR.isTranscribingChunk ? WipaTheme.prismCobalt : WipaTheme.statusReady)
                    .frame(width: 7, height: 7)
                Text(store.settings.meetingLiveMode == .liveCopilot
                     ? L10n.t("ผู้ช่วยสด (Live Transcript + สรุปไหล)", "Live Copilot (Transcript + Rolling Digest)")
                     : L10n.t("ถอดเสียงสด (Live Transcript)", "Live Transcript"))
                    .font(.caption.bold())
                if !liveASR.statusNote.isEmpty {
                    Text("• \(liveASR.statusNote)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if store.settings.meetingLiveMode == .liveCopilot {
                    Button {
                        Task { await liveDigest.generateCatchUp(settings: store.settings) }
                    } label: {
                        HStack(spacing: 4) {
                            if liveDigest.isGeneratingCatchUp {
                                ProgressView().controlSize(.mini).scaleEffect(0.65)
                            } else {
                                Image(systemName: "bolt.fill").font(.system(size: 9))
                            }
                            Text(L10n.t("ตามให้ทัน", "Catch Up"))
                                .font(.caption2.bold())
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(WipaTheme.aiSoft)
                        .foregroundStyle(WipaTheme.aiInk)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(liveDigest.isGeneratingCatchUp || liveASR.segments.isEmpty)
                }
            }

            if !liveDigest.catchUpText.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(L10n.t("สรุปล่าสุด (Catch-up)", "Latest Catch-up"))
                            .font(.caption2.bold())
                            .foregroundStyle(WipaTheme.aiInk)
                        Spacer()
                        Button {
                            liveDigest.catchUpText = ""
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(liveDigest.catchUpText)
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textPrimary)
                        .textSelection(.enabled)
                }
                .padding(8)
                .background(WipaTheme.aiSoft.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            if store.settings.meetingLiveMode == .liveCopilot, !liveDigest.digests.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(liveDigest.digests.suffix(2)) { digest in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("• \(digest.topic)")
                                .font(.caption2.bold())
                                .foregroundStyle(WipaTheme.textPrimary)
                            ForEach(digest.keyPoints.prefix(2), id: \.self) { kp in
                                Text("  - \(kp)")
                                    .font(.caption2)
                                    .foregroundStyle(WipaTheme.textSecondary)
                            }
                            if !digest.actionItems.isEmpty {
                                ForEach(digest.actionItems.prefix(2)) { act in
                                    Text("  ✓ \(act.title)\(act.owner.isEmpty ? "" : " (\(act.owner))")")
                                        .font(.caption2)
                                        .foregroundStyle(WipaTheme.statusReady)
                                }
                            }
                        }
                    }
                }
                .padding(7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WipaTheme.subtle)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    if liveASR.segments.isEmpty {
                        Text(liveASR.statusNote.isEmpty
                             ? L10n.t("กำลังฟังเสียง... ข้อความจะแสดงเมื่อจบแต่ละช่วง (~8–14 วิ)", "Listening... settled turns appear every ~8–14s")
                             : liveASR.statusNote)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .italic()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        let displayedSegments = liveTranscriptNewestFirst
                            ? Array(liveASR.segments.suffix(12).reversed())
                            : Array(liveASR.segments.suffix(12))
                        ForEach(displayedSegments) { seg in
                            HStack(alignment: .top, spacing: 5) {
                                Text(seg.timestamp)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(seg.speaker)
                                    .font(.caption2.bold())
                                    .foregroundStyle(seg.sourceTrack == "mic" ? WipaTheme.dictationInk : WipaTheme.meetingsInk)
                                Text(seg.text)
                                    .font(.caption2)
                                    .foregroundStyle(seg.refinementState == .draft ? .secondary : WipaTheme.textPrimary)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 72, maxHeight: 140)

            if store.settings.meetingLiveMode == .liveCopilot {
                HStack(spacing: 6) {
                    TextField(L10n.t("ถาม Wipa กลางประชุม...", "Ask Wipa live..."), text: $liveAskInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .onSubmit {
                            let q = liveAskInput
                            liveAskInput = ""
                            Task { await liveDigest.askLive(question: q, settings: store.settings) }
                        }
                    Button {
                        let q = liveAskInput
                        liveAskInput = ""
                        Task { await liveDigest.askLive(question: q, settings: store.settings) }
                    } label: {
                        if liveDigest.isAskingLive {
                            ProgressView().controlSize(.mini).scaleEffect(0.7)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(liveAskInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || liveDigest.isAskingLive)
                }

                if let lastReply = liveDigest.liveAskHistory.last(where: { $0.role == "assistant" }) {
                    Text(lastReply.content)
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textSecondary)
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WipaTheme.subtle)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .textSelection(.enabled)
                }
            }
        }
        .padding(9)
        .background(WipaTheme.elevated)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
        )
    }

    private var liveCapturedSlidesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(Array(systemCapture.capturedSlides.reversed())) { slide in
                    liveCapturedSlideTile(slide)
                }
            }
        }
    }

    private func liveCapturedSlideTile(_ slide: MeetingSlideSnapshot) -> some View {
        let imgURL = store.slideURL(for: slide.imageFileName)
        let trimmedOCR = slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPendingOCR = systemCapture.liveOCRActiveSlideID == slide.id
            || systemCapture.liveOCRPendingSlideIDs.contains(slide.id)
        let helpText: String = {
            if !trimmedOCR.isEmpty {
                let short = String(trimmedOCR.replacingOccurrences(of: "\n", with: " ").prefix(120))
                return L10n.t("\(slide.caption)\nOCR (\(slide.ocrEngineUsed)): \(short)\n(คลิกขวาเพื่อคัดลอกข้อความ)", "\(slide.caption)\nOCR (\(slide.ocrEngineUsed)): \(short)\n(Right-click to copy)")
            }
            return L10n.t("\(slide.caption) — คลิกเพื่อดูภาพเต็ม", "\(slide.caption) — Click to open full size")
        }()

        return ZStack(alignment: .topTrailing) {
            ZStack(alignment: .bottomLeading) {
                if let nsImg = NSImage(contentsOf: imgURL) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 92, height: 56)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(WipaTheme.subtle)
                        .frame(width: 92, height: 56)
                        .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                }

                HStack(spacing: 3) {
                    if slide.isStarred {
                        Image(systemName: "star.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 1.5)
                            .background(Color.black.opacity(0.68))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }

                    Text(formatDuration(slide.timestamp))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(Color.black.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    if isPendingOCR {
                        Text("OCR…")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(WipaTheme.prismCobalt.opacity(0.88))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    } else if !trimmedOCR.isEmpty {
                        Text("OCR ✓")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(WipaTheme.statusReady.opacity(0.88))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(3)
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
            )
            .onTapGesture {
                NSWorkspace.shared.open(imgURL)
            }
            .contextMenu {
                Button(L10n.t("เปิดดูภาพเต็ม", "Open Full Image")) {
                    NSWorkspace.shared.open(imgURL)
                }
                if !trimmedOCR.isEmpty {
                    Button(L10n.t("คัดลอกข้อความ OCR ของสไลด์นี้", "Copy Slide OCR Text")) {
                        NSPasteboard.general.setString(slide.ocrText, forType: .string)
                        store.lastStatusBanner = L10n.t("คัดลอกข้อความ OCR ของสไลด์แล้ว", "Copied slide OCR text")
                    }
                }
                Divider()
                Button(L10n.t("ลบสไลด์นี้", "Delete Slide"), role: .destructive) {
                    systemCapture.removeCapturedSlide(slide, store: store)
                }
            }
            .help(helpText)

            Button {
                systemCapture.removeCapturedSlide(slide, store: store)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.white, Color.black.opacity(0.7))
            }
            .buttonStyle(.plain)
            .offset(x: 4, y: -4)
            .help(L10n.t("ลบสไลด์นี้", "Delete this slide"))
        }
        .padding(.top, 4)
        .padding(.trailing, 4)
    }

    private var recordButtonIcon: String {
        switch selectedAudioSource {
        case .micAndSystem: return "waveform.badge.plus"
        case .systemOnly: return "speaker.wave.2.circle.fill"
        case .micOnly: return "record.circle.fill"
        }
    }

    private var recordButtonTitle: String {
        switch selectedAudioSource {
        case .micAndSystem: return L10n.t("เริ่มอัดเสียง (ไมค์ + ในเครื่อง)", "Start Recording (Mic + System)")
        case .systemOnly: return L10n.t("เริ่มอัดเสียง (ในเครื่องเท่านั้น)", "Start Recording (System Only)")
        case .micOnly: return L10n.t("เริ่มอัดเสียง (ไมค์เท่านั้น)", "Start Recording (Mic Only)")
        }
    }

}
