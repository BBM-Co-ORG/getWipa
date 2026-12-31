import SwiftUI
import AppKit

struct FloatingMeetingBarView: View {
    enum PanelRole {
        case mainBar
        case secondaryDrawer
    }

    let panelRole: PanelRole

    init(panelRole: PanelRole = .mainBar) {
        self.panelRole = panelRole
    }

    @ObservedObject var settingsStore = SettingsStore.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var autoSlide = AutoSlideCaptureService.shared
    @ObservedObject var liveASR = LiveMeetingTranscriptionService.shared
    @ObservedObject var liveTranslate = LiveTranslationService.shared
    @ObservedObject var barController = FloatingMeetingBarController.shared
    @AppStorage("wipa.liveTranscriptNewestFirst") private var liveTranscriptNewestFirst: Bool = false
    @State private var pendingDeleteSlideID: UUID? = nil

    @ViewBuilder
    private var secondaryPanel: some View {
        if barController.isConfirmingCancel {
            cancelConfirmationCard
                .transition(.opacity)
        } else if barController.isShowingSilenceGuard {
            silenceGuardBanner
                .transition(.opacity)
        } else if barController.isSlideGalleryVisible {
            slideGalleryDrawer
                .transition(.opacity)
        } else if let preview = systemCapture.latestSlidePreview {
            slidePreviewToast(preview)
                .transition(.opacity)
        } else if settingsStore.settings.showLiveCaptionOnMiniBar,
                  settingsStore.settings.meetingLiveMode != .postOnly,
                  (!liveASR.latestCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                   || (liveTranslate.isUsingAppleStreaming && !liveTranslate.latestOriginal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) {
            let liveText = (liveTranslate.isUsingAppleStreaming && !liveTranslate.latestOriginal.isEmpty)
                ? "\(L10n.t("คู่สนทนา", "Participant")): \(liveTranslate.latestOriginal)"
                : liveASR.latestCaption
            liveCaptionBanner(liveText)
                .transition(.opacity)
        }
    }

    private var hasSecondaryPanel: Bool {
        barController.isConfirmingCancel
            || barController.isShowingSilenceGuard
            || barController.isSlideGalleryVisible
            || systemCapture.latestSlidePreview != nil
            || (settingsStore.settings.showLiveCaptionOnMiniBar
                && settingsStore.settings.meetingLiveMode != .postOnly
                && (!liveASR.latestCaption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || (liveTranslate.isUsingAppleStreaming && !liveTranslate.latestOriginal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)))
    }

    var body: some View {
        Group {
            switch panelRole {
            case .mainBar:
                if barController.orientation == .vertical {
                    compactVerticalBar
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    compactBar
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            case .secondaryDrawer:
                secondaryPanel
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var silenceGuardBanner: some View {
        let mins = max(1, WipaCoordinator.shared.continuousSilenceSeconds / 60)
        let countdown = barController.silenceGuardCountdownSeconds
        let isCountingDown = (countdown ?? 0) > 0
        let countdownDisplay = max(0, countdown ?? 0)

        let subtitleText: String = isCountingDown
            ? L10n.t(
                "จะหยุดบันทึกอัตโนมัติใน \(countdownDisplay) วินาที หากไม่กดอะไร",
                "Auto-stopping recording in \(countdownDisplay)s if no response"
            )
            : L10n.t("ประชุมจบแล้วหรือยัง? หยุดอัดและสรุปเลยไหม", "Meeting ended? Stop and summarize now?")

        let stopLabel: String = isCountingDown
            ? L10n.t("หยุด & สรุป (\(countdownDisplay)s)", "Stop & Summarize (\(countdownDisplay)s)")
            : L10n.t("หยุด & สรุปเลย", "Stop & Summarize")

        let resumeButton = Button {
            WipaCoordinator.shared.snoozeSilenceGuard()
        } label: {
            Text(L10n.t("อัดต่อ", "Keep Recording"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(Color.white.opacity(0.1))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)

        let stopButton = Button {
            Task {
                await WipaCoordinator.shared.finishMeetingRecording(
                    title: WipaCoordinator.shared.draftMeetingTitle,
                    template: WipaCoordinator.shared.draftMeetingTemplate
                )
            }
        } label: {
            Text(stopLabel)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(Color(nsColor: NSColor(hex: isCountingDown ? 0xEA580C : 0xF59E0B)))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)

        return VStack(spacing: 8) {
            if barController.orientation == .vertical {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: isCountingDown ? "timer" : "waveform.slash")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                            .frame(width: 26, height: 26)
                            .background(Color(nsColor: NSColor(hex: 0xFBBF24, alpha: 0.16)))
                            .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("เงียบต่อเนื่องมา \(mins) นาทีแล้ว", "Silent for \(mins) min"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0xFEF3C7)))
                            Text(subtitleText)
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(Color(nsColor: NSColor(hex: isCountingDown ? 0xFDE68A : 0xCBD5E1)))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        resumeButton
                        stopButton
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: isCountingDown ? "timer" : "waveform.slash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                        .frame(width: 26, height: 26)
                        .background(Color(nsColor: NSColor(hex: 0xFBBF24, alpha: 0.16)))
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("เงียบต่อเนื่องมา \(mins) นาทีแล้ว", "Silent for \(mins) min"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFEF3C7)))
                        Text(subtitleText)
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(Color(nsColor: NSColor(hex: isCountingDown ? 0xFDE68A : 0xCBD5E1)))
                    }

                    Spacer(minLength: 4)
                    resumeButton
                    stopButton
                }
            }

            if isCountingDown {
                GeometryReader { geo in
                    let fraction = max(0, min(1, CGFloat(countdownDisplay) / CGFloat(SilenceGuardState.autoStopCountdownDuration)))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(Color(nsColor: NSColor(hex: 0xF59E0B)))
                            .frame(width: geo.size.width * fraction)
                            .animation(.linear(duration: 0.95), value: countdownDisplay)
                    }
                }
                .frame(height: 3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: NSColor(hex: 0x0F172A, alpha: 0.94)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(nsColor: NSColor(hex: isCountingDown ? 0xEA580C : 0xF59E0B, alpha: 0.5)), lineWidth: 1.0)
        )
    }

    private func liveCaptionBanner(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "captions.bubble.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x38BDF8)))
                Text(L10n.t("ถอดเสียงสด (\(liveASR.segments.count) ท่อน)", "Live Transcript (\(liveASR.segments.count))"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))

                Button {
                    settingsStore.settings.enableLiveMeetingTranslation.toggle()
                    if settingsStore.settings.enableLiveMeetingTranslation && !liveTranslate.isLiveMeetingAttached {
                        liveTranslate.attachToLiveMeeting()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "character.book.closed.fill")
                            .font(.system(size: 9))
                        Text(settingsStore.settings.enableLiveMeetingTranslation
                             ? "→ \(settingsStore.settings.liveTranslateTargetLanguage.shortCode)"
                             : L10n.t("แปลสด", "Translate"))
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(settingsStore.settings.enableLiveMeetingTranslation
                                     ? Color(nsColor: NSColor(hex: 0x38BDF8))
                                     : Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(settingsStore.settings.enableLiveMeetingTranslation
                                ? Color(nsColor: NSColor(hex: 0x0EA5E9)).opacity(0.22)
                                : Color.white.opacity(0.08))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(L10n.t("เปิด/ปิดคำแปลภาษาปลายทางแบบเรียลไทม์", "Toggle real-time bilingual translation"))

                Spacer()
                if barController.isCaptionExpanded {
                    Button {
                        liveTranscriptNewestFirst.toggle()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: liveTranscriptNewestFirst ? "arrow.down" : "arrow.up")
                                .font(.system(size: 9, weight: .bold))
                            Text(liveTranscriptNewestFirst ? L10n.t("ใหม่ก่อน", "Newest") : L10n.t("เก่าก่อน", "Oldest"))
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("สลับเรียง เก่า→ใหม่ / ใหม่→เก่า", "Toggle Oldest / Newest first"))
                }
                Button {
                    barController.toggleMainWindow()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                        .padding(4)
                }
                .buttonStyle(.plain)
                .help(L10n.t("เปิดหน้าต่างใหญ่เพื่ออ่านเต็มจอ", "Open main window for full live view"))

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        barController.isCaptionExpanded.toggle()
                    }
                } label: {
                    Image(systemName: barController.isCaptionExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(barController.isCaptionExpanded ? L10n.t("ย่อแถบคำบรรยาย", "Collapse caption drawer") : L10n.t("กางดูหลายบรรทัดล่าสุด", "Expand recent turns"))
            }

            if barController.isCaptionExpanded {
                ScrollViewReader { proxy in
                    ScrollView {
                        let drawerSegments = liveTranscriptNewestFirst
                            ? Array(liveASR.segments.suffix(10).reversed())
                            : Array(liveASR.segments.suffix(10))
                        LazyVStack(alignment: .leading, spacing: 5) {
                            ForEach(drawerSegments) { seg in
                                HStack(alignment: .top, spacing: 6) {
                                    Text(seg.timestamp)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                                    Text(seg.speaker)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(seg.sourceTrack == "mic"
                                                         ? Color(nsColor: NSColor(hex: 0x38BDF8))
                                                         : Color(nsColor: NSColor(hex: 0xF472B6)))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(seg.text)
                                            .font(.system(size: 12, weight: .regular))
                                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                                            .lineSpacing(3)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        if let translated = seg.translatedText, !translated.isEmpty {
                                            Text(translated)
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(Color(nsColor: NSColor(hex: 0x7DD3FC)))
                                                .lineSpacing(2)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                    }
                                }
                                .id(seg.id)
                            }
                        }
                    }
                    .frame(height: 146)
                    .onChange(of: liveASR.segments.count) { _, _ in
                        if let lastID = liveASR.segments.last?.id {
                            proxy.scrollTo(lastID, anchor: liveTranscriptNewestFirst ? .top : .bottom)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(text)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                        .lineSpacing(3)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if settingsStore.settings.enableLiveMeetingTranslation {
                        let displayedTranslation: String? = {
                            if liveTranslate.isUsingAppleStreaming && !liveTranslate.latestTranslated.isEmpty {
                                return liveTranslate.latestTranslated
                            }
                            if let segTrans = liveASR.segments.last?.translatedText, !segTrans.isEmpty {
                                return segTrans
                            }
                            return liveTranslate.latestTranslated.isEmpty ? nil : liveTranslate.latestTranslated
                        }()
                        if let latestTranslated = displayedTranslation {
                            Text(latestTranslated)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0x7DD3FC)))
                                .lineSpacing(2)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else if liveTranslate.isTranslatingLatest {
                            Text(L10n.t("กำลังแปล...", "Translating..."))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0x7DD3FC)).opacity(0.75))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: NSColor(hex: 0x0F172A, alpha: 0.92)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
        )
    }

    private var compactBar: some View {
        HStack(spacing: 5) {
            FloatingBarDragGrip(isVertical: false)
                .frame(width: 10, height: 22)
                .help(L10n.t("ลากเพื่อย้ายตำแหน่งแถบลอย", "Drag to move floating bar"))

            // Isolated timer + waveform so 10-30Hz updates don't re-render the whole bar
            FloatingBarStatusPill(vertical: false)

            dividerLine

            // Pause / Resume
            Button {
                WipaCoordinator.shared.toggleMeetingPause()
            } label: {
                Image(systemName: barController.isMeetingPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(barController.isMeetingPaused ? L10n.t("อัดต่อ", "Resume Recording") : L10n.t("พักการอัด", "Pause Recording"))

            // Highlight
            Button {
                WipaCoordinator.shared.addMeetingHighlight()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                    if barController.highlightCount > 0 {
                        Text("\(barController.highlightCount)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFDE68A)))
                    }
                }
                .padding(.horizontal, 7)
                .frame(height: 26)
                .background(Color(nsColor: NSColor(hex: 0xF59E0B, alpha: 0.18)))
                .overlay(
                    Capsule()
                        .strokeBorder(Color(nsColor: NSColor(hex: 0xFBBF24, alpha: 0.42)), lineWidth: 0.8)
                )
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.t("ปักหมุดไฮไลต์ช่วงเวลานี้", "Bookmark highlight at current timestamp"))

            // Slide Capture + Gallery Split Control (capture mode picker moved to overflow menu)
            HStack(spacing: 0) {
                Button {
                    Task { await WipaCoordinator.shared.captureMeetingSlide() }
                } label: {
                    HStack(spacing: 4) {
                        if systemCapture.isCapturingSlide {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                                .frame(width: 11, height: 11)
                        } else if autoSlide.isRunning {
                            Circle()
                                .fill(Color(nsColor: NSColor(hex: 0x34D399)))
                                .frame(width: 7, height: 7)
                                .shadow(color: Color(nsColor: NSColor(hex: 0x34D399, alpha: 0.7)), radius: 3)
                        } else {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        if !systemCapture.capturedSlides.isEmpty {
                            Text("\(systemCapture.capturedSlides.count)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0xDDD6FE)))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 8)
                    .padding(.trailing, 6)
                    .frame(height: 26)
                }
                .buttonStyle(.plain)
                .disabled(systemCapture.isCapturingSlide)
                .help(L10n.t("เก็บสไลด์ (\(settingsStore.settings.slideCaptureMode.displayName)) • คีย์ลัด \(settingsStore.settings.slideCaptureHotkey.symbolLabel)", "Capture Slide (\(settingsStore.settings.slideCaptureMode.displayName)) • \(settingsStore.settings.slideCaptureHotkey.symbolLabel)"))

                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 1, height: 14)

                Button {
                    barController.toggleSlideGallery()
                } label: {
                    Image(systemName: barController.isSlideGalleryVisible ? "photo.stack.fill" : "photo.stack")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(barController.isSlideGalleryVisible ? Color(nsColor: NSColor(hex: 0x34D399)) : .white.opacity(0.95))
                        .frame(width: 24, height: 26)
                        .background(barController.isSlideGalleryVisible ? Color.white.opacity(0.20) : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("เปิด/ปิดแกลเลอรีสไลด์ที่เก็บแล้ว", "Show/Hide Captured Slides Gallery"))
            }
            .background(
                LinearGradient(
                    colors: [Color(nsColor: NSColor(hex: 0x7C3AED, alpha: 0.85)), Color(nsColor: NSColor(hex: 0x4F46E5, alpha: 0.85))],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
            )
            .clipShape(Capsule())

            // Live Caption toggle
            liveCaptionToggleButton(size: 26)

            Spacer(minLength: 2)

            // Cancel / Discard (asks confirmation first)
            Button {
                systemCapture.dismissSlidePreview()
                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                    WipaCoordinator.shared.isConfirmingCancelMeeting.toggle()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(
                        barController.isConfirmingCancel
                            ? Color(nsColor: NSColor(hex: 0xFDA4AF))
                            : Color(nsColor: NSColor(hex: 0xCBD5E1))
                    )
                    .frame(width: 26, height: 26)
                    .background(
                        barController.isConfirmingCancel
                            ? Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.26))
                            : Color.white.opacity(0.10)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                barController.isConfirmingCancel
                                    ? Color(nsColor: NSColor(hex: 0xFDA4AF, alpha: 0.55))
                                    : Color.clear,
                                lineWidth: 0.8
                            )
                    )
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("ยกเลิกการอัด (ไม่บันทึก)", "Cancel recording (discard)"))

            // Stop & Summarize
            Button {
                let title = WipaCoordinator.shared.draftMeetingTitle
                let template = WipaCoordinator.shared.draftMeetingTemplate
                WipaCoordinator.shared.draftMeetingTitle = ""
                Task {
                    await WipaCoordinator.shared.finishMeetingRecording(title: title, template: template)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(L10n.t("หยุด", "Stop"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(Color(nsColor: NSColor(hex: 0xE11D48)))
                .overlay(
                    Capsule()
                        .strokeBorder(Color(nsColor: NSColor(hex: 0xFDA4AF, alpha: 0.5)), lineWidth: 0.8)
                )
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L10n.t("หยุดอัดและสรุปการประชุม", "Stop & summarize meeting"))

            // Overflow menu (Slide Capture Mode, Bar Shape, Snap Position)
            overflowMenuButton(size: 26)

            // Toggle show / hide main Wipa window
            Button {
                barController.toggleMainWindow()
            } label: {
                Image(systemName: barController.isMainWindowVisible
                      ? "arrow.down.right.and.arrow.up.left"
                      : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(
                        barController.isMainWindowVisible
                            ? WipaTheme.prismCyan
                            : Color(nsColor: NSColor(hex: 0xCBD5E1))
                    )
                    .frame(width: 26, height: 26)
                    .background(
                        barController.isMainWindowVisible
                            ? WipaTheme.prismCyan.opacity(0.18)
                            : Color.white.opacity(0.10)
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(
                                barController.isMainWindowVisible
                                    ? WipaTheme.prismCyan.opacity(0.45)
                                    : Color.clear,
                                lineWidth: 0.8
                            )
                    )
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(barController.isMainWindowVisible
                  ? L10n.t("ซ่อนหน้าต่าง Wipa เหลือเฉพาะแถบลอย", "Hide Wipa window (mini-bar only)")
                  : L10n.t("เปิดหน้าต่าง Wipa เต็มจอ", "Show main Wipa window"))
        }
        .padding(.horizontal, 10)
        .frame(width: 476, height: 50)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
                LinearGradient(
                    colors: [Color.white.opacity(0.18), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
                FloatingBarDragSurface()
            }
            .clipShape(Capsule())
        )
        .overlay(
            Capsule()
                .strokeBorder(WipaTheme.prismGradient, lineWidth: 1.25)
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.36), Color.clear, Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
        )
    }

    private func liveCaptionToggleButton(size: CGFloat) -> some View {
        let isAvailable = settingsStore.settings.meetingLiveMode != .postOnly
        let isOn = isAvailable && settingsStore.settings.showLiveCaptionOnMiniBar

        return Button {
            barController.toggleLiveCaption()
        } label: {
            Image(systemName: isOn ? "captions.bubble.fill" : "captions.bubble")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(
                    isOn
                        ? Color(nsColor: NSColor(hex: 0x38BDF8))
                        : Color(nsColor: NSColor(hex: 0xCBD5E1)).opacity(isAvailable ? 1.0 : 0.45)
                )
                .frame(width: size, height: size)
                .background(
                    isOn
                        ? Color(nsColor: NSColor(hex: 0x38BDF8, alpha: 0.18))
                        : Color.white.opacity(0.10)
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isOn
                                ? Color(nsColor: NSColor(hex: 0x38BDF8, alpha: 0.45))
                                : Color.clear,
                            lineWidth: 0.8
                        )
                )
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .help(
            isAvailable
                ? (isOn
                    ? L10n.t("ซ่อนคำบรรยายสดบนแถบลอย", "Hide Live Caption on mini-bar")
                    : L10n.t("แสดงคำบรรยายสดบนแถบลอย", "Show Live Caption on mini-bar"))
                : L10n.t("คำบรรยายสดปิดอยู่ (โหมดถอดเสียงหลังจบประชุม)", "Live Caption unavailable in Post-Meeting Only mode")
        )
    }

    private func overflowMenuButton(size: CGFloat) -> some View {
        Menu {
            Section(L10n.t("โหมดเก็บสไลด์", "Slide Capture Mode")) {
                ForEach(SlideCaptureMode.allCases) { mode in
                    Button {
                        settingsStore.settings.slideCaptureMode = mode
                    } label: {
                        Label(
                            mode.displayName,
                            systemImage: settingsStore.settings.slideCaptureMode == mode ? "checkmark" : mode.icon
                        )
                    }
                }
                Button {
                    SlidePickerPanelController.shared.toggle(relativeTo: barController.currentPanel)
                } label: {
                    Label(
                        L10n.t("ตั้งค่าหน้าต่าง & Auto Slide…", "Target Window & Auto Slide…"),
                        systemImage: "macwindow.badge.plus"
                    )
                }
            }
            Section(L10n.t("รูปทรงแถบลอย", "Bar Shape")) {
                Button {
                    barController.setOrientation(.horizontal)
                } label: {
                    Label(
                        L10n.t("แนวนอน (Horizontal)", "Horizontal Bar"),
                        systemImage: barController.orientation == .horizontal ? "checkmark" : "rectangle.split.1x2"
                    )
                }
                Button {
                    barController.setOrientation(.vertical)
                } label: {
                    Label(
                        L10n.t("แนวตั้ง (Vertical)", "Vertical Dock"),
                        systemImage: barController.orientation == .vertical ? "checkmark" : "rectangle.split.2x1"
                    )
                }
            }
            Section(L10n.t("จัดตำแหน่งบนจอ", "Snap Position")) {
                Button {
                    barController.snapToAnchor(.left)
                } label: {
                    Label(
                        L10n.t("ชิดซ้าย", "Left"),
                        systemImage: barController.anchor == .left ? "checkmark" : "arrow.left.to.line"
                    )
                }
                Button {
                    barController.snapToAnchor(.center)
                } label: {
                    Label(
                        L10n.t("ตรงกลาง", "Center"),
                        systemImage: barController.anchor == .center ? "checkmark" : "align.horizontal.center"
                    )
                }
                Button {
                    barController.snapToAnchor(.right)
                } label: {
                    Label(
                        L10n.t("ชิดขวา", "Right"),
                        systemImage: barController.anchor == .right ? "checkmark" : "arrow.right.to.line"
                    )
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.10))
                .clipShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: size, height: size)
        .help(L10n.t("ตัวเลือกเพิ่มเติม (โหมดเก็บสไลด์, รูปทรงแถบ, ตำแหน่ง)", "More options (Slide capture mode, bar shape, snap position)"))
    }

    private var compactVerticalBar: some View {
        VStack(spacing: 6) {
            FloatingBarDragGrip(isVertical: true)
                .frame(width: 28, height: 12)
                .help(L10n.t("ลากเพื่อย้ายตำแหน่งแถบลอย", "Drag to move floating bar"))

            FloatingBarStatusPill(vertical: true)

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 34, height: 1)

            // Pause / Resume
            Button {
                WipaCoordinator.shared.toggleMeetingPause()
            } label: {
                Image(systemName: barController.isMeetingPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(barController.isMeetingPaused ? L10n.t("อัดต่อ", "Resume Recording") : L10n.t("พักการอัด", "Pause Recording"))

            // Highlight
            Button {
                WipaCoordinator.shared.addMeetingHighlight()
            } label: {
                VStack(spacing: 1) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                    if barController.highlightCount > 0 {
                        Text("\(barController.highlightCount)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFDE68A)))
                    }
                }
                .frame(width: 36, height: 34)
                .background(Color(nsColor: NSColor(hex: 0xF59E0B, alpha: 0.18)))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color(nsColor: NSColor(hex: 0xFBBF24, alpha: 0.42)), lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(L10n.t("ปักหมุดไฮไลต์ช่วงเวลานี้", "Bookmark highlight at current timestamp"))

            // Slide Capture + Gallery (mode picker moved to overflow menu)
            VStack(spacing: 2) {
                Button {
                    Task { await WipaCoordinator.shared.captureMeetingSlide() }
                } label: {
                    VStack(spacing: 1) {
                        if systemCapture.isCapturingSlide {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(.white)
                                .frame(width: 12, height: 12)
                        } else if autoSlide.isRunning {
                            Circle()
                                .fill(Color(nsColor: NSColor(hex: 0x34D399)))
                                .frame(width: 7, height: 7)
                        } else {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        if !systemCapture.capturedSlides.isEmpty {
                            Text("\(systemCapture.capturedSlides.count)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0xDDD6FE)))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 30)
                }
                .buttonStyle(.plain)
                .disabled(systemCapture.isCapturingSlide)
                .help(L10n.t("เก็บสไลด์ (\(settingsStore.settings.slideCaptureMode.displayName)) • คีย์ลัด \(settingsStore.settings.slideCaptureHotkey.symbolLabel)", "Capture Slide (\(settingsStore.settings.slideCaptureMode.displayName)) • \(settingsStore.settings.slideCaptureHotkey.symbolLabel)"))

                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 24, height: 1)

                Button {
                    barController.toggleSlideGallery()
                } label: {
                    Image(systemName: barController.isSlideGalleryVisible ? "photo.stack.fill" : "photo.stack")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(barController.isSlideGalleryVisible ? Color(nsColor: NSColor(hex: 0x34D399)) : .white.opacity(0.95))
                        .frame(width: 38, height: 22)
                        .background(barController.isSlideGalleryVisible ? Color.white.opacity(0.20) : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("เปิด/ปิดแกลเลอรีสไลด์ที่เก็บแล้ว", "Show/Hide Captured Slides Gallery"))
            }
            .background(
                LinearGradient(
                    colors: [Color(nsColor: NSColor(hex: 0x7C3AED, alpha: 0.85)), Color(nsColor: NSColor(hex: 0x4F46E5, alpha: 0.85))],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Live Caption toggle
            liveCaptionToggleButton(size: 30)

            // Overflow menu (Slide Capture Mode, Bar Shape, Snap Position)
            overflowMenuButton(size: 28)

            // Toggle main window
            Button {
                barController.toggleMainWindow()
            } label: {
                Image(systemName: barController.isMainWindowVisible
                      ? "arrow.down.right.and.arrow.up.left"
                      : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(barController.isMainWindowVisible ? WipaTheme.prismCyan : Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .frame(width: 30, height: 30)
                    .background(barController.isMainWindowVisible ? WipaTheme.prismCyan.opacity(0.18) : Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(barController.isMainWindowVisible
                  ? L10n.t("ซ่อนหน้าต่าง Wipa เหลือเฉพาะแถบลอย", "Hide Wipa window (mini-bar only)")
                  : L10n.t("เปิดหน้าต่าง Wipa เต็มจอ", "Show main Wipa window"))

            Spacer(minLength: 2)

            // Cancel
            Button {
                systemCapture.dismissSlidePreview()
                withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                    WipaCoordinator.shared.isConfirmingCancelMeeting.toggle()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(barController.isConfirmingCancel ? Color(nsColor: NSColor(hex: 0xFDA4AF)) : Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .frame(width: 30, height: 30)
                    .background(barController.isConfirmingCancel ? Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.26)) : Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("ยกเลิกการอัด (ไม่บันทึก)", "Cancel recording (discard)"))

            // Stop
            Button {
                let title = WipaCoordinator.shared.draftMeetingTitle
                let template = WipaCoordinator.shared.draftMeetingTemplate
                WipaCoordinator.shared.draftMeetingTitle = ""
                Task {
                    await WipaCoordinator.shared.finishMeetingRecording(title: title, template: template)
                }
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 34)
                    .background(Color(nsColor: NSColor(hex: 0xE11D48)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color(nsColor: NSColor(hex: 0xFDA4AF, alpha: 0.5)), lineWidth: 0.8)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(L10n.t("หยุดอัดและสรุปการประชุม", "Stop & summarize meeting"))
        }
        .padding(.vertical, 10)
        .frame(width: 68, height: 414)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
                LinearGradient(
                    colors: [Color.white.opacity(0.18), Color.clear],
                    startPoint: .top,
                    endPoint: .center
                )
                FloatingBarDragSurface()
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(WipaTheme.prismGradient, lineWidth: 1.25)
        )
    }

    private var cancelConfirmationCard: some View {
        let slidesCount = systemCapture.capturedSlides.count
        let elapsed = formatDuration(WipaCoordinator.shared.activeMeetingElapsedTime)
        let detailText = slidesCount > 0
            ? L10n.t(
                "เสียงที่อัดไป \(elapsed) และสไลด์ \(slidesCount) ภาพจะถูกลบทิ้งโดยไม่สรุปผล",
                "The \(elapsed) recording and \(slidesCount) slides will be discarded without saving."
            )
            : L10n.t(
                "เสียงที่อัดไป \(elapsed) จะถูกลบทิ้งโดยไม่บันทึกหรือสรุปผล",
                "The \(elapsed) recording will be discarded without saving."
            )

        let header = HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.22)))
                    .frame(width: 32, height: 32)
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xFB7185)))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("ยกเลิกการอัดเสียงนี้?", "Discard this recording?"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                Text(L10n.t(
                    detailText,
                    slidesCount > 0
                        ? "Audio (\(elapsed)) and \(slidesCount) slides will be discarded without summarizing."
                        : "Audio (\(elapsed)) will be discarded without saving."
                ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        let actions = HStack(spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    WipaCoordinator.shared.isConfirmingCancelMeeting = false
                }
            } label: {
                Text(L10n.t("อัดต่อ", "Resume"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button {
                Task {
                    await WipaCoordinator.shared.cancelMeetingRecording()
                }
            } label: {
                Text(L10n.t("ยืนยันยกเลิก", "Discard"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Color(nsColor: NSColor(hex: 0xE11D48)))
                    .overlay(
                        Capsule()
                            .strokeBorder(Color(nsColor: NSColor(hex: 0xFDA4AF, alpha: 0.5)), lineWidth: 0.8)
                    )
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }

        return Group {
            if barController.orientation == .vertical {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    HStack {
                        Spacer(minLength: 0)
                        actions
                    }
                }
            } else {
                HStack(spacing: 12) {
                    header
                    Spacer(minLength: 8)
                    actions
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 530, height: 78)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(nsColor: NSColor(hex: 0xFB7185, alpha: 0.55)), lineWidth: 1.1)
        )
    }

    private var slideGalleryDrawer: some View {
        let slides = systemCapture.capturedSlides
        let indexedSlides = slides.enumerated().map { (index: $0.offset + 1, slide: $0.element) }.reversed()
        let isVertical = barController.orientation == .vertical

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xA78BFA)))

                Text(L10n.t("สไลด์ที่เก็บแล้ว (\(slides.count))", "Captured Slides (\(slides.count))"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    Task { await WipaCoordinator.shared.captureMeetingSlide() }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(L10n.t("เก็บภาพ", "Capture"))
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3.5)
                    .background(Color(nsColor: NSColor(hex: 0x7C3AED, alpha: 0.85)))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(systemCapture.isCapturingSlide)

                Button {
                    pendingDeleteSlideID = nil
                    barController.setSlideGalleryVisible(false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                        .frame(width: 20, height: 20)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("ซ่อนแกลเลอรีสไลด์", "Hide Slide Gallery"))
            }

            liveCaptureMonitorStrip

            if slides.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.dashed")
                        .font(.system(size: 16))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x64748B)))
                    Text(L10n.t(
                        "ยังไม่มีสไลด์ที่เก็บในรอบนี้ — กด \(settingsStore.settings.slideCaptureHotkey.symbolLabel) หรือรอ Auto Slide จับภาพ",
                        "No slides captured yet — press \(settingsStore.settings.slideCaptureHotkey.symbolLabel) or wait for Auto Slide"
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                    .lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isVertical {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(indexedSlides), id: \.slide.id) { item in
                            slideGalleryCard(slide: item.slide, index: item.index, isNewest: item.index == slides.count, thumbWidth: 274, thumbHeight: 104)
                        }
                    }
                    .padding(.trailing, 2)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    LazyHStack(spacing: 8) {
                        ForEach(Array(indexedSlides), id: \.slide.id) { item in
                            slideGalleryCard(slide: item.slide, index: item.index, isNewest: item.index == slides.count, thumbWidth: 142, thumbHeight: 80)
                        }
                    }
                    .padding(.bottom, 2)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: isVertical ? 310 : 656, height: isVertical ? 424 : 194)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
        )
    }

    private var liveCaptureMonitorStrip: some View {
        let mode = settingsStore.settings.slideCaptureMode
        let isAutoOn = autoSlide.isRunning && settingsStore.settings.autoCaptureSlidesEnabled
        let baseTargetName: String = {
            switch mode {
            case .selectedWindow:
                return systemCapture.selectedWindowLabel.isEmpty
                    ? L10n.t("ยังไม่ได้เลือกหน้าต่าง", "No window selected")
                    : systemCapture.selectedWindowLabel
            case .fullScreen:
                if let disp = systemCapture.availableDisplays.first(where: { $0.id == systemCapture.selectedDisplayID }) {
                    return disp.name
                }
                return L10n.t("ทั้งหน้าจอ (ซ่อน Wipa)", "Full Screen (Hide Wipa)")
            case .cropRegion:
                return systemCapture.selectedWindowLabel.isEmpty
                    ? L10n.t("ลากครอบ (Auto: ทั้งหน้าจอ)", "Crop (Auto: Full Screen)")
                    : systemCapture.selectedWindowLabel
            }
        }()
        let targetName: String = {
            switch systemCapture.slideWindowFraming {
            case .fullWindow:
                return baseTargetName
            case .hideBrowserChrome:
                return "\(baseTargetName) • \(SlideWindowFraming.hideBrowserChrome.shortName)"
            case .lockedRegion:
                return "\(baseTargetName) • \(SlideWindowFraming.lockedRegion.shortName)"
            }
        }()

        let (dotColor, statusText): (Color, String) = {
            if !isAutoOn {
                return (Color(nsColor: NSColor(hex: 0x64748B)), L10n.t("Auto ปิดอยู่ (เก็บเอง)", "Auto OFF (Manual)"))
            }
            switch autoSlide.monitorHealth {
            case .watching:
                return (Color(nsColor: NSColor(hex: 0x34D399)), L10n.t("กำลังจับตาดู", "Watching"))
            case .hiddenOrBlank:
                return (Color(nsColor: NSColor(hex: 0xFBBF24)), L10n.t("หน้าต่างถูกบัง (ข้ามภาพว่าง)", "Hidden (skipping blank)"))
            case .needsWindow:
                return (Color(nsColor: NSColor(hex: 0xFB7185)), L10n.t("ไม่พบหน้าต่าง — เลือกใหม่", "Window lost — pick one"))
            case .paused:
                return (Color(nsColor: NSColor(hex: 0x94A3B8)), L10n.t("พักชั่วคราว", "Paused"))
            case .idle:
                return (Color(nsColor: NSColor(hex: 0x64748B)), L10n.t("พร้อมทำงาน", "Ready"))
            }
        }()

        return HStack(spacing: 8) {
            ZStack {
                if let preview = autoSlide.livePreviewImage {
                    Image(nsImage: preview)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 60, height: 34)
                        .clipped()
                        .opacity(autoSlide.monitorHealth == .hiddenOrBlank ? 0.35 : 1.0)
                } else {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .frame(width: 60, height: 34)
                    Image(systemName: autoSlide.monitorHealth == .needsWindow ? "macwindow.badge.plus" : mode.icon)
                        .font(.system(size: 13))
                        .foregroundStyle(autoSlide.monitorHealth == .needsWindow ? Color(nsColor: NSColor(hex: 0xFB7185)) : Color(nsColor: NSColor(hex: 0x94A3B8)))
                }

                if autoSlide.monitorHealth == .hiddenOrBlank {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xFBBF24)))
                }
            }
            .frame(width: 60, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(dotColor.opacity(0.65), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4.5) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                    Text(statusText)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(dotColor)
                        .lineLimit(1)
                }

                Text(targetName)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 4)

            Button {
                SlidePickerPanelController.shared.toggle(relativeTo: barController.currentPanel)
            } label: {
                Text(autoSlide.monitorHealth == .needsWindow ? L10n.t("เลือก", "Pick") : L10n.t("เปลี่ยน", "Change"))
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xE2E8F0)))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(autoSlide.monitorHealth == .needsWindow ? Color(nsColor: NSColor(hex: 0xFB7185, alpha: 0.35)) : Color.white.opacity(0.10))
                    )
            }
            .buttonStyle(.plain)
            .help(L10n.t("เปลี่ยนหน้าต่างเป้าหมายหรือตั้งค่า Auto Slide", "Change target window or Auto Slide settings"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(dotColor.opacity(0.28), lineWidth: 0.8)
        )
    }

    private func slideGalleryCard(
        slide: MeetingSlideSnapshot,
        index: Int,
        isNewest: Bool,
        thumbWidth: CGFloat,
        thumbHeight: CGFloat
    ) -> some View {
        let imgURL = MeetingHistoryStore.shared.slideURL(for: slide.imageFileName)
        let isConfirmingDelete = pendingDeleteSlideID == slide.id

        return VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topLeading) {
                FloatingSlideThumbnailView(url: imgURL, width: thumbWidth, height: thumbHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                isNewest ? Color(nsColor: NSColor(hex: 0x34D399, alpha: 0.9)) : Color.white.opacity(0.22),
                                lineWidth: isNewest ? 1.5 : 0.8
                            )
                    )
                    .onTapGesture {
                        NSWorkspace.shared.open(imgURL)
                    }

                HStack(spacing: 4) {
                    Text("#\(index)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.68))
                        .clipShape(Capsule())

                    if slide.isAutoCaptured {
                        Text("Auto")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0x34D399)))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.68))
                            .clipShape(Capsule())
                    }

                    Spacer(minLength: 2)

                    Button {
                        systemCapture.toggleSlideStar(slide.id)
                    } label: {
                        Image(systemName: slide.isStarred ? "star.fill" : "star")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(slide.isStarred ? Color(nsColor: NSColor(hex: 0xFBBF24)) : .white.opacity(0.85))
                            .frame(width: 18, height: 18)
                            .background(slide.isStarred ? Color(nsColor: NSColor(hex: 0xF59E0B, alpha: 0.28)) : Color.black.opacity(0.62))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(slide.isStarred ? L10n.t("เอาดาวออก", "Remove star") : L10n.t("ติดดาวสไลด์นี้", "Star this slide"))

                    if isConfirmingDelete {
                        HStack(spacing: 3) {
                            Button {
                                pendingDeleteSlideID = nil
                                systemCapture.removeCapturedSlide(slide, store: WipaStore.shared)
                            } label: {
                                Text(L10n.t("ลบ", "Del"))
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color(nsColor: NSColor(hex: 0xE11D48)))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)

                            Button {
                                pendingDeleteSlideID = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 16, height: 16)
                                    .background(Color.black.opacity(0.72))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Button {
                            pendingDeleteSlideID = slide.id
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(Color(nsColor: NSColor(hex: 0xFDA4AF)))
                                .frame(width: 18, height: 18)
                                .background(Color.black.opacity(0.62))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help(L10n.t("ลบสไลด์นี้", "Delete slide"))
                    }
                }
                .padding(4)
            }
            .frame(width: thumbWidth, height: thumbHeight)

            HStack(spacing: 4) {
                Text(formatDuration(slide.timestamp))
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                if isNewest {
                    Text(L10n.t("ล่าสุด", "Latest"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x34D399)))
                }
                Spacer(minLength: 2)
                Button {
                    NSWorkspace.shared.open(imgURL)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                }
                .buttonStyle(.plain)
                .help(L10n.t("เปิดดูรูปใหญ่", "Open full image"))
            }
            .frame(width: thumbWidth)
        }
    }

    private func slidePreviewToast(_ slide: MeetingSlideSnapshot) -> some View {
        let imgURL = MeetingHistoryStore.shared.slideURL(for: slide.imageFileName)
        let slideIndex = (systemCapture.capturedSlides.firstIndex(where: { $0.id == slide.id }) ?? 0) + 1

        return HStack(spacing: 12) {
            if let nsImage = NSImage(contentsOf: imgURL) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 146, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.28), lineWidth: 1)
                    )
                    .onTapGesture {
                        NSWorkspace.shared.open(imgURL)
                    }
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 146, height: 84)
                    .overlay(Image(systemName: "photo").foregroundStyle(.white.opacity(0.6)))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0x34D399)))
                        .font(.system(size: 13))
                    Text(L10n.t("เก็บสไลด์ที่ \(slideIndex) แล้ว", "Captured Slide #\(slideIndex)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: NSColor(hex: 0xF8FAFC)))
                }

                Text(slide.caption.isEmpty ? L10n.t("เวลา \(formatDuration(slide.timestamp))", "Time \(formatDuration(slide.timestamp))") : slide.caption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0xCBD5E1)))
                    .lineLimit(1)

                Text(L10n.t(
                    "กด \(settingsStore.settings.slideCaptureHotkey.symbolLabel) เพื่อเก็บสไลด์ถัดไปได้จากทุกแอป",
                    "Press \(settingsStore.settings.slideCaptureHotkey.symbolLabel) from any app to capture the next slide"
                ))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Button {
                        systemCapture.toggleSlideStar(slide.id)
                    } label: {
                        Label(
                            slide.isStarred ? L10n.t("ติดดาวแล้ว", "Starred") : L10n.t("ติดดาว", "Star"),
                            systemImage: slide.isStarred ? "star.fill" : "star"
                        )
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(slide.isStarred ? Color(nsColor: NSColor(hex: 0xFDE68A)) : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(slide.isStarred ? Color(nsColor: NSColor(hex: 0xF59E0B, alpha: 0.30)) : Color.white.opacity(0.14))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(slide.isStarred ? L10n.t("เอาดาวออกจากสไลด์นี้", "Unstar this slide") : L10n.t("ติดดาวสไลด์สำคัญนี้", "Star this slide as important"))

                    Button {
                        NSWorkspace.shared.open(imgURL)
                    } label: {
                        Label(L10n.t("ดูรูปใหญ่", "Open Full"), systemImage: "eye")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        systemCapture.removeCapturedSlide(slide, store: WipaStore.shared)
                    } label: {
                        Label(L10n.t("ลบทิ้ง", "Delete"), systemImage: "trash")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(nsColor: NSColor(hex: 0xFDA4AF)))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(nsColor: NSColor(hex: 0xF43F5E, alpha: 0.22)))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 4)

            Button {
                systemCapture.dismissSlidePreview()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(Color(nsColor: NSColor(hex: 0x94A3B8)))
                    .frame(width: 22, height: 22)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(11)
        .frame(width: 472, height: 106)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                WipaTheme.hudBackground
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
        )
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.white.opacity(0.18))
            .frame(width: 1, height: 22)
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        let total = Int(t)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// Initiates native window dragging only on the visible floating bar surface so transparent panel regions remain click-through.
private struct FloatingBarDragSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DragHandleNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragHandleNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

/// Loads and downscales slide thumbnails asynchronously off the main thread so the floating gallery stays smooth.
private struct FloatingSlideThumbnailView: View {
    let url: URL
    let width: CGFloat
    let height: CGFloat

    @State private var image: NSImage? = nil

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                Color.white.opacity(0.08)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.45))
                    )
            }
        }
        .frame(width: width, height: height)
        .task(id: url) {
            let targetURL = url
            let maxPx = max(width, height) * 2.0
            let loaded: NSImage? = await Task.detached(priority: .utility) {
                guard let source = CGImageSourceCreateWithURL(targetURL as CFURL, nil) else {
                    return NSImage(contentsOf: targetURL)
                }
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: Int(maxPx)
                ]
                if let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) {
                    return NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
                }
                return NSImage(contentsOf: targetURL)
            }.value
            self.image = loaded
        }
    }
}
