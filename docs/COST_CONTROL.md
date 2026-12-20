# Wipa Cost Control & Metering Guide

> Canonical reference for how Wipa (วิภา) tracks AI/ASR/OCR usage, calculates costs, enforces monthly budget guardrails, and surfaces spending across macOS and the shared Rust/Wasm core.

---

## 1. Architecture & Data Sources

| Component | Source of Truth / Path | Purpose |
| :--- | :--- | :--- |
| **Reference Pricing Catalog** | `shared/pricing/pricing.json` → synced to `macos/Sources/Wipa/Resources/pricing.json` & embedded in `shared/core` (`wipa-core`) | Static per-model rates in USD + default `usdToThb` rate (`34.5`) + local savings baseline |
| **User Pricing Override** | `~/Library/Application Support/Wipa/pricing_override.json` | Optional local override loaded ahead of bundled `pricing.json` (reloadable from Settings) |
| **Usage Event Schema** | `shared/schemas/usage-event.schema.json` | Canonical cross-platform JSON schema for events and pricing entries |
| **Local Usage Ledger** | `~/Library/Application Support/Wipa/usage.db` (SQLite3 WAL) | Append-only raw ledger indexed by `timestamp` and `meeting_id` |
| **Metering Service** | `macos/Sources/Wipa/Services/AIUsageTracker.swift` | Provider token extraction, cost calculation, proactive 80%/100% alerts, CSV export |
| **Shared Rust/Wasm Core** | `shared/core/crates/wipa-core/src/pricing.rs` | Parity cost calculation & budget-cap helpers compiled to Native FFI and WebAssembly |

### How Tokens, Audio & Costs Are Measured
- **Cloud LLMs (Gemini, OpenAI, Anthropic, OpenAI-compatible):** Extracts **actual token counts** from each API response:
  - **Gemini:** `usageMetadata` (`promptTokenCount`, `candidatesTokenCount + thoughtsTokenCount`, `cachedContentTokenCount`, plus `promptTokensDetails` `AUDIO` modality tokens billed at `audioInputPer1MUSD`).
  - **OpenAI / OpenAI-compatible:** `usage` (`prompt_tokens`, `completion_tokens`, `prompt_tokens_details.cached_tokens`).
  - **Anthropic / Anthropic-compatible:** `usage` (`input_tokens`, `output_tokens`, `cache_read_input_tokens`, and `cache_creation_input_tokens` billed at `cacheCreationMultiplier = 1.25x`).
- **Audio Transcription (Whisper / ASR):** Measures real audio duration via `AVURLAsset` (`audioDurationSeconds`) and bills per minute when token counts are not present.
- **Fallback Estimation:** When a provider omits usage metadata (or for CLI subscriptions), Wipa estimates tokens at `~3 chars/token` and flags the event `isEstimated = true` (shown with `~` in the UI).
- **Billing Modes:**
  - `api_metered`: Paid cloud endpoints (including remote non-localhost `openthai` / `openthai_ocr` endpoints).
  - `local_free`: On-device / localhost endpoints (`$0` spend + **Estimated Local Savings** vs cloud baseline).
  - `cli_subscription`: Subscription CLIs (`agy`, `claude`, `codex`, `thClaws`) tracked for calls/latency/tokens with `$0` extra API cost.

---

## 2. Currency Model (USD Internal, THB Default Display)

- **Storage, Pricing & Caps are strictly in `USD`:**
  - `pricing.json`, `usage.db` (`estimated_cost_usd`), `DictationEntry.estimatedCostUSD`, and `AppSettings.monthlyBudgetUSD` always store USD.
- **Display defaults to `THB (฿)`** (`AppSettings.usageCurrency = "THB"`), switchable to `USD ($)` in `Settings → AI & Models → Usage & Cost`.
- **Budget Guard Input matches the active currency:** Typing a budget in `THB (฿)` converts cleanly to/from `monthlyBudgetUSD` using the active exchange rate.
- **Custom Exchange Rate (`1 USD = ฿...`):** Users can override the default `34.5 ฿/USD` directly in `Settings → AI & Models → Usage & Cost` (`AppSettings.customUsdToThb`), or click **Reload** to re-read `pricing_override.json`.

---

## 3. Active Cost-Safety Guardrails

### 3.1 Hard Monthly Budget Cap (`enforceMonthlyBudgetCap`)
- Configured in `Settings → AI & Models → Usage & Cost` (`monthlyBudgetUSD > 0`).
- Checked **before every paid cloud request** in:
  - `AIService.swift`: Gemini, OpenAI (Chat + Whisper), Anthropic / Anthropic-compatible, OpenAI-compatible (remote), and remote OpenThai LLM.
  - `SlideOCRService.swift`: Gemini Vision OCR, Claude Vision OCR, and remote OpenThai OCR.
- Localhost endpoints (`127.0.0.1`, `localhost`, `[::1]`) and on-device engines are never blocked.

### 3.2 Auto-Fallback to Local on Budget Cap (`fallbackToLocalOnBudgetCap`)
- Optional toggle inside **Budget Guard**.
- When monthly spend reaches the budget cap, `AIService.effectiveProvider(settings:)` automatically routes paid cloud LLM requests to `.onDevice`, and `SlideOCRService` falls back to **Apple Vision On-Device**, keeping Wipa usable at `$0` instead of failing with a hard error.

### 3.3 Proactive 80% & 100% Budget Alerts
- Evaluated automatically after every successful paid `api_metered` call in `AIUsageTracker.record(...)`.
- Fires at most **once per threshold (80%, 100%) per calendar month** (persisted per `YYYY-MM` in `UserDefaults`).
- Surfaces both:
  - An in-app dismissible alert banner at the top of `MainWindowView` with a one-click **View Budget** button.
  - A native macOS `UNUserNotificationCenter` notification (when running as a bundled `.app`).

### 3.4 Output Token Caps (`8192` Tokens)
- Prevents runaway output generations across all cloud LLM providers (`AIService.defaultMaxOutputTokens = 8192`):
  - **Gemini:** `generationConfig.maxOutputTokens = 8192`
  - **OpenAI:** `max_tokens = 8192` (or `max_completion_tokens = 8192` for `o1`/`o3`/`o4`/`gpt-5` reasoning models)
  - **OpenAI-compatible / OpenThai LLM / Anthropic:** `max_tokens = 8192`

### 3.5 Background Call & Recording Guards
- **Live Meeting Digest Toggle (`enableLiveMeetingDigest`):** In `Settings → Permissions & Hotkeys → Live Mode (Live Copilot)`, users can turn off automatic background block summarization while keeping manual Live Ask / Catch-Up on demand. All `LiveMeetingDigestService` calls are tagged with accurate `AIUsageContext` features (`.meetingSummary` / `.askWipa`).
- **Silence Guard & Hallucination-Loop Auto-Stop:** Detects extended silence or repeated Whisper/ASR silence hallucinations and auto-stops recording after a 10-second countdown.
- **Max Recording Duration Cap (`maxRecordingHours`, default `4h`)** & **Skip Auto-Summarize on Unattended Stop (`skipAutoSummarizeOnUnattendedStop`)**: Prevents accidental overnight recordings from triggering huge summarization bills.

---

## 4. Cost Visibility Across the UI

| Surface | File | What Is Shown |
| :--- | :--- | :--- |
| **Toolbox (Menu Bar Popover)** | `MenuBarContentView.swift` | Clickable monthly spend/budget pill (`฿... / ฿...` or `Local ฟรี`) in the footer bar; color-coded at 80% / 100%; opens Usage & Cost settings |
| **Main Window Sidebar** | `MainWindowView.swift` | Monthly spend row + mini budget progress bar inside the bottom status card; clickable to Usage & Cost settings |
| **Top Budget Alert Banner** | `MainWindowView.swift` | Proactive 80% / 100% warning banner visible from any tab |
| **Dictation History Cards** | `DictationView.swift` | Per-dictation cost + token badge (persisted on `DictationEntry` via `AIUsageContext`) |
| **Meeting Notes List** | `MeetingListSidebarView.swift` | Per-meeting cost badge (`฿...` / `Local ฟรี`) on every note row, live-updated via `AIUsageTracker` |
| **Meeting Detail & Pre-flight Estimates** | `MeetingDetailView.swift`, `MeetingTranscriptView.swift` | Per-meeting total cost & tokens in header + **pre-flight estimated API cost** inside the **Summarize** and **Translate** menus before clicking |
| **Usage & Cost Dashboard** | `SettingsUsageCostTab.swift` | Full KPI cards, Budget Guard controls, custom THB rate, Provider/Model & Feature breakdowns, Recent Activity (25), CSV export, and Clear History |

---

## 5. Known Accuracy Caveats

1. **Static Reference Rates:** Unless overridden in `pricing_override.json` or `customUsdToThb`, provider price changes or FX fluctuations are not fetched dynamically.
2. **Long-Context Tiered Pricing (>200k tokens):** Models with >200k tiered pricing (e.g., Gemini 2.5 Pro) currently use their standard tier rate.
3. **Custom OpenAI-Compatible Endpoints:** Models not matching an explicit pattern fall back to the provider wildcard (`*`).
4. **Rounding to 2 Decimal Places:** Sub-baht values (`≥ ฿0.01`) are rounded to 2 decimal places for readability (e.g., `฿0.4178` and `฿0.4216` both display as `฿0.42`), while values `< ฿0.01` show 4 decimal places (`฿0.0045`). Exact 6-decimal USD figures are always preserved in `usage.db` and CSV exports.

---

## 6. Verification Commands

```bash
# Architecture & shared-contract guardrails (validates pricing.json sync across platforms)
python3 scripts/check-architecture.py

# Shared Rust core tests + Native FFI + Wasm builds
./scripts/build-core.sh

# macOS unit & cost-control guardrail tests
cd macos && swift test
```
