# Changelog

การเปลี่ยนแปลงสำคัญทั้งหมดของโปรเจกต์ **Wipa (วิภา)** จะถูกบันทึกไว้ในไฟล์นี้ตามมาตรฐาน [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) และใช้ระบบเลขเวอร์ชันตาม [RELEASE_POLICY.md](docs/RELEASE_POLICY.md)

## [Unreleased]

## [0.4.0-preview.11] - 2027-01-01

### Added
- **Rolling 2–3 Turn Live Subtitles with Full Wrap & Auto-Scroll:** Upgraded the floating Live Video Subtitles panel to show the previous 1–2 settled turns (subtly dimmed) above the active turn inside an auto-scrolling `ScrollView` with full text wrapping (no `...` clipping on long sentences).
- **Configurable Pause Split Duration (`0.6s – 3.0s`):** Added a live pause timer picker (`⏱ 1.6s ▾`) on the subtitle bar (default `1.6s`, max clause length `220` chars) so users can prevent premature mid-sentence cuts in movies and dramas — tuning both Apple Speech Streaming and Local Whisper VAD live.
- **Real-Time Speaker-Change Detection (`TitaNet`):** Added a fast local `POST /v1/speaker_embedding` endpoint in `openthai_asr_server.py` (~20–40ms) and a toggleable speaker detector (`person.2.fill`) that color-codes live subtitle turns (`S1`, `S2`, `S3`...) when the voice changes.

### Fixed
- **Zero-Disk Stream-Only Capture for Standalone Video Subtitles:** Added `SystemMeetingCaptureService.startSystemAudioStreamOnly()` (`outputURL: nil`) so watching long movies writes **0 MB** to disk and never fails with `AVAssetWriter: Disk Full`.
- **Eliminated Apple Speech & Apple Translation Freezes:** Added restart cooldown + 10-second audio-active watchdog in `LiveStreamingSpeechService`, anchored `extractUncommittedTail` on trailing words so text-shrinking revisions never stall new words, serialized and cached a single warm `TranslationSession` per language pair (with 0ms reuse of just-translated partials) to prevent `Unable to Translate` errors, and prevented silent fallback to slow CLI providers (`agy_cli` / `claude_cli` / `codex_cli`).

## [0.4.0-preview.10] - 2026-12-31

### Added
- **Live Real-Time Video Dual-Language Subtitles (`Live Video Subtitles` in Wipa Toolbox):** Added a draggable, always-on-top translucent subtitle bar for any playing video (YouTube, courses, movies) displaying **Original** on top and **Target** translation underneath (`EN`, `TH`, `JA`, `KO`, `ZH`, `VI`, `ES`, `FR`, `DE` → `TH / EN / JA / KO / ZH`), with font size (`A-`/`A+`), expandable bilingual history + Copy All, Pause/Resume, and 1-click Save to Wipa Library.
- **Apple Speech Live Streaming (`~1s` Real-Time ASR) + Dual Translation Engines:** Added `LiveStreamingSpeechService` (`SFSpeechAudioBufferRecognitionRequest`, on-device Neural Engine when supported) for ~0.5–1.5s streaming subtitles with instant language switching (zero model reload), paired with **Apple On-Device Translation** (macOS 15+, free offline ~0.15s with 1-click native macOS language pack download sheet) and **Wipa AI** (context-aware, metered under `live_translate`).
- **Real-Time Streaming & Bilingual Translation in Live Meetings:** Integrated live dual-language streaming, Source/Target pickers, ASR mode (`Stream ~1s` / `Whisper`), and Translator selector directly into **Floating Meeting Bar** and **Live Meeting Workspace** — preserving full `.m4a` recording, slide capture, speaker diarization, and post-meeting summary/Mind Map with `translatedText` written onto saved segments.
- **3-Stage Latency Telemetry (`Audio → ASR → Trans`):** Added a toggleable clock strip showing exact wall-clock timestamps and per-stage latency for audio capture, speech-to-text, and translation in both the live overlay and history drawer.

### Improved
- **Cleaner System Audio Capture & BGM-Resilient VAD:** Upgraded 48kHz → 16kHz downsampling in `SystemAudioWriterOutput` with boxcar anti-aliasing averaging to reduce high-frequency BGM/sibilant distortion, added an adaptive noise-floor VAD with quietest energy-dip splitting so fast speech with background music splits between words instead of mid-syllable, and added stale-queue dropping in live subtitle mode to prevent latency backlog accumulation.

### Fixed
- **Overlay Dragging & Apple Translation Sheet Readability:** Added native `performDrag` surface and 6-dot drag grip handle so the floating subtitle bar moves smoothly anywhere on screen (and remembers its position), and isolated `.environment(\.colorScheme, .dark)` from `.translationTask` so macOS's native language-pack download sheet renders readable system text.

## [0.4.0-preview.9] - 2026-12-28

### Added
- **Selective Slide Framing (`Whole` / `No Chrome` / `Slide Area`):** Added window-anchored selective framing for both Auto Slide and manual/highlight captures — trim browser tabs/bookmarks automatically (**No Chrome**) or drag-lock a normalized **Slide Area** viewport that tracks window moves and resizes while excluding Zoom toolbars, Chrome chrome, and audience panels from both saved slides and change detection.
- **Live Slide Monitor Strip & Visual Window Picker Thumbnails:** Added a live watching strip at the top of the Floating Slide Gallery showing a real-time mini-preview of the locked target, 🟢/🟡/🔴 live health status (`Watching`, `Hidden (skipping blank)`, `Window lost — pick one`), active framing badge, and 1-click **Change / Pick** button. Upgraded the Slide Window Picker with live thumbnails of open windows, multi-monitor Display chips in Full Screen mode, and a collapsible Advanced row for sensitivity/interval.

### Improved
- **Faster Major Slide-Flip Capture & Clean Target Switching:** Rock-steady full-slide flips (`changedRatio >= 0.35`, `frameMotionRatio < 0.06`) now commit after 1 settled tick (~2s instead of 4–6s) so fast presenter transitions aren't missed; switching target windows, displays, or framing immediately resets stale motion masks; and display `backingScaleFactor` now resolves per target screen across multi-monitor setups.

### Fixed
- **Blank/Black Capture Guard When Switching Away:** Added `SlideFrameFingerprint.isBlankOrBlackCanvas()` across every auto-capture tick (and full-res save) plus `CGWindowListCopyWindowInfo` occlusion detection so occluded or Picture-in-Picture browser/Zoom windows rendering a black inner canvas are skipped cleanly instead of polluting the slide deck.
- **Wrong-Window Selection & Space-Switch Hijacking:** Restricted window enumeration and click-to-pick to normal app windows (`windowLayer == 0`), preserved exact `selectedWindowID` across macOS Spaces (`onScreenWindowsOnly: false`), replaced aggressive largest-window browser re-binding with conservative title-aware `selectSafeRebindCandidate`, removed random frontmost-window fallback in manual capture, and surfaced exact capture error messages in the HUD.

## [0.4.0-preview.8] - 2026-12-27

### Added
- **Unified Record Hero Card (Compact & Expanded):** Added a **Record Hero Card** (`Ready to Record` red orb + `⌘⇧R` + inline Audio Source, Import Audio, and Options) to **Voice Notes** across both Compact and Expanded modes so **Quick Dictate**, **Voice Notes**, and **Wipa Assistant** share one consistent Hero Card + workspace rhythm.
- **Responsive Content-Pane Layout (`wipaIsNarrowContent`):** Added content-pane width awareness (`< 640pt`) so all 7 **Settings** tabs, **Library**, **Usage & Cost**, **Simple Presets**, **Dictate**, and **Assistant** automatically switch to stacked pickers, 2×2 pipeline/KPI grids, and single-column cards in both Compact Mode and half-screen Expanded windows (`640–850pt` with sidebar).
- **Static Rust Core FFI & Shared `silence_guard` (Phase D2):** Statically linked `wipa-core-ffi` into the macOS target and unified silence-guard evaluation in `shared/core`.

### Improved
- **Streamlined Compact Top Chrome:** Left-aligned the Compact Mode brand header (`Wipa`) cleanly with the tab bar and removed redundant 3rd-row section titles on **Dictate**, **Voice Notes**, and **Assistant**.
- **Modular Services & Dedicated Stores (Phases A–D1):** Split `AIService` into `Services/Providers/`, decomposed capture/floating-bar/model/agent files, enforced cross-platform hardware ports, and isolated `HUDStateStore` and domain stores from the `WipaStore` facade.

### Fixed
- **Active Recording & Display-Sleep Guards:** Guarded active recordings against accidental background quit and display-sleep `SCStream` drops.
- **Compact & Narrow-Window Wrapping:** Fixed Settings `System Readiness` vertical letter-wrapping, `Live Pipeline Strip` truncation, `Library` fixed-width segmented picker overflow, `DictationHistoryView` card header overlap (now clean 2-row metadata), and `Assistant` `Run Command` truncation (with collapsible `+ Add Task`).

## [0.4.0-preview.7] - 2026-12-23

### Added
- **Unified Single-Surface Workspaces:** Replaced redundant `Command | History` (Quick Dictate), `Record | Library` (Voice Notes), and `Command | Logs & Tasks` (Wipa Assistant) segmented toggles with streamlined single-surface workspaces — while retaining standalone Pop-out windows and Compact Companion Mode (`⌘\`).
- **Background Local Ollama Manager (`LocalOllamaService`):** Automatically starts `ollama serve` in the background on launch when OpenThai Local (Ollama) is configured (`autoStartLocalOllama`) and stops Wipa-managed processes cleanly on Quit, plus manual **Start / Stop Ollama** controls in **Settings > AI & Models** and a 1-click **Start Ollama** button on the Quick Dictate readiness banner.
- **First-Run Guided Onboarding Wizard (`OnboardingView`):** Added a 3-step bilingual setup wizard covering live macOS Permissions, 5 Quick Mode Presets, and core shortcuts — shown automatically on first launch and re-openable anytime from **Settings > General** or the **Help** menu.
- **Dedicated Meetings Settings Tab:** Moved meeting-specific controls (`Auto Meeting Detection`, `Silence Guard`, `Max Duration Cap`, `Cost-Safety Guard`, `Live Meeting Mode`, `Post-Meeting ASR Reuse`, `Live Caption/Digest`) out of `Permissions & Hotkeys` into a dedicated **Meetings** tab in Settings.
- **Toolbox Shortcut Hints & 19-Tool Parity:** Added subtle monospace shortcut badges (`⌥D`, `⌥A`, `⌘⇧R`, `⌥S`) on Wipa Toolbox cards and synced documentation for all 19 tools (including `Prompt Enhancer`).

### Improved
- **Compact Floating Meeting Mini-Bar & Single-Drawer Guard:** Slimmed the horizontal Floating Meeting Mini-Bar (`666pt → 484pt`) by consolidating secondary controls (orientation, anchor snap, slide capture mode) into a `⋯` overflow menu, and enforced mutual-exclusion between `Slide Gallery` and `Live Caption` drawers.
- **Streamlined Sidebar & Settings Layout:** Combined the Sidebar brand header (`Wipa` logo + Compact/Theme buttons) into a single space-efficient row, kept `Library (⌘4)` cleanly inside Settings (`7` scrollable non-truncating tabs), deduplicated `General` vs `AI & Models`, collapsed `Provider Credentials & API Keys` into an Advanced disclosure, and tightened the `1. ASR → 2. LLM → 3. OCR → 4. Cost` Pipeline Strip.
- **Meeting Reading Viewport:** Removed duplicate synced slide banners on the Transcript tab, tightened vertical chrome stacking in `MeetingDetailView` / `MeetingTranscriptView`, redesigned `meetingHeader` into a breathable 2-row layout, and made the `Diarization / Voiceprints` bar and Transcript toolbar cleanly responsive.

### Fixed
- **Compact Mode Expand & App Reopen from `/Applications`:** Fixed `WipaWindowModeController.setCompactMode(false)` targeting the wrong non-panel status window so both **Expand** buttons reliably restore the full window (`≥ 1040×680`), restored the Wipa logo and short tab labels in Compact Mode, and fixed reopening the main window when clicking `/Applications/Wipa.app` or the Dock icon after closing (`isReleasedWhenClosed = false` + `showMainWindow()`).
- **UI Truncation & Pill Wrapping:** Added single-line non-wrapping guards to `WipaPillBadge`, horizontal scrolling for Meeting list badges and Settings/Detail tabs, and fixed `Options` / `Ready` truncation across narrow widths.
- **QuickGuide Links:** Updated `QuickGuideView` GitHub links to `BBM-Co-ORG/getWipa/blob/main/docs/USER_GUIDE_MACOS(.th).md`.

## [0.4.0-preview.6] - 2026-12-20

### Added
- **Full AI Cost Control & Budget Guardrails (`docs/COST_CONTROL.md`):**
  - **Hard Monthly Budget Cap Everywhere:** Enforced `enforceMonthlyBudgetCapIfNeeded` across all paid cloud endpoints in both `AIService` (including remote OpenThai LLM) and `SlideOCRService` (Gemini Vision, Claude Vision, remote OpenThai OCR).
  - **Auto-Fallback to Local on Budget Cap:** Added optional `fallbackToLocalOnBudgetCap` toggle so reaching the monthly budget seamlessly falls back to on-device mode (and Apple Vision for Slide OCR) instead of stopping work.
  - **Proactive 80% & 100% Budget Alerts:** Fires once per threshold per month with an in-app dismissible banner in `MainWindowView` (with 1-click **View Budget**) plus native macOS notifications.
  - **Pricing Accuracy & Custom THB Exchange Rate:** Added Gemini multimodal audio input pricing (`audioInputPer1MUSD` via `promptTokensDetails`), Anthropic 1.25× cache-creation pricing (`cacheCreationMultiplier`), remote `openthai` / `openthai_ocr` reference rates, inline `1 USD = ฿...` custom rate control, and 1-click Reload Pricing in Settings.
  - **Output Token Caps & Live Digest Toggle:** Applied `8192` output token caps across Gemini, OpenAI (`max_tokens` / `max_completion_tokens`), OpenAI-compatible, and OpenThai LLM, plus an `enableLiveMeetingDigest` toggle to pause background auto-summarization during Live Copilot meetings.
  - **Shared Rust Core Parity:** Synced Gemini audio input, Anthropic cache creation, remote OpenThai pricing, and budget-cap / threshold helpers into `shared/core` (`wipa-core` Native FFI + WebAssembly).
- **Cost Visibility Outside Settings:**
  - **Toolbox & Main Sidebar Spend Pills:** Added clickable monthly spend/budget pills (color-coded at 80% / 100%) in the Toolbox footer (`MenuBarContentView`) and Main Window sidebar footer (`MainWindowView`).
  - **Per-Item Cost Badges:** Added cost & token badges to every **Dictation** history card (`DictationView`) and every **Meeting Note** row (`MeetingListSidebarView`, live-updating via `AIUsageTracker`).
  - **Pre-flight Cost Estimates:** Displays estimated API cost (`~฿...` / `Local Free` / `CLI Plan`) inside the **Summarize** (`MeetingDetailView`) and **Translate** (`MeetingTranscriptView`) menus before running heavy actions.
- **Cost-Safety Recording & Transcript Guards:** Added Silence Guard auto-stop countdown with raw audio level fix, hallucination-loop auto-stop, Max Recording Duration Cap, unattended-stop skip auto-summarize, range re-transcribe, and multi-select transcript actions with confirmation.

### Fixed
- **Budget Guard Currency & Thai UI:** Aligned the Budget Guard input field in `SettingsUsageCostTab` with the active display currency (`฿` / `$`) instead of hardcoding USD, and completed Thai localization for remaining usage labels and units.
- **Live Meeting Digest Usage Attribution:** Tagged `LiveMeetingDigestService` calls (`runBlockDigest`, `generateCatchUp`, `askLive`) with accurate `@TaskLocal AIUsageContext` features (`.meetingSummary` / `.askWipa`) instead of defaulting to `.quickDictate`.

## [0.4.0-preview.5] - 2026-12-19

### Added
- **AI Usage & Cost Metering (Phase 1 Cross-Platform Core):**
  - Added canonical usage schema (`shared/schemas/usage-event.schema.json`) and reference pricing catalog (`shared/pricing/pricing.json`, bundled as `Resources/pricing.json` with optional `pricing_override.json` support).
  - Added `AIUsageTracker` + `@TaskLocal AIUsageContext` metering across all LLM, ASR, Vision OCR, and CLI providers (`api_metered`, `local_free` with estimated cloud savings, and `cli_subscription`).
  - Added **Usage & Cost Dashboard** (`Settings > AI & Models > 4. Usage & Cost`) with period filter, THB/USD currency toggle, 4 KPI cards, Monthly Soft Budget Guard, Provider/Model & Feature breakdowns, Recent Activity, and CSV export, plus per-meeting cost/token badges in `MeetingDetailView`.
- **Shared Rust Core & Sandboxed Wasm Plugin Runtime (Phases 2 & 3):**
  - Added `shared/core` Rust workspace (`wipa-core`, `wipa-core-ffi` with `wipa_core.h`, `wipa-core-wasm` targeting `wasm32-unknown-unknown`, and `wipa-plugin-host` using `wasmi` with fuel metering and memory limits) plus `./scripts/build-core.sh`.
  - Added canonical `shared/schemas/plugin-manifest.schema.json`, example 60 KB `.wasm` plugin (`shared/plugins/thai-meeting-formatter`), and macOS `WipaPluginService` + **Wasm Plugins (Sandbox Runtime)** card in `Settings > Integrations` with live **Test Run** execution.
- **Architecture Governance & Cross-Platform Guardrails:** Added `docs/ARCHITECTURE.md`, lean `AGENTS.md`, `scripts/check-architecture.py` (covering `shared/`, `macos/`, `android/`, and upcoming `ios/`/`windows/`/`web/`), and architecture guardrail unit tests in `WipaCoreTests.swift`.
- **Local Whisper Multilingual ASR (`sherpa-onnx-whisper-turbo`):** Added offline Thai+English bilingual ASR support to the local sidecar (`scripts/openthai_asr_server.py`, `engine=whisper`, `language=auto|th|en`, automatic 28s chunking), setup script (`scripts/setup-local-whisper.sh`), and `ASREngine.localWhisper` / `MeetingTranscriptionMode.localWhisper` across the macOS app.
- **1-Click Local ASR Model Manager in Settings:** Added inline **Install / Update / Delete** buttons (with live progress, Cancel, actual disk-size badges, and delete confirmation) for both OpenThai 2.0 ASR Streaming and Local Whisper Multilingual in `Settings > AI & Models > Speech (ASR)`. Both setup scripts are now bundled inside `Wipa.app/Contents/Resources/`.
- **Redesigned Settings (`AI & Models` + Synced `General` Tab):**
  - Replaced stacked preset + segmented controls with a collapsible **Quick Mode** bar, interactive **Live Pipeline Strip** (`1. Speech (ASR)` → `2. AI (LLM)` → `3. Slide OCR`) displaying real-time active models and readiness, and a **Unified Sticky Save / Revert Bar** shared across `General` and `AI & Models`.
  - Separated **Active AI Engine** (with inline **Per-Task Routing** and live Ollama offline warning) from **Provider Credentials & Endpoints** (with shared Gemini Audio/Vision/LLM guidance).
  - Added **Thai + English Best (Cloud)** (auto-upgrading `gemini-2.5-flash-lite` to `gemini-2.5-flash` to avoid audio repetition loops) and **Thai + English Hybrid** (free offline Local Whisper Multilingual + fast Cloud/CLI LLM) presets alongside **Balanced**, **Local / Private**, and **Fastest Thai ⚡**, plus smart bilingual auto-routing in `Auto` ASR mode.
  - Added a 1-click **`Switch to gemini-2.5-flash`** guardrail in `Speech (ASR)` whenever `Gemini Audio` is paired with a `lite` Gemini model.
  - Synced `General > System Readiness Overview` to use live active ASR/LLM/OCR summaries instead of hardcoded labels.
- **Cancel-While-Processing HUD & Esc Support:** Added an `✕` cancel button on the Floating HUD during `.processing(...)` states and kept `Esc` cancel active through transcription/polishing so slow or stalled network requests can be aborted cleanly with audio backups preserved.

### Fixed
- **Mixed Thai-English Dictation Phonetic Repair:** Added Thai/English ASR phonetic mishearing repair rules to dictation prompts (`WipaModels.swift` & `shared/prompts/prompts.json`) and prevented `canFastLocalPolish` from bypassing LLM polish when mixed Thai + Latin script is detected.
- **Visible Ollama/OpenThai LLM Offline Warning:** Replaced the silent fallback in `AIService.polishExistingText` (`.openThai`) with a logged warning plus HUD/Status Banner notice whenever local Ollama is unreachable, while still pasting raw text so no speech is lost.
- **Quick Dictation Timeouts:** Tightened quick dictation timeouts to 30s (Gemini Audio/Text, with thinking disabled on 2.5 Flash) and 25s (OpenThai/Ollama) to prevent 3-minute hangs.
- **Quick Setup Presets False Unsaved Banner:** Fixed `SimpleSettingsPresetView` popping up "Preset staged in draft / Save Preset" when editing individual sub-tab fields (`AI (LLM)`, `Speech (ASR)`, `Slide OCR`); the Preset save bar now appears only when a Preset card is actually selected.

## [0.4.0-preview.4] - 2026-12-19

### Fixed
- **Low-Latency Gemini Dictation Polish:** Disabled Gemini thinking (`thinkingConfig`) for Quick Dictate polishing and voice-command text edits on Flash models (`gemini-2.5-flash`, `gemini-2.5-flash-lite`, `gemini-flash-latest`, `gemini-3-*`), eliminating 10–30 second post-release pauses.
- **Hold-to-Talk (`Right ⌥`) Short-Press Race Condition:** Added `isStartingDictation` / `pendingHoldToTalkRelease` synchronization in `WipaCoordinator` so releasing Push-to-Talk while OpenThai ASR WebSocket or mic capture is still initializing immediately stops and finalizes cleanly.
- **Fastest Preset First-Run Safety:** Updated the 1-click **Fastest ⚡** preset in `SimpleSettingsPresetView` to use `Auto` ASR (`80ms` OpenThai Streaming when installed, automatic fallback to on-device Apple Speech for fresh installs without Python `.venv`).

### Security
- **Local MCP Server Hardening:** Removed wildcard `Access-Control-Allow-Origin: *` and enforced strict localhost-only `Host` and `Origin` header validation (`127.0.0.1`, `localhost`, `::1`) in `WipaMCPServerService` to prevent DNS rebinding and cross-origin browser exfiltration.

### Added
- **Automated Unit Tests (`WipaTests`):** Added `macos/Tests/WipaTests/WipaCoreTests.swift` covering MCP localhost `Host`/`Origin` validation, Simple Settings presets & first-run defaults, and Fast Polish eligibility.

## [0.4.0-preview.3] - 2026-12-19

### Added
- **Local MCP Server (`127.0.0.1:38490`):** Built-in zero-dependency Streamable HTTP JSON-RPC 2.0 MCP server exposing read-only tools (`list_meetings`, `get_meeting_detail`, `search_meetings`, `list_recent_dictations`, `list_tasks`) for Antigravity, Claude Code, Cursor, and external AI clients, plus **Copy Agent Install Prompt** & **Copy JSON** in Settings > Integrations.
- **Simple Settings Preset:** Added 1-click **Local / Private**, **Balanced**, and **Fastest** presets in `SimpleSettingsPresetView`, with an **Advanced / Per-Task Routing** toggle.
- **Accidental Start Guard:** Silently ignores accidental short Quick Dictate presses (`< 0.5s` or empty audio) and prompts `Discard / Keep` for very short meeting recordings (`< 15s`, `< 5` words, and no slides).

### Changed & Fixed
- **Modular View Refactoring:** Split `SettingsAndDictionaryView.swift` and `MeetingsView.swift` into cohesive subviews under `Views/Settings/` and `Views/Meetings/`.
- **Clean Build (Zero Warnings):** Resolved the `AVAudioPlayerNode.scheduleBuffer` async context compiler warning in `VoiceIsolationService.swift` via `renderIsolatedSpeechSync(from:)`.

## [0.4.0-preview.2] - 2026-12-16

### Added
- **Auto Meeting Detection & Silence Guard:**
  - Dual-signal meeting detection using `CoreAudio` (`kAudioDevicePropertyDeviceIsRunningSomewhere`) + active conferencing app / browser window matching (Zoom, Google Meet, Microsoft Teams, Slack Huddle, FaceTime, Discord, Webex, LINE) with a non-activating Liquid Glass toast prompt, 4-second debounce, session cooldown, and per-app ignore list.
  - Configurable **Silence Guard** (`3 / 5 / 10 min`) that monitors live audio RMS during active recordings and surfaces an inline amber prompt on the Floating Meeting Mini-Bar to stop & summarize or snooze.
- **Per-Task AI Provider Routing & Expanded LLM / Vision OCR Backends:**
  - Configure independent AI provider & model overrides per workflow (**Quick Text**, **Meeting Summary**, and **Wipa Assistant / Agent**).
  - Added **Antigravity CLI (`agy`)**, **Anthropic Claude API**, **OpenAI-Compatible API** (custom Base URL), **Anthropic-Compatible API** (custom Base URL), and **OpenThai 2.0 Local (Ollama / vLLM)** providers.
  - Added **Gemini Vision** and **Claude Vision** as pluggable Slide OCR engines alongside **OpenThai OCR / Typhoon OCR** and offline **Apple Vision On-Device**.
- **Floating Slide Window Picker & Post-Meeting Controls:**
  - Added an anchored Slide Window Picker panel on the Floating Meeting Mini-Bar to switch slide capture mode or target window mid-call without opening the main window.
  - Added **Live Transcript Reuse** (`reuse_live_transcript` + local diarization alignment for zero double-billing) and optional **Save Meeting Audio** retention control.

### Fixed
- **Non-Blocking Meeting Reprocess Banner & Live Progress:** Replaced the full-pane blocking spinner during meeting processing/reprocessing with a compact top status banner showing real-time per-meeting progress (`Slide OCR X/Y`, transcription chunks, diarization, summarization) while keeping existing Summary, Transcript, Slides, Mind Map, and Ask Wipa tabs fully browsable; added cancellation & incremental saving to batch Slide OCR.
- **Apple Vision Slide OCR Recovery:** Added supported-language filtering and a CPU/explicit-language `.accurate` retry path before falling back to `.fast` (with `usesLanguageCorrection = true`) when macOS Vision throws `CRImageReaderError error 1`, and surfaced `"Apple Vision (Fast)"` honestly in the slide OCR engine badge when degraded.
- **Auto-Slide Capture Reliability & Deduplication:** Prevented unattended auto-capture in `Selected Window` mode from grabbing unrelated system popups (such as `storeuid` rating dialogs) before a window is selected, expanded system-window exclusions, and strengthened perceptual-hash (`dHash`) revisit matching so near-identical frames with minor video/scrubber motion deduplicate instead of saving duplicate JPEGs.
- **Localized Slide Captions:** Replaced hardcoded Thai slide caption prefixes (`สไลด์` / `อัตโนมัติ` / `ลากครอบ` / `หน้าต่าง` / `ทั้งหน้าจอ`) with `L10n.t(...)` so English UI mode produces native English captions.
- **Visible Local Diarization Diagnostics:** Logged a clear warning in `wipa.log` and updated the post-meeting status banner whenever local Pyannote/TitaNet speaker diarization is skipped because the local sidecar is unavailable.
- **Meeting Start Re-entrancy Guard:** Added an `isStartingMeetingRecording` guard around async `ScreenCaptureKit` startup to prevent duplicate recording starts and `AutoSlide` / `LiveMeetingASR` double-restarts.

## [0.4.0-preview.1] - 2026-12-10

### Added
- **Wipa Toolbox (18-Tool Menu Bar UI):** Quick access to Screen OCR, Quick Translate, Mute Mic, Keep Awake, and readiness-aware guards across Toolbox, macOS menus, and Main Window.
- **Live Meeting Copilot & Slide Intelligence:**
  - **Live Slide OCR & Rolling Block Digest Copilot:** Real-time slide OCR and rolling digest summaries during meetings, paired with VAD live transcription and local diarization alignment.
  - **Automatic Unique Slide Capture:** Auto-captures unique slides with dynamic PiP/timer masking and time-synced replay.
  - **Offline Voiceprint Profiles:** Cross-meeting speaker recognition using local voiceprint profiles.
  - **Voice Isolation & Playback Tools:** Voice Isolation, re-transcribe, translate, audio track switcher, playback sync, and chunked map-reduce summarization for long meetings.
  - **Expandable Live Transcript & Mini-Bar Drawer:** Full-pane live transcript, expandable mini-bar caption, and Oldest/Newest sort toggle.
- **Task Board & Wipa Assistant Upgrades:**
  - **Task Group Manager & Editor:** 3-level collapsible task groups, task tags, search/filter/sort, priority picker, and cleanup actions.
  - **Assistant Enhancements:** Native `open_app` tool, `--run-assistant` launch support, running timer, activity deletion, and `thClaws` CLI provider with session persistence and bot routing.
- **Redesigned Settings & Live Model Discovery:**
  - 5 sticky Settings tabs with AI/ASR/OCR sub-tabs, Readiness overview, Draft → Test → Save/Revert flow, and a consolidated **Library** tab (Dictionary, Snippets, Voiceprints).
  - Dynamic model discovery for Gemini API, OpenAI API, Claude CLI, and Codex CLI.
  - Auto-start and clean shutdown of the Local OpenThai ASR sidecar tied to the `Wipa.app` lifecycle.

### Fixed
- **Live ASR & Audio Capture:** Local-first live ASR routing and improved `AudioBufferList` PCM extraction.
- **Window & UI Reliability:** Single-instance main window enforcement, non-blocking Stop button for isolated dictation/assistant streams, auto-heal for stuck meeting processing states, and complete Thai/English localization across the Floating HUD and all views.

## [0.3.1] - 2026-11-29

### Added
- **Separate Bilingual Public Documentation (English + Thai):**
  - [README.md](README.md) (English) & [README.th.md](README.th.md) (ภาษาไทย) with top language switcher links.
  - [docs/USER_GUIDE.md](docs/USER_GUIDE.md) (English) & [docs/USER_GUIDE.th.md](docs/USER_GUIDE.th.md) (ภาษาไทย).
  - Language-aware in-app Help links automatically open the matching English or Thai guide based on the active app language.

## [0.3.0] - 2026-11-29

### Added
- **Pro Quick Dictate Suite:**
  - **Hold-to-Talk & Double-Tap Hands-Free Lock:** Hold Right `⌥` (configurable to `Fn`, Right `⌘`, Right `⌃`) to speak and release to paste, or double-tap to lock hands-free mode with combo-key safety guard.
  - **App & Context-Aware Smart Tone + AI Prompt Mode:** Automatically detects active macOS app, window title, and text around cursor via Accessibility to adapt tone (Casual for LINE/Slack, Formal for Mail/Docs, Technical for IDEs/Terminals, Structured `AI Prompt` for interactive AI chats & agents).
  - **Voice Command Mode (Voice Edit Selection):** Highlight text in any app and speak an edit instruction to transform and replace it in place.
  - **Voice Snippets:** Multi-line template expansion with dynamic `{{date}}`, `{{time}}`, `{{weekday}}`, and `{{iso_date}}` variables (instant `<0.05s` exact match expansion).
  - **Fast Polish Mode (`เร็วสุด ⚡`):** Sub-second local cleanup for short utterances + fast model routing with latency badges on dictation history cards.
  - **Clipboard Preservation, `Esc` Cancel, Audio Earcons & Voice Auto-Submit:** Restores previous clipboard after `⌘V`, supports `Esc` cancel, plays gentle macOS earcons, and supports trailing `"ส่งเลย"` / `"send it"` auto-Enter submission.
- **Meeting Intelligence Upgrades:**
  - **System-Only Recording Mode & Live Audio Metering:** 3 aligned audio modes (`ไมค์+ในเครื่อง`, `ในเครื่อง`, `ไมค์`) with real-time RMS waveform metering for system audio.
  - **Local Voiceprint Speaker Diarization:** Offline Pyannote 3.0 + TitaNet speaker diarization (`POST /v1/transcribe_diarized`) separating `Speaker 1, 2, 3...` across all recording modes.
  - **Floating Meeting Mini-Bar:** Draggable Liquid Glass panel with auto-minimize main window, toggleable expand/collapse button, live slide thumbnail preview toast, and cancel recording with explicit confirmation.
  - **3-Mode Slide Capture + Global Hotkey (`⌥S`):** Full Screen (hiding Wipa), Selected Window, and interactive Drag-to-Crop (`screencapture -i -x`), plus live thumbnail strip in the recording card.
  - **Pluggable Slide OCR:** Supports **OpenThai OCR / Typhoon OCR** (Ollama / llama.cpp / vLLM OpenAI-compatible Vision API) with automatic fallback to **Apple Vision On-Device OCR**, feeding slide content into summaries, search, and `Ask Wipa`.
  - **1-Click Speaker Rename & Click-to-Seek Audio:** Rename any speaker across the entire transcript and summary in 1 click, and click any transcript or slide timestamp to jump playback immediately.
  - **1-Click Export & Follow-Up:** Copy for LINE/Slack, export Markdown with embedded slide assets to `~/Documents/WipaNotes`, draft follow-up emails in Apple Mail, and batch-send Action Items to Wipa Assistant.
- **Full Bilingual Thai / English UI & Native macOS Menu Bar:**
  - Live Thai / English interface switcher (`L10n`), bundled `en.lproj` + `th.lproj` and `CFBundleLocalizations` so native macOS system menus match cleanly with zero mixed languages.
  - Complete macOS Top Menu Bar (`⌘,`, `⌘1–⌘5`, `⌘I`, `⌘⇧E`, `⌘⇧R`, `⌘⇧H`, `⌘?`), built-in **Quick Guide & Shortcuts sheet (`⌘?`)**, [docs/USER_GUIDE.md](docs/USER_GUIDE.md), and [docs/BACKLOG.md](docs/BACKLOG.md).

## [0.2.0] - 2026-11-28

### Added
- **Brand Identity & Assets:** โลโก้ Frosted Crystal `Wi` ([Assets/AppIcon.icns](Assets/AppIcon.icns), [Assets/AppIcon.png](Assets/AppIcon.png)), เวกเตอร์ [Assets/WipaLogo.svg](Assets/WipaLogo.svg), [Assets/WipaMark-Mono.svg](Assets/WipaMark-Mono.svg), ไอคอน Menu Bar ขาวดำแบบ Monochrome Template และคู่มือ [docs/BRAND_GUIDE.md](docs/BRAND_GUIDE.md)
- **Liquid Glass & Quiet Luminance UI:** ระบบธีม [WipaTheme.swift](Sources/Wipa/Theme/WipaTheme.swift), หน้าต่างกระจกโปร่งแสงไร้ขอบ Titlebar, Sidebar แคปซูลกระจกเงา, ปุ่มไมค์ 3D Prism Orb, Floating Liquid Glass HUD พร้อมตัวเลือกโหมดสี (`ตามระบบ / สว่าง / มืด`) และระดับความใส 3 แบบ (`Quiet Glass / Liquid Gloss / Prism Crystal`)
- **Diagnostic Logger (`WipaLogger`):** บันทึกการทำงานและข้อผิดพลาดลง `~/Library/Logs/Wipa/wipa.log` + `OSLog` พร้อมหน้าต่างดู/คัดลอก/เปิดไฟล์ Log ในหน้าตั้งค่า
- **Customizable Global Hotkeys:** เลือกเปลี่ยนคีย์ลัดได้ในหน้าตั้งค่า (ค่าเริ่มต้นใหม่ `⌥D` พิมพ์เสียง และ `⌥A` ผู้ช่วยวิภา เพื่อไม่ชน `⌥Space` ของ ChatGPT Desktop) พร้อมแจ้งเตือนเมื่อคีย์ลัดชน

### Fixed
- **OpenThai 2.0 ASR Streaming Server:** Preload โมเดล ONNX ตั้งแต่เปิดเซิร์ฟเวอร์ (`/health` รายงาน `"ready": true`) และปิด WebSocket สมบูรณ์ (`code=1000`) หลังส่ง `is_final: true`
- **Long Dictation Reliability:** เพิ่มระบบหั่นไฟล์เสียงอัตโนมัติทีละ 45 วินาทีสำหรับ Apple Speech (แก้ปัญหาพูดเกิน 60 วินาทีแล้วได้ค่าว่าง), ล็อก `isBusy` กันกดอัดซ้อน, และเก็บข้อความดิบ/ไฟล์เสียงสำรองไว้เสมอเมื่อ LLM เกลาคำไม่สำเร็จ
- **Fail-Loud Config Validation:** แสดงแถบแจ้งเตือนชัดเจนเมื่อเลือก Provider ที่ยังไม่ได้ใส่ API Key หรือ CLI ไม่พร้อม พร้อมย่อข้อความ Error ของ CLI ให้อ่านง่าย
- **Narrow Window Layout:** แก้ปัญหาป้าย `แหล่งเสียง` โดนบีบแนวตั้ง, ปรับคอนทราสต์แถวที่เลือกบน Sidebar และป้องกันข้อความคีย์ลัดตัดบรรทัด

## [0.1.0] - 2026-11-28

### Added
- แอป Native macOS (Swift + SwiftUI) สำหรับ **Wipa (วิภา)** พร้อมแถบเมนู (Menu Bar) และแถบลอย (Floating HUD)
- **พิมพ์เสียง (Quick Dictate):** ถอดเสียงสด, เกลาคำตามสไตล์, คำศัพท์ส่วนตัว (My Vocabulary) และพิมพ์อัตโนมัติลงแอปที่เปิดอยู่ (`⌘V`)
- **บันทึก & สรุป (Voice Notes & Meetings):** อัดเสียงประชุมไร้บอท (`ScreenCaptureKit` ไมค์ + เสียงระบบ), แยกแทร็กผู้พูด, ปุ่มเก็บภาพสไลด์พร้อมแกลเลอรี, สรุปตามเทมเพลต, Action Items, Mind Map และแชทถาม-ตอบ Ask Wipa
- **ผู้ช่วยวิภา (Wipa Assistant):** สั่งงานด้วยเสียงและข้อความ เชื่อมต่อ Task Board, Apple Reminders, Apple Calendar, Mail, Markdown Notes, macOS Shortcuts และ Webhook
- รองรับ **OpenThai 2.0 ASR Streaming**, **OpenThai 2.0 LLM (Ollama/vLLM)**, **Claude Code CLI**, **Codex CLI**, **Gemini API**, **OpenAI API** และ **Apple Speech On-Device**
- เอกสาร [Platform Capability Matrix](docs/PLATFORM_MATRIX.md) และ [Release Policy](docs/RELEASE_POLICY.md)
