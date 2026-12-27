# Wipa Architecture & Cross-Platform Core Guide

This document is the canonical technical architecture reference for **Wipa** across macOS, Android, and upcoming targets (Windows, iOS, Web).

---

## 1. Repository Layout (Monorepo)

| Path | Role |
| :--- | :--- |
| `shared/` | **Single Source of Truth** for cross-platform contracts: JSON schemas (`schemas/`), AI prompt specs (`prompts/`), reference pricing (`pricing/pricing.json`), and ASR API contracts (`api-contracts/`). |
| `macos/` | Native Swift + SwiftUI macOS app (`Package.swift`, `Sources/Wipa/`, `Sources/CWipaCore/`, `Tests/WipaTests/`), statically linked against `shared/core` (`libwipa_core_ffi.a`). |
| `android/` | Native Kotlin + Jetpack Compose Android app. |
| `scripts/` | Build, release, local ASR/Whisper setup scripts, and local sidecar server (`openthai_asr_server.py`). |
| `docs/` | Product & engineering documentation (`ARCHITECTURE.md`, `PLATFORM_MATRIX.md`, `BRAND_GUIDE.md`, `RELEASE_POLICY.md`, `BACKLOG.md`, user guides). |
| `site/` | Public landing page & docs site. |

---

## 2. Layered Architecture & Module Boundaries

```
┌──────────────────────────────────────────────────────────┐
│  Views (SwiftUI / Compose / WinUI / Web)                 │
│  • Pure UI & user interaction — NO direct AI HTTP calls  │
└────────────────────────────┬─────────────────────────────┘
                             ▼
┌──────────────────────────────────────────────────────────┐
│  Orchestration & State (WipaCoordinator / WipaStore)     │
│  • Sets AIUsageContext (feature + meetingID)             │
│  • Manages workflows, local persistence, OS hooks        │
└────────────────────────────┬─────────────────────────────┘
                             ▼
┌──────────────────────────────────────────────────────────┐
│  AI / ASR / OCR Gateway & Metering Wrapper               │
│  • AIService + Services/Providers/*, SlideOCRService     │
│  • AIUsageTracker (token/audio/cost ledger + pricing)    │
│  • shared/core (Rust -> libwipa_core_ffi.a + Wasm)       │
└────────────────────────────┬─────────────────────────────┘
                             ▼
┌──────────────────────────────────────────────────────────┐
│  OS Drivers (Audio, ScreenCapture, Hotkeys, Keychain)    │
│  • Services/Audio/, Services/Platform/, Integrations/    │
│  • Routed via Core/Ports/HardwarePorts.swift             │
└──────────────────────────────────────────────────────────┘
```

### Hard Boundary Rules
1. **No Direct AI Calls Outside Wrappers:** Views and feature coordinators must NEVER construct `URLRequest` / `URLSession` calls to AI/ASR/OCR endpoints (`generativelanguage.googleapis.com`, `api.openai.com`, `api.anthropic.com`, `/chat/completions`, `/v1/messages`). All provider calls MUST go through `AIService` or `SlideOCRService` (and future `Services/Providers/` or `shared/core`).
2. **Mandatory Metering:** Every LLM, ASR, Vision OCR, and CLI invocation MUST record an `AIUsageEvent` via `AIUsageTracker.shared.record(...)` with accurate `billingMode` (`api_metered`, `local_free`, or `cli_subscription`).
3. **Context Propagation:** Top-level workflows MUST set `@TaskLocal AIUsageContext.current` (`feature`, `meetingID`) so downstream provider calls attribute usage and cost to the right feature and meeting automatically.
4. **Pricing Single Source of Truth:** Always edit `shared/pricing/pricing.json` first and sync it to `macos/Sources/Wipa/Resources/pricing.json`. Automated tests fail if the two files diverge.
5. **Canonical Schemas:** Data models (`WipaModels.swift`, `AIUsageModels.swift`, Android Kotlin models) must stay aligned with `shared/schemas/wipa-models.schema.json` and `shared/schemas/usage-event.schema.json`.
6. **External Model Weights & User Data:** Never commit model weights, API keys, or user recordings into the repo. On macOS, runtime data lives in `~/Library/Application Support/Wipa/`.

---

## 3. AI Usage & Cost Metering Design (Phase 1 — Implemented)

* **Schema:** `shared/schemas/usage-event.schema.json`
* **Local Storage:** Append-only raw event ledger in native **SQLite3 (`~/Library/Application Support/Wipa/usage.db`, WAL mode)** with indexes on `timestamp` and `meeting_id` (plus automatic one-time migration from legacy `usage_events.json`).
* **Reference Pricing:** `shared/pricing/pricing.json` (plus optional user override at `~/Library/Application Support/Wipa/pricing_override.json`)
* **Billing Modes:**
  * `api_metered` — Cloud APIs billed per token / audio minute (Gemini, Claude API, OpenAI, OpenAI/Anthropic-Compatible remote endpoints).
  * `local_free` — Offline / localhost models (`$0` cost + calculates **Estimated Savings** vs cloud baseline: Ollama/OpenThai, Local Whisper, Apple Speech, Apple Vision).
  * `cli_subscription` — Subscription CLIs (`agy`, `claude`, `codex`, `thClaws`) tracked for call count, latency, and estimated tokens with `$0` extra API bill.
* **UI Surfaces (see [`docs/COST_CONTROL.md`](COST_CONTROL.md) for the complete Cost Control specification):**
  * `Settings → AI & Models → 4. Usage & Cost` (`SettingsUsageCostTab.swift`) — KPI summary, Hard Monthly Budget Cap + Auto-Fallback to Local, currency-aware budget input, custom `USD → THB` rate, Provider/Model & Feature breakdowns, Recent Activity, CSV export.
  * `MenuBarContentView.swift` (Toolbox) & `MainWindowView.swift` (Sidebar + proactive 80%/100% alert banner) — Monthly spend & budget progress outside Settings.
  * `DictationView.swift`, `MeetingListSidebarView.swift`, `MeetingDetailView.swift`, & `MeetingTranscriptView.swift` — Per-item cost badges and pre-flight cost estimates on Summarize/Translate menus.

---

## 4. Cross-Platform Core & Wasm Roadmap (Phases 2 & 3)

| Phase | Target | Key Deliverables |
| :--- | :--- | :--- |
| **Phase 1 (Done)** | macOS + `shared/` | Canonical usage schema & pricing catalog, `AIUsageTracker` SQLite WAL wrapper, Usage & Cost dashboard, architecture guardrail tests. |
| **Phase 2 (Done)** | `shared/core` (Rust) → Native (`wipa-core-ffi`) + Web (`wipa-core-wasm`) | Pure Rust `wipa-core` (`pricing`, `usage`, `dictation`, `silence_guard`, `slide_dedup` dHash, `export`), C-ABI FFI + `wipa_core.h` statically linked into macOS (`CWipaCore` + `WipaCoreBridge.swift`), `wasm-bindgen` WebAssembly module, and `./scripts/build-core.sh`. |
| **Phase 3 (Done)** | Wasm Plugin Runtime (`wipa-plugin-host` + macOS Settings UI) | Sandboxed `.wasm` ABI v1 runtime (`wasmi` fuel metering + memory caps + zero host imports), canonical `plugin-manifest.schema.json`, example `thai-meeting-formatter` plugin (60 KB), and macOS `Settings → Integrations → Wasm Plugins` runner UI. |

---

## 5. Automated Architecture Guardrails

Guardrails run at **two levels**:
1. **Cross-Platform Repo Checker (`python3 scripts/check-architecture.py`):**
   * Validates all `shared/` JSON contracts and verifies every platform copy of `pricing.json` (`macos/`, `android/`, `ios/`, `windows/`, `web/`) matches `shared/pricing/pricing.json`.
   * Enforces wrapper boundaries across **macOS/iOS** (`.swift`), **Android** (`.kt`), **Web** (`.ts`/`.tsx`), and **Windows** (`.cs`) — automatically activating as new platform folders are added.
   * Enforces platform-agnostic boundaries on macOS: `Core/` (except `MacOSHardwareAdapters.swift`), `Features/`, `Models/`, and `Storage/` must not import `AppKit`/`ScreenCaptureKit`/`Carbon`/`AVFoundation`, and `Features/` must access audio/sound/floating-bar services through `PlatformHardwarePorts`.
2. **macOS Unit Tests (`macos/Tests/WipaTests/WipaCoreTests.swift`):**
   * Runs `swift test` checks for pricing calculation, provider usage JSON extraction, CSV export, and macOS wrapper guardrails.
