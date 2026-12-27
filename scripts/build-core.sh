#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CORE_DIR="$ROOT_DIR/shared/core"
EXAMPLE_PLUGIN_DIR="$ROOT_DIR/shared/plugins/thai-meeting-formatter"

echo "==> [1/4] Running wipa-core, wipa-core-ffi & wipa-plugin-host Rust tests..."
cargo test --manifest-path "$CORE_DIR/Cargo.toml" -p wipa-core -p wipa-core-ffi -p wipa-plugin-host

echo "==> [2/4] Building Native FFI library & Wasm Plugin CLI (release)..."
cargo build --manifest-path "$CORE_DIR/Cargo.toml" -p wipa-core-ffi -p wipa-plugin-host --release
if [ -d "$ROOT_DIR/macos/Sources/CWipaCore/include" ]; then
  cp "$CORE_DIR/crates/wipa-core-ffi/include/wipa_core.h" "$ROOT_DIR/macos/Sources/CWipaCore/include/wipa_core.h"
fi

echo "==> [3/4] Building WebAssembly core module (wipa-core-wasm, wasm32-unknown-unknown)..."
if rustup target list --installed | grep -q "^wasm32-unknown-unknown$"; then
  cargo build --manifest-path "$CORE_DIR/Cargo.toml" -p wipa-core-wasm --target wasm32-unknown-unknown --release
  WASM_OUT="$CORE_DIR/target/wasm32-unknown-unknown/release/wipa_core_wasm.wasm"
  if [ -f "$WASM_OUT" ]; then
    echo "    Built Wasm core: $WASM_OUT ($(du -h "$WASM_OUT" | cut -f1))"
  fi

  echo "==> [4/4] Building example Wasm plugin (thai-meeting-formatter)..."
  cargo build --manifest-path "$EXAMPLE_PLUGIN_DIR/Cargo.toml" --target wasm32-unknown-unknown --release
  cp "$EXAMPLE_PLUGIN_DIR/target/wasm32-unknown-unknown/release/wipa_plugin_thai_meeting_formatter.wasm" \
     "$EXAMPLE_PLUGIN_DIR/plugin.wasm"
  echo "    Built example plugin: $EXAMPLE_PLUGIN_DIR/plugin.wasm ($(du -h "$EXAMPLE_PLUGIN_DIR/plugin.wasm" | cut -f1))"

  echo "    Smoke-testing plugin inside wasmi sandbox via wipa-plugin-cli..."
  "$CORE_DIR/target/release/wipa-plugin-cli" run "$EXAMPLE_PLUGIN_DIR" \
    '{"title":"Wipa Phase 3 Demo","overview":"ทดสอบรันปลั๊กอิน Wasm ใน Sandbox","decisions":["ใช้ wasmi fuel metering"],"actionItems":["เชื่อมหน้าจอ Settings บน macOS"]}'
else
  echo "    Skipping wasm32 builds (install via: rustup target add wasm32-unknown-unknown)"
fi

echo "==> Done! Native header: $CORE_DIR/crates/wipa-core-ffi/include/wipa_core.h"
