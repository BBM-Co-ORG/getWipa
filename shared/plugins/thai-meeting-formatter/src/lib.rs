//! Example Wipa ABI v1 Sandboxed Wasm Plugin: Thai Executive Brief Formatter.
//! Zero host imports (no filesystem, no network, no env access).

use serde::{Deserialize, Serialize};
use std::alloc::{alloc, Layout};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PluginInput {
    #[serde(default)]
    title: String,
    #[serde(default)]
    overview: String,
    #[serde(default)]
    decisions: Vec<String>,
    #[serde(default)]
    action_items: Vec<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PluginOutput {
    formatted: String,
    decision_count: usize,
    action_count: usize,
}

#[no_mangle]
pub extern "C" fn wipa_alloc(len: i32) -> i32 {
    if len <= 0 {
        return 0;
    }
    let Ok(layout) = Layout::from_size_align(len as usize, 1) else {
        return -1;
    };
    let ptr = unsafe { alloc(layout) };
    if ptr.is_null() {
        -1
    } else {
        ptr as i32
    }
}

#[no_mangle]
pub extern "C" fn wipa_run(ptr: i32, len: i32) -> u64 {
    let input_slice = if ptr > 0 && len > 0 {
        unsafe { std::slice::from_raw_parts(ptr as *const u8, len as usize) }
    } else {
        b"{}"
    };

    let input: PluginInput = serde_json::from_slice(input_slice).unwrap_or(PluginInput {
        title: "การประชุม".to_string(),
        overview: String::new(),
        decisions: Vec::new(),
        action_items: Vec::new(),
    });

    let mut lines = Vec::new();
    let title = if input.title.trim().is_empty() {
        "สรุปการประชุม"
    } else {
        input.title.trim()
    };
    lines.push(format!("📋 สรุปผู้บริหาร: {title}"));
    if !input.overview.trim().is_empty() {
        lines.push(format!("ภาพรวม: {}", input.overview.trim()));
    }
    if !input.decisions.is_empty() {
        lines.push(format!("\n✅ มติสำคัญ ({} ข้อ):", input.decisions.len()));
        for (i, d) in input.decisions.iter().enumerate() {
            lines.push(format!("  {}. {}", i + 1, d.trim()));
        }
    }
    if !input.action_items.is_empty() {
        lines.push(format!("\n📌 สิ่งที่ต้องทำต่อ ({} รายการ):", input.action_items.len()));
        for item in &input.action_items {
            lines.push(format!("  - [ ] {}", item.trim()));
        }
    }

    let output = PluginOutput {
        formatted: lines.join("\n"),
        decision_count: input.decisions.len(),
        action_count: input.action_items.len(),
    };
    let out_bytes = serde_json::to_vec(&output).unwrap_or_else(|_| b"{}".to_vec());
    let out_len = out_bytes.len() as u64;
    let out_ptr = Box::into_raw(out_bytes.into_boxed_slice()) as *const u8 as usize as u64;
    (out_ptr << 32) | (out_len & 0xFFFF_FFFF)
}
