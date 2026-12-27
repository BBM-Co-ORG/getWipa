//! Native C-ABI FFI bridge for `wipa-core`.
//! Callable from Swift (macOS/iOS), Kotlin/JNI (Android), and C#/C++ (Windows).
//!
//! Memory contract: Every non-null `*mut c_char` returned by `wipa_*` functions
//! MUST be freed by calling `wipa_free_string(ptr)`.

use serde::Deserialize;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use wipa_core::{
    dictation::{
        can_fast_local_polish, clean_dictation_locally, detect_voice_auto_submit, DictationStyle,
    },
    export::{format_meeting_chat, format_meeting_markdown, MeetingExportInput},
    pricing::{AIBillingMode, PricingCatalog},
    silence_guard::is_likely_silence_hallucination,
    slide_dedup::compute_dhash_64,
    usage::{aggregate, AIUsageEvent},
    CORE_VERSION,
};

fn ptr_to_str<'a>(ptr: *const c_char) -> Option<&'a str> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }.to_str().ok()
}

fn string_to_ptr(s: String) -> *mut c_char {
    CString::new(s)
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn wipa_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

#[no_mangle]
pub extern "C" fn wipa_core_version() -> *mut c_char {
    string_to_ptr(CORE_VERSION.to_string())
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct CostRequest {
    provider: String,
    model: String,
    billing_mode: Option<AIBillingMode>,
    #[serde(default)]
    input_tokens: u64,
    #[serde(default)]
    output_tokens: u64,
    #[serde(default)]
    cached_input_tokens: u64,
    #[serde(default)]
    audio_seconds: f64,
    #[serde(default)]
    image_count: u64,
}

#[no_mangle]
pub extern "C" fn wipa_calculate_cost_json(request_json: *const c_char) -> *mut c_char {
    let Some(raw) = ptr_to_str(request_json) else {
        return std::ptr::null_mut();
    };
    let Ok(req) = serde_json::from_str::<CostRequest>(raw) else {
        return std::ptr::null_mut();
    };
    let Ok(catalog) = PricingCatalog::embedded() else {
        return std::ptr::null_mut();
    };
    let mode = req
        .billing_mode
        .unwrap_or_else(|| AIBillingMode::infer(&req.provider));
    let calc = catalog.calculate_cost_and_savings(
        &req.provider,
        &req.model,
        mode,
        req.input_tokens,
        req.output_tokens,
        req.cached_input_tokens,
        req.audio_seconds,
        req.image_count,
    );
    serde_json::to_string(&calc)
        .map(string_to_ptr)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn wipa_aggregate_usage_json(events_json: *const c_char) -> *mut c_char {
    let Some(raw) = ptr_to_str(events_json) else {
        return std::ptr::null_mut();
    };
    let Ok(events) = serde_json::from_str::<Vec<AIUsageEvent>>(raw) else {
        return std::ptr::null_mut();
    };
    let summary = aggregate(&events);
    serde_json::to_string(&summary)
        .map(string_to_ptr)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn wipa_can_fast_local_polish(
    raw_text: *const c_char,
    style_str: *const c_char,
) -> bool {
    let Some(text) = ptr_to_str(raw_text) else {
        return false;
    };
    let style_raw = ptr_to_str(style_str).unwrap_or("natural");
    let style: DictationStyle =
        serde_json::from_str(&format!("\"{}\"", style_raw)).unwrap_or(DictationStyle::Natural);
    can_fast_local_polish(text, style)
}

#[no_mangle]
pub extern "C" fn wipa_clean_dictation_locally(
    raw_text: *const c_char,
    style_str: *const c_char,
) -> *mut c_char {
    let Some(text) = ptr_to_str(raw_text) else {
        return std::ptr::null_mut();
    };
    let style_raw = ptr_to_str(style_str).unwrap_or("natural");
    let style: DictationStyle =
        serde_json::from_str(&format!("\"{}\"", style_raw)).unwrap_or(DictationStyle::Natural);
    string_to_ptr(clean_dictation_locally(text, style))
}

#[no_mangle]
pub extern "C" fn wipa_detect_auto_submit_json(text: *const c_char) -> *mut c_char {
    let Some(raw) = ptr_to_str(text) else {
        return std::ptr::null_mut();
    };
    let res = detect_voice_auto_submit(raw);
    serde_json::to_string(&res)
        .map(string_to_ptr)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn wipa_compute_dhash_64(luma_ptr: *const u8, len: usize) -> u64 {
    if luma_ptr.is_null() || len < 72 {
        return 0;
    }
    let slice = unsafe { std::slice::from_raw_parts(luma_ptr, len) };
    compute_dhash_64(slice).unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn wipa_is_likely_silence_hallucination(text: *const c_char) -> bool {
    let Some(raw) = ptr_to_str(text) else {
        return true;
    };
    is_likely_silence_hallucination(raw)
}

#[no_mangle]
pub extern "C" fn wipa_format_meeting_markdown_json(input_json: *const c_char) -> *mut c_char {
    let Some(raw) = ptr_to_str(input_json) else {
        return std::ptr::null_mut();
    };
    let Ok(input) = serde_json::from_str::<MeetingExportInput>(raw) else {
        return std::ptr::null_mut();
    };
    string_to_ptr(format_meeting_markdown(&input))
}

#[no_mangle]
pub extern "C" fn wipa_format_meeting_chat_json(input_json: *const c_char) -> *mut c_char {
    let Some(raw) = ptr_to_str(input_json) else {
        return std::ptr::null_mut();
    };
    let Ok(input) = serde_json::from_str::<MeetingExportInput>(raw) else {
        return std::ptr::null_mut();
    };
    string_to_ptr(format_meeting_chat(&input))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ffi_cost_and_dictation_round_trip() {
        let req = CString::new(
            r#"{"provider":"gemini","model":"gemini-2.5-flash","inputTokens":1000000,"outputTokens":100000}"#,
        )
        .unwrap();
        let out_ptr = wipa_calculate_cost_json(req.as_ptr());
        assert!(!out_ptr.is_null());
        let out = unsafe { CStr::from_ptr(out_ptr) }.to_str().unwrap().to_string();
        wipa_free_string(out_ptr);
        assert!(out.contains("costUsd"));

        let text = CString::new("ทำเลย").unwrap();
        let style = CString::new("ai_prompt").unwrap();
        assert!(wipa_can_fast_local_polish(text.as_ptr(), style.as_ptr()));
    }
}
