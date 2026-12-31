import SwiftUI

enum WipaToolboxCategory: String, CaseIterable, Identifiable {
    case all = "all"
    case voice = "voice"
    case meetings = "meetings"
    case capture = "capture"
    case assistant = "assistant"
    case export = "export"
    case system = "system"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all: return L10n.t("ทั้งหมด", "All")
        case .voice: return L10n.t("เสียง & พิมพ์", "Voice")
        case .meetings: return L10n.t("ประชุม", "Meetings")
        case .capture: return L10n.t("หน้าจอ & OCR", "Capture & OCR")
        case .assistant: return L10n.t("ผู้ช่วย AI", "Assistant")
        case .export: return L10n.t("ส่งออก", "Export")
        case .system: return L10n.t("ระบบ", "System")
        }
    }
}

enum WipaToolboxToolID: String, CaseIterable, Identifiable, Codable {
    // Voice & Dictation (5)
    case quickDictate = "quick_dictate"
    case aiPromptDictate = "ai_prompt_dictate"
    case promptEnhancerDictate = "prompt_enhancer_dictate"
    case voiceEdit = "voice_edit"
    case copyLastDictation = "copy_last_dictation"

    // Meetings & Audio (4)
    case recordMeeting = "record_meeting"
    case recordSystemAudio = "record_system_audio"
    case recordVoiceMemo = "record_voice_memo"
    case importAudio = "import_audio"

    // Screen, Slides & OCR (4)
    case recognizeTextOCR = "recognize_text_ocr"
    case captureSlideFull = "capture_slide_full"
    case captureSlideWindow = "capture_slide_window"
    case captureSlideArea = "capture_slide_area"

    // AI Assistant & Utilities (3)
    case voiceAssistant = "voice_assistant"
    case quickTranslate = "quick_translate"
    case liveVideoTranslate = "live_video_translate"

    // Export & Share (2)
    case copySummaryChat = "copy_summary_chat"
    case draftFollowUpEmail = "draft_follow_up_email"

    // macOS System Productivity (2)
    case muteMicrophone = "mute_microphone"
    case keepAwake = "keep_awake"

    var id: String { rawValue }

    static var defaultPinnedIDs: [String] {
        [
            Self.quickDictate.rawValue,
            Self.aiPromptDictate.rawValue,
            Self.voiceEdit.rawValue,
            Self.recognizeTextOCR.rawValue,
            Self.recordMeeting.rawValue,
            Self.recordSystemAudio.rawValue,
            Self.captureSlideArea.rawValue,
            Self.captureSlideWindow.rawValue,
            Self.voiceAssistant.rawValue,
            Self.quickTranslate.rawValue,
            Self.liveVideoTranslate.rawValue,
            Self.muteMicrophone.rawValue,
            Self.keepAwake.rawValue
        ]
    }

    var category: WipaToolboxCategory {
        switch self {
        case .quickDictate, .aiPromptDictate, .promptEnhancerDictate, .voiceEdit, .copyLastDictation:
            return .voice
        case .recordMeeting, .recordSystemAudio, .recordVoiceMemo, .importAudio:
            return .meetings
        case .recognizeTextOCR, .captureSlideFull, .captureSlideWindow, .captureSlideArea:
            return .capture
        case .voiceAssistant, .quickTranslate, .liveVideoTranslate:
            return .assistant
        case .copySummaryChat, .draftFollowUpEmail:
            return .export
        case .muteMicrophone, .keepAwake:
            return .system
        }
    }

    var title: String {
        switch self {
        case .quickDictate: return L10n.t("พิมพ์เสียง", "Quick Dictate")
        case .aiPromptDictate: return L10n.t("พูดสั่ง AI", "AI Prompt")
        case .promptEnhancerDictate: return L10n.t("ช่วยเขียน Prompt", "Prompt Enhancer")
        case .voiceEdit: return L10n.t("สั่งแก้ข้อความ", "Voice Edit")
        case .copyLastDictation: return L10n.t("คัดลอกล่าสุด", "Copy Last Text")
        case .recordMeeting: return L10n.t("อัดประชุม", "Record Meeting")
        case .recordSystemAudio: return L10n.t("เสียงในเครื่อง", "System Audio")
        case .recordVoiceMemo: return L10n.t("อัดเสียงไมค์", "Voice Memo")
        case .importAudio: return L10n.t("นำเข้าไฟล์เสียง", "Import Audio")
        case .recognizeTextOCR: return L10n.t("อ่านข้อความจอ", "Recognize Text")
        case .captureSlideFull: return L10n.t("เก็บทั้งหน้าจอ", "Capture Screen")
        case .captureSlideWindow: return L10n.t("เก็บหน้าต่าง", "Capture Window")
        case .captureSlideArea: return L10n.t("ลากครอบภาพ", "Capture Area")
        case .voiceAssistant: return L10n.t("ผู้ช่วยวิภา", "Voice Assistant")
        case .quickTranslate: return L10n.t("แปลข้อความ", "Quick Translate")
        case .liveVideoTranslate: return L10n.t("ซับแปลวิดีโอสด", "Live Video Subtitles")
        case .copySummaryChat: return L10n.t("สรุปส่งแชท", "Chat Summary")
        case .draftFollowUpEmail: return L10n.t("ร่างอีเมลประชุม", "Follow-Up Email")
        case .muteMicrophone: return L10n.t("ปิด/เปิดไมค์", "Mute Mic")
        case .keepAwake: return L10n.t("กันจอหลับ", "Keep Awake")
        }
    }

    var subtitle: String {
        switch self {
        case .quickDictate:
            return L10n.t("พูดแล้วเกลาคำและวางลงแอปที่เปิดอยู่ทันที", "Speak to polish and paste into the active app")
        case .aiPromptDictate:
            return L10n.t("พูดสั่ง ChatGPT / Claude / Cursor แบบจัดโครงสร้าง Prompt", "Dictate structured prompts for AI chats and agents")
        case .promptEnhancerDictate:
            return L10n.t("พูดไอเดียคร่าวๆ แล้วให้ AI ขยายและปรับปรุงเป็น Prompt พร้อมใช้", "Speak a rough idea and expand it into an optimized AI prompt")
        case .voiceEdit:
            return L10n.t("อ่านข้อความที่คลุมอยู่แล้วพูดสั่งแก้ แปล หรือย่อทันที", "Edit, rewrite, or translate selected text by voice")
        case .copyLastDictation:
            return L10n.t("คัดลอกข้อความที่พิมพ์ด้วยเสียงล่าสุดเข้า Clipboard", "Copy your most recent dictated text to clipboard")
        case .recordMeeting:
            return L10n.t("อัดไมค์ + เสียงในเครื่องแบบไร้บอท พร้อมสรุปและแยกผู้พูด", "Bot-free Mic + System Audio recording with summary")
        case .recordSystemAudio:
            return L10n.t("อัดเฉพาะเสียงในเครื่อง (Zoom / YouTube / Webinar)", "Capture system audio only without microphone noise")
        case .recordVoiceMemo:
            return L10n.t("อัดเสียงผ่านไมโครโฟนสำหรับห้องประชุมจริงหรือบันทึกด่วน", "Record microphone voice notes or in-person meetings")
        case .importAudio:
            return L10n.t("นำเข้าไฟล์ .m4a / .mp3 / .wav เพื่อถอดเทปและสรุปผล", "Import .m4a / .mp3 / .wav to transcribe and summarize")
        case .recognizeTextOCR:
            return L10n.t("ลากครอบพื้นที่บนจอ อ่านข้อความไทย–อังกฤษด้วย OCR แล้วคัดลอก", "Drag to OCR Thai & English text anywhere on screen")
        case .captureSlideFull:
            return L10n.t("บันทึกภาพทั้งหน้าจอ (เก็บเป็นสไลด์ประชุมหรือคัดลอกลงคลิปบอร์ด)", "Capture full screen as meeting slide or clipboard image")
        case .captureSlideWindow:
            return L10n.t("บันทึกภาพเฉพาะหน้าต่างเป้าหมายที่เปิดอยู่", "Capture a specific application window cleanly")
        case .captureSlideArea:
            return L10n.t("ลากกรอบเก็บภาพเฉพาะส่วนสไลด์หรือหน้าจอที่ต้องการ", "Drag to capture a custom screen or slide region")
        case .voiceAssistant:
            return L10n.t("พูดสั่งสร้างงาน Reminders, Calendar, ร่างอีเมล หรือโน้ต", "Speak to create Reminders, Calendar events, or notes")
        case .quickTranslate:
            return L10n.t("แปลข้อความใน Clipboard ไทย ↔ อังกฤษ อัตโนมัติด้วย AI", "Auto-translate clipboard text between Thai and English")
        case .liveVideoTranslate:
            return L10n.t("ฟังเสียงวิดีโอที่กำลังเล่น แล้วขึ้นซับ 2 ภาษา (ต้นฉบับ + คำแปล) แบบเรียลไทม์", "Listen to playing video audio and show real-time dual-language subtitles")
        case .copySummaryChat:
            return L10n.t("คัดลอกสรุปประชุมล่าสุดรูปแบบพร้อมส่ง LINE / Slack", "Copy latest meeting summary formatted for LINE / Slack")
        case .draftFollowUpEmail:
            return L10n.t("สร้างร่างอีเมลติดตามผลการประชุมล่าสุดใน Apple Mail", "Draft a follow-up email from the latest meeting in Mail")
        case .muteMicrophone:
            return L10n.t("สลับปิด–เปิดไมโครโฟนระบบ macOS ใน 1 คลิก", "Toggle macOS system microphone mute in one click")
        case .keepAwake:
            return L10n.t("ป้องกัน Mac พักหน้าจอระหว่างอัดประชุมหรือพรีเซนต์", "Prevent Mac display sleep during meetings or demos")
        }
    }

    var icon: String {
        switch self {
        case .quickDictate: return "waveform.and.mic"
        case .aiPromptDictate: return "sparkles"
        case .promptEnhancerDictate: return "wand.and.sparkles"
        case .voiceEdit: return "wand.and.stars"
        case .copyLastDictation: return "doc.on.clipboard"
        case .recordMeeting: return "waveform.badge.plus"
        case .recordSystemAudio: return "speaker.wave.2.fill"
        case .recordVoiceMemo: return "mic.circle.fill"
        case .importAudio: return "square.and.arrow.down.fill"
        case .recognizeTextOCR: return "text.viewfinder"
        case .captureSlideFull: return "display"
        case .captureSlideWindow: return "macwindow"
        case .captureSlideArea: return "crop"
        case .voiceAssistant: return "cpu.fill"
        case .quickTranslate: return "character.book.closed.fill"
        case .liveVideoTranslate: return "captions.bubble.fill"
        case .copySummaryChat: return "bubble.left.and.bubble.right.fill"
        case .draftFollowUpEmail: return "envelope.fill"
        case .muteMicrophone: return "mic.slash.fill"
        case .keepAwake: return "cup.and.saucer.fill"
        }
    }

    var gradientColors: [Color] {
        switch self {
        case .quickDictate:
            return [Color(nsColor: NSColor(hex: 0x06B6D4)), Color(nsColor: NSColor(hex: 0x2563EB))]
        case .aiPromptDictate:
            return [Color(nsColor: NSColor(hex: 0x8B5CF6)), Color(nsColor: NSColor(hex: 0x4F46E5))]
        case .promptEnhancerDictate:
            return [Color(nsColor: NSColor(hex: 0xEC4899)), Color(nsColor: NSColor(hex: 0x8B5CF6))]
        case .voiceEdit:
            return [Color(nsColor: NSColor(hex: 0xA855F7)), Color(nsColor: NSColor(hex: 0xEC4899))]
        case .copyLastDictation:
            return [Color(nsColor: NSColor(hex: 0x14B8A6)), Color(nsColor: NSColor(hex: 0x0284C7))]
        case .recordMeeting:
            return [Color(nsColor: NSColor(hex: 0xF43F5E)), Color(nsColor: NSColor(hex: 0xE11D48))]
        case .recordSystemAudio:
            return [Color(nsColor: NSColor(hex: 0x6366F1)), Color(nsColor: NSColor(hex: 0x3B82F6))]
        case .recordVoiceMemo:
            return [Color(nsColor: NSColor(hex: 0xEC4899)), Color(nsColor: NSColor(hex: 0xF43F5E))]
        case .importAudio:
            return [Color(nsColor: NSColor(hex: 0xF59E0B)), Color(nsColor: NSColor(hex: 0xEA580C))]
        case .recognizeTextOCR:
            return [Color(nsColor: NSColor(hex: 0x10B981)), Color(nsColor: NSColor(hex: 0x0D9488))]
        case .captureSlideFull:
            return [Color(nsColor: NSColor(hex: 0x0EA5E9)), Color(nsColor: NSColor(hex: 0x2563EB))]
        case .captureSlideWindow:
            return [Color(nsColor: NSColor(hex: 0x3B82F6)), Color(nsColor: NSColor(hex: 0x6366F1))]
        case .captureSlideArea:
            return [Color(nsColor: NSColor(hex: 0x06B6D4)), Color(nsColor: NSColor(hex: 0x0D9488))]
        case .voiceAssistant:
            return [Color(nsColor: NSColor(hex: 0xF97316)), Color(nsColor: NSColor(hex: 0xD97706))]
        case .quickTranslate:
            return [Color(nsColor: NSColor(hex: 0x3B82F6)), Color(nsColor: NSColor(hex: 0x7C3AED))]
        case .liveVideoTranslate:
            return [Color(nsColor: NSColor(hex: 0x0EA5E9)), Color(nsColor: NSColor(hex: 0x6366F1))]
        case .copySummaryChat:
            return [Color(nsColor: NSColor(hex: 0x22C55E)), Color(nsColor: NSColor(hex: 0x059669))]
        case .draftFollowUpEmail:
            return [Color(nsColor: NSColor(hex: 0x0284C7)), Color(nsColor: NSColor(hex: 0x1D4ED8))]
        case .muteMicrophone:
            return [Color(nsColor: NSColor(hex: 0x64748B)), Color(nsColor: NSColor(hex: 0x475569))]
        case .keepAwake:
            return [Color(nsColor: NSColor(hex: 0xD97706)), Color(nsColor: NSColor(hex: 0xB45309))]
        }
    }

    var searchKeywords: String {
        switch self {
        case .quickDictate: return "dictate voice speech type พิมพ์เสียง พูด พิมพ์"
        case .aiPromptDictate: return "ai prompt chatgpt claude cursor antigravity agent สั่ง ai พูดสั่ง"
        case .promptEnhancerDictate: return "prompt enhancer optimizer improve expand rewrite ปรับปรุง ขยาย ช่วยเขียน prompt"
        case .voiceEdit: return "edit selection rewrite command สั่งแก้ข้อความ แก้คำ คลุมข้อความ"
        case .copyLastDictation: return "copy clipboard last dictation คัดลอก ล่าสุด"
        case .recordMeeting: return "record meeting zoom meet teams mic system อัดประชุม บันทึกเสียง ประชุม"
        case .recordSystemAudio: return "system audio youtube webinar record อัดเสียงในเครื่อง เสียงระบบ"
        case .recordVoiceMemo: return "voice memo mic microphone record อัดเสียงไมค์ บันทึกเสียง"
        case .importAudio: return "import audio file m4a mp3 wav transcribe นำเข้าไฟล์เสียง ถอดเทป"
        case .recognizeTextOCR: return "ocr recognize text screen capture openthai typhoon vision อ่านข้อความ หน้าจอ ตัวอักษร"
        case .captureSlideFull: return "capture screen full slide screenshot เก็บสไลด์ ทั้งหน้าจอ แคปจอ"
        case .captureSlideWindow: return "capture window slide screenshot เก็บหน้าต่าง สไลด์"
        case .captureSlideArea: return "capture area crop region slide screenshot ลากครอบ สไลด์"
        case .voiceAssistant: return "assistant agent reminder calendar mail shortcut ผู้ช่วยวิภา สั่งงาน"
        case .quickTranslate: return "translate thai english clipboard แปลภาษา แปลข้อความ อังกฤษ ไทย"
        case .liveVideoTranslate: return "live subtitle video translate dual caption youtube movie japanese korean chinese thai english ซับไตเติล แปลวิดีโอ แปลสด 2 ภาษา ญี่ปุ่น เกาหลี จีน"
        case .copySummaryChat: return "summary line slack chat copy export สรุปประชุม ส่งแชท"
        case .draftFollowUpEmail: return "email mail follow up draft summary ร่างอีเมล ติดตามผล"
        case .muteMicrophone: return "mute mic microphone silence audio ปิดไมค์ เปิดไมค์ ไมโครโฟน"
        case .keepAwake: return "awake caffeinate sleep screen presentation กันจอหลับ ไม่ให้หลับ พรีเซนต์"
        }
    }

    func matches(query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return title.localizedCaseInsensitiveContains(q)
            || subtitle.localizedCaseInsensitiveContains(q)
            || searchKeywords.localizedCaseInsensitiveContains(q)
    }
}
