import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.wipaIsNarrowContent) private var isCompactWindow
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
        VStack(alignment: .leading, spacing: isCompactWindow ? 14 : 18) {
            let titleBlock = VStack(alignment: .leading, spacing: 4) {
                Text(headerTitle)
                    .font(isCompactWindow ? .headline.bold() : .title3.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundStyle(WipaTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let categoryPicker = Picker(L10n.t("หมวดหมู่", "Category"), selection: $store.selectedLibrarySubTab) {
                ForEach(SettingsLibrarySubTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if isCompactWindow {
                VStack(alignment: .leading, spacing: 10) {
                    categoryPicker
                        .frame(maxWidth: .infinity)
                    titleBlock
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    titleBlock
                    Spacer()
                    categoryPicker
                        .frame(maxWidth: 340)
                }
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
            let addTermButton = Button(L10n.t("เพิ่มคำ", "Add Term")) {
                addEntry()
            }
            .buttonStyle(.borderedProminent)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(spokenTerm.trimmingCharacters(in: .whitespaces).isEmpty || replacement.trimmingCharacters(in: .whitespaces).isEmpty)

            Group {
                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField(L10n.t("คำที่ได้ยิน (เช่น วิภา)", "Spoken term (e.g. Wipa)"), text: $spokenTerm)
                                .textFieldStyle(.roundedBorder)
                            Image(systemName: "arrow.right")
                                .foregroundStyle(.secondary)
                            TextField(L10n.t("คำที่ต้องการ (เช่น Wipa)", "Preferred spelling"), text: $replacement)
                                .textFieldStyle(.roundedBorder)
                        }
                        HStack(spacing: 8) {
                            TextField(L10n.t("หมายเหตุ (ไม่บังคับ)", "Note (optional)"), text: $note)
                                .textFieldStyle(.roundedBorder)
                            addTermButton
                        }
                    }
                } else {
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
                        addTermButton
                    }
                }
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
                        if isCompactWindow {
                            HStack(alignment: .center, spacing: 10) {
                                Toggle("", isOn: $entry.isEnabled)
                                    .labelsHidden()
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(entry.spokenTerm)
                                            .font(.subheadline.bold())
                                            .lineLimit(1)
                                        Image(systemName: "arrow.right")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                        Text(entry.replacement)
                                            .font(.subheadline)
                                            .foregroundStyle(WipaTheme.dictationInk)
                                            .lineLimit(1)
                                    }
                                    if !entry.note.isEmpty {
                                        Text(entry.note)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                Button(role: .destructive) {
                                    store.dictionary.removeAll { $0.id == entry.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(.red.opacity(0.85))
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(WipaTheme.subtle.opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else {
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
    }

    private var snippetsTabBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField(L10n.t("วลีที่พูด (เช่น ลิงก์นัดประชุม, ที่อยู่บริษัท)", "Trigger phrase (e.g. meeting link, email sign-off)"), text: $snippetTrigger)
                            .textFieldStyle(.roundedBorder)
                        TextField(L10n.t("หมายเหตุ (ไม่บังคับ)", "Note (optional)"), text: $snippetNote)
                            .textFieldStyle(.roundedBorder)
                    }
                } else {
                    HStack(spacing: 10) {
                        TextField(L10n.t("วลีที่พูด (เช่น ลิงก์นัดประชุม, ที่อยู่บริษัท)", "Trigger phrase (e.g. meeting link, email sign-off)"), text: $snippetTrigger)
                            .textFieldStyle(.roundedBorder)
                        TextField(L10n.t("หมายเหตุ (ไม่บังคับ)", "Note (optional)"), text: $snippetNote)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    let tokenButtons = ForEach(["{{date}}", "{{time}}", "{{weekday}}", "{{iso_date}}"], id: \.self) { token in
                        Button("+ \(token)") {
                            snippetExpansion += token
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if isCompactWindow {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L10n.t("ข้อความที่จะแทรก (รองรับหลายบรรทัด)", "Expansion Text (multi-line supported)"))
                                .font(.caption.bold())
                                .foregroundStyle(WipaTheme.textSecondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    tokenButtons
                                }
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            Text(L10n.t("ข้อความที่จะแทรก (รองรับหลายบรรทัด)", "Expansion Text (multi-line supported)"))
                                .font(.caption.bold())
                                .foregroundStyle(WipaTheme.textSecondary)
                            Spacer()
                            tokenButtons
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
                    .fixedSize(horizontal: true, vertical: false)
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
                let vpToggle = Toggle(L10n.t(
                    "จำเสียงผู้พูดข้ามประชุมอัตโนมัติ (Auto-Recognize Known Voices)",
                    "Auto-Recognize Known Voices Across Meetings"
                ), isOn: $store.settings.enableVoiceprintMatching)
                    .font(.subheadline.bold())

                let vpStatusAndRefresh = HStack(spacing: 8) {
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

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 6) {
                        vpToggle
                        vpStatusAndRefresh
                    }
                } else {
                    HStack {
                        vpToggle
                        Spacer()
                        vpStatusAndRefresh
                    }
                }

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(L10n.t("ความเข้มงวดในการจับคู่เสียง:", "Match Threshold:"))
                                .font(.caption)
                                .foregroundStyle(WipaTheme.textSecondary)
                            Text("\(Int((store.settings.voiceprintMatchThreshold * 100).rounded()))%")
                                .font(.caption.monospacedDigit().bold())
                                .foregroundStyle(WipaTheme.textPrimary)
                            Text(L10n.t("(แนะนำ 55–62%)", "(Recommended 55–62%)"))
                                .font(.caption2)
                                .foregroundStyle(WipaTheme.textTertiary)
                        }
                        Slider(value: $store.settings.voiceprintMatchThreshold, in: 0.45...0.75, step: 0.01)
                            .disabled(!store.settings.enableVoiceprintMatching)
                    }
                } else {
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
                }

                Divider()

                // Enroll new or add sample to existing speaker
                let vpNameField = TextField(L10n.t("ชื่อเจ้าของเสียง (เช่น ไก่ / พี่บอส) — พิมพ์ชื่อเดิมเพื่อเพิ่มตัวอย่างเสียง", "Speaker name (e.g. Kai / Boss) — reuse a name to add more samples"), text: $vpNameInput)
                    .textFieldStyle(.roundedBorder)
                    .disabled(isEnrollingVP)

                let vpRecordButton = Button {
                    toggleVoiceprintRecording()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isRecordingVPSample ? "stop.circle.fill" : "mic.fill")
                            .foregroundStyle(isRecordingVPSample ? .red : WipaTheme.meetingsInk)
                        Text(isRecordingVPSample
                             ? L10n.t("หยุด & บันทึก (\(vpRecordElapsed)s)", "Stop & Save (\(vpRecordElapsed)s)")
                             : L10n.t("อัดเสียงตัวอย่าง", "Record Sample"))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.bordered)
                .fixedSize(horizontal: true, vertical: false)
                .disabled((!isRecordingVPSample && vpNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || isEnrollingVP || !openThai.voiceprintsReady)
                .help(L10n.t("อัดเสียงพูดสั้นๆ 5–10 วินาทีเพื่อสร้าง Voiceprint Profile", "Record a 5–10s speech sample to enroll a Voiceprint Profile"))

                let vpFileButton = Button {
                    enrollVoiceprintFromFile()
                } label: {
                    Label(L10n.t("จากไฟล์เสียง", "From Audio"), systemImage: "doc.badge.plus")
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .fixedSize(horizontal: true, vertical: false)
                .disabled(vpNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isEnrollingVP || isRecordingVPSample || !openThai.voiceprintsReady)
                .help(L10n.t("เลือกไฟล์เสียง (.m4a, .wav, .mp3) เพื่อลงทะเบียน Voiceprint", "Pick an audio file (.m4a, .wav, .mp3) to enroll a Voiceprint"))

                if isCompactWindow {
                    VStack(alignment: .leading, spacing: 8) {
                        vpNameField
                        HStack(spacing: 8) {
                            vpRecordButton
                            vpFileButton
                            Spacer(minLength: 0)
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        vpNameField
                        vpRecordButton
                        vpFileButton
                    }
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
                        let vpProfileInfo = HStack(spacing: 10) {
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
                                    .lineLimit(1)
                                Text(L10n.t("เก็บตัวอย่างเสียงแล้ว \(vp.sampleCount) ช่วง (สูงสุด 12)", "\(vp.sampleCount) voice sample(s) saved (max 12)"))
                                    .font(.caption2)
                                    .foregroundStyle(WipaTheme.textTertiary)
                                    .lineLimit(1)
                            }
                        }

                        let vpActions = HStack(spacing: 8) {
                            Button {
                                vpNameInput = vp.name
                            } label: {
                                Label(L10n.t("เพิ่มตัวอย่าง", "Add Sample"), systemImage: "plus.circle")
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fixedSize(horizontal: true, vertical: false)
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

                        Group {
                            if isCompactWindow {
                                VStack(alignment: .leading, spacing: 8) {
                                    vpProfileInfo
                                    HStack {
                                        Spacer()
                                        vpActions
                                    }
                                }
                            } else {
                                HStack(spacing: 10) {
                                    vpProfileInfo
                                    Spacer()
                                    vpActions
                                }
                            }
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
