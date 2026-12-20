use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DictationStyle {
    AutoContext,
    AiPrompt,
    PromptEnhancer,
    Natural,
    Formal,
    Casual,
    Bullets,
    Technical,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DictionaryEntry {
    pub spoken_term: String,
    pub replacement: String,
    #[serde(default = "default_true")]
    pub is_enabled: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VoiceSnippet {
    pub trigger_phrase: String,
    pub expansion: String,
    #[serde(default = "default_true")]
    pub is_enabled: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AutoSubmitResult {
    pub cleaned_text: String,
    pub should_submit: bool,
}

fn default_true() -> bool {
    true
}

const BACKTRACK_CUES: &[&str] = &[
    "เอ้ย",
    "ไม่ใช่",
    "เอาใหม่",
    "เปลี่ยนเป็น",
    "ขอแก้เป็น",
    "แก้เป็น",
    "ไม่เอา",
    "wait no",
    "actually make it",
    "scratch that",
    "i mean",
];

const FILLER_PREFIXES: &[&str] = &[
    "เอ่อ ",
    "อ่า ",
    "อืม ",
    "คือว่า ",
    "แบบว่า ",
    "um ",
    "uh ",
    "like ",
];

const AUTO_SUBMIT_SUFFIXES: &[&str] = &[
    "ส่งเลย",
    "ส่งข้อความเลย",
    "กดส่งเลย",
    "send it",
    "submit now",
];

/// Mirrors macOS `AIService.canFastLocalPolish(rawText:style:)`.
/// Returns true when short, single-script text without backtrack cues can bypass cloud LLM polish.
pub fn can_fast_local_polish(raw_text: &str, style: DictationStyle) -> bool {
    if !matches!(
        style,
        DictationStyle::Natural | DictationStyle::Casual | DictationStyle::AutoContext | DictationStyle::AiPrompt
    ) {
        return false;
    }
    let trimmed = raw_text.trim();
    let char_count = trimmed.chars().count();
    if char_count == 0 || char_count >= 75 {
        return false;
    }

    let lower = trimmed.to_lowercase();
    if BACKTRACK_CUES.iter().any(|cue| lower.contains(cue)) {
        return false;
    }

    let has_thai = trimmed.chars().any(|c| ('\u{0E00}'..='\u{0E7F}').contains(&c));
    let has_latin = trimmed.chars().any(|c| c.is_ascii_alphabetic());
    if has_thai && has_latin {
        return false;
    }

    true
}

/// Deterministic local cleanup: trims fillers, resolves simple trailing backtrack cues, and collapses whitespace.
pub fn clean_dictation_locally(raw_text: &str, _style: DictationStyle) -> String {
    let mut text = raw_text.trim().to_string();

    for cue in &["เปลี่ยนเป็น", "ขอแก้เป็น", "แก้เป็น", "เอาใหม่", "scratch that"] {
        if let Some(idx) = text.to_lowercase().rfind(cue) {
            let after = text[idx + cue.len()..].trim();
            if !after.is_empty() {
                text = after.to_string();
                break;
            }
        }
    }

    let mut changed = true;
    while changed {
        changed = false;
        let lower = text.to_lowercase();
        for prefix in FILLER_PREFIXES {
            if lower.starts_with(prefix) {
                text = text[prefix.len()..].trim_start().to_string();
                changed = true;
                break;
            }
        }
    }

    text.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Case-insensitive dictionary replacement.
pub fn apply_dictionary(text: &str, entries: &[DictionaryEntry]) -> String {
    let mut result = text.to_string();
    for entry in entries {
        if !entry.is_enabled || entry.spoken_term.is_empty() {
            continue;
        }
        result = replace_case_insensitive(&result, &entry.spoken_term, &entry.replacement);
    }
    result
}

/// Expands matching voice snippet and substitutes `{{date}}`, `{{time}}`, `{{weekday}}`, `{{iso_date}}`.
pub fn expand_snippet(
    raw_text: &str,
    snippets: &[VoiceSnippet],
    date_str: &str,
    time_str: &str,
    weekday_str: &str,
    iso_date_str: &str,
) -> Option<String> {
    let normalized = raw_text.trim().to_lowercase();
    let matched = snippets.iter().find(|s| {
        s.is_enabled
            && !s.trigger_phrase.trim().is_empty()
            && s.trigger_phrase.trim().to_lowercase() == normalized
    })?;

    let expanded = matched
        .expansion
        .replace("{{date}}", date_str)
        .replace("{{time}}", time_str)
        .replace("{{weekday}}", weekday_str)
        .replace("{{iso_date}}", iso_date_str);
    Some(expanded)
}

/// Detects trailing voice auto-submit cue (e.g., "ส่งเลย" / "send it") and strips it cleanly.
pub fn detect_voice_auto_submit(text: &str) -> AutoSubmitResult {
    let trimmed = text.trim();
    let lower = trimmed.to_lowercase();
    for suffix in AUTO_SUBMIT_SUFFIXES {
        if lower.ends_with(suffix) {
            let cut = trimmed.len().saturating_sub(suffix.len());
            let cleaned = trimmed[..cut]
                .trim_end_matches(|c: char| c.is_whitespace() || matches!(c, ',' | '.' | '!' | '。'))
                .trim()
                .to_string();
            return AutoSubmitResult {
                cleaned_text: cleaned,
                should_submit: true,
            };
        }
    }
    AutoSubmitResult {
        cleaned_text: trimmed.to_string(),
        should_submit: false,
    }
}

fn replace_case_insensitive(haystack: &str, needle: &str, replacement: &str) -> String {
    let lower_haystack = haystack.to_lowercase();
    let lower_needle = needle.to_lowercase();
    if lower_needle.is_empty() {
        return haystack.to_string();
    }
    // Safe fallback when Unicode case folding changes byte lengths
    if lower_haystack.len() != haystack.len() {
        return haystack.replace(needle, replacement);
    }
    let mut out = String::with_capacity(haystack.len());
    let mut last = 0;
    for (idx, _) in lower_haystack.match_indices(&lower_needle) {
        out.push_str(&haystack[last..idx]);
        out.push_str(replacement);
        last = idx + lower_needle.len();
    }
    out.push_str(&haystack[last..]);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fast_local_polish_matches_swift_rules() {
        assert!(can_fast_local_polish("ลองแบบสั้น ๆ", DictationStyle::Natural));
        assert!(can_fast_local_polish("ทำเลย", DictationStyle::AiPrompt));
        assert!(!can_fast_local_polish("ช่วยเขียน prompt สรุปข่าว", DictationStyle::PromptEnhancer));
        assert!(!can_fast_local_polish("เอ้ย ไม่ใช่ เปลี่ยนเป็นพรุ่งนี้", DictationStyle::Natural));
        assert!(!can_fast_local_polish("แค้นอยู่ speak ไทย", DictationStyle::Natural));
        assert!(!can_fast_local_polish("สวัสดีครับ", DictationStyle::Formal));
        assert!(!can_fast_local_polish(&"ก".repeat(80), DictationStyle::Natural));
    }

    #[test]
    fn backtrack_snippet_dictionary_and_auto_submit() {
        assert_eq!(
            clean_dictation_locally("เอ่อ เจอกันวันนี้ เปลี่ยนเป็น พรุ่งนี้บ่ายสอง", DictationStyle::Natural),
            "พรุ่งนี้บ่ายสอง"
        );

        let dict = vec![DictionaryEntry {
            spoken_term: "วิภา".into(),
            replacement: "Wipa".into(),
            is_enabled: true,
        }];
        assert_eq!(apply_dictionary("เปิดแอป วิภา หน่อย", &dict), "เปิดแอป Wipa หน่อย");

        let snippets = vec![VoiceSnippet {
            trigger_phrase: "วันที่วันนี้".into(),
            expansion: "{{weekday}} {{date}} ({{iso_date}}) {{time}}".into(),
            is_enabled: true,
        }];
        assert_eq!(
            expand_snippet("วันที่วันนี้", &snippets, "19 ธ.ค.", "11:00", "เสาร์", "2026-12-19"),
            Some("เสาร์ 19 ธ.ค. (2026-12-19) 11:00".into())
        );

        let submit = detect_voice_auto_submit("สรุปประชุมนี้ให้หน่อย ส่งเลย");
        assert!(submit.should_submit);
        assert_eq!(submit.cleaned_text, "สรุปประชุมนี้ให้หน่อย");
    }
}
