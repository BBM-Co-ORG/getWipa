//! WebAssembly (`wasm-bindgen`) bindings for `wipa-core`.
//! Powers Wipa Web (Desktop & Mobile browsers) with identical logic to Native clients.

use wasm_bindgen::prelude::*;
use wipa_core::{
    dictation::{
        apply_dictionary, can_fast_local_polish, clean_dictation_locally, detect_voice_auto_submit,
        expand_snippet, DictationStyle, DictionaryEntry, VoiceSnippet,
    },
    export::{format_meeting_chat, format_meeting_markdown, MeetingExportInput},
    pricing::{AIBillingMode, PricingCatalog, EMBEDDED_PRICING_JSON},
    slide_dedup::{compute_dhash_64, hamming_distance, is_duplicate_slide, AutoSlideSensitivity},
    usage::{aggregate, build_csv, estimate_tokens, AIUsageEvent},
    CORE_VERSION,
};

#[wasm_bindgen]
pub fn core_version() -> String {
    CORE_VERSION.to_string()
}

#[wasm_bindgen]
pub fn embedded_pricing_json() -> String {
    EMBEDDED_PRICING_JSON.to_string()
}

#[wasm_bindgen]
#[allow(clippy::too_many_arguments)]
pub fn calculate_cost_json(
    provider: &str,
    model: &str,
    billing_mode: &str,
    input_tokens: u64,
    output_tokens: u64,
    cached_input_tokens: u64,
    audio_seconds: f64,
    image_count: u64,
) -> Result<String, JsValue> {
    let catalog = PricingCatalog::embedded()
        .map_err(|e| JsValue::from_str(&format!("pricing parse error: {e}")))?;
    let mode: AIBillingMode = serde_json::from_str(&format!("\"{}\"", billing_mode))
        .unwrap_or_else(|_| AIBillingMode::infer(provider));
    let calc = catalog.calculate_cost_and_savings(
        provider,
        model,
        mode,
        input_tokens,
        output_tokens,
        cached_input_tokens,
        audio_seconds,
        image_count,
    );
    serde_json::to_string(&calc).map_err(|e| JsValue::from_str(&e.to_string()))
}

#[wasm_bindgen]
pub fn aggregate_usage_json(events_json: &str) -> Result<String, JsValue> {
    let events: Vec<AIUsageEvent> = serde_json::from_str(events_json)
        .map_err(|e| JsValue::from_str(&format!("invalid events JSON: {e}")))?;
    let summary = aggregate(&events);
    serde_json::to_string(&summary).map_err(|e| JsValue::from_str(&e.to_string()))
}

#[wasm_bindgen]
pub fn export_usage_csv(events_json: &str) -> Result<String, JsValue> {
    let events: Vec<AIUsageEvent> = serde_json::from_str(events_json)
        .map_err(|e| JsValue::from_str(&format!("invalid events JSON: {e}")))?;
    Ok(build_csv(&events))
}

#[wasm_bindgen]
pub fn estimate_token_count(text: &str) -> u64 {
    estimate_tokens(text)
}

#[wasm_bindgen]
pub fn can_fast_polish(raw_text: &str, style: &str) -> bool {
    let parsed: DictationStyle =
        serde_json::from_str(&format!("\"{}\"", style)).unwrap_or(DictationStyle::Natural);
    can_fast_local_polish(raw_text, parsed)
}

#[wasm_bindgen]
pub fn clean_dictation(raw_text: &str, style: &str) -> String {
    let parsed: DictationStyle =
        serde_json::from_str(&format!("\"{}\"", style)).unwrap_or(DictationStyle::Natural);
    clean_dictation_locally(raw_text, parsed)
}

#[wasm_bindgen]
pub fn detect_auto_submit_json(text: &str) -> Result<String, JsValue> {
    let res = detect_voice_auto_submit(text);
    serde_json::to_string(&res).map_err(|e| JsValue::from_str(&e.to_string()))
}

#[wasm_bindgen]
pub fn apply_dictionary_json(text: &str, entries_json: &str) -> Result<String, JsValue> {
    let entries: Vec<DictionaryEntry> = serde_json::from_str(entries_json)
        .map_err(|e| JsValue::from_str(&format!("invalid dictionary JSON: {e}")))?;
    Ok(apply_dictionary(text, &entries))
}

#[wasm_bindgen]
pub fn expand_snippet_json(
    raw_text: &str,
    snippets_json: &str,
    date_str: &str,
    time_str: &str,
    weekday_str: &str,
    iso_date_str: &str,
) -> Result<Option<String>, JsValue> {
    let snippets: Vec<VoiceSnippet> = serde_json::from_str(snippets_json)
        .map_err(|e| JsValue::from_str(&format!("invalid snippets JSON: {e}")))?;
    Ok(expand_snippet(
        raw_text,
        &snippets,
        date_str,
        time_str,
        weekday_str,
        iso_date_str,
    ))
}

#[wasm_bindgen]
pub fn compute_slide_dhash(luma_9x8: &[u8]) -> Option<u64> {
    compute_dhash_64(luma_9x8)
}

#[wasm_bindgen]
pub fn slide_hamming_distance(a: u64, b: u64) -> u32 {
    hamming_distance(a, b)
}

#[wasm_bindgen]
pub fn is_slide_duplicate(a: u64, b: u64, sensitivity: &str) -> bool {
    let sens: AutoSlideSensitivity = serde_json::from_str(&format!("\"{}\"", sensitivity))
        .unwrap_or(AutoSlideSensitivity::Balanced);
    is_duplicate_slide(a, b, sens)
}

#[wasm_bindgen]
pub fn format_meeting_markdown_json(input_json: &str) -> Result<String, JsValue> {
    let input: MeetingExportInput = serde_json::from_str(input_json)
        .map_err(|e| JsValue::from_str(&format!("invalid meeting export JSON: {e}")))?;
    Ok(format_meeting_markdown(&input))
}

#[wasm_bindgen]
pub fn format_meeting_chat_json(input_json: &str) -> Result<String, JsValue> {
    let input: MeetingExportInput = serde_json::from_str(input_json)
        .map_err(|e| JsValue::from_str(&format!("invalid meeting export JSON: {e}")))?;
    Ok(format_meeting_chat(&input))
}
