# Wipa Shared Contracts (Single Source of Truth)

This directory holds platform-agnostic specifications shared across **macOS (`macos/Sources/Wipa/`)**, **Android (`android/`)**, and future clients/backends.

## Directory Layout

- `schemas/wipa-models.schema.json` — Canonical JSON data models for Dictation, Dictionary, Snippets, Meetings, Summaries, Mind Maps, and Tasks. Both Swift `Codable` and Kotlin `kotlinx.serialization` models must conform to these field names and enum values so export/import and future cloud sync stay 100% compatible.
- `prompts/prompts.json` — Canonical AI prompt templates, dictation tone rules, Fast Polish thresholds, and Thai/English backtrack cues extracted from macOS (`macos/Sources/Wipa/Services/AIService.swift` & `macos/Sources/Wipa/Models/WipaModels.swift`).
- `api-contracts/asr-server.md` — HTTP & WebSocket contract for `scripts/openthai_asr_server.py` (OpenThai 2.0 ASR streaming + Pyannote/TitaNet speaker diarization), including optional Bearer token auth for Android/LAN/Tailscale clients.

## Monorepo Convention

- `macos/` holds the native Swift + SwiftUI macOS app (`Package.swift` + `Sources/Wipa/` + `VERSION` + `CHANGELOG.md`), built via `./scripts/build-macos.sh`.
- `android/` holds the native Kotlin + Jetpack Compose Android app (`VERSION` + `CHANGELOG.md`).
- `scripts/prepare-public-release.sh <macos|android>` cuts independent per-platform public releases tagged `<platform>-v<VERSION>`.
