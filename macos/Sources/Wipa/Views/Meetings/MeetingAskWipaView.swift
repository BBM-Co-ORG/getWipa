import SwiftUI
import AppKit

extension MeetingsView {
    func askWipaTabView(_ meeting: MeetingRecording) -> some View {
        let askReadiness = WipaReadinessService.shared.meetingLLMReadiness
        let quickPrompts: [String] = L10n.isEnglish
            ? ["Summarize action items", "What decisions were made?", "Draft follow-up email"]
            : ["สรุปสิ่งที่ต้องทำต่อ", "มีการตัดสินใจอะไรบ้าง", "ร่างอีเมลสรุปประชุม"]

        return VStack(spacing: 0) {
            if !askReadiness.isReady, let reason = askReadiness.reason {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.t("ไปหน้าตั้งค่า", "Open Settings")) {
                        store.openSettings(tab: .aiModels)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(10)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding([.horizontal, .top], 16)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if meeting.askHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(L10n.t("Ask Wipa — ถาม-ตอบจากเนื้อหาการประชุมนี้", "Ask Wipa — Q&A About This Meeting"))
                                .font(.headline)
                            Text(L10n.t("ลองเลือกคำถามด่วนหรือพิมพ์ถามเองได้เลย:", "Pick a quick prompt or ask anything below:"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack {
                                ForEach(quickPrompts, id: \.self) { prompt in
                                    Button(prompt) {
                                        Task { await coordinator.askWipa(question: prompt, meetingID: meeting.id, includeSlideOCR: askIncludeSlideOCR) }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .disabled(!askReadiness.isReady)
                                    .opacity(askReadiness.isReady ? 1.0 : 0.5)
                                }
                            }
                        }
                        .padding(16)
                    } else {
                        ForEach(meeting.askHistory) { msg in
                            HStack {
                                if msg.role == "user" { Spacer() }
                                Text(msg.content)
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .background(msg.role == "user" ? Color.accentColor.opacity(0.2) : Color(nsColor: .controlBackgroundColor))
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                if msg.role != "user" { Spacer() }
                            }
                        }
                    }
                }
                .padding(20)
            }

            Divider()

            VStack(spacing: 8) {
                let slidesWithOCR = meeting.slides.filter { !$0.ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
                HStack(spacing: 8) {
                    Text(L10n.t("ข้อมูลที่ส่งให้ AI:", "Context:"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Label(L10n.t("คำถอดเสียง", "Transcript"), systemImage: "waveform")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())

                    Button {
                        askIncludeSlideOCR.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: askIncludeSlideOCR ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10.5))
                            Text(
                                slidesWithOCR > 0
                                    ? L10n.t("รวม OCR สไลด์ (\(slidesWithOCR))", "Include Slide OCR (\(slidesWithOCR))")
                                    : L10n.t("รวม OCR สไลด์", "Include Slide OCR")
                            )
                            .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(
                            askIncludeSlideOCR && slidesWithOCR > 0
                                ? Color.purple.opacity(0.16)
                                : Color.primary.opacity(0.06)
                        )
                        .foregroundStyle(
                            askIncludeSlideOCR && slidesWithOCR > 0
                                ? Color.purple
                                : Color.secondary
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    askIncludeSlideOCR && slidesWithOCR > 0 ? Color.purple.opacity(0.45) : Color.clear,
                                    lineWidth: 0.8
                                )
                        )
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(slidesWithOCR == 0)
                    .opacity(slidesWithOCR == 0 ? 0.5 : 1.0)
                    .help(L10n.t("เลือกว่าจะส่งข้อความ OCR จากสไลด์เข้าไปช่วยตอบด้วยหรือไม่ (ปิดเพื่อถามเฉพาะจากเสียงและสรุป)", "Toggle whether to include Slide OCR text in Ask Wipa context (turn off to ask from transcript & summary only)"))

                    Spacer()

                    if !meeting.askHistory.isEmpty {
                        Button {
                            coordinator.clearAskHistory(meetingID: meeting.id)
                        } label: {
                            Label(L10n.t("ล้างแชต", "Clear Chat"), systemImage: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 10) {
                    TextField(L10n.t("ถามอะไรก็ได้เกี่ยวกับการประชุมนี้...", "Ask anything about this meeting..."), text: $askInput)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!askReadiness.isReady)
                        .onSubmit {
                            if askReadiness.isReady { sendAsk(meetingID: meeting.id) }
                        }

                    Button(L10n.t("ถาม", "Ask")) {
                        sendAsk(meetingID: meeting.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!askReadiness.isReady || askInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(askReadiness.isReady ? 1.0 : 0.5)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func sendAsk(meetingID: UUID) {
        let q = askInput
        askInput = ""
        Task { await coordinator.askWipa(question: q, meetingID: meetingID, includeSlideOCR: askIncludeSlideOCR) }
    }

}
