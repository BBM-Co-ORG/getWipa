//! Wipa Sandboxed Wasm Plugin Runtime (`wipa-plugin-host`, ABI v1).
//!
//! Runs untrusted `.wasm` plugins inside a pure-Rust `wasmi` sandbox with:
//! - Strict fuel metering (prevents infinite loops / CPU DoS)
//! - Bounded linear memory (64 KiB pages cap via `StoreLimits`)
//! - Zero filesystem / network / environment host imports by default

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::time::Instant;
use wasmi::{Config, Engine, Linker, Module, Store, StoreLimits, StoreLimitsBuilder};

pub const PLUGIN_ABI_VERSION: u32 = 1;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PluginKind {
    TextTransform,
    MeetingExporter,
    AssistantTool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginCapabilities {
    #[serde(default = "default_max_fuel")]
    pub max_fuel: u64,
    #[serde(default = "default_max_memory_pages")]
    pub max_memory_pages: u32,
    #[serde(default)]
    pub allowed_hosts: Vec<String>,
}

fn default_max_fuel() -> u64 {
    5_000_000
}

fn default_max_memory_pages() -> u32 {
    32 // 2 MiB
}

impl Default for PluginCapabilities {
    fn default() -> Self {
        Self {
            max_fuel: default_max_fuel(),
            max_memory_pages: default_max_memory_pages(),
            allowed_hosts: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginManifest {
    pub id: String,
    pub name: String,
    pub version: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub author: String,
    pub abi_version: u32,
    pub kind: PluginKind,
    pub entry: String,
    #[serde(default)]
    pub capabilities: PluginCapabilities,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiscoveredPlugin {
    pub manifest: PluginManifest,
    pub directory: String,
    pub wasm_path: String,
    pub wasm_exists: bool,
    pub wasm_size_bytes: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginExecutionResult {
    pub ok: bool,
    pub output_json: Option<String>,
    pub error: Option<String>,
    pub fuel_consumed: u64,
    pub elapsed_ms: u64,
}

struct SandboxState {
    limits: StoreLimits,
}

pub struct WipaPluginHost;

impl WipaPluginHost {
    /// Discovers plugins in `plugins_root` (each subdirectory containing `manifest.json`).
    pub fn discover_plugins(plugins_root: &Path) -> Vec<DiscoveredPlugin> {
        let Ok(entries) = std::fs::read_dir(plugins_root) else {
            return Vec::new();
        };
        let mut discovered = Vec::new();
        for entry in entries.flatten() {
            let dir = entry.path();
            if !dir.is_dir() {
                continue;
            }
            let manifest_path = dir.join("manifest.json");
            if !manifest_path.is_file() {
                continue;
            }
            let Ok(raw) = std::fs::read_to_string(&manifest_path) else {
                continue;
            };
            let Ok(manifest) = serde_json::from_str::<PluginManifest>(&raw) else {
                continue;
            };
            if manifest.abi_version != PLUGIN_ABI_VERSION {
                continue;
            }
            let wasm_path = dir.join(&manifest.entry);
            let meta = std::fs::metadata(&wasm_path).ok();
            discovered.push(DiscoveredPlugin {
                manifest,
                directory: dir.to_string_lossy().to_string(),
                wasm_path: wasm_path.to_string_lossy().to_string(),
                wasm_exists: meta.as_ref().map(|m| m.is_file()).unwrap_or(false),
                wasm_size_bytes: meta.map(|m| m.len()).unwrap_or(0),
            });
        }
        discovered.sort_by(|a, b| a.manifest.id.cmp(&b.manifest.id));
        discovered
    }

    /// Loads `manifest.json` + its `.wasm` entry from `plugin_dir` and executes it on `input_json`.
    pub fn run_plugin_dir(plugin_dir: &Path, input_json: &str) -> PluginExecutionResult {
        let start = Instant::now();
        let manifest_path = plugin_dir.join("manifest.json");
        let raw_manifest = match std::fs::read_to_string(&manifest_path) {
            Ok(s) => s,
            Err(e) => {
                return Self::err_result(
                    format!("Failed to read manifest.json: {e}"),
                    0,
                    start.elapsed().as_millis() as u64,
                )
            }
        };
        let manifest: PluginManifest = match serde_json::from_str(&raw_manifest) {
            Ok(m) => m,
            Err(e) => {
                return Self::err_result(
                    format!("Invalid manifest.json: {e}"),
                    0,
                    start.elapsed().as_millis() as u64,
                )
            }
        };
        if manifest.abi_version != PLUGIN_ABI_VERSION {
            return Self::err_result(
                format!(
                    "Unsupported plugin ABI version {} (expected {})",
                    manifest.abi_version, PLUGIN_ABI_VERSION
                ),
                0,
                start.elapsed().as_millis() as u64,
            );
        }

        let wasm_path: PathBuf = plugin_dir.join(&manifest.entry);
        let wasm_bytes = match std::fs::read(&wasm_path) {
            Ok(b) => b,
            Err(e) => {
                return Self::err_result(
                    format!("Failed to read Wasm binary '{}': {e}", manifest.entry),
                    0,
                    start.elapsed().as_millis() as u64,
                )
            }
        };

        Self::run_bytes(&wasm_bytes, input_json, &manifest.capabilities)
    }

    /// Executes raw `.wasm` bytes inside a fuel-metered, memory-capped `wasmi` sandbox.
    pub fn run_bytes(
        wasm_bytes: &[u8],
        input_json: &str,
        capabilities: &PluginCapabilities,
    ) -> PluginExecutionResult {
        let start = Instant::now();
        let max_fuel = capabilities.max_fuel.clamp(10_000, 500_000_000);
        let max_mem_bytes = (capabilities.max_memory_pages.clamp(1, 256) as usize) * 65_536;

        let mut config = Config::default();
        config.consume_fuel(true);
        let engine = Engine::new(&config);

        let module = match Module::new(&engine, wasm_bytes) {
            Ok(m) => m,
            Err(e) => {
                return Self::err_result(
                    format!("Invalid Wasm module: {e}"),
                    0,
                    start.elapsed().as_millis() as u64,
                )
            }
        };

        let limits = StoreLimitsBuilder::new()
            .memory_size(max_mem_bytes)
            .instances(2)
            .memories(1)
            .build();

        let mut store = Store::new(&engine, SandboxState { limits });
        store.limiter(|state| &mut state.limits);
        if let Err(e) = store.set_fuel(max_fuel) {
            return Self::err_result(
                format!("Failed to set sandbox fuel: {e}"),
                0,
                start.elapsed().as_millis() as u64,
            );
        }

        // Strict zero-import sandbox: plugins cannot access filesystem, env, or sockets.
        let linker = Linker::<SandboxState>::new(&engine);
        let instance = match linker
            .instantiate(&mut store, &module)
            .and_then(|pre| pre.start(&mut store))
        {
            Ok(inst) => inst,
            Err(e) => {
                let consumed = max_fuel.saturating_sub(store.get_fuel().unwrap_or(0));
                return Self::err_result(
                    format!("Sandbox instantiation failed: {e}"),
                    consumed,
                    start.elapsed().as_millis() as u64,
                );
            }
        };

        let Some(memory) = instance.get_memory(&store, "memory") else {
            return Self::err_result(
                "Plugin does not export 'memory'".to_string(),
                0,
                start.elapsed().as_millis() as u64,
            );
        };

        let alloc_fn = match instance.get_typed_func::<i32, i32>(&store, "wipa_alloc") {
            Ok(f) => f,
            Err(e) => {
                return Self::err_result(
                    format!("Plugin missing export 'wipa_alloc(i32) -> i32': {e}"),
                    0,
                    start.elapsed().as_millis() as u64,
                )
            }
        };

        let run_fn = match instance.get_typed_func::<(i32, i32), u64>(&store, "wipa_run") {
            Ok(f) => f,
            Err(e) => {
                return Self::err_result(
                    format!("Plugin missing export 'wipa_run(i32, i32) -> u64': {e}"),
                    0,
                    start.elapsed().as_millis() as u64,
                )
            }
        };

        let input_bytes = input_json.as_bytes();
        let in_len = input_bytes.len() as i32;
        let in_ptr = match alloc_fn.call(&mut store, in_len) {
            Ok(p) if p >= 0 => p,
            Ok(p) => {
                let consumed = max_fuel.saturating_sub(store.get_fuel().unwrap_or(0));
                return Self::err_result(
                    format!("Plugin wipa_alloc returned negative pointer: {p}"),
                    consumed,
                    start.elapsed().as_millis() as u64,
                );
            }
            Err(e) => {
                let consumed = max_fuel.saturating_sub(store.get_fuel().unwrap_or(0));
                return Self::err_result(
                    format!("Plugin wipa_alloc trapped: {e}"),
                    consumed,
                    start.elapsed().as_millis() as u64,
                );
            }
        };

        if let Err(e) = memory.write(&mut store, in_ptr as usize, input_bytes) {
            let consumed = max_fuel.saturating_sub(store.get_fuel().unwrap_or(0));
            return Self::err_result(
                format!("Failed to write input into plugin memory: {e}"),
                consumed,
                start.elapsed().as_millis() as u64,
            );
        }

        let packed = match run_fn.call(&mut store, (in_ptr, in_len)) {
            Ok(v) => v,
            Err(e) => {
                let consumed = max_fuel.saturating_sub(store.get_fuel().unwrap_or(0));
                return Self::err_result(
                    format!("Plugin execution trapped: {e}"),
                    consumed,
                    start.elapsed().as_millis() as u64,
                );
            }
        };

        let out_ptr = (packed >> 32) as usize;
        let out_len = (packed & 0xFFFF_FFFF) as usize;
        let consumed = max_fuel.saturating_sub(store.get_fuel().unwrap_or(0));

        if out_len > max_mem_bytes {
            return Self::err_result(
                format!("Plugin output length {out_len} exceeds sandbox memory limit"),
                consumed,
                start.elapsed().as_millis() as u64,
            );
        }

        let mut out_buf = vec![0u8; out_len];
        if let Err(e) = memory.read(&store, out_ptr, &mut out_buf) {
            return Self::err_result(
                format!("Failed to read output from plugin memory: {e}"),
                consumed,
                start.elapsed().as_millis() as u64,
            );
        }

        match String::from_utf8(out_buf) {
            Ok(out_str) => PluginExecutionResult {
                ok: true,
                output_json: Some(out_str),
                error: None,
                fuel_consumed: consumed,
                elapsed_ms: start.elapsed().as_millis() as u64,
            },
            Err(e) => Self::err_result(
                format!("Plugin output is not valid UTF-8: {e}"),
                consumed,
                start.elapsed().as_millis() as u64,
            ),
        }
    }

    fn err_result(msg: String, fuel_consumed: u64, elapsed_ms: u64) -> PluginExecutionResult {
        PluginExecutionResult {
            ok: false,
            output_json: None,
            error: Some(msg),
            fuel_consumed,
            elapsed_ms,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sandbox_stops_infinite_loop_via_fuel_limit() {
        // Minimal valid Wasm module (WAT compiled to bytes):
        // (module
        //   (memory (export "memory") 1)
        //   (func (export "wipa_alloc") (param i32) (result i32) i32.const 0)
        //   (func (export "wipa_run") (param i32 i32) (result i64)
        //     (loop $l (br $l))
        //     i64.const 0))
        let infinite_loop_wasm: &[u8] = &[
            0x00, 0x61, 0x73, 0x6d, // magic
            0x01, 0x00, 0x00, 0x00, // version
            // Type section: 2 types: (i32)->i32 and (i32,i32)->i64 (12 bytes)
            0x01, 0x0c, 0x02,
            0x60, 0x01, 0x7f, 0x01, 0x7f,
            0x60, 0x02, 0x7f, 0x7f, 0x01, 0x7e,
            // Function section: 2 funcs
            0x03, 0x03, 0x02, 0x00, 0x01,
            // Memory section: 1 memory min=1 page
            0x05, 0x03, 0x01, 0x00, 0x01,
            // Export section: memory, wipa_alloc, wipa_run (34 bytes)
            0x07, 0x22, 0x03,
            0x06, b'm', b'e', b'm', b'o', b'r', b'y', 0x02, 0x00,
            0x0a, b'w', b'i', b'p', b'a', b'_', b'a', b'l', b'l', b'o', b'c', 0x00, 0x00,
            0x08, b'w', b'i', b'p', b'a', b'_', b'r', b'u', b'n', 0x00, 0x01,
            // Code section: func 0 returns 0; func 1 loops forever
            0x0a, 0x10, 0x02,
            0x04, 0x00, 0x41, 0x00, 0x0b,
            0x09, 0x00, 0x03, 0x40, 0x0c, 0x00, 0x0b, 0x42, 0x00, 0x0b,
        ];

        let caps = PluginCapabilities {
            max_fuel: 20_000,
            max_memory_pages: 4,
            allowed_hosts: vec![],
        };
        let res = WipaPluginHost::run_bytes(infinite_loop_wasm, "{}", &caps);
        assert!(!res.ok, "Infinite loop plugin MUST be trapped by fuel limit");
        let err = res.error.unwrap_or_default().to_lowercase();
        assert!(
            err.contains("fuel") || err.contains("trap"),
            "Expected fuel exhaustion error, got: {err}"
        );
        assert!(res.fuel_consumed >= 10_000);
    }
}
