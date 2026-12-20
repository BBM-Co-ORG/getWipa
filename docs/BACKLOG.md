# Wipa Product Backlog

Tracked feature enhancements for future releases of **Wipa • วิภา** (macOS & cross-platform roadmap).

---

## Meetings & Voice Intelligence

### 1. Hybrid Meeting Notes (Live User Notes + AI Synthesis)
- **Status:** Backlog (`P1`)
- **Goal:** Let users jot quick bullet points during an active meeting (both in the main window and via a quick-note popover on the Floating Meeting Mini-Bar).
- **Behavior:** After recording finishes, AI synthesizes the user's manual notes as the structural spine and enriches each point with verbatim details, decisions, and figures from the transcript and OCR'd slides.

### 2. Automatic Meeting Detection & Silence Guard
- **Status:** Implemented (`v0.4.0-preview.2`)
- **Goal:** Prevent forgetting to start or stop recordings.
- **Behavior:**
  - **Auto-Detect:** Detect active conferencing calls (Zoom, Google Meet, Microsoft Teams, Slack Huddle) and surface a lightweight non-intrusive prompt: *"ตรวจพบการประชุม เริ่มอัดเสียงเลยไหม?"*
  - **Silence Guard:** During active recording, if sustained silence exceeds a configurable threshold (e.g., 5 minutes), prompt gently on the Floating Meeting Mini-Bar to stop & summarize so recordings don't bloat indefinitely.

### 3. Ask Across All Meetings (Cross-Meeting Memory & Search)
- **Status:** Backlog (`P2`)
- **Goal:** Extend `Ask Wipa` from single-meeting Q&A to a workspace-wide memory across all historical meetings, transcripts, decisions, action items, and OCR'd slides.
- **Behavior:** Support queries such as *"เดือนนี้เราคุยเรื่องราคาไปกี่รอบ มติล่าสุดคืออะไร"* with clickable citations jumping directly to the exact meeting and timestamp.

### 4. Local OpenThai OCR Sidecar Setup Script (Optional Enhancement)
- **Status:** Backlog (`P2`)
- **Goal:** Add an optional one-command installer script (`scripts/setup-openthai-ocr.sh`) to download `iapp/OpenThai2.0-OCR-Markdown-GGUF` (or `iapp/OpenThai2.1-OCR-Markdown`) externally into `~/Library/Application Support/Wipa/Models/` and run a local OpenAI-compatible Vision/OCR endpoint alongside `openthai_asr_server.py`.
- **Note:** Wipa already supports connecting directly to any local Ollama / `llama-server` / vLLM OpenThai OCR or Typhoon OCR endpoint via Settings > Slide OCR, with automatic fallback to Apple Vision On-Device OCR.

---

## Cross-Platform Core, Wasm & Plugin Architecture

### 5. Phase 1: Shared Usage Contracts, Metering Wrapper & Architecture Guardrails
- **Status:** Implemented (`v0.4.0-preview.5`)
- **Summary:** Added `shared/schemas/usage-event.schema.json`, `shared/pricing/pricing.json`, `AIUsageTracker`, macOS Usage & Cost Dashboard (`Settings > AI & Models > 4. Usage & Cost`), per-meeting cost badges, `docs/ARCHITECTURE.md`, `AGENTS.md`, and cross-platform `scripts/check-architecture.py`.

### 6. Phase 2: Shared Rust Core (`shared/core` → Native FFI + Web Wasm)
- **Status:** Implemented (`v0.4.0-preview.5`)
- **Summary:** Created `shared/core` Rust workspace (`wipa-core`, `wipa-core-ffi` with `wipa_core.h`, `wipa-core-wasm` with `wasm-bindgen`) sharing Pricing/Usage Ledger, Fast Polish / Thai-EN Backtrack / Snippets / Dictionary / Auto-Submit, 64-bit `dHash` Slide Dedup, and Markdown/LINE Export, verified via `./scripts/build-core.sh`.

### 7. Phase 3: Sandboxed Wasm Plugin Runtime
- **Status:** Implemented (`v0.4.0-preview.5`)
- **Summary:** Added canonical `shared/schemas/plugin-manifest.schema.json`, `wipa-plugin-host` (`wasmi` fuel-metered, memory-capped, zero-network sandbox + `wipa-plugin-cli`), working 60 KB example `.wasm` plugin (`shared/plugins/thai-meeting-formatter`), and macOS `WipaPluginService` + `Settings → Integrations → Wasm Plugins` UI with live sandbox Test Run.

### 8. End-to-End AI Cost Control, Budget Guardrails & Workspace Visibility
- **Status:** Implemented (`v0.4.0-preview.6`)
- **Summary:** Hard Budget Cap across `AIService` & `SlideOCRService`, Auto-Fallback to Local, proactive 80%/100% alerts, Gemini audio & Anthropic 1.25× cache-creation pricing accuracy, custom `USD → THB` rate, `8192` output token caps, Live Digest toggle, Rust/Wasm core parity, pre-flight cost estimates, Toolbox/Sidebar spend pills, per-item Dictation/Meeting cost badges, and canonical `docs/COST_CONTROL.md`.
