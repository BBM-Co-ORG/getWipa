import SwiftUI
import AppKit

struct QuickGuideView: View {
    @ObservedObject var settingsStore = SettingsStore.shared
    @Environment(\.dismiss) private var dismiss

    enum GuideTab: String, CaseIterable, Identifiable {
        case shortcuts = "shortcuts"
        case dictation = "dictation"
        case meetings = "meetings"
        case setup = "setup"
        var id: String { rawValue }

        var title: String {
            switch self {
            case .shortcuts: return L10n.t("คีย์ลัดทั้งหมด", "Shortcuts")
            case .dictation: return L10n.t("พิมพ์เสียง", "Quick Dictate")
            case .meetings: return L10n.t("ประชุม & สไลด์", "Meetings & Slides")
            case .setup: return L10n.t("สิทธิ์ & โมเดล", "Setup & Models")
            }
        }
    }

    @State private var selectedTab: GuideTab = .shortcuts

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                WipaLogoView(size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("คู่มือการใช้งาน & คีย์ลัด Wipa • วิภา", "Wipa Quick Guide & Shortcuts"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(WipaTheme.textPrimary)
                    Text(L10n.t("วิธีใช้งานครบทั้ง 4 โหมด (พิมพ์เสียง, ประชุม, ผู้ช่วย, Wipa Toolbox) พร้อมคีย์ลัดจริงตามการตั้งค่าปัจจุบันของคุณ", "Complete guide across all 4 workflows (Dictate, Meetings, Assistant, Wipa Toolbox) with your live shortcuts"))
                        .font(.caption)
                        .foregroundStyle(WipaTheme.textSecondary)
                }
                Spacer()
                Button {
                    let guideURL = L10n.isEnglish
                        ? "https://github.com/BBM-Co-ORG/getWipa/blob/main/docs/USER_GUIDE_MACOS.md"
                        : "https://github.com/BBM-Co-ORG/getWipa/blob/main/docs/USER_GUIDE_MACOS.th.md"
                    if let url = URL(string: guideURL) {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label(L10n.t("คู่มือฉบับเต็ม (GitHub)", "Full Guide (GitHub)"), systemImage: "safari")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(L10n.t("ปิด", "Done")) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(WipaTheme.prismCobalt)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            Divider()

            Picker("", selection: $selectedTab) {
                ForEach(GuideTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTab {
                    case .shortcuts:
                        shortcutsTab
                    case .dictation:
                        dictationTab
                    case .meetings:
                        meetingsTab
                    case .setup:
                        setupTab
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 720, height: 590)
        .background(WipaTheme.windowCanvasTint(for: settingsStore.settings.glassFinish))
    }

    private var shortcutsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            guideCard(title: L10n.t("คีย์ลัดทั่วระบบ (ใช้ได้จากทุกแอปบน macOS)", "Global Hotkeys (Work in Any macOS App)"), icon: "command") {
                shortcutRow(
                    keys: settingsStore.settings.holdToTalkKey == .disabled ? "—" : "\(settingsStore.settings.holdToTalkKey.symbolLabel) (Hold)",
                    desc: L10n.t("กดค้างพูด แล้วปล่อยมือเพื่อเกลาคำและวางทันที (แตะ 2 ทีเพื่อล็อกโหมดแฮนด์ฟรี)", "Hold to speak, release to polish & paste (double-tap for hands-free lock)")
                )
                shortcutRow(
                    keys: settingsStore.settings.dictationHotkey.symbolLabel,
                    desc: L10n.t("สลับเปิด/ปิด พิมพ์เสียง (หากคลุมข้อความอยู่จะเข้าโหมดสั่งแก้ข้อความอัตโนมัติ)", "Toggle Quick Dictate (auto-enters Voice Edit when text is selected)")
                )
                shortcutRow(
                    keys: settingsStore.settings.agentHotkey.symbolLabel,
                    desc: L10n.t("พูดสั่งงานผู้ช่วยวิภา (สร้างงาน, Reminders, Calendar, ร่างอีเมล, โน้ต)", "Trigger Wipa Assistant voice command")
                )
                shortcutRow(
                    keys: settingsStore.settings.slideCaptureHotkey.symbolLabel,
                    desc: L10n.t("เก็บภาพสไลด์ระหว่างอัดประชุม (ทำงานจาก Zoom / Chrome / Keynote ได้ทันที)", "Capture slide snapshot during meeting recording from any app")
                )
                shortcutRow(
                    keys: "Esc",
                    desc: L10n.t("ยกเลิกการอัดพิมพ์เสียงหรือคำสั่งเสียงที่กำลังฟังอยู่โดยไม่วางข้อความ", "Cancel active dictation or voice command without pasting")
                )
            }

            guideCard(title: L10n.t("คีย์ลัดภายในแอป Wipa", "In-App Shortcuts"), icon: "keyboard") {
                shortcutRow(keys: "⌘1 – ⌘5", desc: L10n.t("สลับหน้า: พิมพ์เสียง / บันทึกประชุม / ผู้ช่วยวิภา / คลังข้อมูล (คำศัพท์, Snippets, Voiceprints) / ตั้งค่า", "Switch sections: Dictate / Meetings / Assistant / Library (Vocabulary, Snippets, Voiceprints) / Settings"))
                shortcutRow(keys: "⌘,", desc: L10n.t("เปิดหน้าตั้งค่า (Settings)", "Open Settings"))
                shortcutRow(keys: "⌘⇧R", desc: L10n.t("เริ่มอัดเสียงประชุม (ไมค์ + เสียงในเครื่อง)", "Start meeting recording (Mic + System Audio)"))
                shortcutRow(keys: "⌘⇧H", desc: L10n.t("ปักหมุดไฮไลต์ช่วงเวลาสำคัญระหว่างอัดประชุม", "Add highlight bookmark while recording"))
                shortcutRow(keys: "⌘I / ⌘⇧E", desc: L10n.t("นำเข้าไฟล์เสียงประชุม / ส่งออกสรุปประชุมเป็น Markdown + สไลด์", "Import meeting audio / Export meeting summary to Markdown + slides"))
                shortcutRow(keys: "⌘?", desc: L10n.t("เปิดคู่มือการใช้งานและคีย์ลัดนี้", "Open this Quick Guide & Shortcuts sheet"))
            }
        }
    }

    private var dictationTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            guideCard(title: L10n.t("1. กดค้างพูด & แฮนด์ฟรี (Hold-to-Talk)", "1. Hold-to-Talk & Hands-Free Lock"), icon: "hand.tap.fill") {
                bullet(L10n.t("กด \(settingsStore.settings.holdToTalkKey.symbolLabel) ค้างไว้แล้วพูด พอปล่อยมือข้อความจะถูกเกลาและวางลงช่องอัตโนมัติ (พร้อมคืนค่า Clipboard เดิมให้ไม่ทับของที่ก๊อปไว้)", "Hold \(settingsStore.settings.holdToTalkKey.symbolLabel) to dictate and release to polish & paste immediately (your previous clipboard is restored automatically)."))
                bullet(L10n.t("แตะ \(settingsStore.settings.holdToTalkKey.symbolLabel) 2 ทีติดกัน เพื่อล็อกพูดยาวแบบแฮนด์ฟรี แล้วแตะอีกครั้งเมื่อพูดจบ", "Double-tap \(settingsStore.settings.holdToTalkKey.symbolLabel) to lock hands-free recording; tap once again to finish."))
            }

            guideCard(title: L10n.t("2. Smart Tone ตามแอป + โหมดสั่งงาน AI Prompt", "2. App-Aware Smart Tone & AI Prompt Mode"), icon: "sparkles") {
                bullet(L10n.t("ตั้งสไตล์เป็น \"อัตโนมัติตามแอป\" เพื่อปรับโทนตามแอปที่เปิดอยู่ เช่น LINE/Slack (แชทสบายๆ), Mail/Docs (ทางการ), VS Code/Terminal (เทคนิค), ChatGPT/Claude/Antigravity/Cursor (จัดโครงสร้าง AI Prompt)", "Select \"Auto by App\" to adapt tone automatically: LINE/Slack (Casual), Mail/Docs (Formal), VS Code/Terminal (Technical), and AI chats/agents (Structured AI Prompt)."))
                bullet(L10n.t("พูดเปลี่ยนใจกลางประโยคได้ เช่น \"เจอกันบ่ายสอง เอ้ย เปลี่ยนเป็นบ่ายสามครึ่ง\" — ระบบจะตัดส่วนที่ยกเลิกออกให้เอง", "Self-correct naturally mid-sentence (\"meet at 2, wait make that 3:30\") — Wipa outputs only your final intent."))
            }

            guideCard(title: L10n.t("3. สั่งแก้ข้อความที่คลุม (Voice Edit) & Voice Auto-Submit", "3. Voice Edit Selection & Voice Auto-Submit"), icon: "wand.and.stars") {
                bullet(L10n.t("คลุมข้อความเดิมในแอปไหนก็ได้ แล้วกดพูดคำสั่ง เช่น \"แปลเป็นอังกฤษแบบสุภาพ\" หรือ \"สรุปเป็น 3 ข้อ\" -> ระบบจะวางทับข้อความเดิมทันที", "Highlight existing text in any app and speak an edit command (e.g. \"make more concise\" or \"translate to Thai\") to replace it in place."))
                bullet(L10n.t("พูดปิดท้ายว่า \"ส่งเลย\" หรือ \"send it\" ในแชท AI เพื่อวางข้อความและกด Enter ส่งให้อัตโนมัติ", "End your sentence with \"send it\" or \"ส่งเลย\" in interactive chats to paste and press Enter automatically."))
                bullet(L10n.t("เพิ่มคำเฉพาะและ Voice Snippets (รองรับ {{date}}, {{time}}, {{weekday}}) ได้ในหน้า คลังข้อมูล (⌘4) เพื่อขยายข้อความยาวใน <0.05 วิ", "Add custom terms and multi-line Voice Snippets ({{date}}, {{time}}, {{weekday}}) in Library (⌘4) for instant <0.05s expansion."))
            }
        }
    }

    private var meetingsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            guideCard(title: L10n.t("1. อัดประชุมไร้บอท 3 โหมด + แถบลอยขนาดเล็ก", "1. Bot-Free 3-Mode Recording & Floating Mini-Bar"), icon: "record.circle") {
                bullet(L10n.t("ไมค์+ในเครื่อง: อัดทั้งเสียงคุณและเสียงผู้ร่วมประชุมจาก Zoom / Meet / Teams / YouTube โดยไม่มีบอทเข้าห้อง", "Mic + System: records both your mic and meeting audio (Zoom / Meet / Teams / YouTube) with zero meeting bots."))
                bullet(L10n.t("ในเครื่อง: อัดเฉพาะเสียงในเครื่อง (เช่น คลิปบรรยาย/YouTube) • ไมค์: อัดห้องประชุมจริงผ่านไมค์", "System Only: captures system audio cleanly • Mic Only: records in-person meetings."))
                bullet(L10n.t("เมื่อเริ่มอัด หน้าต่างใหญ่จะย่อหลบเหลือแถบลอยลากย้ายได้ กดปุ่มขวาสุดเพื่อสลับเปิด/ซ่อนหน้าต่างหลัก และกด ✕ เพื่อยกเลิกการอัด (ถามยืนยันก่อน)", "Main window auto-collapses to a draggable Liquid Glass mini-bar. Toggle expand/hide with the rightmost button, or click ✕ to cancel with confirmation."))
            }

            guideCard(title: L10n.t("2. เก็บสไลด์ 3 โหมด + อ่านข้อความสไลด์ (Slide OCR)", "2. 3-Mode Slide Capture & Slide OCR"), icon: "text.viewfinder") {
                bullet(L10n.t("กด \(settingsStore.settings.slideCaptureHotkey.symbolLabel) หรือปุ่ม เก็บสไลด์ บนแถบลอย เลือกได้ทั้ง ทั้งหน้าจอ (ซ่อน Wipa อัตโนมัติ) / เฉพาะหน้าต่าง / ลากครอบกรอบสไลด์ พร้อมพรีวิวภาพจริงเด้งยืนยันทันที", "Press \(settingsStore.settings.slideCaptureHotkey.symbolLabel) or click Slide on the mini-bar: Full Screen (hiding Wipa), Specific Window, or Drag-to-Crop — with an instant live thumbnail toast."))
                bullet(L10n.t("ระบบอ่านข้อความและตัวเลขบนสไลด์ด้วย OpenThai OCR / Typhoon OCR (Ollama/vLLM) หรือ Apple Vision On-Device ออฟไลน์ แล้วส่งเข้าสรุปประชุม ค้นหา และ Ask Wipa ให้อัตโนมัติ", "Slides are automatically OCR'd via OpenThai OCR / Typhoon OCR (Ollama/vLLM) or offline Apple Vision and fed into summaries, search, and Ask Wipa."))
            }

            guideCard(title: L10n.t("3. แยกผู้พูด เปลี่ยนชื่อทั้งเทป กระโดดเสียง & ส่งออก 1 คลิก", "3. Speaker Diarization, Rename, Click-to-Seek & Export"), icon: "person.2.wave.2") {
                bullet(L10n.t("Local Speaker Diarization (Pyannote + TitaNet) แยก Speaker 1, 2, 3... จากโทนเสียงจริงออฟไลน์ คลิกที่ชื่อผู้พูดเพื่อตั้งชื่อจริงแล้วอัปเดตทั้งเทปและสรุปในคลิกเดียว", "Offline voiceprint diarization separates Speaker 1, 2, 3... Click any speaker badge to rename across the entire transcript and summary."))
                bullet(L10n.t("คลิกปุ่มเวลา ▶ 00:45 ในถอดเทปหรือบนการ์ดสไลด์เพื่อกระโดดเสียงไปฟังวินาทีนั้นทันที", "Click any ▶ 00:45 timestamp in the transcript or on slide cards to jump audio playback immediately."))
                bullet(L10n.t("กดปุ่ม ส่งออก ▾ เพื่อคัดลอกส่ง LINE/Slack, บันทึกเป็น Markdown พร้อมรูปสไลด์, หรือสร้างร่างอีเมล Follow-up ใน Apple Mail", "Use Export ▾ to copy for LINE/Slack, export Markdown with embedded slide assets, or draft a follow-up email in Apple Mail."))
            }
        }
    }

    private var setupTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            guideCard(title: L10n.t("สิทธิ์ระบบ macOS ที่จำเป็น", "Required macOS Permissions"), icon: "lock.shield.fill") {
                bullet(L10n.t("Microphone: สำหรับพิมพ์เสียง อัดประชุม และสั่งงานผู้ช่วย", "Microphone: required for dictation, meeting recording, and voice commands."))
                bullet(L10n.t("Accessibility: สำหรับ Auto-Paste (⌘V), อ่านบริบทแอป, สั่งแก้ข้อความที่คลุม และปุ่ม Hold-to-Talk (หากอัปเดตบิลด์ใหม่แล้วยังวางไม่ได้ ให้ลบ (-) Wipa เก่าแล้วบวก (+) Wipa.app ใหม่ใน System Settings)", "Accessibility: required for Auto-Paste (⌘V), app context, Voice Edit, and Hold-to-Talk. After ad-hoc rebuilds, remove (-) and re-add (+) Wipa.app if needed."))
                bullet(L10n.t("Screen & System Audio Recording: สำหรับอัดเสียงในเครื่องแบบไร้บอทและเก็บภาพสไลด์", "Screen & System Audio Recording: required for bot-free system audio and slide capture."))
            }

            guideCard(title: L10n.t("โมเดลภายนอก (OpenThai ASR + Diarization + OpenThai OCR)", "External AI Models (Zero Bloat Inside Wipa.app)"), icon: "cpu") {
                bullet(L10n.t("ไฟล์โมเดลทั้งหมดเก็บแยกไว้ที่ ~/Library/Application Support/Wipa/Models/ ทำให้ตัวแอปเบาและอัปเดตง่าย", "All model weights live externally in ~/Library/Application Support/Wipa/Models/ to keep Wipa.app lightweight."))
                bullet(L10n.t("รัน ./scripts/setup-openthai-asr.sh และ ./scripts/run-openthai-asr.sh เพื่อเปิด OpenThai 2.0 ASR Streaming + Local Speaker Diarization", "Run ./scripts/setup-openthai-asr.sh and ./scripts/run-openthai-asr.sh to enable OpenThai 2.0 Streaming ASR + offline Speaker Diarization."))
                bullet(L10n.t("สำหรับ Slide OCR ขั้นสูง สามารถต่อ Ollama / vLLM กับโมเดล iapp/openthai2.0-ocr-markdown หรือ scb10x/typhoon-ocr-7b ได้ในหน้า ตั้งค่า > Slide OCR", "For advanced Thai/table Slide OCR, point Settings > Slide OCR to Ollama/vLLM running iapp/openthai2.0-ocr-markdown or scb10x/typhoon-ocr-7b (auto-falls back to Apple Vision)."))
            }
        }
    }

    private func guideCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(WipaTheme.textPrimary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .wipaCard(cornerRadius: 14, padding: 16)
    }

    private func shortcutRow(keys: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(keys)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(WipaTheme.dictationInk)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .frame(minWidth: 110, alignment: .center)
                .background(WipaTheme.dictationSoft)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text(desc)
                .font(.system(size: 12.5))
                .lineSpacing(3)
                .foregroundStyle(WipaTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
                .bold()
                .foregroundStyle(WipaTheme.dictationInk)
            Text(text)
                .font(.system(size: 12.5))
                .lineSpacing(3.5)
                .foregroundStyle(WipaTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
