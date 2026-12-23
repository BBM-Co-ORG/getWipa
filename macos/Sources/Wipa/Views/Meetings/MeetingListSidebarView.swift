import SwiftUI

extension MeetingsView {
    // MARK: - Left Column (Pure Meeting History List — Phase 2.2)

    var leftListColumn: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(WipaTheme.textTertiary)
                TextField(L10n.t("ค้นหาในบันทึกและคำถอดเทป...", "Search meetings, transcripts & slides..."), text: $searchQuery)
                    .textFieldStyle(.plain)
            }
            .padding(10)
            .background(WipaTheme.subtle)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if filteredMeetings.isEmpty {
                ContentUnavailableView(
                    L10n.t("ยังไม่มีบันทึกการประชุม", "No Meeting Notes Yet"),
                    systemImage: "mic.badge.plus",
                    description: Text(L10n.t("เริ่มอัดเสียงหรือนำเข้าไฟล์ .m4a / .mp3 / .wav", "Start recording or import an .m4a / .mp3 / .wav file"))
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredMeetings) { meeting in
                            meetingRowCard(meeting)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    private func meetingRowCard(_ meeting: MeetingRecording) -> some View {
        let isSelected = store.selectedMeetingID == meeting.id
        let audioURL = store.audioURL(for: meeting.audioFileName)
        let isPlayingThis = recorder.isPlaying && recorder.playingURL == audioURL

        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if isPlayingThis {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(WipaTheme.meetingsInk)
                    }
                    Text(meeting.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if meeting.isProcessing {
                        ProgressView().controlSize(.mini)
                    }
                }
                HStack(spacing: 6) {
                    Text(meeting.createdAt, style: .date)
                    if meeting.durationSeconds > 0 {
                        Text("• \(formatDuration(meeting.durationSeconds))")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(WipaTheme.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        if meeting.audioSource == .micAndSystem {
                            WipaPillBadge(text: L10n.t("ไมค์+เครื่อง", "Mic+Sys"), ink: WipaTheme.dictationInk, tint: WipaTheme.dictationSoft)
                        } else if meeting.audioSource == .systemOnly {
                            WipaPillBadge(text: L10n.t("เสียงเครื่อง", "System"), ink: WipaTheme.aiInk, tint: WipaTheme.aiSoft)
                        }
                        if !meeting.slides.isEmpty {
                            WipaPillBadge(text: L10n.t("\(meeting.slides.count) สไลด์", "\(meeting.slides.count) slides"), ink: WipaTheme.meetingsInk, tint: WipaTheme.meetingsSoft)
                        }
                        if let count = meeting.summary?.actionItems.count, count > 0 {
                            WipaPillBadge(text: L10n.t("\(count) งาน", "\(count) actions"), ink: WipaTheme.agentInk, tint: WipaTheme.agentSoft)
                        } else if !meeting.isProcessing && meeting.summary == nil {
                            WipaPillBadge(text: L10n.t("ยังไม่สรุป", "Unsummarized"), ink: WipaTheme.agentInk, tint: WipaTheme.agentSoft)
                        }
                        let noteUsage = AIUsageTracker.shared.summary(forMeetingID: meeting.id)
                        if noteUsage.totalCalls > 0 {
                            let isPaid = noteUsage.totalCostUSD > 0
                            WipaPillBadge(
                                text: isPaid ? AIUsageTracker.shared.formatCurrency(noteUsage.totalCostUSD) : L10n.t("Local ฟรี", "Local Free"),
                                icon: isPaid ? "dollarsign.circle" : "leaf.fill",
                                ink: isPaid ? WipaTheme.aiInk : WipaTheme.statusReady,
                                tint: isPaid ? WipaTheme.aiSoft : WipaTheme.statusReadySoft
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                    store.selectedMeetingID = meeting.id
                }
            }

            // Per-row quick management menu (•••)
            Menu {
                meetingManagementMenuItems(for: meeting)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? WipaTheme.textPrimary : WipaTheme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(WipaTheme.subtle.opacity(isSelected ? 0.9 : 0.55))
                    .clipShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L10n.t("จัดการบันทึกนี้ (เล่นเสียง / เปลี่ยนชื่อ / สรุปใหม่ / ส่งออก / ลบ)", "Manage recording (Play / Rename / Summarize / Export / Delete)"))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Group {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [WipaTheme.prismCyan.opacity(0.18), WipaTheme.prismCobalt.opacity(0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(WipaTheme.dictationInk.opacity(0.36), lineWidth: 1.1)
                        )
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(WipaTheme.cardSurfaceTint(for: store.settings.glassFinish, isHero: false))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
                        )
                }
            }
        )
        .contextMenu {
            meetingManagementMenuItems(for: meeting)
        }
    }

    @ViewBuilder
    private func meetingManagementMenuItems(for meeting: MeetingRecording) -> some View {
        let audioURL = store.audioURL(for: meeting.audioFileName)
        let isPlayingThis = recorder.isPlaying && recorder.playingURL == audioURL

        Button {
            store.selectedMeetingID = meeting.id
            recorder.togglePlayback(url: audioURL)
        } label: {
            Label(
                isPlayingThis ? L10n.t("หยุดเล่นเสียง", "Stop Audio") : L10n.t("ฟังเสียงบันทึก", "Play Audio"),
                systemImage: isPlayingThis ? "stop.circle" : "play.circle"
            )
        }

        Button {
            meetingToRename = meeting
            meetingRenameDraft = meeting.title
        } label: {
            Label(L10n.t("เปลี่ยนชื่อบันทึก…", "Rename…"), systemImage: "pencil")
        }

        Divider()

        if meeting.isProcessing {
            Button(role: .destructive) {
                coordinator.cancelMeetingProcessing(meetingID: meeting.id)
            } label: {
                Label(L10n.t("หยุดการประมวลผล", "Stop Processing"), systemImage: "xmark.circle")
            }
        } else {
            Menu {
                ForEach(SummaryTemplate.allCases) { tpl in
                    Button(tpl.displayName) {
                        store.selectedMeetingID = meeting.id
                        Task { await coordinator.processMeeting(meetingID: meeting.id, template: tpl) }
                    }
                }
            } label: {
                Label(
                    meeting.summary == nil ? L10n.t("สรุปบันทึกนี้", "Summarize") : L10n.t("สรุปใหม่ด้วยเทมเพลต", "Re-Summarize"),
                    systemImage: "sparkles"
                )
            }
        }

        Menu {
            Button {
                let chatText = MeetingExportService.shared.formatForChat(meeting)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(chatText, forType: .string)
                store.lastStatusBanner = L10n.t("คัดลอกสรุปสำหรับ LINE / Slack แล้ว", "Copied summary for LINE / Slack")
            } label: {
                Label(L10n.t("คัดลอกสรุปสำหรับ LINE / Slack", "Copy Summary for LINE / Slack"), systemImage: "bubble.left.and.bubble.right")
            }

            Button {
                do {
                    let url = try MeetingExportService.shared.exportMarkdownToNotesFolder(meeting, store: store)
                    store.lastStatusBanner = L10n.t("บันทึกไฟล์ \(url.lastPathComponent) แล้ว", "Exported \(url.lastPathComponent)")
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } catch {
                    coordinator.errorMessage = L10n.t("ส่งออกไฟล์ Markdown ไม่สำเร็จ: \(error.localizedDescription)", "Failed to export Markdown: \(error.localizedDescription)")
                }
            } label: {
                Label(L10n.t("ส่งออก Markdown (.md + สไลด์)", "Export Markdown (.md + Slides)"), systemImage: "square.and.arrow.up")
            }

            Button {
                MeetingExportService.shared.draftFollowUpEmail(meeting, store: store)
            } label: {
                Label(L10n.t("สร้างร่างอีเมลติดตามผล (Mail)", "Draft Follow-Up Email (Mail)"), systemImage: "envelope")
            }

            Divider()

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([audioURL])
            } label: {
                Label(L10n.t("เปิดไฟล์เสียงใน Finder", "Reveal Audio in Finder"), systemImage: "folder")
            }
        } label: {
            Label(L10n.t("ส่งออก & ไฟล์", "Export & File"), systemImage: "square.and.arrow.up")
        }

        Divider()

        Button(role: .destructive) {
            meetingToDelete = meeting
        } label: {
            Label(L10n.t("ลบรายการ…", "Delete…"), systemImage: "trash")
        }
    }

}
