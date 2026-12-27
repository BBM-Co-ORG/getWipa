//! Pure silence-hallucination detection shared across platforms.
//!
//! Catches classic Whisper hallucinations produced on faint background noise or silence
//! (e.g. `"..."`, `"so"`, `"thank you"`, or the same phrase looped 3+ times).

use std::collections::HashSet;

const SILENCE_HALLUCINATION_TOKENS: &[&str] = &[
    "so",
    "you",
    "thank you",
    "thanks",
    "thanks for watching",
    "thank you for watching",
    "okay",
    "ok",
    "hmm",
    "hm",
    "uh",
    "um",
    "ah",
    "oh",
    "yeah",
    "yes",
    "bye",
    "bye bye",
    "subtitles by",
    "amara.org",
    "ครับ",
    "ค่ะ",
    "อืม",
    "เอ่อ",
];

fn is_trim_punct_or_symbol(c: char) -> bool {
    c.is_whitespace()
        || c.is_ascii_punctuation()
        || matches!(
            c,
            '…' | '—' | '–' | '•' | '·' | '、' | '。' | '！' | '？' | '「' | '」' | '『' | '』'
                | '（' | '）' | '♪' | '♫' | '★' | '☆' | 'ฯ' | 'ๆ'
        )
}

/// Returns `true` if `text` is empty, punctuation-only, a known Whisper silence token,
/// or a repetitive phrase loop (3+ repeats across 6+ tokens).
pub fn is_likely_silence_hallucination(text: &str) -> bool {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return true;
    }

    let stripped = trimmed
        .trim_matches(is_trim_punct_or_symbol)
        .to_lowercase();
    if stripped.is_empty() {
        return true;
    }

    if SILENCE_HALLUCINATION_TOKENS.contains(&stripped.as_str()) {
        return true;
    }

    // Detect repetitive phrase loops (e.g. Japanese/Thai/English phrase repeated 3+ times)
    if stripped.chars().count() >= 24 {
        let parts: Vec<&str> = stripped
            .split(|c| matches!(c, ' ' | ',' | '.' | '、' | '。' | '!' | '?'))
            .filter(|part| part.chars().count() >= 2)
            .collect();
        if parts.len() >= 6 {
            let unique: HashSet<&str> = parts.iter().copied().collect();
            if (unique.len() as f64) / (parts.len() as f64) <= 0.50 {
                return true;
            }
        }
    }

    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_classic_whisper_silence_hallucinations() {
        assert!(is_likely_silence_hallucination(""));
        assert!(is_likely_silence_hallucination("... ... ..."));
        assert!(is_likely_silence_hallucination("so"));
        assert!(is_likely_silence_hallucination("Thank you."));
        assert!(is_likely_silence_hallucination("ครับ"));
        assert!(is_likely_silence_hallucination(
            "このように、私は、私のお気に入りのために、私は、私のお気に入りのために、私は、私のお気に入りのために"
        ));
        assert!(!is_likely_silence_hallucination(
            "We should ship the new onboarding flow next Tuesday."
        ));
    }
}
