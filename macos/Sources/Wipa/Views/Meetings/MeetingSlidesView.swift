import SwiftUI
import AppKit

extension MeetingsView {
    func slidesTabView(_ meeting: MeetingRecording) -> some View {
        let isThisPlaying = isPlayingMeeting(meeting)
        let syncedSlide: MeetingSlideSnapshot? = {
            if isThisPlaying {
                return meeting.activeSlide(at: recorder.playbackCurrentTime)
            }
            if let manualID = manuallySelectedSlideID,
               let match = meeting.slides.first(where: { $0.id == manualID }) {
                return match
            }
            return meeting.slides.first
        }()

        return ScrollView {
            if meeting.slides.isEmpty {
                ContentUnavailableView(
                    L10n.t("ยังไม่มีภาพสไลด์ในบันทึกนี้", "No Slides Captured Yet"),
                    systemImage: "photo.on.rectangle.angled",
                    description: Text(L10n.t(
                        "ระหว่างอัดเสียงประชุม เปิด \"เก็บสไลด์อัตโนมัติ\" หรือกด \(store.settings.slideCaptureHotkey.symbolLabel) เพื่อบันทึกภาพสไลด์คู่กับเวลา",
                        "While recording a meeting, enable \"Auto Slide\" or press \(store.settings.slideCaptureHotkey.symbolLabel) to capture slides with timestamps."
                    ))
                )
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    // Time-Synced Slide Replay Stage
                    if let stageSlide = syncedSlide {
                        let stageURL = store.slideURL(for: stageSlide.imageFileName)
                        let currentIdx = meeting.slides.firstIndex(where: { $0.id == stageSlide.id }) ?? 0
                        let appearances = meeting.appearanceTimestamps(for: stageSlide.id)

                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: isThisPlaying ? "play.rectangle.fill" : "rectangle.on.rectangle")
                                    .foregroundStyle(WipaTheme.aiInk)
                                Text(L10n.t("สไลด์ที่ \(currentIdx + 1) จาก \(meeting.slides.count)", "Slide \(currentIdx + 1) of \(meeting.slides.count)"))
                                    .font(.system(size: 13.5, weight: .semibold))
                                if isThisPlaying {
                                    WipaPillBadge(
                                        text: L10n.t("กำลังซิงก์ตามเสียง", "Synced to Audio"),
                                        icon: "waveform",
                                        ink: WipaTheme.meetingsInk,
                                        tint: WipaTheme.meetingsSoft
                                    )
                                }
                                if stageSlide.isStarred {
                                    WipaPillBadge(
                                        text: L10n.t("ติดดาว", "Starred"),
                                        icon: "star.fill",
                                        ink: WipaTheme.agentInk,
                                        tint: WipaTheme.agentSoft
                                    )
                                }
                                if stageSlide.isAutoCaptured {
                                    WipaPillBadge(
                                        text: "Auto",
                                        icon: "sparkles",
                                        ink: WipaTheme.dictationInk,
                                        tint: WipaTheme.dictationSoft
                                    )
                                }
                                Spacer()
                                HStack(spacing: 4) {
                                    Button {
                                        let prevIdx = max(0, currentIdx - 1)
                                        let target = meeting.slides[prevIdx]
                                        manuallySelectedSlideID = target.id
                                        if isThisPlaying, let audioURL = activePlaybackURL(for: meeting) {
                                            recorder.playAndSeek(url: audioURL, to: target.timestamp)
                                        }
                                    } label: {
                                        Image(systemName: "chevron.left")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(currentIdx == 0)

                                    Button {
                                        let nextIdx = min(meeting.slides.count - 1, currentIdx + 1)
                                        let target = meeting.slides[nextIdx]
                                        manuallySelectedSlideID = target.id
                                        if isThisPlaying, let audioURL = activePlaybackURL(for: meeting) {
                                            recorder.playAndSeek(url: audioURL, to: target.timestamp)
                                        }
                                    } label: {
                                        Image(systemName: "chevron.right")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(currentIdx >= meeting.slides.count - 1)

                                    Button(L10n.t("เปิดเต็มจอ", "Open Full")) {
                                        NSWorkspace.shared.open(stageURL)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }

                            if let nsImage = NSImage(contentsOf: stageURL) {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxWidth: .infinity, maxHeight: 340)
                                    .background(Color.black.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .onTapGesture {
                                        NSWorkspace.shared.open(stageURL)
                                    }
                            }

                            HStack(spacing: 6) {
                                Text(appearances.count > 1 ? L10n.t("ปรากฏในช่วงเวลา:", "Appeared at:") : L10n.t("ช่วงเวลา:", "Timestamp:"))
                                    .font(.caption)
                                    .foregroundStyle(WipaTheme.textSecondary)
                                ForEach(Array(appearances.enumerated()), id: \.offset) { _, ts in
                                    Button {
                                        manuallySelectedSlideID = stageSlide.id
                                        if let audioURL = activePlaybackURL(for: meeting) {
                                            recorder.playAndSeek(url: audioURL, to: ts)
                                        }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 8))
                                            Text(formatDuration(ts))
                                                .font(.caption.monospaced().bold())
                                        }
                                        .foregroundStyle(WipaTheme.aiInk)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(WipaTheme.aiSoft)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }
                        }
                        .padding(14)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(isThisPlaying ? WipaTheme.aiInk.opacity(0.45) : Color.secondary.opacity(0.16), lineWidth: 1.2)
                        )
                    }

                    HStack(spacing: 10) {
                        Text(L10n.t("ภาพสไลด์ไม่ซ้ำทั้งหมด (\(meeting.slides.count) หน้า)", "Unique Slides (\(meeting.slides.count))"))
                            .font(.headline)
                        if meeting.effectiveSlideTimeline.count > meeting.slides.count {
                            WipaPillBadge(
                                text: L10n.t("เปลี่ยนหน้า \(meeting.effectiveSlideTimeline.count) ครั้ง", "\(meeting.effectiveSlideTimeline.count) transitions"),
                                icon: "arrow.triangle.2.circlepath",
                                ink: WipaTheme.textSecondary,
                                tint: WipaTheme.subtle
                            )
                        }
                        Spacer()
                        let isThisMeetingRunningOCR = slideOCR.isRunningOCR(for: meeting.id)
                        let ocrProgress = slideOCR.ocrProgressByMeeting[meeting.id]
                        Button {
                            Task { await coordinator.runSlideOCR(meetingID: meeting.id, forceReprocess: true) }
                        } label: {
                            HStack(spacing: 5) {
                                if isThisMeetingRunningOCR {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "text.viewfinder")
                                }
                                if isThisMeetingRunningOCR {
                                    if let p = ocrProgress, p.total > 0 {
                                        Text(L10n.t("กำลังอ่าน OCR (\(p.completed)/\(p.total))...", "Running OCR (\(p.completed)/\(p.total))..."))
                                    } else {
                                        Text(L10n.t("กำลังอ่าน OCR...", "Running OCR..."))
                                    }
                                } else {
                                    Text(L10n.t("อ่านข้อความสไลด์ (OCR)", "Run Slide OCR"))
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isThisMeetingRunningOCR)
                    }

                    let columns = [GridItem(.adaptive(minimum: 290), spacing: 16)]
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(meeting.slides) { slide in
                            let imgURL = store.slideURL(for: slide.imageFileName)
                            let isActive = syncedSlide?.id == slide.id
                            let appearances = meeting.appearanceTimestamps(for: slide.id)

                            VStack(alignment: .leading, spacing: 8) {
                                if let nsImage = NSImage(contentsOf: imgURL) {
                                    Image(nsImage: nsImage)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(maxHeight: 190)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .onTapGesture {
                                            manuallySelectedSlideID = slide.id
                                            if isThisPlaying, let audioURL = activePlaybackURL(for: meeting) {
                                                recorder.playAndSeek(url: audioURL, to: slide.timestamp)
                                            }
                                        }
                                }
                                HStack(spacing: 5) {
                                    ForEach(Array(appearances.prefix(3).enumerated()), id: \.offset) { _, ts in
                                        Button {
                                            manuallySelectedSlideID = slide.id
                                            if let audioURL = activePlaybackURL(for: meeting) {
                                                recorder.playAndSeek(url: audioURL, to: ts)
                                            }
                                        } label: {
                                            HStack(spacing: 3) {
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 8))
                                                Text(formatDuration(ts))
                                                    .font(.caption.monospaced().bold())
                                            }
                                            .foregroundStyle(WipaTheme.aiInk)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(WipaTheme.aiSoft)
                                            .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                        .help(L10n.t("คลิกเพื่อฟังเสียงช่วงที่เปิดสไลด์นี้", "Click to play audio when this slide appeared"))
                                    }
                                    if slide.isStarred {
                                        WipaPillBadge(
                                            text: L10n.t("ติดดาว", "Starred"),
                                            icon: "star.fill",
                                            ink: WipaTheme.agentInk,
                                            tint: WipaTheme.agentSoft
                                        )
                                    }
                                    if isActive && isThisPlaying {
                                        WipaPillBadge(
                                            text: L10n.t("กำลังแสดง", "Now"),
                                            icon: "waveform",
                                            ink: WipaTheme.meetingsInk,
                                            tint: WipaTheme.meetingsSoft
                                        )
                                    } else if slide.isAutoCaptured {
                                        WipaPillBadge(
                                            text: "Auto",
                                            icon: "sparkles",
                                            ink: WipaTheme.dictationInk,
                                            tint: WipaTheme.dictationSoft
                                        )
                                    }
                                    if !slide.ocrEngineUsed.isEmpty {
                                        WipaPillBadge(
                                            text: slide.ocrEngineUsed,
                                            icon: "text.viewfinder",
                                            ink: WipaTheme.dictationInk,
                                            tint: WipaTheme.dictationSoft
                                        )
                                    }
                                    Spacer()
                                    Button(L10n.t("เปิดดูเต็มจอ", "Open Full")) {
                                        NSWorkspace.shared.open(imgURL)
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption)
                                }

                                if !slide.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(L10n.t("ข้อความที่อ่านจากสไลด์ (OCR)", "Extracted Slide Text (OCR)"))
                                                .font(.system(size: 10.5, weight: .semibold))
                                                .foregroundStyle(WipaTheme.textSecondary)
                                            Spacer()
                                            Button {
                                                NSPasteboard.general.clearContents()
                                                NSPasteboard.general.setString(slide.ocrText, forType: .string)
                                            } label: {
                                                Image(systemName: "doc.on.doc")
                                                    .font(.system(size: 10.5))
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundStyle(WipaTheme.textSecondary)
                                            .help(L10n.t("คัดลอกข้อความ OCR ของสไลด์นี้", "Copy OCR text from this slide"))
                                        }
                                        ScrollView {
                                            Text(slide.ocrText)
                                                .font(.system(size: 11.5))
                                                .lineSpacing(3)
                                                .foregroundStyle(WipaTheme.textPrimary)
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .frame(maxHeight: 92)
                                    }
                                    .padding(8)
                                    .background(WipaTheme.subtle)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                            .padding(10)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(
                                        isActive ? WipaTheme.aiInk.opacity(0.75) : Color.secondary.opacity(0.15),
                                        lineWidth: isActive ? 2 : 1
                                    )
                            )
                        }
                    }
                }
                .padding(20)
            }
        }
    }

}
