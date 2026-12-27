# Wipa Shared Contracts (Single Source of Truth)

This directory holds platform-agnostic specifications shared across **macOS (`macos/Sources/Wipa/`)**, **Android (`android/`)**, and future clients/backends.

## Directory Layout

- `schemas/wipa-models.schema.json` — Canonical JSON data models for Dictation, Dictionary, Snippets, Meetings, Summaries, Mind Maps, and Tasks. Both Swift `Codable` and Kotlin `kotlinx.serialization` models must conform to these field names and enum values so export/import and future cloud sync stay 100% compatible.
- `schemas/usage-event.schema.json` — Canonical JSON schema for AI/ASR/OCR usage & cost metering events (`AIUsageEvent`, `AIBillingMode`, `AIFeatureType`, `PricingCatalog`).
- `schemas/plugin-manifest.schema.json` — Canonical JSON schema for sandboxed Wasm Plugin ABI v1 manifests (`manifest.json`).
- `pricing/pricing.json` — Canonical reference pricing catalog for cloud API models (Gemini, Claude, OpenAI, Whisper) and local-vs-cloud baseline savings rates.
- `core/` — Cross-platform Rust workspace (`wipa-core` pure logic: `pricing`, `usage`, `dictation`, `silence_guard`, `slide_dedup`, `export` + `wipa-core-ffi` C-ABI statically linked into macOS via `macos/Sources/CWipaCore` & `WipaCoreBridge.swift` + `wipa-core-wasm` `wasm-bindgen` + `wipa-plugin-host` `wasmi` sandbox runtime). Build & test via `./scripts/build-core.sh`.
- `plugins/` — Example ABI v1 sandboxed `.wasm` plugins (e.g. `thai-meeting-formatter`).
- `prompts/prompts.json` — Canonical AI prompt templates, dictation tone rules, Fast Polish thresholds, and Thai/English backtrack cues extracted from macOS (`macos/Sources/Wipa/Services/AIService.swift` & `macos/Sources/Wipa/Models/WipaModels.swift`).
- `api-contracts/asr-server.md` — HTTP & WebSocket contract for `scripts/openthai_asr_server.py` (OpenThai 2.0 ASR streaming + Pyannote/TitaNet speaker diarization), including optional Bearer token auth for Android/LAN/Tailscale clients.

## Monorepo Convention

- `macos/` holds the native Swift + SwiftUI macOS app (`Package.swift` + `Sources/Wipa/` + `VERSION` + `CHANGELOG.md`), built via `./scripts/build-macos.sh`.
- `android/` holds the native Kotlin + Jetpack Compose Android app (`VERSION` + `CHANGELOG.md`).
- `scripts/prepare-public-release.sh <macos|android>` cuts independent per-platform public releases tagged `<platform>-v<VERSION>`.
