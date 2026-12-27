//! Wipa Cross-Platform Core (`wipa-core`)
//!
//! Pure, OS-independent Rust business logic shared across:
//! - Native clients (macOS, iOS, Android, Windows) via `wipa-core-ffi`
//! - Web clients (Desktop & Mobile browsers) via `wipa-core-wasm`

pub mod dictation;
pub mod export;
pub mod pricing;
pub mod silence_guard;
pub mod slide_dedup;
pub mod usage;

pub const CORE_VERSION: &str = env!("CARGO_PKG_VERSION");
