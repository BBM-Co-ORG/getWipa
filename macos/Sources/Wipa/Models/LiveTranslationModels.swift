import Foundation

// MARK: - Live Real-Time Video & Meeting Translation Models

enum LiveSubtitleASREngine: String, Codable, CaseIterable, Identifiable, Sendable {
    case appleStreaming = "apple_streaming"
    case localWhisper = "local_whisper"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .appleStreaming:
            return L10n.t("Apple สตรีมสด (~1 วิ, สลับภาษาทันที)", "Apple Live Stream (~1s, Instant Switch)")
        case .localWhisper:
            return L10n.t("Local Whisper (แม่นศัพท์เฉพาะ, รองรับ Auto)", "Local Whisper (High Accuracy, Supports Auto)")
        }
    }

    var shortBadge: String {
        switch self {
        case .appleStreaming:
            return L10n.t("สตรีม ~1วิ", "Stream ~1s")
        case .localWhisper:
            return "Whisper"
        }
    }
}

enum LiveTranslationBackend: String, Codable, CaseIterable, Identifiable, Sendable {
    case appleOnDevice = "apple_on_device"
    case aiProvider = "ai_provider"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .appleOnDevice:
            return L10n.t("Apple ออฟไลน์ (ฟรี/เร็ว)", "Apple On-Device (Free/Fast)")
        case .aiProvider:
            return L10n.t("Wipa AI (รองรับทุกภาษา/บริบท)", "Wipa AI (Any Language/Context)")
        }
    }

    var shortBadge: String {
        switch self {
        case .appleOnDevice:
            return L10n.t("Apple ออฟไลน์", "Apple Offline")
        case .aiProvider:
            return "Wipa AI"
        }
    }
}

enum LiveSubtitleSourceLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case english = "en"
    case thai = "th"
    case japanese = "ja"
    case korean = "ko"
    case chinese = "zh"
    case vietnamese = "vi"
    case spanish = "es"
    case french = "fr"
    case german = "de"

    var id: String { rawValue }

    var shortCode: String {
        switch self {
        case .auto: return L10n.t("อัตโนมัติ", "Auto")
        case .english: return "EN"
        case .thai: return "TH"
        case .japanese: return "JA"
        case .korean: return "KO"
        case .chinese: return "ZH"
        case .vietnamese: return "VI"
        case .spanish: return "ES"
        case .french: return "FR"
        case .german: return "DE"
        }
    }

    var displayName: String {
        switch self {
        case .auto: return L10n.t("ตรวจจับอัตโนมัติ (Auto)", "Auto-Detect")
        case .english: return L10n.t("อังกฤษ (English)", "English (EN)")
        case .thai: return L10n.t("ไทย (Thai)", "Thai (TH)")
        case .japanese: return L10n.t("ญี่ปุ่น (日本語)", "Japanese (JA)")
        case .korean: return L10n.t("เกาหลี (한국어)", "Korean (KO)")
        case .chinese: return L10n.t("จีน (中文)", "Chinese (ZH)")
        case .vietnamese: return L10n.t("เวียดนาม (Tiếng Việt)", "Vietnamese (VI)")
        case .spanish: return L10n.t("สเปน (Español)", "Spanish (ES)")
        case .french: return L10n.t("ฝรั่งเศส (Français)", "French (FR)")
        case .german: return L10n.t("เยอรมัน (Deutsch)", "German (DE)")
        }
    }

    /// ISO 639-1 language code passed to Whisper / OpenThai ASR (`"auto"` for automatic detection).
    var whisperLanguageCode: String {
        rawValue
    }

    /// BCP-47 identifier suitable for Apple Speech Recognition & Apple Translation.
    var appleLocaleIdentifier: String? {
        switch self {
        case .auto: return nil
        case .english: return "en-US"
        case .thai: return "th-TH"
        case .japanese: return "ja-JP"
        case .korean: return "ko-KR"
        case .chinese: return "zh-CN"
        case .vietnamese: return "vi-VN"
        case .spanish: return "es-ES"
        case .french: return "fr-FR"
        case .german: return "de-DE"
        }
    }

    var promptLanguageName: String {
        switch self {
        case .auto: return "the detected spoken language"
        case .english: return "English"
        case .thai: return "Thai"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .chinese: return "Chinese"
        case .vietnamese: return "Vietnamese"
        case .spanish: return "Spanish"
        case .french: return "French"
        case .german: return "German"
        }
    }
}

enum LiveSubtitleTargetLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case thai = "th"
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case chinese = "zh"

    var id: String { rawValue }

    var shortCode: String {
        rawValue.uppercased()
    }

    var displayName: String {
        switch self {
        case .thai: return L10n.t("ไทย (Thai)", "Thai (TH)")
        case .english: return L10n.t("อังกฤษ (English)", "English (EN)")
        case .japanese: return L10n.t("ญี่ปุ่น (日本語)", "Japanese (JA)")
        case .korean: return L10n.t("เกาหลี (한국어)", "Korean (KO)")
        case .chinese: return L10n.t("จีน (中文)", "Chinese (ZH)")
        }
    }

    var appleLocaleIdentifier: String {
        switch self {
        case .thai: return "th-TH"
        case .english: return "en-US"
        case .japanese: return "ja-JP"
        case .korean: return "ko-KR"
        case .chinese: return "zh-CN"
        }
    }

    var promptInstruction: String {
        switch self {
        case .thai:
            return "natural, concise Thai subtitles (keep well-known English technical/brand terms where natural)"
        case .english:
            return "natural, concise English subtitles"
        case .japanese:
            return "natural, concise Japanese subtitles"
        case .korean:
            return "natural, concise Korean subtitles"
        case .chinese:
            return "natural, concise Simplified Chinese subtitles"
        }
    }
}

enum LiveTranslationAvailabilityState: Equatable, Sendable {
    case unknown
    case installed
    case downloadRequired
    case unsupported
    case unavailableOS

    var statusLabel: String {
        switch self {
        case .unknown:
            return L10n.t("กำลังตรวจสอบ...", "Checking...")
        case .installed:
            return L10n.t("พร้อมใช้ออฟไลน์", "Offline Ready")
        case .downloadRequired:
            return L10n.t("ต้องดาวน์โหลดแพ็กภาษา", "Download Pack")
        case .unsupported:
            return L10n.t("คู่นี้ไม่รองรับออฟไลน์ (ใช้ AI แทน)", "Pair unsupported offline (using AI)")
        case .unavailableOS:
            return L10n.t("ต้องใช้ macOS 15+ (ใช้ AI แทน)", "Requires macOS 15+ (using AI)")
        }
    }
}

struct LiveSegmentTiming: Codable, Equatable, Sendable {
    var audioCapturedAt: Date
    var asrCompletedAt: Date
    var audioDurationMs: Int
}

struct LiveSubtitleEntry: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var segmentID: UUID
    var timestamp: String
    var speaker: String
    var speakerIndex: Int? = nil
    var originalText: String
    var translatedText: String? = nil
    var isTranslating: Bool = false
    var detectedLanguageCode: String? = nil
    var backendLabel: String? = nil
    var audioCapturedAt: Date? = nil
    var asrCompletedAt: Date? = nil
    var translationCompletedAt: Date? = nil
    var audioDurationMs: Int? = nil

    var asrLatencyMs: Int? {
        guard let cap = audioCapturedAt, let asr = asrCompletedAt else { return nil }
        return max(0, Int((asr.timeIntervalSince(cap) * 1000).rounded()))
    }

    var translationLatencyMs: Int? {
        guard let asr = asrCompletedAt, let tr = translationCompletedAt else { return nil }
        return max(0, Int((tr.timeIntervalSince(asr) * 1000).rounded()))
    }

    var totalLatencyMs: Int? {
        guard let cap = audioCapturedAt, let tr = translationCompletedAt else { return nil }
        return max(0, Int((tr.timeIntervalSince(cap) * 1000).rounded()))
    }

    static func formatClockTime(_ date: Date?) -> String {
        guard let date else { return "--:--:--" }
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let h = comps.hour ?? 0
        let m = comps.minute ?? 0
        let s = comps.second ?? 0
        let tenth = min(9, max(0, (comps.nanosecond ?? 0) / 100_000_000))
        return String(format: "%02d:%02d:%02d.%d", h, m, s, tenth)
    }

    static func formatLatency(_ ms: Int?) -> String {
        guard let ms else { return "--" }
        if ms >= 1000 {
            return String(format: "%.1fs", Double(ms) / 1000.0)
        }
        return "\(ms)ms"
    }
}
