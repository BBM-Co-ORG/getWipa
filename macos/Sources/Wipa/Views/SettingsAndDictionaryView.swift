import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers

struct LibraryView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared

    @State private var spokenTerm: String = ""
    @State private var replacement: String = ""
    @State private var note: String = ""

    @State private var snippetTrigger: String = ""
    @State private var snippetExpansion: String = ""
    @State private var snippetNote: String = ""

    // Voiceprint Profiles UI state
    @State private var vpNameInput: String = ""
    @State private var vpStatusMessage: String = ""
    @State private var vpStatusIsError: Bool = false
    @State private var isEnrollingVP: Bool = false
    @State private var isRecordingVPSample: Bool = false
    @State private var vpRecorder: AVAudioRecorder? = nil
    @State private var vpRecordFileURL: URL? = nil
    @State private var vpRecordElapsed: Int = 0
    @State private var vpRecordTimerTask: Task<Void, Never>? = nil
    @State private var vpToRename: VoiceprintProfile? = nil
    @State private var vpRenameDraft: String = ""

    private var headerTitle: String {
        switch store.selectedLibrarySubTab {
        case .dictionary:
            return L10n.t("คลังคำศัพท์เฉพาะ (Personal Dictionary)", "Personal Dictionary")
        case .snippets:
            return L10n.t("Voice Snippets (ข้อความสำเร็จรูป)", "Voice Snippets (Trigger -> Template)")
        case .voiceprints:
            return L10n.t("Voiceprints (ลายนิ้วมือเสียงผู้พูด)", "Voiceprint Profiles (Speaker Recognition)")
        }
    }

    private var headerSubtitle: String {
        switch store.selectedLibrarySubTab {
        case .dictionary:
            return L10n.t("เพิ่มชื่อคน ชื่อโปรเจกต์ หรือศัพท์เทคนิค เพื่อให้ Wipa สะกดตรงใจทั้งตอนพิมพ์ด้วยเสียงและถอดเทปประชุม", "Add names, project terms, or technical vocabulary so Wipa spells them accurately in dictation and meetings.")
        case .snippets:
            return L10n.t("พูดวลีสั้นๆ เช่น \"ลงท้ายอีเมล\" หรือ \"ลิงก์นัดประชุม\" เพื่อขยายเป็นข้อความหลายบรรทัดทันที (รองรับ {{date}}, {{time}}, {{weekday}})", "Say a short trigger phrase to expand multi-line text instantly (supports {{date}}, {{time}}, {{weekday}}, {{iso_date}}).")
        case .voiceprints:
            return L10n.t("สอนให้ Wipa จำโทนเสียงแต่ละคน (ออฟไลน์ด้วย TitaNet) เพื่อแยกชื่อผู้พูดให้อัตโนมัติข้ามทุกการประชุม", "Teach Wipa to recognize each speaker's voice (offline TitaNet) to auto-label speakers across meetings.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(headerTitle)
                        .font(.title3.bold())
                    Text(headerSubtitle)
                        .font(.caption)
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                Spacer()
                Picker(L10n.t("หมวดหมู่", "Category"), selection: $store.selectedLibrarySubTab) {
                    ForEach(SettingsLibrarySubTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 340)
            }

            switch store.selectedLibrarySubTab {
            case .dictionary:
                dictionaryTabBody
            case .snippets:
                snippetsTabBody
            case .voiceprints:
                voiceprintsTabBody
            }
        }
    }

    private var dictionaryTabBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                TextField(L10n.t("คำที่ได้ยิน (เช่น วิภา)", "Spoken term (e.g. Wipa)"), text: $spokenTerm)
                    .textFieldStyle(.roundedBorder)
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                TextField(L10n.t("คำที่ต้องการให้เขียน (เช่น Wipa)", "Preferred spelling (e.g. Wipa)"), text: $replacement)
                    .textFieldStyle(.roundedBorder)
                TextField(L10n.t("หมายเหตุ (ไม่บังคับ)", "Note (optional)"), text: $note)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                Button(L10n.t("เพิ่มคำ", "Add Term")) {
                    addEntry()
                }
                .buttonStyle(.borderedProminent)
                .disabled(spokenTerm.trimmingCharacters(in: .whitespaces).isEmpty || replacement.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .wipaCard(cornerRadius: 14, padding: 14)

            if store.dictionary.isEmpty {
                Text(L10n.t("ยังไม่มีคำศัพท์เฉพาะ เพิ่มคำด้านบนได้เลย", "No custom dictionary terms yet — add one above."))
                    .font(.caption)
                    .foregroundStyle(WipaTheme.textTertiary)
                    .padding(.horizontal, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach($store.dictionary) { $entry in
                        HStack(spacing: 12) {
                            Toggle("", isOn: $entry.isEnabled)
                                .labelsHidden()
                            Text(entry.spokenTerm)
                                .font(.body.bold())
                                .frame(minWidth: 130, alignment: .leading)
                            Image(systemName: "arrow.right")
                                .foregroundStyle(.secondary)
                            Text(entry.replacement)
                                .font(.body)
                                .foregroundStyle(WipaTheme.dictationInk)
                                .frame(minWidth: 130, alignment: .leading)
                            if !entry.note.isEmpty {
                                Text(entry.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.dictionary.removeAll { $0.id == entry.id }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red.opacity(0.85))
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(WipaTheme.subtle.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    private var snippetsTabBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    TextField(L10n.t("วลีที่พูด (เช่น ลิงก์นัดประชุม, ที่อยู่บริษัท)", "Trigger phrase (e.g. meeting link, email sign-off)"), text: $snippetTrigger)
                        .textFieldStyle(.roundedBorder)
                    TextField(L10n.t("หมายเหตุ (ไม่บังคับ)", "Note (optional)"), text: $snippetNote)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(L10n.t("ข้อความที่จะแทรก (รองรับหลายบรรทัด)", "Expansion Text (multi-line supported)"))
                            .font(.caption.bold())
                            .foregroundStyle(WipaTheme.textSecondary)
                        Spacer()
                        ForEach(["{{date}}", "{{time}}", "{{weekday}}", "{{iso_date}}"], id: \.self) { token in
                            Button("+ \(token)") {
                                snippetExpansion += token
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }

                    TextEditor(text: $snippetExpansion)
                        .font(.system(size: 13))
                        .frame(height: 82)
                        .padding(6)
                        .background(WipaTheme.subtle)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(WipaTheme.borderHairline, lineWidth: 1)
                        )
                }

                HStack {
                    if !snippetExpansion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(L10n.t("ตัวอย่าง: ", "Preview: ") + store.expandSnippetTemplate(snippetExpansion).replacingOccurrences(of: "\n", with: " ↵ "))
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(L10n.t("เพิ่ม Voice Snippet", "Add Voice Snippet")) {
                        addSnippet()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(
                        snippetTrigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || snippetExpansion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
            .wipaCard(cornerRadius: 14, padding: 14)

            if store.snippets.isEmpty {
                Text(L10n.t("ยังไม่มี Voice Snippet เพิ่มวลีด้านบนได้เลย", "No Voice Snippets yet — add one above."))
                    .font(.caption)
                    .foregroundStyle(WipaTheme.textTertiary)
                    .padding(.horizontal, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach($store.snippets) { $snippet in
                        HStack(alignment: .top, spacing: 12) {
                            Toggle("", isOn: $snippet.isEnabled)
                                .labelsHidden()
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    WipaPillBadge(
                                        text: snippet.triggerPhrase,
                                        icon: "text.badge.star",
                                        ink: WipaTheme.aiInk,
                                        tint: WipaTheme.aiSoft
                                    )
                                    if !snippet.note.isEmpty {
                                        Text(snippet.note)
                                            .font(.caption)
                                            .foregroundStyle(WipaTheme.textSecondary)
                                    }
                                }
                                Text(snippet.expansion)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(WipaTheme.textPrimary)
                                    .lineLimit(4)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.snippets.removeAll { $0.id == snippet.id }
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red.opacity(0.85))
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(WipaTheme.subtle.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
    }

    private var voiceprintsTabBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Toggle(L10n.t(
                        "จำเสียงผู้พูดข้ามประชุมอัตโนมัติ (Auto-Recognize Known Voices)",
                        "Auto-Recognize Known Voices Across Meetings"
                    ), isOn: $store.settings.enableVoiceprintMatching)
                        .font(.subheadline.bold())

                    Spacer()

                    HStack(spacing: 6) {
                        Circle()
                            .fill(openThai.voiceprintsReady ? WipaTheme.statusReady : WipaTheme.agentIcon)
                            .frame(width: 7, height: 7)
                        Text(openThai.voiceprintsReady
                             ? L10n.t("TitaNet พร้อมใช้งาน", "TitaNet Ready")
                             : L10n.t("ยังไม่พบ Local ASR Server", "Local ASR Offline"))
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                    }

                    Button {
                        Task {
                            _ = await openThai.pingASRServer(baseURL: store.settings.openThaiASRBaseURL)
                            _ = await openThai.fetchVoiceprints(baseURL: store.settings.openThaiASRBaseURL)
                        }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.t("รีเฟรชรายการ Voiceprints", "Refresh Voiceprint Profiles"))
                }

                HStack(spacing: 10) {
                    Text(L10n.t("ความเข้มงวดในการจับคู่เสียง:", "Match Threshold:"))
                        .font(.caption)
                        .foregroundStyle(WipaTheme.textSecondary)
                    Slider(value: $store.settings.voiceprintMatchThreshold, in: 0.45...0.75, step: 0.01)
                        .frame(width: 180)
                        .disabled(!store.settings.enableVoiceprintMatching)
                    Text("\(Int((store.settings.voiceprintMatchThreshold * 100).rounded()))%")
                        .font(.caption.monospacedDigit().bold())
                        .foregroundStyle(WipaTheme.textPrimary)
                        .frame(width: 38, alignment: .leading)
                    Text(L10n.t("(แนะนำ 55–62%)", "(Recommended 55–62%)"))
                        .font(.caption2)
                        .foregroundStyle(WipaTheme.textTertiary)
                    Spacer()
                }

                Divider()

                // Enroll new or add sample to existing speaker
                HStack(spacing: 8) {
                    TextField(L10n.t("ชื่อเจ้าของเสียง (เช่น ไก่ / พี่บอส) — พิมพ์ชื่อเดิมเพื่อเพิ่มตัวอย่างเสียง", "Speaker name (e.g. Kai / Boss) — reuse a name to add more samples"), text: $vpNameInput)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isEnrollingVP)

                    Button {
                        toggleVoiceprintRecording()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isRecordingVPSample ? "stop.circle.fill" : "mic.fill")
                                .foregroundStyle(isRecordingVPSample ? .red : WipaTheme.meetingsInk)
                            Text(isRecordingVPSample
                                 ? L10n.t("หยุด & บันทึก (\(vpRecordElapsed)s)", "Stop & Save (\(vpRecordElapsed)s)")
                                 : L10n.t("อัดเสียงตัวอย่าง", "Record Sample"))
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled((!isRecordingVPSample && vpNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || isEnrollingVP || !openThai.voiceprintsReady)
                    .help(L10n.t("อัดเสียงพูดสั้นๆ 5–10 วินาทีเพื่อสร้าง Voiceprint Profile", "Record a 5–10s speech sample to enroll a Voiceprint Profile"))

                    Button {
                        enrollVoiceprintFromFile()
                    } label: {
                        Label(L10n.t("จากไฟล์เสียง", "From Audio"), systemImage: "doc.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    .disabled(vpNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isEnrollingVP || isRecordingVPSample || !openThai.voiceprintsReady)
                    .help(L10n.t("เลือกไฟล์เสียง (.m4a, .wav, .mp3) เพื่อลงทะเบียน Voiceprint", "Pick an audio file (.m4a, .wav, .mp3) to enroll a Voiceprint"))
                }

                if isEnrollingVP {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(L10n.t("กำลังสกัดลายนิ้วมือเสียง (TitaNet)...", "Extracting voiceprint embedding (TitaNet)..."))
                            .font(.caption)
                            .foregroundStyle(WipaTheme.textSecondary)
                    }
                } else if !vpStatusMessage.isEmpty {
                    Text(vpStatusMessage)
                        .font(.caption)
                        .foregroundStyle(vpStatusIsError ? .red : WipaTheme.statusReady)
                }
            }
            .wipaCard(cornerRadius: 14, padding: 16)

            if openThai.voiceprints.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t(
                        "ยังไม่มี Voiceprint Profile",
                        "No Voiceprint Profiles yet"
                    ))
                    .font(.subheadline.bold())
                    .foregroundStyle(WipaTheme.textSecondary)
                    Text(L10n.t(
                        "อัดเสียงตัวอย่างด้านบน เลือกไฟล์เสียง หรือคลิกเปลี่ยนชื่อผู้พูดในหน้า Voice Notes เพื่อบันทึกเสียงอัตโนมัติ (เก็บเฉพาะ vector ไว้ในเครื่อง local เท่านั้น)",
                        "Record a sample above, pick an audio file, or rename any speaker in Voice Notes to enroll automatically (stored locally as voice vectors only)."
                    ))
                    .font(.caption)
                    .foregroundStyle(WipaTheme.textTertiary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WipaTheme.subtle.opacity(0.4))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(spacing: 8) {
                    ForEach(openThai.voiceprints) { vp in
                        HStack(spacing: 10) {
                            Image(systemName: "person.wave.2.fill")
                                .font(.body)
                                .foregroundStyle(WipaTheme.aiInk)
                                .frame(width: 28, height: 28)
                                .background(WipaTheme.aiSoft)
                                .clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vp.name)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(WipaTheme.textPrimary)
                                Text(L10n.t("เก็บตัวอย่างเสียงแล้ว \(vp.sampleCount) ช่วง (สูงสุด 12)", "\(vp.sampleCount) voice sample(s) saved (max 12)"))
                                    .font(.caption2)
                                    .foregroundStyle(WipaTheme.textTertiary)
                            }
                            Spacer()
                            Button {
                                vpNameInput = vp.name
                            } label: {
                                Label(L10n.t("เพิ่มตัวอย่าง", "Add Sample"), systemImage: "plus.circle")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(L10n.t("ใส่ชื่อนี้ในช่องด้านบนเพื่ออัดหรือเพิ่มไฟล์เสียงตัวอย่างให้แม่นขึ้น", "Prefill this name above to add another voice sample"))

                            Button {
                                vpToRename = vp
                                vpRenameDraft = vp.name
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help(L10n.t("เปลี่ยนชื่อโปรไฟล์เสียง", "Rename Voiceprint Profile"))

                            Button(role: .destructive) {
                                Task {
                                    do {
                                        try await openThai.deleteVoiceprint(id: vp.id, baseURL: store.settings.openThaiASRBaseURL)
                                        vpStatusIsError = false
                                        vpStatusMessage = L10n.t("ลบโปรไฟล์ \"\(vp.name)\" แล้ว", "Deleted profile \"\(vp.name)\"")
                                    } catch {
                                        vpStatusIsError = true
                                        vpStatusMessage = error.localizedDescription
                                    }
                                }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(.red.opacity(0.85))
                            }
                            .buttonStyle(.borderless)
                            .help(L10n.t("ลบโปรไฟล์เสียงนี้", "Delete this Voiceprint Profile"))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(WipaTheme.subtle.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
        .task {
            _ = await openThai.pingASRServer(baseURL: store.settings.openThaiASRBaseURL)
            _ = await openThai.fetchVoiceprints(baseURL: store.settings.openThaiASRBaseURL)
        }
        .alert(L10n.t("เปลี่ยนชื่อ Voiceprint Profile", "Rename Voiceprint Profile"), isPresented: Binding(
            get: { vpToRename != nil },
            set: { if !$0 { vpToRename = nil } }
        )) {
            TextField(L10n.t("ชื่อใหม่", "New name"), text: $vpRenameDraft)
            Button(L10n.t("ยกเลิก", "Cancel"), role: .cancel) { vpToRename = nil }
            Button(L10n.t("บันทึก", "Save")) {
                if let target = vpToRename {
                    let clean = vpRenameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        Task {
                            do {
                                try await openThai.renameVoiceprint(id: target.id, newName: clean, baseURL: store.settings.openThaiASRBaseURL)
                                vpStatusIsError = false
                                vpStatusMessage = L10n.t("เปลี่ยนชื่อเป็น \"\(clean)\" แล้ว", "Renamed to \"\(clean)\"")
                            } catch {
                                vpStatusIsError = true
                                vpStatusMessage = error.localizedDescription
                            }
                        }
                    }
                }
                vpToRename = nil
            }
        }
    }

    private func toggleVoiceprintRecording() {
        if isRecordingVPSample {
            vpRecordTimerTask?.cancel()
            vpRecordTimerTask = nil
            vpRecorder?.stop()
            vpRecorder = nil
            isRecordingVPSample = false

            let targetName = vpNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let fileURL = vpRecordFileURL, !targetName.isEmpty else { return }
            vpRecordFileURL = nil

            isEnrollingVP = true
            vpStatusMessage = ""
            Task {
                defer {
                    isEnrollingVP = false
                    try? FileManager.default.removeItem(at: fileURL)
                }
                do {
                    let vp = try await openThai.enrollVoiceprint(
                        audioURL: fileURL,
                        name: targetName,
                        baseURL: store.settings.openThaiASRBaseURL
                    )
                    vpNameInput = ""
                    vpStatusIsError = false
                    vpStatusMessage = L10n.t(
                        "บันทึกเสียง \"\(vp.name)\" เรียบร้อยแล้ว (\(vp.sampleCount) ตัวอย่าง)",
                        "Enrolled \"\(vp.name)\" (\(vp.sampleCount) samples)"
                    )
                } catch {
                    vpStatusIsError = true
                    vpStatusMessage = error.localizedDescription
                }
            }
            return
        }

        let targetName = vpNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetName.isEmpty else { return }

        Task {
            let granted = await recorder.requestMicrophonePermission()
            guard granted else {
                vpStatusIsError = true
                vpStatusMessage = L10n.t("ไม่ได้รับสิทธิ์ไมโครโฟน", "Microphone permission denied")
                return
            }

            let tmpURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("wipa-vp-\(UUID().uuidString).wav")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatLinearPCM),
                AVSampleRateKey: 16000.0,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]
            do {
                let rec = try AVAudioRecorder(url: tmpURL, settings: settings)
                rec.prepareToRecord()
                rec.record()
                vpRecorder = rec
                vpRecordFileURL = tmpURL
                vpRecordElapsed = 0
                isRecordingVPSample = true
                vpStatusIsError = false
                vpStatusMessage = L10n.t("กำลังอัดเสียง... พูดประโยคธรรมชาติสัก 5–10 วินาที แล้วกด หยุด & บันทึก", "Recording... speak naturally for 5–10s then click Stop & Save.")

                vpRecordTimerTask = Task {
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        if Task.isCancelled { break }
                        vpRecordElapsed += 1
                    }
                }
            } catch {
                vpStatusIsError = true
                vpStatusMessage = error.localizedDescription
            }
        }
    }

    private func enrollVoiceprintFromFile() {
        let targetName = vpNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetName.isEmpty else { return }

        let panel = NSOpenPanel()
        panel.title = L10n.t("เลือกไฟล์เสียงตัวอย่างผู้พูด", "Select Speaker Audio Sample")
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let fileURL = panel.url else { return }

        isEnrollingVP = true
        vpStatusMessage = ""
        Task {
            defer { isEnrollingVP = false }
            do {
                let vp = try await openThai.enrollVoiceprint(
                    audioURL: fileURL,
                    name: targetName,
                    baseURL: store.settings.openThaiASRBaseURL
                )
                vpNameInput = ""
                vpStatusIsError = false
                vpStatusMessage = L10n.t(
                    "บันทึกเสียง \"\(vp.name)\" เรียบร้อยแล้ว (\(vp.sampleCount) ตัวอย่าง)",
                    "Enrolled \"\(vp.name)\" (\(vp.sampleCount) samples)"
                )
            } catch {
                vpStatusIsError = true
                vpStatusMessage = error.localizedDescription
            }
        }
    }

    private func addEntry() {
        let entry = DictionaryEntry(
            spokenTerm: spokenTerm.trimmingCharacters(in: .whitespacesAndNewlines),
            replacement: replacement.trimmingCharacters(in: .whitespacesAndNewlines),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        store.dictionary.insert(entry, at: 0)
        spokenTerm = ""
        replacement = ""
        note = ""
    }

    private func addSnippet() {
        let snippet = VoiceSnippet(
            triggerPhrase: snippetTrigger.trimmingCharacters(in: .whitespacesAndNewlines),
            expansion: snippetExpansion.trimmingCharacters(in: .whitespacesAndNewlines),
            note: snippetNote.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        store.snippets.insert(snippet, at: 0)
        snippetTrigger = ""
        snippetExpansion = ""
        snippetNote = ""
    }
}

struct SettingsView: View {
    @ObservedObject var store = WipaStore.shared
    @ObservedObject var recorder = AudioRecorderService.shared
    @ObservedObject var speech = SpeechService.shared
    @ObservedObject var hotkeys = HotkeyAndPasteService.shared
    @ObservedObject var openThai = OpenThaiStreamingService.shared
    @ObservedObject var localCLI = LocalCLIService.shared
    @ObservedObject var systemCapture = SystemMeetingCaptureService.shared
    @ObservedObject var slideOCR = SlideOCRService.shared
    @ObservedObject var logger = WipaLogger.shared

    // Draft-before-save state for AI Provider, ASR Engine, and Slide OCR Engine
    @State private var draft: AppSettings = WipaStore.shared.settings
    @State private var isTestingAI: Bool = false
    @State private var aiTestResult: EngineTestResult? = nil
    @State private var aiTestedSignature: String = ""
    @State private var isTestingASR: Bool = false
    @State private var asrTestResult: EngineTestResult? = nil
    @State private var asrTestedSignature: String = ""
    @State private var isTestingOCR: Bool = false
    @State private var ocrTestResult: EngineTestResult? = nil
    @State private var ocrTestedSignature: String = ""
    @State private var fetchedGeminiModels: [String] = []
    @State private var isFetchingGeminiModels: Bool = false
    @State private var geminiModelsNote: String = ""
    @State private var fetchedOpenAIModels: [String] = []
    @State private var isFetchingOpenAIModels: Bool = false
    @State private var openAIModelsNote: String = ""
    @State private var fetchedClaudeAPIModels: [String] = []
    @State private var isFetchingClaudeAPIModels: Bool = false
    @State private var claudeAPIModelsNote: String = ""
    @State private var fetchedOpenAICompatModels: [String] = []
    @State private var isFetchingOpenAICompatModels: Bool = false
    @State private var openAICompatModelsNote: String = ""
    @State private var fetchedAnthropicCompatModels: [String] = []
    @State private var isFetchingAnthropicCompatModels: Bool = false
    @State private var anthropicCompatModelsNote: String = ""
    @State private var isFetchingOCRModels: Bool = false
    @State private var editingConnectionProvider: AIProvider = .agyCLI

    private var aiDraftSignature: String {
        [
            draft.provider.rawValue,
            editingConnectionProvider.rawValue,
            draft.openThaiLLMBaseURL, draft.openThaiLLMModel, draft.openThaiLLMAPIKey,
            draft.claudeCLIPath, draft.claudeCLIModel,
            draft.codexCLIPath, draft.codexCLIModel,
            draft.agyCLIPath, draft.agyCLIModel,
            draft.thClawsCLIPath, draft.thClawsCLIModel, draft.thClawsWorkspacePath,
            draft.geminiAPIKey, draft.geminiModel,
            draft.claudeAPIKey, draft.claudeAPIModel,
            draft.openAIAPIKey, draft.openAIModel,
            draft.openAICompatBaseURL, draft.openAICompatAPIKey, draft.openAICompatModel,
            draft.anthropicCompatBaseURL, draft.anthropicCompatAPIKey, draft.anthropicCompatModel,
            "\(draft.quickTextRoute.useDefault):\(draft.quickTextRoute.provider.rawValue):\(draft.quickTextRoute.modelOverride)",
            "\(draft.meetingSummaryRoute.useDefault):\(draft.meetingSummaryRoute.provider.rawValue):\(draft.meetingSummaryRoute.modelOverride)",
            "\(draft.agentRoute.useDefault):\(draft.agentRoute.provider.rawValue):\(draft.agentRoute.modelOverride)"
        ].joined(separator: "|")
    }

    private var asrDraftSignature: String {
        [
            draft.asrEngine.rawValue,
            draft.language.rawValue,
            draft.openThaiASRBaseURL,
            draft.openThaiASRLatency.rawValue,
            "\(draft.autoStartLocalASR)",
            "\(draft.enableSpeakerDiarization)",
            "\(draft.diarizationExpectedSpeakers)"
        ].joined(separator: "|")
    }

    private var ocrDraftSignature: String {
        [
            draft.slideOCREngine.rawValue,
            draft.openThaiOCRBaseURL,
            draft.openThaiOCRModel,
            draft.openThaiOCRAPIKey
        ].joined(separator: "|")
    }

    private var hasUnsavedConnections: Bool {
        let s = store.settings
        return draft.openThaiLLMBaseURL != s.openThaiLLMBaseURL
            || draft.openThaiLLMModel != s.openThaiLLMModel
            || draft.openThaiLLMAPIKey != s.openThaiLLMAPIKey
            || draft.claudeCLIPath != s.claudeCLIPath
            || draft.claudeCLIModel != s.claudeCLIModel
            || draft.codexCLIPath != s.codexCLIPath
            || draft.codexCLIModel != s.codexCLIModel
            || draft.agyCLIPath != s.agyCLIPath
            || draft.agyCLIModel != s.agyCLIModel
            || draft.thClawsCLIPath != s.thClawsCLIPath
            || draft.thClawsCLIModel != s.thClawsCLIModel
            || draft.thClawsWorkspacePath != s.thClawsWorkspacePath
            || draft.geminiAPIKey != s.geminiAPIKey
            || draft.geminiModel != s.geminiModel
            || draft.claudeAPIKey != s.claudeAPIKey
            || draft.claudeAPIModel != s.claudeAPIModel
            || draft.openAIAPIKey != s.openAIAPIKey
            || draft.openAIModel != s.openAIModel
            || draft.openAICompatBaseURL != s.openAICompatBaseURL
            || draft.openAICompatAPIKey != s.openAICompatAPIKey
            || draft.openAICompatModel != s.openAICompatModel
            || draft.anthropicCompatBaseURL != s.anthropicCompatBaseURL
            || draft.anthropicCompatAPIKey != s.anthropicCompatAPIKey
            || draft.anthropicCompatModel != s.anthropicCompatModel
    }

    private var hasUnsavedRouting: Bool {
        let s = store.settings
        return draft.provider != s.provider
            || draft.quickTextRoute != s.quickTextRoute
            || draft.meetingSummaryRoute != s.meetingSummaryRoute
            || draft.agentRoute != s.agentRoute
    }

    private var hasUnsavedAI: Bool {
        hasUnsavedConnections || hasUnsavedRouting
    }

    private var hasUnsavedASR: Bool {
        let s = store.settings
        return draft.asrEngine != s.asrEngine
            || draft.language != s.language
            || draft.openThaiASRBaseURL != s.openThaiASRBaseURL
            || draft.openThaiASRLatency != s.openThaiASRLatency
            || draft.autoStartLocalASR != s.autoStartLocalASR
            || draft.enableSpeakerDiarization != s.enableSpeakerDiarization
            || draft.diarizationExpectedSpeakers != s.diarizationExpectedSpeakers
            || draft.voiceIsolationForMeetings != s.voiceIsolationForMeetings
            || draft.saveMeetingAudio != s.saveMeetingAudio
    }

    private var hasUnsavedOCR: Bool {
        let s = store.settings
        return draft.slideOCREngine != s.slideOCREngine
            || draft.slideOCRTiming != s.slideOCRTiming
            || draft.openThaiOCRBaseURL != s.openThaiOCRBaseURL
            || draft.openThaiOCRModel != s.openThaiOCRModel
            || draft.openThaiOCRAPIKey != s.openThaiOCRAPIKey
    }

    private var aiTabNeedsAttention: Bool {
        hasUnsavedAI || hasUnsavedASR || hasUnsavedOCR
            || WipaReadinessService.shared.aiConfigIssue != nil
            || (store.settings.asrEngine == .openThaiStreaming && !openThai.serverReachable)
    }

    private var permissionsTabNeedsAttention: Bool {
        !recorder.microphoneAuthorized
            || !systemCapture.isScreenCaptureAuthorized
            || !hotkeys.isHotkeyRegistered
    }

    var body: some View {
        VStack(spacing: 0) {
            // Sticky Header + 5-Tab Bar
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    Text(L10n.t("ตั้งค่า Wipa", "Wipa Settings"))
                        .font(.system(size: 22, weight: .semibold))
                        .kerning(-0.35)
                        .foregroundStyle(WipaTheme.textPrimary)
                    Spacer()
                    Button {
                        WipaReadinessService.shared.refreshAllChecks()
                    } label: {
                        Label(L10n.t("รีเฟรชสถานะ", "Refresh Status"), systemImage: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // 5-Tab Horizontal Bar
                HStack(spacing: 6) {
                    ForEach(SettingsTab.allCases) { tab in
                        settingsTabButton(tab)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider()

            // Active Tab Content (compact, fits ~1 screen!)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch store.selectedSettingsTab {
                    case .general:
                        generalTabContent
                    case .aiModels:
                        aiModelsTabContent
                    case .library:
                        LibraryView()
                    case .permissionsHotkeys:
                        permissionsHotkeysTabContent
                    case .integrations:
                        integrationsTabContent
                    case .diagnostics:
                        diagnosticsTabContent
                    }
                }
                .padding(24)
            }
        }
        .onAppear {
            draft = store.settings
            editingConnectionProvider = store.settings.provider.isRealLLM ? store.settings.provider : .agyCLI
            localCLI.refreshInstalledCLIs(settings: store.settings)
            WipaReadinessService.shared.refreshAllChecks()
            if !store.settings.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && fetchedGeminiModels.isEmpty {
                fetchGeminiModelList()
            }
            if !store.settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && fetchedOpenAIModels.isEmpty {
                fetchOpenAIModelList()
            }
        }
    }

    private func settingsTabButton(_ tab: SettingsTab) -> some View {
        let isSelected = store.selectedSettingsTab == tab
        let hasBadge = (tab == .aiModels && aiTabNeedsAttention)
            || (tab == .permissionsHotkeys && permissionsTabNeedsAttention)

        return Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                store.selectedSettingsTab = tab
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(tab.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                if hasBadge {
                    Circle()
                        .fill(WipaTheme.agentIcon)
                        .frame(width: 6, height: 6)
                }
            }
            .foregroundStyle(isSelected ? .white : WipaTheme.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(WipaTheme.prismGradient)
                    } else {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(WipaTheme.subtle)
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: General (Overview Readiness + Appearance / Language / Glass)

    private var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: L10n.t("ภาพรวมความพร้อมระบบ", "System Readiness Overview"), icon: "checkmark.shield.fill") {
                let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                LazyVGrid(columns: columns, spacing: 10) {
                    let aiIssue = WipaReadinessService.shared.aiConfigIssue
                    readinessTile(
                        title: L10n.t("ตัวประมวลผล AI", "AI Provider"),
                        value: store.settings.provider.shortName,
                        isOK: aiIssue == nil,
                        note: aiIssue == nil
                            ? (store.settings.provider == .onDevice
                               ? L10n.t("ออฟไลน์ (Voice Edit/แปล ต้องเลือก AI)", "Offline (Voice Edit/Translate need AI)")
                               : L10n.t("พร้อมใช้งาน", "Ready"))
                            : L10n.t("ตั้งค่ายังไม่ครบ", "Needs setup")
                    ) {
                        store.openSettings(tab: .aiModels, aiSubTab: .llm)
                    }

                    let asrOK = store.settings.asrEngine != .openThaiStreaming || openThai.serverReachable
                    readinessTile(
                        title: L10n.t("ถอดเสียง (ASR)", "Speech (ASR)"),
                        value: openThai.serverReachable ? "OpenThai 2.0" : "Apple Speech",
                        isOK: asrOK,
                        note: openThai.serverReachable
                            ? (openThai.diarizationReady ? L10n.t("Streaming + แยกผู้พูดพร้อม", "Streaming + Diarization ready") : L10n.t("Streaming พร้อม", "Streaming ready"))
                            : L10n.t("ใช้ Apple Speech ออฟไลน์", "Apple Speech fallback")
                    ) {
                        store.openSettings(tab: .aiModels, aiSubTab: .asr)
                    }

                    let ocrOK = store.settings.slideOCREngine != .openThaiOCR || slideOCR.isServerReachable
                    readinessTile(
                        title: L10n.t("อ่านสไลด์ (OCR)", "Slide OCR"),
                        value: slideOCR.isServerReachable && !slideOCR.availableOCRModels.isEmpty ? "OpenThai OCR" : "Apple Vision",
                        isOK: ocrOK,
                        note: ocrOK ? L10n.t("พร้อมอ่านไทย–อังกฤษ", "Thai & English ready") : L10n.t("OCR Server ยังไม่พร้อม", "OCR server offline")
                    ) {
                        store.openSettings(tab: .aiModels, aiSubTab: .ocr)
                    }

                    let permsOK = recorder.microphoneAuthorized && systemCapture.isScreenCaptureAuthorized
                    readinessTile(
                        title: L10n.t("สิทธิ์ระบบ macOS", "macOS Permissions"),
                        value: permsOK ? L10n.t("ครบถ้วน", "All Ready") : L10n.t("ต้องเปิดเพิ่ม", "Action Needed"),
                        isOK: permsOK,
                        note: hotkeys.isAccessibilityTrusted
                            ? L10n.t("Mic / Screen / Auto-Paste พร้อม", "Mic / Screen / Auto-Paste ready")
                            : L10n.t("เปิด Accessibility เพิ่มเพื่อ Auto-Paste", "Enable Accessibility for Auto-Paste")
                    ) {
                        store.openSettings(tab: .permissionsHotkeys)
                    }
                }
            }

            // Appearance, Language & Liquid Glass Finish
            settingsCard(title: L10n.t("ภาษา ธีมสี & ผิวกระจก", "Language, Appearance & Liquid Glass"), icon: store.settings.appearance.icon) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.t("ภาษาของแอปและเมนู", "App & Menu Language"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("ภาษาของแอป", "App Language"), selection: $store.settings.appLanguage) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        if L10n.needsRestartForSystemMenus {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                    .foregroundStyle(WipaTheme.dictationInk)
                                Text(L10n.t(
                                    "รีสตาร์ท Wipa เพื่อให้เมนูระบบ macOS (แก้ไข/หน้าต่าง/เกี่ยวกับ) เปลี่ยนเป็นภาษาไทยครบ 100%",
                                    "Restart Wipa so all macOS system menus (Edit / Window / About) match English 100%."
                                ))
                                    .font(.caption)
                                    .foregroundStyle(WipaTheme.textSecondary)
                                Spacer()
                                Button(L10n.t("รีสตาร์ทตอนนี้", "Restart Now")) {
                                    L10n.relaunchApp()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(WipaTheme.prismCobalt)
                                .controlSize(.mini)
                            }
                            .padding(8)
                            .background(WipaTheme.dictationSoft)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.t("ธีมสี", "Appearance"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("ธีมสี", "Appearance"), selection: $store.settings.appearance) {
                            ForEach(AppAppearance.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(L10n.t("ผิวกระจก", "Glass Finish"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("ผิวกระจก", "Glass Finish"), selection: $store.settings.glassFinish) {
                            ForEach(GlassFinish.allCases) { finish in
                                Text(finish.displayName).tag(finish)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    Text(L10n.t(
                        "สลับภาษาไทย-อังกฤษได้ทันทีทั้งเมนูด้านบนและหน้าจอแอป และเลือกความใสของกระจก Liquid Glass ได้ 3 ระดับ",
                        "Switch Thai & English live across both the macOS Menu Bar and app interface, and pick from 3 Liquid Glass finishes."
                    ))
                        .font(.caption)
                        .foregroundStyle(WipaTheme.textSecondary)
                }
            }
        }
    }

    private func readinessTile(title: String, value: String, isOK: Bool, note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isOK ? WipaTheme.statusReady : WipaTheme.agentIcon)
                        .frame(width: 7, height: 7)
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WipaTheme.textSecondary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WipaTheme.textTertiary)
                }
                Text(value)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                    .lineLimit(1)
                Text(note)
                    .font(.system(size: 10.5))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .lineLimit(1)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WipaTheme.subtle)
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(WipaTheme.borderHairline, lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 2: AI & Models (3 Sub-Tabs: LLM | ASR | OCR)

    private var aiModelsTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: $store.selectedSettingsAISubTab) {
                Text(hasUnsavedAI ? "\(SettingsAISubTab.llm.title) •" : SettingsAISubTab.llm.title)
                    .tag(SettingsAISubTab.llm)
                Text(hasUnsavedASR ? "\(SettingsAISubTab.asr.title) •" : SettingsAISubTab.asr.title)
                    .tag(SettingsAISubTab.asr)
                Text(hasUnsavedOCR ? "\(SettingsAISubTab.ocr.title) •" : SettingsAISubTab.ocr.title)
                    .tag(SettingsAISubTab.ocr)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch store.selectedSettingsAISubTab {
            case .llm:
                VStack(alignment: .leading, spacing: 14) {
                    aiProviderCard
                    taskRoutingCard
                }
            case .asr:
                asrEngineCard
            case .ocr:
                ocrEngineCard
            }
        }
    }

    private func knownModels(for provider: AIProvider) -> [String] {
        switch provider {
        case .onDevice: return []
        case .agyCLI: return localCLI.availableAgyModels
        case .claudeCLI: return localCLI.availableClaudeModels
        case .codexCLI: return localCLI.availableCodexModels
        case .thClawsCLI: return localCLI.availableThClawsModels
        case .gemini:
            return fetchedGeminiModels.isEmpty
                ? ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-flash-latest"]
                : fetchedGeminiModels
        case .claudeAPI:
            return fetchedClaudeAPIModels.isEmpty
                ? ["claude-sonnet-4-5", "claude-haiku-4-5", "claude-opus-4-5", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"]
                : fetchedClaudeAPIModels
        case .openAI:
            return fetchedOpenAIModels.isEmpty
                ? ["gpt-4o-mini", "gpt-4.1-mini", "gpt-4o"]
                : fetchedOpenAIModels
        case .openAICompatible: return fetchedOpenAICompatModels
        case .anthropicCompatible: return fetchedAnthropicCompatModels
        case .openThai: return openThai.availableLLMModels
        }
    }

    private func isConnectionReady(_ provider: AIProvider) -> Bool {
        var temp = draft
        temp.provider = provider
        return AIService.shared.configurationIssue(settings: temp) == nil
    }

    private var aiProviderCard: some View {
        settingsCard(
            title: L10n.t("1. การเชื่อมต่อ LLM (Connections — CLI / API Key / Endpoint)", "1. LLM Connections (CLI / API Keys / Custom Endpoints)"),
            icon: "network",
            hasUnsavedChanges: hasUnsavedConnections
        ) {
            Picker(L10n.t("ตั้งค่าการเชื่อมต่อ", "Configure Connection"), selection: $editingConnectionProvider) {
                ForEach(AIProvider.llmProviders) { provider in
                    HStack {
                        Text(isConnectionReady(provider) ? "● \(provider.displayName)" : "○ \(provider.displayName)")
                    }
                    .tag(provider)
                }
            }

            if editingConnectionProvider == .openThai {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle()
                            .fill(openThai.llmReachable ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(openThai.llmReachable
                             ? L10n.t("เชื่อมต่อ OpenThai / Ollama Server สำเร็จ (\(openThai.availableLLMModels.count) โมเดล)", "Connected to OpenThai / Ollama Server (\(openThai.availableLLMModels.count) models)")
                             : L10n.t("ยังไม่พบ OpenThai LLM Server ที่ URL ด้านล่าง", "OpenThai LLM Server not reachable at URL below"))
                            .font(.caption.bold())
                        Spacer()
                        Button(L10n.t("ดึงรายชื่อโมเดล", "Fetch Models")) {
                            Task {
                                let (ok, models) = await openThai.fetchOpenAICompatibleModels(
                                    baseURL: draft.openThaiLLMBaseURL,
                                    apiKey: draft.openThaiLLMAPIKey
                                )
                                openThai.llmReachable = ok
                                openThai.availableLLMModels = models
                            }
                        }
                        .controlSize(.small)
                    }

                    TextField(L10n.t("OpenAI-Compatible Base URL (Ollama: http://127.0.0.1:11434/v1 หรือ vLLM Server)", "OpenAI-Compatible Base URL (Ollama: http://127.0.0.1:11434/v1 or vLLM)"), text: $draft.openThaiLLMBaseURL)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        TextField(L10n.t("ชื่อโมเดล (เช่น openthai2.0 หรือโมเดลใน Ollama)", "Model Name (e.g. openthai2.0)"), text: $draft.openThaiLLMModel)
                            .textFieldStyle(.roundedBorder)
                        if !openThai.availableLLMModels.isEmpty {
                            Menu(L10n.t("เลือกจาก Server", "Pick from Server")) {
                                ForEach(openThai.availableLLMModels, id: \.self) { m in
                                    Button(m) { draft.openThaiLLMModel = m }
                                }
                            }
                            .controlSize(.small)
                        }
                    }

                    SecureField(L10n.t("API Key (เว้นว่างได้สำหรับ Local Ollama)", "API Key (optional for Local Ollama)"), text: $draft.openThaiLLMAPIKey)
                        .textFieldStyle(.roundedBorder)

                    Text(L10n.t("ไม่จำเป็นต้องฝังโมเดลไว้ใน Wipa.app — สามารถรันผ่าน Ollama บนเครื่อง หรือชี้ไปที่ Server กลาง (vLLM) เพื่อให้เครื่องเบา", "No model weights bundled in Wipa.app — run locally via Ollama or connect to a remote vLLM server."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .claudeCLI {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        let resolved = localCLI.resolveExecutable(name: "claude", customPath: draft.claudeCLIPath)
                        Circle()
                            .fill(resolved != nil ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(resolved != nil
                             ? L10n.t("พบ Claude Code CLI: \(localCLI.claudeVersion.isEmpty ? resolved! : localCLI.claudeVersion)", "Found Claude Code CLI: \(localCLI.claudeVersion.isEmpty ? resolved! : localCLI.claudeVersion)")
                             : L10n.t("ยังไม่พบคำสั่ง claude บนเครื่อง", "claude command not found on this Mac"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            localCLI.refreshInstalledCLIs(settings: draft)
                        } label: {
                            Label(L10n.t("รีเฟรชรายการโมเดล", "Refresh Models"), systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    TextField(L10n.t("พาธคำสั่ง claude (เว้นว่างเพื่อค้นหาอัตโนมัติ)", "Path to claude binary (blank = auto-detect)"), text: $draft.claudeCLIPath)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("รุ่นโมเดล (ไม่บังคับ เช่น sonnet, claude-opus-5-5 — เว้นว่างใช้ค่าเริ่มต้นของ CLI)", "Model override (optional e.g. sonnet, claude-opus-5-5 — blank = CLI default)"), text: $draft.claudeCLIModel)
                            .textFieldStyle(.roundedBorder)
                        Menu(localCLI.availableClaudeModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(localCLI.availableClaudeModels.count))", "Pick Model (\(localCLI.availableClaudeModels.count))")) {
                            Button(L10n.t("ค่าเริ่มต้นของ CLI (เว้นว่าง)", "CLI Default (blank)")) { draft.claudeCLIModel = "" }
                            Divider()
                            Button("haiku (\(L10n.t("เร็วสุด", "Fastest")))") { draft.claudeCLIModel = "haiku" }
                            Button("sonnet (\(L10n.t("สมดุล — แนะนำ", "Balanced — Recommended")))") { draft.claudeCLIModel = "sonnet" }
                            Button("opus (\(L10n.t("ฉลาดสุด", "Most Capable")))") { draft.claudeCLIModel = "opus" }
                            Button("fable") { draft.claudeCLIModel = "fable" }
                            if !localCLI.availableClaudeModels.isEmpty {
                                Divider()
                                ForEach(localCLI.availableClaudeModels, id: \.self) { m in
                                    Button(m) { draft.claudeCLIModel = m }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    Text(L10n.t("จับคู่กับ OpenThai 2.0 ASR Streaming หรือ Apple Speech เพื่อถอดเสียง แล้วส่งให้ Claude Code CLI (`claude -p`) ช่วยเกลาคำ สรุปประชุม และวางแผนงาน", "Pairs OpenThai 2.0 Streaming ASR or Apple Speech with Claude Code CLI (`claude -p`) for polishing, meeting summaries, and planning."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .codexCLI {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        let resolved = localCLI.resolveExecutable(name: "codex", customPath: draft.codexCLIPath)
                        Circle()
                            .fill(resolved != nil ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(resolved != nil
                             ? L10n.t("พบ Codex CLI: \(localCLI.codexVersion.isEmpty ? resolved! : localCLI.codexVersion)", "Found Codex CLI: \(localCLI.codexVersion.isEmpty ? resolved! : localCLI.codexVersion)")
                             : L10n.t("ยังไม่พบคำสั่ง codex บนเครื่อง", "codex command not found on this Mac"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            localCLI.refreshInstalledCLIs(settings: draft)
                        } label: {
                            Label(L10n.t("รีเฟรชรายการโมเดล", "Refresh Models"), systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    TextField(L10n.t("พาธคำสั่ง codex (เว้นว่างเพื่อค้นหาอัตโนมัติ)", "Path to codex binary (blank = auto-detect)"), text: $draft.codexCLIPath)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("รุ่นโมเดล (เว้นว่างใช้ค่าจาก ~/.codex/config.toml หรือเลือกจากรายการ)", "Model override (blank = ~/.codex/config.toml, or pick available model)"), text: $draft.codexCLIModel)
                            .textFieldStyle(.roundedBorder)
                        Menu(L10n.t("เลือกโมเดล", "Pick Model")) {
                            Button(L10n.t("ค่าเริ่มต้นของ CLI (เว้นว่าง)", "CLI Default (blank)")) { draft.codexCLIModel = "" }
                            if !localCLI.availableCodexModels.isEmpty {
                                Divider()
                                ForEach(localCLI.availableCodexModels, id: \.self) { m in
                                    Button(m) { draft.codexCLIModel = m }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    Text(L10n.t("จับคู่กับ OpenThai 2.0 ASR Streaming หรือ Apple Speech เพื่อถอดเสียง แล้วส่งให้ Codex CLI (`codex exec`) ช่วยเกลาคำ สรุปประชุม และวางแผนงาน", "Pairs OpenThai 2.0 Streaming ASR or Apple Speech with Codex CLI (`codex exec`) for polishing, meeting summaries, and planning."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .agyCLI {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        let resolved = localCLI.resolveExecutable(name: "agy", customPath: draft.agyCLIPath)
                        Circle()
                            .fill(resolved != nil ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(resolved != nil
                             ? L10n.t("พบ Antigravity CLI: \(localCLI.agyVersion.isEmpty ? resolved! : localCLI.agyVersion)", "Found Antigravity CLI: \(localCLI.agyVersion.isEmpty ? resolved! : localCLI.agyVersion)")
                             : L10n.t("ยังไม่พบคำสั่ง agy บนเครื่อง", "agy command not found on this Mac"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            localCLI.refreshInstalledCLIs(settings: draft)
                        } label: {
                            Label(L10n.t("รีเฟรชรายการโมเดล", "Refresh Models"), systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    TextField(L10n.t("พาธคำสั่ง agy (เว้นว่างเพื่อค้นหาอัตโนมัติ)", "Path to agy binary (blank = auto-detect)"), text: $draft.agyCLIPath)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("รุ่นโมเดล (เว้นว่างใช้ค่าเริ่มต้นของ agy หรือเลือกจากรายการ)", "Model override (blank = agy default, or pick available model)"), text: $draft.agyCLIModel)
                            .textFieldStyle(.roundedBorder)
                        Menu(localCLI.availableAgyModels.isEmpty ? L10n.t("เลือกโมเดล", "Pick Model") : L10n.t("เลือกโมเดล (\(localCLI.availableAgyModels.count))", "Pick Model (\(localCLI.availableAgyModels.count))")) {
                            Button(L10n.t("ค่าเริ่มต้นของ CLI (เว้นว่าง)", "CLI Default (blank)")) { draft.agyCLIModel = "" }
                            if !localCLI.availableAgyModels.isEmpty {
                                Divider()
                                ForEach(localCLI.availableAgyModels, id: \.self) { m in
                                    Button(m) { draft.agyCLIModel = m }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    Text(L10n.t("ใช้ Antigravity CLI (`agy -p`) ด้วยสิทธิ์บัญชี Google (AI Pro / AI Ultra) สำหรับเกลาคำ สรุปการประชุม แปลภาษา และวางแผนงาน โดยจับคู่กับ Apple Speech หรือ OpenThai ASR สำหรับถอดเสียง", "Uses Antigravity CLI (`agy -p`) with your local Google account (AI Pro / Ultra) for polishing, meeting summaries, translation, and planning, paired with Apple Speech or OpenThai ASR for speech-to-text."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .thClawsCLI {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        let resolved = localCLI.resolveExecutable(name: "thclaws", customPath: draft.thClawsCLIPath)
                        Circle()
                            .fill(resolved != nil ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(resolved != nil
                             ? L10n.t("พบ thClaws CLI: \(localCLI.thClawsVersion.isEmpty ? resolved! : localCLI.thClawsVersion)", "Found thClaws CLI: \(localCLI.thClawsVersion.isEmpty ? resolved! : localCLI.thClawsVersion)")
                             : L10n.t("ยังไม่พบคำสั่ง thclaws บนเครื่อง", "thclaws command not found on this Mac"))
                            .font(.caption.bold())
                        Spacer()
                        Button {
                            localCLI.refreshInstalledCLIs(settings: draft)
                        } label: {
                            Label(L10n.t("รีเฟรชรายการโมเดล", "Refresh Models"), systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    TextField(L10n.t("พาธคำสั่ง thclaws (เว้นว่างเพื่อค้นหาอัตโนมัติ)", "Path to thclaws binary (blank = auto-detect)"), text: $draft.thClawsCLIPath)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("รุ่นโมเดล (เช่น opencode-go/deepseek-v4.1-flash)", "Model override (e.g. opencode-go/deepseek-v4.1-flash)"), text: $draft.thClawsCLIModel)
                            .textFieldStyle(.roundedBorder)
                        Menu(localCLI.availableThClawsModels.isEmpty ? L10n.t("เลือกโมเดล", "Pick Model") : L10n.t("เลือกโมเดล (\(localCLI.availableThClawsModels.count))", "Pick Model (\(localCLI.availableThClawsModels.count))")) {
                            Button(L10n.t("ค่าเริ่มต้นของ CLI (เว้นว่าง)", "CLI Default (blank)")) { draft.thClawsCLIModel = "" }
                            Button("opencode-go/deepseek-v4.1-flash") { draft.thClawsCLIModel = "opencode-go/deepseek-v4.1-flash" }
                            if !localCLI.availableThClawsModels.isEmpty {
                                Divider()
                                ForEach(localCLI.availableThClawsModels, id: \.self) { m in
                                    Button(m) { draft.thClawsCLIModel = m }
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    TextField(L10n.t("โฟลเดอร์ Workspace เริ่มต้นสำหรับ thClaws Harness (ไม่บังคับ)", "Default Workspace folder for thClaws Harness (optional)"), text: $draft.thClawsWorkspacePath)
                        .textFieldStyle(.roundedBorder)
                    Text(L10n.t("ใช้ thClaws CLI (`thclaws -p --output-format json`) ทั้งเป็นตัวช่วยเกลาคำ/สรุปประชุม และเป็น Agent Harness 64 tools ให้ผู้ช่วยวิภาสั่งงานได้", "Uses thClaws CLI (`thclaws -p --output-format json`) for text intelligence and as a 64-tool Agent Harness for Wipa Assistant."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .gemini {
                VStack(alignment: .leading, spacing: 8) {
                    SecureField("Gemini API Key (AIza...)", text: $draft.geminiAPIKey)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("Model (เช่น gemini-2.5-flash)", "Model (e.g. gemini-2.5-flash)"), text: $draft.geminiModel)
                            .textFieldStyle(.roundedBorder)
                        Menu(fetchedGeminiModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(fetchedGeminiModels.count))", "Pick Model (\(fetchedGeminiModels.count))")) {
                            if !fetchedGeminiModels.isEmpty {
                                ForEach(fetchedGeminiModels, id: \.self) { m in
                                    Button(m) { draft.geminiModel = m }
                                }
                                Divider()
                            }
                            Button("gemini-2.5-flash") { draft.geminiModel = "gemini-2.5-flash" }
                            Button("gemini-2.5-pro") { draft.geminiModel = "gemini-2.5-pro" }
                            Button("gemini-2.5-flash-lite") { draft.geminiModel = "gemini-2.5-flash-lite" }
                        }
                        .controlSize(.small)
                        Button {
                            fetchGeminiModelList()
                        } label: {
                            if isFetchingGeminiModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก API", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingGeminiModels || draft.geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !geminiModelsNote.isEmpty {
                        Text(geminiModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedGeminiModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                    Text(L10n.t("Gemini รองรับไฟล์เสียงภาษาไทย-อังกฤษผสมกันโดยตรง ทั้งพิมพ์เสียง, สรุปประชุม/Mind Map และผู้ช่วยวิภาในคอลเดียว", "Gemini processes mixed Thai-English audio natively for dictation, meeting summaries, Mind Maps, and Wipa Assistant."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .openAI {
                VStack(alignment: .leading, spacing: 8) {
                    SecureField("OpenAI API Key (sk-...)", text: $draft.openAIAPIKey)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("Chat Model (เช่น gpt-4o-mini)", "Chat Model (e.g. gpt-4o-mini)"), text: $draft.openAIModel)
                            .textFieldStyle(.roundedBorder)
                        Menu(fetchedOpenAIModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(fetchedOpenAIModels.count))", "Pick Model (\(fetchedOpenAIModels.count))")) {
                            if !fetchedOpenAIModels.isEmpty {
                                ForEach(fetchedOpenAIModels, id: \.self) { m in
                                    Button(m) { draft.openAIModel = m }
                                }
                                Divider()
                            }
                            Button("gpt-4o-mini") { draft.openAIModel = "gpt-4o-mini" }
                            Button("gpt-4.1-mini") { draft.openAIModel = "gpt-4.1-mini" }
                            Button("gpt-4o") { draft.openAIModel = "gpt-4o" }
                        }
                        .controlSize(.small)
                        Button {
                            fetchOpenAIModelList()
                        } label: {
                            if isFetchingOpenAIModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก API", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingOpenAIModels || draft.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !openAIModelsNote.isEmpty {
                        Text(openAIModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedOpenAIModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                }
            } else if editingConnectionProvider == .claudeAPI {
                VStack(alignment: .leading, spacing: 8) {
                    SecureField("Anthropic Claude API Key (sk-ant-...)", text: $draft.claudeAPIKey)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("Model (เช่น claude-sonnet-4-5, claude-haiku-4-5)", "Model (e.g. claude-sonnet-4-5, claude-haiku-4-5)"), text: $draft.claudeAPIModel)
                            .textFieldStyle(.roundedBorder)
                        Menu(fetchedClaudeAPIModels.isEmpty ? L10n.t("รุ่นแนะนำ", "Presets") : L10n.t("เลือกโมเดล (\(fetchedClaudeAPIModels.count))", "Pick Model (\(fetchedClaudeAPIModels.count))")) {
                            if !fetchedClaudeAPIModels.isEmpty {
                                ForEach(fetchedClaudeAPIModels, id: \.self) { m in
                                    Button(m) { draft.claudeAPIModel = m }
                                }
                                Divider()
                            }
                            Button("claude-sonnet-4-5") { draft.claudeAPIModel = "claude-sonnet-4-5" }
                            Button("claude-haiku-4-5") { draft.claudeAPIModel = "claude-haiku-4-5" }
                            Button("claude-opus-4-5") { draft.claudeAPIModel = "claude-opus-4-5" }
                            Button("claude-3-7-sonnet-latest") { draft.claudeAPIModel = "claude-3-7-sonnet-latest" }
                            Button("claude-3-5-haiku-latest") { draft.claudeAPIModel = "claude-3-5-haiku-latest" }
                        }
                        .controlSize(.small)
                        Button {
                            fetchClaudeAPIModelList()
                        } label: {
                            if isFetchingClaudeAPIModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก API", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingClaudeAPIModels || draft.claudeAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !claudeAPIModelsNote.isEmpty {
                        Text(claudeAPIModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedClaudeAPIModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                }
            } else if editingConnectionProvider == .openAICompatible {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(L10n.t("Base URL (เช่น https://openrouter.ai/api/v1, https://api.deepseek.com/v1)", "Base URL (e.g. https://openrouter.ai/api/v1, https://api.deepseek.com/v1)"), text: $draft.openAICompatBaseURL)
                        .textFieldStyle(.roundedBorder)
                    SecureField(L10n.t("API Key (เว้นว่างได้หาก Endpoint ไม่ต้องใช้)", "API Key (optional if endpoint needs none)"), text: $draft.openAICompatAPIKey)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("Model ID (เช่น deepseek-chat, qwen-plus)", "Model ID (e.g. deepseek-chat, qwen-plus)"), text: $draft.openAICompatModel)
                            .textFieldStyle(.roundedBorder)
                        if !fetchedOpenAICompatModels.isEmpty {
                            Menu(L10n.t("เลือกโมเดล (\(fetchedOpenAICompatModels.count))", "Pick Model (\(fetchedOpenAICompatModels.count))")) {
                                ForEach(fetchedOpenAICompatModels, id: \.self) { m in
                                    Button(m) { draft.openAICompatModel = m }
                                }
                            }
                            .controlSize(.small)
                        }
                        Button {
                            fetchOpenAICompatModelList()
                        } label: {
                            if isFetchingOpenAICompatModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก Server", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingOpenAICompatModels || draft.openAICompatBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !openAICompatModelsNote.isEmpty {
                        Text(openAICompatModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedOpenAICompatModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                    Text(L10n.t("รองรับทุกบริการที่ใช้ OpenAI Chat Completions API (/v1/chat/completions) เช่น OpenRouter, DeepSeek, Groq, Together, LiteLLM, DashScope", "Works with any OpenAI Chat Completions API (/v1/chat/completions) such as OpenRouter, DeepSeek, Groq, Together, LiteLLM, or DashScope."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if editingConnectionProvider == .anthropicCompatible {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(L10n.t("Base URL (เช่น https://api.z.ai/api/anthropic หรือ Proxy ขององค์กร)", "Base URL (e.g. https://api.z.ai/api/anthropic or custom proxy)"), text: $draft.anthropicCompatBaseURL)
                        .textFieldStyle(.roundedBorder)
                    SecureField(L10n.t("API Key (ส่งผ่าน Header x-api-key)", "API Key (sent via x-api-key header)"), text: $draft.anthropicCompatAPIKey)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        TextField(L10n.t("Model ID", "Model ID"), text: $draft.anthropicCompatModel)
                            .textFieldStyle(.roundedBorder)
                        if !fetchedAnthropicCompatModels.isEmpty {
                            Menu(L10n.t("เลือกโมเดล (\(fetchedAnthropicCompatModels.count))", "Pick Model (\(fetchedAnthropicCompatModels.count))")) {
                                ForEach(fetchedAnthropicCompatModels, id: \.self) { m in
                                    Button(m) { draft.anthropicCompatModel = m }
                                }
                            }
                            .controlSize(.small)
                        }
                        Button {
                            fetchAnthropicCompatModelList()
                        } label: {
                            if isFetchingAnthropicCompatModels {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(L10n.t("ดึงจาก Server", "Fetch"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(isFetchingAnthropicCompatModels || draft.anthropicCompatBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if !anthropicCompatModelsNote.isEmpty {
                        Text(anthropicCompatModelsNote)
                            .font(.caption2)
                            .foregroundStyle(fetchedAnthropicCompatModels.isEmpty ? Color.red : WipaTheme.statusReady)
                    }
                    Text(L10n.t("รองรับทุกบริการที่ใช้ Anthropic Messages API (/v1/messages) พร้อม Header x-api-key และ anthropic-version", "Works with any Anthropic Messages API (/v1/messages) endpoint using x-api-key and anthropic-version headers."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let result = aiTestResult {
                engineTestResultBanner(result, isStale: aiTestedSignature != aiDraftSignature)
            }

            engineActionBar(
                testTitle: L10n.t("ทดสอบ \(editingConnectionProvider.shortName)", "Test \(editingConnectionProvider.shortName)"),
                isTesting: isTestingAI,
                hasUnsavedChanges: hasUnsavedConnections,
                onTest: { runAITest() },
                onRevert: { revertConnections() },
                onSave: { saveConnections() }
            )
        }
    }

    private var taskRoutingCard: some View {
        settingsCard(
            title: L10n.t("2. เลือก LLM & โมเดลแยกตามงาน (Task Routing)", "2. Task Routing — Pick Provider & Model per Task"),
            icon: "arrow.triangle.branch",
            hasUnsavedChanges: hasUnsavedRouting
        ) {
            VStack(alignment: .leading, spacing: 6) {
                Picker(L10n.t("LLM หลัก (Default)", "Default LLM"), selection: $draft.provider) {
                    ForEach(AIProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                Text(L10n.t("ใช้สำหรับงานที่เปิด \"ใช้ค่า Default\" (การถอดเสียง ASR แยกตั้งค่าอิสระในแท็บ ASR — Apple Speech ไม่ใช่ LLM)", "Used by tasks set to \"Use Default\". Speech-to-text (ASR) is configured separately in the ASR tab — Apple Speech is not an LLM."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                let anyUsingDefault = draft.quickTextRoute.useDefault || draft.meetingSummaryRoute.useDefault || draft.agentRoute.useDefault
                if draft.provider == .onDevice && anyUsingDefault {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(L10n.t(
                            "Default LLM ถูกตั้งเป็น Off — งานที่เปิด \"ใช้ค่า Default\" จะใช้งานฟีเจอร์ AI ไม่ได้ (เช่น Voice Edit, แปลภาษา, Ask Wipa และผู้ช่วยวิภาจะถูกปิดเป็นสีเทา) กรุณาเลือก LLM Provider ด้านบนหรือกำหนดแยกแต่ละงาน",
                            "Default LLM is Off — tasks using \"Use Default\" will have AI features disabled (Voice Edit, Translate, Ask Wipa, and Wipa Assistant will be greyed out). Pick an LLM Provider above or override each task."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if draft.provider.isRealLLM && anyUsingDefault,
                          let issue = AIService.shared.configurationIssue(settings: draft) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(issue)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(Color.orange.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }

            Divider()

            taskRouteRow(task: .quickText, route: $draft.quickTextRoute)
            Divider()
            taskRouteRow(task: .meetingSummary, route: $draft.meetingSummaryRoute)
            Divider()
            taskRouteRow(task: .agent, route: $draft.agentRoute)

            if hasUnsavedRouting {
                Divider()
                HStack {
                    Spacer()
                    Button(L10n.t("ยกเลิก", "Revert")) { revertRouting() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(L10n.t("บันทึก Task Routing", "Save Task Routing")) { saveRouting() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private func taskRouteRow(task: AITaskType, route: Binding<TaskAIRoute>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(.callout.weight(.semibold))
                    Text(task.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(L10n.t("ใช้ค่า Default", "Use Default"), isOn: route.useDefault)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            if !route.wrappedValue.useDefault {
                HStack(spacing: 8) {
                    Picker(L10n.t("Provider", "Provider"), selection: route.provider) {
                        ForEach(task.allowedProviders) { p in
                            Text(p.shortName).tag(p)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 175)

                    if route.wrappedValue.provider.isRealLLM {
                        let defaultM = draft.defaultModel(for: route.wrappedValue.provider)
                        TextField(
                            defaultM.isEmpty
                                ? L10n.t("รุ่นโมเดล (เว้นว่าง = ค่าหลักของ Provider)", "Model override (blank = provider default)")
                                : L10n.t("เว้นว่าง = \(defaultM)", "Blank = \(defaultM)"),
                            text: route.modelOverride
                        )
                        .textFieldStyle(.roundedBorder)

                        let suggestions = knownModels(for: route.wrappedValue.provider)
                        if !suggestions.isEmpty {
                            Menu(L10n.t("เลือก", "Pick")) {
                                Button(L10n.t("ใช้ค่าหลักของ Provider (เว้นว่าง)", "Provider Default (blank)")) {
                                    route.wrappedValue.modelOverride = ""
                                }
                                Divider()
                                ForEach(suggestions, id: \.self) { m in
                                    Button(m) { route.wrappedValue.modelOverride = m }
                                }
                            }
                            .controlSize(.small)
                        }
                    } else {
                        Text(L10n.t("ทำงานแบบพื้นฐานบนเครื่อง (ไม่ส่งเข้า LLM)", "Basic local processing only (no LLM call)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if route.wrappedValue.provider.isRealLLM {
                    var checkSettings = draft
                    let _ = { checkSettings.provider = route.wrappedValue.provider }()
                    if let routeIssue = AIService.shared.configurationIssue(settings: checkSettings) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.orange)
                                .font(.caption)
                            Text(routeIssue)
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }

    private var asrEngineCard: some View {
        settingsCard(
            title: L10n.t("เครื่องยนต์ถอดเสียง (ASR) — แยกอิสระจาก LLM", "Speech-to-Text Engine (ASR) — Independent from LLM"),
            icon: "waveform",
            hasUnsavedChanges: hasUnsavedASR
        ) {
            Picker(L10n.t("ตัวถอดเสียง (Speech-to-Text)", "Speech-to-Text Engine"), selection: $draft.asrEngine) {
                ForEach(ASREngine.allCases) { engine in
                    Text(engine.displayName).tag(engine)
                }
            }

            Picker(L10n.t("ภาษาของเสียงหลัก (Audio Language)", "Default Audio Language"), selection: $draft.language) {
                ForEach(SpeechLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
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

                    Picker(L10n.t("ระดับความหน่วง (Latency Profile)", "Latency Profile"), selection: $draft.openThaiASRLatency) {
                        ForEach(OpenThaiLatencyProfile.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }

                    Toggle(L10n.t("เปิด Local ASR อัตโนมัติเมื่อเปิด Wipa (และปิดให้อัตโนมัติเมื่อออกจากแอป)", "Auto-start Local ASR when Wipa launches (stops cleanly on Quit)"), isOn: $draft.autoStartLocalASR)
                        .font(.caption.bold())

                    Divider()

                    Toggle(L10n.t("แยกผู้พูดอัตโนมัติด้วยโทนเสียง (Local Speaker Diarization — Pyannote + TitaNet)", "Offline Voiceprint Speaker Diarization (Pyannote 3.0 + TitaNet)"), isOn: $draft.enableSpeakerDiarization)
                        .font(.caption.bold())

                    HStack {
                        Circle()
                            .fill(openThai.diarizationReady ? WipaTheme.statusReady : WipaTheme.agentIcon)
                            .frame(width: 7, height: 7)
                        Text(openThai.diarizationReady
                             ? L10n.t("Speaker Diarization พร้อมใช้งาน (แยก Speaker 1, 2, 3... จากโทนเสียงจริงออฟไลน์)", "Speaker Diarization ready (offline voiceprint separation)")
                             : L10n.t("ยังไม่พบโมเดล Diarization (รัน scripts/setup-openthai-asr.sh)", "Diarization models not installed (run scripts/setup-openthai-asr.sh)"))
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                        Spacer()
                        Picker(L10n.t("จำนวนผู้พูด", "Speakers"), selection: $draft.diarizationExpectedSpeakers) {
                            Text(L10n.t("อัตโนมัติ", "Auto")).tag(0)
                            Text(L10n.t("2 คน", "2 speakers")).tag(2)
                            Text(L10n.t("3 คน", "3 speakers")).tag(3)
                            Text(L10n.t("4 คน", "4 speakers")).tag(4)
                            Text(L10n.t("5 คน", "5 speakers")).tag(5)
                        }
                        .frame(width: 155)
                        .disabled(!draft.enableSpeakerDiarization)
                    }

                    Divider()

                    HStack(spacing: 10) {
                        Image(systemName: "person.wave.2.fill")
                            .font(.caption)
                            .foregroundStyle(WipaTheme.aiInk)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.t("จำเสียงผู้พูดข้ามประชุม (Voiceprint Profiles)", "Cross-Meeting Speaker Recognition (Voiceprint Profiles)"))
                                .font(.caption.bold())
                            Text(
                                store.settings.enableVoiceprintMatching
                                    ? L10n.t("เปิดใช้งานอยู่ • จำเสียงแล้ว \(openThai.voiceprints.count) คน (Threshold \(Int((store.settings.voiceprintMatchThreshold * 100).rounded()))%)", "Enabled • \(openThai.voiceprints.count) profile(s) saved (Threshold \(Int((store.settings.voiceprintMatchThreshold * 100).rounded()))%)")
                                    : L10n.t("ปิดใช้งานอยู่ • จัดการเสียงและตั้งค่าได้ที่แท็บ คลังข้อมูล (Library)", "Disabled • Manage profiles and threshold in Library")
                            )
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                        }
                        Spacer()
                        Button {
                            store.openSettings(tab: .library, librarySubTab: .voiceprints)
                        } label: {
                            Label(L10n.t("จัดการใน คลังข้อมูล", "Manage in Library"), systemImage: "books.vertical.fill")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .task {
                        _ = await openThai.fetchVoiceprints(baseURL: draft.openThaiASRBaseURL)
                    }

                    Divider()

                    HStack(spacing: 10) {
                        Label(
                            openThai.isLocalASRModelDownloaded
                                ? L10n.t("พบไฟล์โมเดลภายนอกแล้ว (~650MB)", "External ASR models installed (~650MB)")
                                : L10n.t("ยังไม่ได้ดาวน์โหลดโมเดลลงเครื่อง (รัน scripts/setup-openthai-asr.sh)", "Models not downloaded yet (run scripts/setup-openthai-asr.sh)"),
                            systemImage: openThai.isLocalASRModelDownloaded ? "checkmark.circle.fill" : "arrow.down.circle"
                        )
                        .font(.caption)
                        .foregroundStyle(openThai.isLocalASRModelDownloaded ? .green : .secondary)

                        Spacer()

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
                    }

                    if !openThai.statusNote.isEmpty {
                        Text(openThai.statusNote)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Text(L10n.t("ไฟล์โมเดล OpenThai 2.0 ASR (INT8 ~650MB) ถูกแยกเก็บไว้ที่ ~/Library/Application Support/Wipa/Models/ ไม่ได้ฝังใน Wipa.app", "External model weights live in ~/Library/Application Support/Wipa/Models/ (never bundled inside Wipa.app)."))
                        .font(.caption)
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
                HStack(spacing: 10) {
                    Circle()
                        .fill(hasGeminiKey ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasGeminiKey
                             ? L10n.t("Gemini Audio API พร้อมใช้งาน (ใช้ Gemini API Key จากแท็บ LLM)", "Gemini Audio API Ready (uses Gemini API Key from LLM tab)")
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

    private var ocrEngineCard: some View {
        settingsCard(
            title: L10n.t("เครื่องยนต์อ่านข้อความบนสไลด์ (Slide OCR — OpenThai OCR / Apple Vision)", "Slide OCR Engine (OpenThai OCR / Typhoon OCR / Apple Vision)"),
            icon: "text.viewfinder",
            hasUnsavedChanges: hasUnsavedOCR
        ) {
            Picker(L10n.t("ตัวอ่านสไลด์ (OCR Engine)", "Slide OCR Engine"), selection: $draft.slideOCREngine) {
                ForEach(SlideOCREngine.allCases) { engine in
                    Text(engine.displayName).tag(engine)
                }
            }

            Picker(L10n.t("จังหวะการอ่านสไลด์ (OCR Timing)", "Slide OCR Timing"), selection: $draft.slideOCRTiming) {
                ForEach(SlideOCRTiming.allCases) { timing in
                    Text(timing.displayName).tag(timing)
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

                    HStack {
                        TextField(L10n.t("ชื่อโมเดล OCR (เช่น iapp/openthai2.0-ocr-markdown)", "OCR Model (e.g. iapp/openthai2.0-ocr-markdown)"), text: $draft.openThaiOCRModel)
                            .textFieldStyle(.roundedBorder)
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

    // MARK: - Tab 3: Permissions & Hotkeys

    private var permissionsHotkeysTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: L10n.t("สิทธิ์ระบบ macOS", "macOS Permissions"), icon: "lock.shield.fill") {
                permissionRow(
                    title: L10n.t("ไมโครโฟน (Microphone)", "Microphone"),
                    granted: recorder.microphoneAuthorized,
                    actionTitle: L10n.t("ขอสิทธิ์", "Request")
                ) {
                    Task { _ = await recorder.requestMicrophonePermission() }
                }

                permissionRow(
                    title: L10n.t("Apple Speech Recognition (สำหรับโหมดออฟไลน์)", "Apple Speech Recognition (Offline Mode)"),
                    granted: speech.authorizationStatus == .authorized,
                    actionTitle: L10n.t("ขอสิทธิ์", "Request")
                ) {
                    Task { _ = await speech.requestPermission() }
                }

                permissionRow(
                    title: L10n.t("Accessibility (สำหรับ Auto-Paste ⌘V ลงทุกแอป)", "Accessibility (Auto-Paste ⌘V & Smart Tone)"),
                    granted: hotkeys.isAccessibilityTrusted,
                    actionTitle: L10n.t("เปิด System Settings", "Open System Settings")
                ) {
                    hotkeys.requestAccessibilityPermission()
                    hotkeys.openAccessibilitySettings()
                }

                permissionRow(
                    title: L10n.t("Screen & System Audio Recording (อัดประชุมไร้บอท & เก็บสไลด์)", "Screen & System Audio Recording (Meetings & Slides)"),
                    granted: systemCapture.isScreenCaptureAuthorized,
                    actionTitle: L10n.t("เปิด System Settings", "Open System Settings")
                ) {
                    systemCapture.requestScreenCapturePermission()
                    systemCapture.openScreenCaptureSettings()
                }

                if !hotkeys.isAccessibilityTrusted {
                    Text(L10n.t("หากเปิดสวิตช์ Wipa ใน System Settings > Privacy & Security > Accessibility แล้วแต่ยังไม่เปลี่ยนเป็นสีเขียว ให้กดปุ่มลบ (-) รายการ Wipa เก่าออกแล้วบวก (+) ไฟล์ Wipa.app ใหม่ (เนื่องจาก macOS จำลายเซ็นของบิลด์เก่า)", "If Wipa is toggled ON in Accessibility but still shows ungranted after rebuilding, remove (-) the old Wipa entry and add (+) Wipa.app again."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            settingsCard(title: L10n.t("คีย์ลัดทั่วระบบ & พฤติกรรมการทำงาน", "Global Hotkeys & Behavior"), icon: "keyboard") {
                HStack {
                    Label(
                        hotkeys.isHotkeyRegistered
                            ? L10n.t("คีย์ลัดทั่วระบบพร้อมใช้: \(store.settings.dictationHotkey.symbolLabel) พิมพ์ • \(store.settings.agentHotkey.symbolLabel) ผู้ช่วย • \(store.settings.slideCaptureHotkey.symbolLabel) สไลด์", "Global hotkeys active: \(store.settings.dictationHotkey.symbolLabel) Dictate • \(store.settings.agentHotkey.symbolLabel) Assist • \(store.settings.slideCaptureHotkey.symbolLabel) Slide")
                            : L10n.t("คีย์ลัดบางตัวชนกับแอปอื่น กรุณาเปลี่ยนปุ่มด้านล่าง", "Some hotkeys conflicted — choose another preset below"),
                        systemImage: hotkeys.isHotkeyRegistered ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(hotkeys.isHotkeyRegistered ? WipaTheme.statusReady : WipaTheme.statusRecording)
                    Spacer()
                    Button(L10n.t("รีเฟรชคีย์ลัด", "Re-register")) {
                        hotkeys.registerHotkeys(
                            dictationPreset: store.settings.dictationHotkey,
                            agentPreset: store.settings.agentHotkey,
                            slidePreset: store.settings.slideCaptureHotkey
                        )
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.t("คีย์ลัดพิมพ์เสียง", "Dictation Hotkey"))
                            .font(.caption.bold())
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("คีย์ลัดพิมพ์เสียง", "Dictation Hotkey"), selection: $store.settings.dictationHotkey) {
                            ForEach(DictationHotkeyPreset.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.t("คีย์ลัดผู้ช่วยวิภา", "Assistant Hotkey"))
                            .font(.caption.bold())
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("คีย์ลัดผู้ช่วยวิภา", "Assistant Hotkey"), selection: $store.settings.agentHotkey) {
                            ForEach(AgentHotkeyPreset.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.t("คีย์ลัดเก็บสไลด์", "Slide Capture Hotkey"))
                            .font(.caption.bold())
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("คีย์ลัดเก็บสไลด์", "Slide Capture Hotkey"), selection: $store.settings.slideCaptureHotkey) {
                            ForEach(SlideHotkeyPreset.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .labelsHidden()
                    }
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.t("ปุ่ม Hold-to-Talk (กดค้างพูด ปล่อยแล้วพิมพ์)", "Hold-to-Talk Key (Press & Hold to Speak)"))
                            .font(.caption.bold())
                            .foregroundStyle(WipaTheme.textSecondary)
                        Picker(L10n.t("ปุ่ม Hold-to-Talk", "Hold-to-Talk Key"), selection: $store.settings.holdToTalkKey) {
                            ForEach(HoldToTalkKeyPreset.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .labelsHidden()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.t("โหมดแฮนด์ฟรี", "Hands-Free Mode"))
                            .font(.caption.bold())
                            .foregroundStyle(WipaTheme.textSecondary)
                        Toggle(L10n.t("แตะปุ่ม Hold-to-Talk 2 ที เพื่อล็อกพูดแบบแฮนด์ฟรี", "Double-tap Hold-to-Talk key to lock hands-free"), isOn: $store.settings.enableDoubleTapHandsFree)
                            .font(.caption)
                            .disabled(store.settings.holdToTalkKey == .disabled)
                    }
                }

                Toggle(L10n.t("ย่อหน้าต่าง Wipa เป็นแถบลอยอัตโนมัติเมื่อเริ่มอัดเสียงประชุม (มองเห็นสไลด์เต็มจอ)", "Auto-minimize Wipa into Floating Mini-Bar when recording meetings"), isOn: $store.settings.autoMinimizeOnMeetingRecord)
                    .font(.caption)

                Toggle(L10n.t("ตรวจจับการประชุมอัตโนมัติ (Zoom / Meet / Teams / Slack Huddle) แล้วถามก่อนเริ่มอัด", "Auto-detect active meetings (Zoom / Meet / Teams / Slack Huddle) and prompt to record"), isOn: $store.settings.enableAutoMeetingDetection)
                    .font(.caption)

                if !store.settings.ignoredMeetingApps.isEmpty {
                    HStack(spacing: 8) {
                        Text(L10n.t("แอปที่ปิดการแจ้งเตือน: \(store.settings.ignoredMeetingApps.count) รายการ", "Ignored meeting apps: \(store.settings.ignoredMeetingApps.count)"))
                            .font(.caption2)
                            .foregroundStyle(WipaTheme.textSecondary)
                        Button(L10n.t("รีเซ็ต", "Reset")) {
                            store.settings.ignoredMeetingApps = []
                        }
                        .font(.caption2.bold())
                        .buttonStyle(.borderless)
                    }
                    .padding(.leading, 20)
                }

                HStack(spacing: 10) {
                    Toggle(L10n.t("เตือนเมื่อเงียบต่อเนื่องขณะอัดประชุม (Silence Guard)", "Prompt when silent during recording (Silence Guard)"), isOn: $store.settings.enableSilenceGuard)
                        .font(.caption)
                    Spacer(minLength: 8)
                    if store.settings.enableSilenceGuard {
                        Picker("", selection: $store.settings.silenceGuardMinutes) {
                            Text(L10n.t("3 นาที", "3 min")).tag(3)
                            Text(L10n.t("5 นาที", "5 min")).tag(5)
                            Text(L10n.t("10 นาที", "10 min")).tag(10)
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 92)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.t("โหมดประมวลผลระหว่างประชุม (Live Meeting Mode)", "Live Meeting Processing Mode"))
                        .font(.caption.bold())
                        .foregroundStyle(WipaTheme.textSecondary)

                    Picker(L10n.t("โหมดระหว่างประชุม", "Live Mode"), selection: $store.settings.meetingLiveMode) {
                        ForEach(MeetingLiveMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    if store.settings.meetingLiveMode != .postOnly {
                        Picker(L10n.t("หลังจบประชุม", "Post-Meeting ASR"), selection: $store.settings.postMeetingASRReuse) {
                            ForEach(PostMeetingASRReuseMode.allCases) { reuse in
                                Text(reuse.displayName).tag(reuse)
                            }
                        }

                        Toggle(L10n.t("แสดงคำบรรยายสด (Live Caption) 1–2 บรรทัดบน Floating Mini-Bar", "Show 1–2 line Live Caption on Floating Mini-Bar"), isOn: $store.settings.showLiveCaptionOnMiniBar)
                            .font(.caption)

                        Text(L10n.t("ระบบจะตัดส่งตามจังหวะเงียบทุก ~15–25 วิ และใช้ข้อความที่ถอดสดต่อตอนจบ + รันแยกผู้พูดออฟไลน์ (Pyannote/TitaNet ฟรี) เพื่อไม่จ่ายค่า API ซ้ำซ้อน", "Chunks audio on silence (~15–25s) and reuses the live transcript at finalize with local Pyannote/TitaNet speaker alignment to avoid double-billing."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if let warning = hotkeys.hotkeyWarningMessage {
                    Text(warning)
                        .font(.caption)
                        .foregroundStyle(WipaTheme.statusRecording)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(WipaTheme.statusRecordingSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: - Tab 4: Integrations & Storage

    private var integrationsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsCard(title: L10n.t("การเชื่อมต่อผู้ช่วยวิภา & Automation", "Wipa Assistant & Automation Integrations"), icon: "network") {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(L10n.t("โฟลเดอร์บันทึกไฟล์โน้ต Markdown", "Markdown Notes Folder"), text: $store.settings.workspaceNotesPath)
                        .textFieldStyle(.roundedBorder)
                    TextField(L10n.t("ชื่อ macOS Shortcut เริ่มต้น (ไม่บังคับ)", "Default macOS Shortcut Name (optional)"), text: $store.settings.defaultShortcutName)
                        .textFieldStyle(.roundedBorder)
                    TextField(L10n.t("Webhook URL (เช่น n8n, Make หรือ Backend Server ของคุณ)", "Webhook URL (e.g. n8n, Make, or your backend)"), text: $store.settings.webhookURL)
                        .textFieldStyle(.roundedBorder)
                    Text(L10n.t("ข้อมูลทั้งหมดของ Wipa เก็บเป็น JSON มาตรฐานที่ ~/Library/Application Support/Wipa/ ทำให้ต่อยอดเชื่อมกับ Web App / Server-based Backend ในอนาคตได้ทันที", "All Wipa data is stored as standard JSON in ~/Library/Application Support/Wipa/ for future sync or web integrations."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            settingsCard(title: L10n.t("โฟลเดอร์ข้อมูลและไฟล์โมเดล", "Data & External Model Folders"), icon: "folder.fill") {
                HStack(spacing: 10) {
                    Button {
                        let expanded = (store.settings.workspaceNotesPath as NSString).expandingTildeInPath
                        let url = URL(fileURLWithPath: expanded, isDirectory: true)
                        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label(L10n.t("เปิดโฟลเดอร์ WipaNotes", "Open WipaNotes"), systemImage: "doc.text")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        NSWorkspace.shared.open(store.baseDirectory)
                    } label: {
                        Label(L10n.t("เปิดโฟลเดอร์ข้อมูล Wipa", "Open Wipa Data"), systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        NSWorkspace.shared.open(openThai.externalModelsDirectory)
                    } label: {
                        Label(L10n.t("เปิดโฟลเดอร์โมเดลภายนอก", "Open External Models"), systemImage: "cpu")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Tab 5: Diagnostics Log

    private var diagnosticsTabContent: some View {
        settingsCard(title: L10n.t("บันทึกการทำงานของระบบ (Diagnostic Log)", "System Diagnostic Log"), icon: "doc.text.magnifyingglass") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(logger.logFileURL.path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(WipaTheme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button(L10n.t("คัดลอก Log", "Copy Log")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(logger.allRecentText(), forType: .string)
                    }
                    .controlSize(.small)
                    Button(L10n.t("เปิดไฟล์ Log", "Open Log File")) {
                        NSWorkspace.shared.open(logger.logFileURL)
                    }
                    .controlSize(.small)
                    Button(L10n.t("ล้าง", "Clear")) {
                        logger.clear()
                    }
                    .controlSize(.small)
                }

                ScrollView {
                    Text(logger.recentLines.isEmpty ? L10n.t("ยังไม่มีบันทึก Log", "No log entries yet") : logger.recentLines.suffix(120).joined(separator: "\n"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(WipaTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(minHeight: 360)
                .background(WipaTheme.subtle)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    // MARK: - Draft Test / Save / Revert Actions

    private func runAITest() {
        guard !isTestingAI else { return }
        var snapshot = draft
        snapshot.provider = editingConnectionProvider
        let sig = aiDraftSignature
        isTestingAI = true
        Task {
            let result = await AIService.shared.testProviderConnection(settings: snapshot)
            localCLI.refreshInstalledCLIs(settings: snapshot)
            if snapshot.provider == .gemini && result.success {
                fetchGeminiModelList()
            } else if snapshot.provider == .openAI && result.success {
                fetchOpenAIModelList()
            } else if snapshot.provider == .claudeAPI && result.success {
                fetchClaudeAPIModelList()
            } else if snapshot.provider == .openAICompatible && result.success {
                fetchOpenAICompatModelList()
            } else if snapshot.provider == .anthropicCompatible && result.success {
                fetchAnthropicCompatModelList()
            }
            aiTestResult = result
            aiTestedSignature = sig
            isTestingAI = false
        }
    }

    private func fetchGeminiModelList() {
        guard !isFetchingGeminiModels else { return }
        let key = draft.geminiAPIKey
        isFetchingGeminiModels = true
        Task {
            let res = await AIService.shared.fetchGeminiModels(apiKey: key)
            isFetchingGeminiModels = false
            if res.ok {
                fetchedGeminiModels = res.models
                geminiModelsNote = L10n.t("ดึงรายการโมเดลจาก Gemini API แล้ว (\(res.models.count) รุ่น)", "Fetched \(res.models.count) models from Gemini API")
            } else {
                geminiModelsNote = res.error ?? L10n.t("ดึงรายการโมเดลไม่สำเร็จ", "Failed to fetch Gemini models")
            }
        }
    }

    private func fetchOpenAIModelList() {
        guard !isFetchingOpenAIModels else { return }
        let key = draft.openAIAPIKey
        isFetchingOpenAIModels = true
        Task {
            let res = await AIService.shared.fetchOpenAIModels(apiKey: key)
            isFetchingOpenAIModels = false
            if res.ok {
                fetchedOpenAIModels = res.models
                openAIModelsNote = L10n.t("ดึงรายการโมเดลจาก OpenAI API แล้ว (\(res.models.count) รุ่น)", "Fetched \(res.models.count) models from OpenAI API")
            } else {
                openAIModelsNote = res.error ?? L10n.t("ดึงรายการโมเดลไม่สำเร็จ", "Failed to fetch OpenAI models")
            }
        }
    }

    private func fetchClaudeAPIModelList() {
        guard !isFetchingClaudeAPIModels else { return }
        let key = draft.claudeAPIKey
        isFetchingClaudeAPIModels = true
        Task {
            let res = await AIService.shared.fetchAnthropicModels(baseURL: "https://api.anthropic.com", apiKey: key)
            isFetchingClaudeAPIModels = false
            if res.ok {
                fetchedClaudeAPIModels = res.models
                claudeAPIModelsNote = L10n.t("ดึงรายการโมเดลจาก Claude API แล้ว (\(res.models.count) รุ่น)", "Fetched \(res.models.count) models from Claude API")
            } else {
                claudeAPIModelsNote = res.error ?? L10n.t("ดึงรายการโมเดลไม่สำเร็จ", "Failed to fetch Claude models")
            }
        }
    }

    private func fetchOpenAICompatModelList() {
        guard !isFetchingOpenAICompatModels else { return }
        let baseURL = draft.openAICompatBaseURL
        let key = draft.openAICompatAPIKey
        isFetchingOpenAICompatModels = true
        Task {
            let (ok, models) = await openThai.fetchOpenAICompatibleModels(baseURL: baseURL, apiKey: key)
            isFetchingOpenAICompatModels = false
            if ok && !models.isEmpty {
                fetchedOpenAICompatModels = models
                openAICompatModelsNote = L10n.t("ดึงรายการโมเดลแล้ว (\(models.count) รุ่น)", "Fetched \(models.count) models")
            } else {
                openAICompatModelsNote = L10n.t("ไม่สามารถดึงรายการโมเดลจาก Server ได้ (สามารถพิมพ์ชื่อโมเดลเองได้)", "Could not fetch model list (you can still type the model ID manually)")
            }
        }
    }

    private func fetchAnthropicCompatModelList() {
        guard !isFetchingAnthropicCompatModels else { return }
        let baseURL = draft.anthropicCompatBaseURL
        let key = draft.anthropicCompatAPIKey
        isFetchingAnthropicCompatModels = true
        Task {
            let res = await AIService.shared.fetchAnthropicModels(baseURL: baseURL, apiKey: key)
            isFetchingAnthropicCompatModels = false
            if res.ok && !res.models.isEmpty {
                fetchedAnthropicCompatModels = res.models
                anthropicCompatModelsNote = L10n.t("ดึงรายการโมเดลแล้ว (\(res.models.count) รุ่น)", "Fetched \(res.models.count) models")
            } else {
                anthropicCompatModelsNote = res.error ?? L10n.t("ไม่สามารถดึงรายการโมเดลได้ (สามารถพิมพ์ชื่อโมเดลเองได้)", "Could not fetch model list (you can still type the model ID manually)")
            }
        }
    }

    private func saveConnections() {
        var s = store.settings
        s.openThaiLLMBaseURL = draft.openThaiLLMBaseURL
        s.openThaiLLMModel = draft.openThaiLLMModel
        s.openThaiLLMAPIKey = draft.openThaiLLMAPIKey
        s.claudeCLIPath = draft.claudeCLIPath
        s.claudeCLIModel = draft.claudeCLIModel
        s.codexCLIPath = draft.codexCLIPath
        s.codexCLIModel = draft.codexCLIModel
        s.agyCLIPath = draft.agyCLIPath
        s.agyCLIModel = draft.agyCLIModel
        s.thClawsCLIPath = draft.thClawsCLIPath
        s.thClawsCLIModel = draft.thClawsCLIModel
        s.thClawsWorkspacePath = draft.thClawsWorkspacePath
        s.geminiAPIKey = draft.geminiAPIKey
        s.geminiModel = draft.geminiModel
        s.claudeAPIKey = draft.claudeAPIKey
        s.claudeAPIModel = draft.claudeAPIModel
        s.openAIAPIKey = draft.openAIAPIKey
        s.openAIModel = draft.openAIModel
        s.openAICompatBaseURL = draft.openAICompatBaseURL
        s.openAICompatAPIKey = draft.openAICompatAPIKey
        s.openAICompatModel = draft.openAICompatModel
        s.anthropicCompatBaseURL = draft.anthropicCompatBaseURL
        s.anthropicCompatAPIKey = draft.anthropicCompatAPIKey
        s.anthropicCompatModel = draft.anthropicCompatModel
        store.settings = s
        localCLI.refreshInstalledCLIs(settings: s)
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่าการเชื่อมต่อ LLM แล้ว", "Saved LLM Connections")
    }

    private func revertConnections() {
        let s = store.settings
        draft.openThaiLLMBaseURL = s.openThaiLLMBaseURL
        draft.openThaiLLMModel = s.openThaiLLMModel
        draft.openThaiLLMAPIKey = s.openThaiLLMAPIKey
        draft.claudeCLIPath = s.claudeCLIPath
        draft.claudeCLIModel = s.claudeCLIModel
        draft.codexCLIPath = s.codexCLIPath
        draft.codexCLIModel = s.codexCLIModel
        draft.agyCLIPath = s.agyCLIPath
        draft.agyCLIModel = s.agyCLIModel
        draft.thClawsCLIPath = s.thClawsCLIPath
        draft.thClawsCLIModel = s.thClawsCLIModel
        draft.thClawsWorkspacePath = s.thClawsWorkspacePath
        draft.geminiAPIKey = s.geminiAPIKey
        draft.geminiModel = s.geminiModel
        draft.claudeAPIKey = s.claudeAPIKey
        draft.claudeAPIModel = s.claudeAPIModel
        draft.openAIAPIKey = s.openAIAPIKey
        draft.openAIModel = s.openAIModel
        draft.openAICompatBaseURL = s.openAICompatBaseURL
        draft.openAICompatAPIKey = s.openAICompatAPIKey
        draft.openAICompatModel = s.openAICompatModel
        draft.anthropicCompatBaseURL = s.anthropicCompatBaseURL
        draft.anthropicCompatAPIKey = s.anthropicCompatAPIKey
        draft.anthropicCompatModel = s.anthropicCompatModel
        aiTestResult = nil
    }

    private func saveRouting() {
        var s = store.settings
        s.provider = draft.provider
        s.quickTextRoute = draft.quickTextRoute
        s.meetingSummaryRoute = draft.meetingSummaryRoute
        s.agentRoute = draft.agentRoute
        store.settings = s
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่า Task Routing (\(s.provider.shortName)) แล้ว", "Saved Task Routing (\(s.provider.shortName))")
    }

    private func revertRouting() {
        let s = store.settings
        draft.provider = s.provider
        draft.quickTextRoute = s.quickTextRoute
        draft.meetingSummaryRoute = s.meetingSummaryRoute
        draft.agentRoute = s.agentRoute
    }

    private func runASRTest() {
        guard !isTestingASR else { return }
        let snapshot = draft
        let sig = asrDraftSignature
        isTestingASR = true
        Task {
            let result = await openThai.testASREngine(settings: snapshot)
            asrTestResult = result
            asrTestedSignature = sig
            isTestingASR = false
        }
    }

    private func saveASR() {
        var s = store.settings
        s.asrEngine = draft.asrEngine
        s.language = draft.language
        s.openThaiASRBaseURL = draft.openThaiASRBaseURL
        s.openThaiASRLatency = draft.openThaiASRLatency
        s.autoStartLocalASR = draft.autoStartLocalASR
        s.enableSpeakerDiarization = draft.enableSpeakerDiarization
        s.diarizationExpectedSpeakers = draft.diarizationExpectedSpeakers
        s.voiceIsolationForMeetings = draft.voiceIsolationForMeetings
        s.saveMeetingAudio = draft.saveMeetingAudio
        store.settings = s
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่าเครื่องยนต์ ASR แล้ว", "Saved ASR Engine settings")
    }

    private func revertASR() {
        let s = store.settings
        draft.asrEngine = s.asrEngine
        draft.language = s.language
        draft.openThaiASRBaseURL = s.openThaiASRBaseURL
        draft.openThaiASRLatency = s.openThaiASRLatency
        draft.autoStartLocalASR = s.autoStartLocalASR
        draft.enableSpeakerDiarization = s.enableSpeakerDiarization
        draft.diarizationExpectedSpeakers = s.diarizationExpectedSpeakers
        draft.voiceIsolationForMeetings = s.voiceIsolationForMeetings
        draft.saveMeetingAudio = s.saveMeetingAudio
        asrTestResult = nil
    }

    private func runOCRTest() {
        guard !isTestingOCR else { return }
        let snapshot = draft
        let sig = ocrDraftSignature
        isTestingOCR = true
        Task {
            let result = await slideOCR.testOCREngine(settings: snapshot)
            ocrTestResult = result
            ocrTestedSignature = sig
            isTestingOCR = false
        }
    }

    private func saveOCR() {
        var s = store.settings
        s.slideOCREngine = draft.slideOCREngine
        s.slideOCRTiming = draft.slideOCRTiming
        s.openThaiOCRBaseURL = draft.openThaiOCRBaseURL
        s.openThaiOCRModel = draft.openThaiOCRModel
        s.openThaiOCRAPIKey = draft.openThaiOCRAPIKey
        store.settings = s
        WipaSoundService.shared.playSuccess()
        store.lastStatusBanner = L10n.t("บันทึกการตั้งค่า Slide OCR แล้ว", "Saved Slide OCR settings")
    }

    private func revertOCR() {
        let s = store.settings
        draft.slideOCREngine = s.slideOCREngine
        draft.slideOCRTiming = s.slideOCRTiming
        draft.openThaiOCRBaseURL = s.openThaiOCRBaseURL
        draft.openThaiOCRModel = s.openThaiOCRModel
        draft.openThaiOCRAPIKey = s.openThaiOCRAPIKey
        ocrTestResult = nil
    }

    private func engineActionBar(
        testTitle: String,
        isTesting: Bool,
        hasUnsavedChanges: Bool,
        onTest: @escaping () -> Void,
        onRevert: @escaping () -> Void,
        onSave: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Button(action: onTest) {
                HStack(spacing: 6) {
                    if isTesting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "bolt.horizontal.circle.fill")
                    }
                    Text(isTesting ? L10n.t("กำลังทดสอบ...", "Testing...") : testTitle)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isTesting)

            Spacer()

            if hasUnsavedChanges {
                Button(L10n.t("ยกเลิก", "Revert"), action: onRevert)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isTesting)

                Button(action: onSave) {
                    Label(L10n.t("บันทึกการตั้งค่า", "Save Changes"), systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.prismCobalt)
                .controlSize(.small)
                .disabled(isTesting)
            } else {
                Label(L10n.t("บันทึกแล้ว", "Saved"), systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(WipaTheme.statusReady)
            }
        }
        .padding(.top, 4)
    }

    private func engineTestResultBanner(_ result: EngineTestResult, isStale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: result.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(result.success ? WipaTheme.statusReady : WipaTheme.statusRecording)
                    .font(.system(size: 12.5))
                Text(result.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                Spacer()
                Text("\(result.latencyMs) ms")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(WipaTheme.subtle)
                    .clipShape(Capsule())
            }
            if !result.detail.isEmpty {
                Text(result.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(WipaTheme.textSecondary)
                    .textSelection(.enabled)
            }
            if isStale {
                Text(L10n.t("มีการแก้ไขค่าหลังการทดสอบครั้งล่าสุด — แนะนำกดทดสอบอีกครั้งก่อนบันทึก", "Values changed since last test — run Test again before saving."))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(WipaTheme.agentInk)
                    .padding(.top, 2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(result.success ? WipaTheme.statusReadySoft : WipaTheme.statusRecordingSoft)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder((result.success ? WipaTheme.statusReady : WipaTheme.statusRecording).opacity(0.32), lineWidth: 0.9)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func settingsCard<Content: View>(
        title: String,
        icon: String,
        hasUnsavedChanges: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(title, systemImage: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(WipaTheme.textPrimary)
                Spacer()
                if hasUnsavedChanges {
                    WipaPillBadge(
                        text: L10n.t("ยังไม่บันทึก", "Unsaved"),
                        icon: "circle.fill",
                        ink: WipaTheme.agentInk,
                        tint: WipaTheme.agentSoft
                    )
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wipaCard(cornerRadius: 14, padding: 18)
    }

    private func permissionRow(title: String, granted: Bool, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? WipaTheme.statusReady : WipaTheme.agentIcon)
            Text(title)
                .font(.system(size: 13.5))
                .foregroundStyle(WipaTheme.textPrimary)
            Spacer()
            if granted {
                WipaPillBadge(
                    text: L10n.t("อนุญาตแล้ว", "Granted"),
                    ink: WipaTheme.statusReady,
                    tint: WipaTheme.statusReadySoft
                )
            } else {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }

}
