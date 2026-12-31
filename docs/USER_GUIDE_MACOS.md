🌐 **English** | [ภาษาไทย](USER_GUIDE_MACOS.th.md)

# Wipa — Complete User Guide (English)

**Wipa** (`v0.4.0-preview.11`) is a native macOS **Voice Intelligence** application unifying Quick Dictate, Bot-Free Meeting Intelligence, Wipa Assistant, and a 19-tool Menu Bar Toolbox — built for mixed Thai-English workflows with live **English / Thai** UI switching and optional offline AI models.

---

## Table of Contents
1. [Installation & macOS Permissions](#1-installation--macos-permissions)
2. [Quick Dictate](#2-quick-dictate)
3. [Bot-Free Voice Notes & Meetings](#3-bot-free-voice-notes--meetings)
4. [Wipa Assistant & Task Board](#4-wipa-assistant--task-board)
5. [Wipa Toolbox (19-Tool Menu Bar UI)](#5-wipa-toolbox-19-tool-menu-bar-ui)
6. [Settings, Library & External Local AI Models](#6-settings-library--external-local-ai-models)
7. [Keyboard Shortcuts Reference](#7-keyboard-shortcuts-reference)
8. [Troubleshooting](#8-troubleshooting)

---

## 1. Installation & macOS Permissions

### Option A: Install Preview Release (macOS 14+, Apple Silicon)
1. Download the latest `.dmg` or `.zip` from **[GitHub Releases](https://github.com/BBM-Co-ORG/getWipa/releases)**.
2. Open the `.dmg` and drag **Wipa.app** into **Applications** (or unzip `Wipa-*.zip` and move `Wipa.app` to `/Applications`).
3. Because preview builds are ad-hoc signed (not yet Apple-notarized), clear the quarantine flag once before first launch:
   ```bash
   xattr -cr /Applications/Wipa.app
   open /Applications/Wipa.app
   ```

### Option B: Build & Launch from Source
```bash
./scripts/build-macos.sh
open build/Wipa.app
```

### Recommended macOS Permissions (`Settings ⌘,` > Permissions & Hotkeys)
| Permission | Purpose |
|---|---|
| **Microphone** | Quick Dictate, meeting recording, and voice commands |
| **Accessibility** | Auto-Paste (`⌘V`), clipboard preservation, App-Aware Smart Tone, Voice Edit Selection, and Hold-to-Talk |
| **Screen & System Audio Recording** | Bot-free system audio capture (`ScreenCaptureKit`), slide screenshots, and Screen OCR |
| **Apple Speech Recognition** | Offline transcription in On-Device mode |

### Switching App & Menu Language (English / Thai)
- Change language live in **Settings (`⌘,`) > General > App & Menu Language** or via the top Menu Bar **`View > Language`**.
- Supports **System Default**, **English**, and **ภาษาไทย (Thai)**.
- If you switch to a different language than the one macOS launched with, click **Restart Now** in Settings so all native macOS system submenus (`Edit / Window / About`) switch 100%.

---

## 2. Quick Dictate

### Two Ways to Trigger (Both Active Simultaneously)
1. **Hold-to-Talk (Recommended):**
   - Press and hold **Right `⌥ Option`**, speak naturally, and **release to polish & paste immediately**.
   - **Hands-Free Lock (Double-Tap):** Double-tap **Right `⌥`** to lock recording for longer thoughts; tap once again to finish and paste.
   - Change the Hold-to-Talk key to `Fn / Globe`, Right `⌘`, or Right `⌃` in **Settings (`⌘,`) > Permissions & Hotkeys**.
2. **Toggle Hotkey:**
   - Press **`⌥D`** to start listening and press **`⌥D`** again to finish and paste.
3. **Instant Cancel (Recording & Processing):** Press **`Esc`** (or click **`✕`** on the Floating HUD) at any time — both while recording and while transcribing/polishing — to abort cleanly without pasting (audio backups are preserved if cancelled mid-processing).

### Pro Dictation Capabilities
- **App-Aware Smart Tone & AI Prompt Mode:**
  - Set style to **`Auto by App (Smart Tone)`** so Wipa detects your active app, window title, and nearby text:
    - **LINE / Slack / Discord / WhatsApp** → concise Casual chat tone
    - **Mail / Gmail / Outlook / Docs** → structured Formal prose
    - **VS Code / Xcode / Terminal** → Technical tone preserving identifiers, flags, and file paths
    - **ChatGPT / Claude / Antigravity / Cursor / Gemini** → crisp structured **AI Prompt** format
- **Mid-Sentence Backtrack & Self-Correction:** Speak naturally and change your mind mid-sentence (*"meet at 2 PM, wait actually make that 3:30"*) — Wipa outputs only your final intent.
- **Voice Edit Selection (Command Mode):** Highlight existing text in any app and trigger dictation to speak an edit command (e.g., *"make this more polite"*, *"translate to Thai"*, *"turn into 3 bullets"*) — Wipa replaces the selection in place.
- **Voice Auto-Submit (`"send it"` / `"ส่งเลย"`):** End a spoken message with *"send it"*, *"submit now"*, or *"ส่งเลย"* to strip the cue, paste the message, and press `Enter` automatically (toggleable in Quick Dictate).
- **Mixed Thai-English Phonetic Repair:** Dictation polishing automatically repairs Thai-script phonetic mishearings of English words (e.g. `"แค้นอยู่ speak ไทย"` → `"Can you speak Thai?"`) and routes mixed Thai + Latin utterances through AI polishing even in Fast Polish mode.
- **Fast Polish Mode (`Fast ⚡`):** Short clean single-language utterances polish locally in **`< 0.1s`**, while longer, backtrack, or mixed Thai-English sentences use fast model routing.
- **Visible Local LLM Fallback Warning:** If **OpenThai Local (Ollama)** is selected while Ollama is offline, Wipa still pastes the raw transcript so nothing is lost and displays a clear HUD/status warning that AI polishing was skipped.
- **Preserve Clipboard:** Automatically snapshots and restores your previous clipboard contents after Auto-Paste (`⌘V`).
- **Library — Dictionary, Voice Snippets & Voiceprints (`⌘4`):**
  - Open the top-level **Library** section in the Sidebar (`⌘4`) to manage custom names, acronyms, and project terminology.
  - Create multi-line **Voice Snippets** with dynamic variables (`{{date}}`, `{{time}}`, `{{weekday}}`, `{{iso_date}}`). Exact trigger phrases expand instantaneously in `< 0.05s`.

---

## 3. Bot-Free Voice Notes & Meetings

### 3 Bot-Free Audio Sources
| Mode | Best For |
|---|---|
| **Mic + System** | Online meetings (Zoom, Google Meet, Teams, Slack Huddle) — works even with headphones, zero bots joining the call |
| **System Only** | Lectures, YouTube videos, podcasts, or clean system audio without microphone room noise |
| **Mic Only** | In-person meetings or voice memos |

### Auto Meeting Detection & Silence Guard
- **Auto Meeting Detection:** Uses `CoreAudio` mic-in-use detection paired with active conferencing app/browser window matching (Zoom, Google Meet, Microsoft Teams, Slack Huddle, FaceTime, Discord, Webex, LINE) to pop a lightweight non-activating Liquid Glass toast (*"Meeting detected — Start bot-free recording now?"*) with **Record**, **Dismiss**, and **Ignore App** actions.
- **Silence Guard:** Monitors live audio levels while recording; if sustained silence reaches your configured threshold (**3 / 5 / 10 minutes** in **Settings (`⌘,`) > Permissions & Hotkeys**), an amber banner appears on the Floating Meeting Mini-Bar offering **Stop & Summarize** or **Keep Recording** (auto-dismisses immediately if speech resumes).

### Floating Meeting Mini-Bar & Live Meeting Copilot
- When recording starts (or press **`⌘⇧R`**), the main Wipa window auto-collapses into a compact draggable Liquid Glass bar (Horizontal or Vertical) whose secondary drawers (`Live Transcript`, `Slide Gallery`, `Slide Preview`) float in a tightly-sized child panel so empty areas underneath remain natively click-through:
  - **`⏸ / ▶`** Pause / Resume
  - **`★`** Bookmark Highlight (`⌘⇧H`)
  - **`📷 Slide | 🗂 | ▾`** Capture Slide (`⌥S`), toggle the **Live Slide Gallery** ON/OFF (newest-first thumbnails with **Star**, Open Full, and confirmed Delete), and open the Mode/Window picker
  - **Expandable Live Caption Drawer & Real-Time Bilingual Translation:** Toggle live captions and **Live Translate** directly from the mini-bar or the Live Meeting header — choose Source Language (`Auto`, `EN`, `TH`, `JA`, `KO`, `ZH`, etc.), Target Language (`TH`, `EN`, `JA`, `KO`, `ZH`), **Apple Live Stream (~1s)** vs. **Local Whisper**, **Apple Offline (~0.15s)** vs. **Wipa AI**, and optional **3-stage timing**. Every settled clause is saved with its `translatedText` into the Meeting Note alongside full audio, slides, and summary.
  - **`✕`** Cancel & discard recording (always asks confirmation first)
  - **`■ Stop`** Stop recording, restore main window, and generate summary
  - **`⤢ / ⤡`** Toggle show/hide main Wipa window
- **Live Slide OCR & Rolling Block Digest Copilot:** While the meeting is in progress, Wipa runs local-first VAD live transcription with overlap deduplication and diarization alignment, extracts text from captured slides in real time, and generates rolling block digest summaries so you can catch up mid-call.

### Automatic Unique Slide Capture, Selective Framing, Live Monitor & Pluggable Slide OCR
- **Automatic Unique Slide Capture & Occlusion/Blank-Frame Guard:** Automatically detects and captures unique slides during screen sharing with dynamic PiP/timer masking (`>= 4/8` moving tiles), off-main-thread perceptual-hash (`dHash`) revisit deduplication with drift protection, fast 1-tick commit on steady full-slide flips, and time-synced replay. When you switch away to another app or Space and macOS/Chromium renders a blank or black video canvas, Wipa cleanly skips blank frames instead of polluting your deck and preserves your exact selected window across Spaces without hijacking unrelated browser windows.
- **Live Watching Monitor & Visual Window Picker (`⌥S`):** Open the Floating Slide Gallery to monitor a **live 16:9 preview** of what Wipa is watching alongside a 🟢/🟡/🔴 health badge (`Watching`, `Hidden (skipping blank)`, `Window lost — pick one`) and a 1-click **Change / Pick** button. The Slide Window Picker shows **live thumbnails** of open windows, multi-monitor **Display chips** in Full Screen mode, and **Selective Framing**:
  1. **Whole Window / Full Screen** — full window or selected display (hiding Wipa automatically)
  2. **No Chrome** — trims top browser tabs/bookmarks (~12%) so Zoom Web / Google Meet looks clean
  3. **Slide Area (Lock Region)** — drag once over *just* the slide viewport (excluding Zoom menus and audience panels); anchored in window-relative coordinates so it follows window moves and resizes for both Auto Slide and manual captures
  4. **One-Shot Drag to Crop (`Crop`)** — interactive crosshair capture (muted shutter sound, `Esc` to cancel)
- Each capture pops a **Live Thumbnail Preview Toast** (and appears at the front of the newest-first **Live Slide Gallery** and main-window slide strip) with **Star / Starred** toggle (manual snaps are no longer auto-starred — mark only the slides you want highlighted), Open Full, and Delete buttons. Starred slides sync with meeting highlights and display a gold **Starred** badge in the post-meeting Slides tab.
- Captured slides are automatically OCR'd (or re-processed anytime via **Slide OCR** in the Slides tab) using **OpenThai OCR / Typhoon OCR**, **Gemini Vision**, **Claude Vision**, or offline **Apple Vision On-Device**, feeding slide text and numbers into the meeting summary, search bar, and **Ask Wipa**.

### Post-Meeting Intelligence & Audio Playback Tools
- **Non-Blocking Background Processing & Live Progress Banner:** When summarizing or re-transcribing a long meeting, Wipa runs in the background and shows a compact top status banner with real-time progress (`Slide OCR X/Y`, transcription chunks, diarization, summarization) and a Stop button — so you can keep browsing existing Summary, Transcript, Slides, Mind Map, and Ask Wipa tabs without losing screen access.
- **Zero Double-Billing Live Reuse & Optional Audio Retention:** Reuses your live transcript with offline local diarization alignment (`reuse_live_transcript`) to avoid duplicate ASR work, and lets you choose whether to keep or auto-discard meeting audio files after processing.
- **Offline Speaker Diarization & Voiceprint Profiles:** Separates `Speaker 1, 2, 3...` locally using Pyannote 3.0 + TitaNet, and recognizes recurring teammates automatically across meetings using **Offline Voiceprint Profiles** (`⌘4` > Voiceprints). If the local sidecar is offline when a recording ends, Wipa logs a warning in `wipa.log` and shows a status notice while continuing straight to summarization.
- **1-Click Speaker Rename:** Click any speaker badge (`Speaker 1 ✎`) to rename across the entire transcript and summary at once.
- **Audio & Transcript Tools:** Includes **Voice Isolation**, **Audio Track Switcher** (Mic / System / Mix), **Re-transcribe**, **Translate**, **Click-to-Seek** timestamps (`▶ 00:45`) synced with playback and slides, and **Chunked Map-Reduce Summarization** for long multi-hour meetings.
- **1-Click Export (`Export ▾` or `⌘⇧E`):**
  - Copy clean summary for **LINE / Slack**
  - Copy or export full **Markdown** (`.md` + slide PNGs copied into `assets/`) to `~/Documents/WipaNotes`
  - **Draft Follow-Up Email** in Apple Mail with summary, action items, and slide attachments
  - Batch-send all Action Items to **Wipa Assistant** in one click

---

## 4. Wipa Assistant & Task Board

Press **`⌥A`** globally or open **Wipa Assistant (`⌘3`)** to run macOS actions by voice or text:
- **Wipa Task Board & Task Group Manager:** Organize tasks in **3-level collapsible task groups**, attach tags, set priorities, search/filter/sort, and run quick cleanup actions.
- **macOS & Cloud Actions:**
  - Open macOS apps natively (`open_app`)
  - Add **Apple Reminders** & schedule **Apple Calendar** events
  - Draft emails in **Apple Mail**
  - Save Markdown notes to `~/Documents/WipaNotes`
  - Run **macOS Shortcuts** or call **Webhooks** (n8n, Make, or custom APIs)
  - Supports local CLI providers including Claude Code CLI, Codex CLI, and `thClaws` CLI (with session persistence and bot routing), plus `--run-assistant` launch support.

---

## 5. Wipa Toolbox (20-Tool Menu Bar UI)

Click the **Wipa icon in the macOS Menu Bar** to open the **Wipa Toolbox** — 20 quick-access tools organized into 6 categories with pinning, recent history, grid/list toggle, shortcut hints, and readiness-aware guards:

| Category | Tools |
|---|---|
| **Voice** | Quick Dictate, AI Prompt Dictate, **Prompt Enhancer**, Voice Edit Selection, Copy Last Dictation |
| **Meetings** | Record Meeting (Mic + System), Record System Audio, Record Voice Memo, Import Audio |
| **Capture & OCR** | **Screen OCR** (drag-to-copy text from any screen), Capture Slide (Full / Window / Area) |
| **Assistant** | Voice Assistant, **Quick Translate**, **Live Video Subtitles** |
| **Export** | Copy Summary for Chat, Draft Follow-Up Email |
| **System** | **Mute Microphone**, **Keep Awake** (prevent display sleep) |

### Live Video Subtitles (Standalone Real-Time Dual-Language Bar)
Launch **Live Video Subtitles** from the Toolbox to listen to any playing video (YouTube, Netflix, VLC movies, courses, webinars) with **0 MB disk writes** (stream-only capture):
- **Draggable Always-on-Top Rolling Bar:** Grab the 6-dot grip or any background area to move the translucent subtitle bar anywhere over your video; displays **2–3 rolling bilingual turns** (previous 1–2 turns dimmed above + active turn bright below) with full text wrap and auto-scroll.
- **Configurable Pause Split (`⏱ 1.6s ▾`) & Live Speaker-Change Badges (`S1 / S2`):** Adjust the silence duration (`0.6s – 3.0s`) right on the bar to avoid mid-sentence cuts during dramatic movie pauses, and toggle real-time **TitaNet speaker-change detection** (`person.2.fill`) to color-code turns when voices change.
- **Fast Real-Time Streaming (~1s) vs. Local Whisper:**
  - Pick an explicit source language (`EN`, `KO`, `JA`, `ZH`, `TH`, `VI`, `ES`, `FR`, `DE`) to use **Apple Speech Streaming (~1s)** with instant language switching and **Apple On-Device Translation (~0.15s, free offline on macOS 15+)** (includes a 1-click **Download Pack** button when a language pack is not yet installed).
  - Pick **`Auto`** or switch ASR to **Local Whisper** for mixed-language clips or movies with heavy background music/soundtracks, and switch translator to **Wipa AI** for context-aware technical jargon.
- **3-Stage Timing Telemetry (`clock` toggle), History & Save:** Toggle the clock icon to inspect per-line latency (`Audio → ASR → Trans • Total`), open the expandable bilingual history drawer to copy all lines, or click **Save** to store the bilingual transcript as a Wipa Library note.

---

## 6. Settings, Library & External Local AI Models

Open **Settings (`⌘,`)** (or press **`⌘4`** to jump straight to **Library**) to access 7 responsive tabs (automatically adapting to **Compact Mode `⌘\`** with stacked pickers, 2×2 pipeline/KPI grids, and single-column cards):
1. **General:** Collapsible Quick Setup Presets (**Thai + English Best**, **Thai + English Hybrid**, **Balanced**, **Local / Private**, **Fastest Thai ⚡**), compact System Readiness summary, First-Run Setup Wizard launcher, Language, Appearance, and Liquid Glass finish.
2. **AI & Models:** Current Mode pill, interactive **Live Pipeline Strip** (`1. ASR` → `2. LLM` → `3. OCR` → `4. Cost`, 2×2 grid in Compact Mode) showing live active models & readiness, **Active AI Engine** (with inline **Per-Task Routing**), expandable **Advanced: Provider Credentials & API Keys** (including **Auto/Manual Background Ollama Manager** for `ollama serve`), **Gemini Audio `flash-lite` guardrail**, **1-Click Local ASR Model Manager**, and a **Unified Sticky Save / Revert Bar** at the bottom.
3. **Meetings:** Dedicated Meeting Copilot settings — auto meeting detection, silence guard & 10s auto-stop, max recording duration cap, cost-safety guard, live meeting mode, post-meeting ASR reuse, and live caption/digest toggles.
4. **Library (`⌘4`):** Central hub for **Personal Dictionary**, **Voice Snippets**, and **Voiceprint Profiles**.
5. **Permissions & Hotkeys:** macOS permission checks (including macOS 27's **System & App Protection Override** Accessibility flow) and global shortcut customization.
6. **Integrations:** Workspace notes folder, Local MCP Server, macOS Shortcuts, Wasm Plugins, and Webhook endpoints.
7. **Diagnostics:** Quick access to diagnostic logs (`wipa.log`) and sidecar health.

> **Unified Hero Cards & Responsive Layout (`⌘\`):** Across **both Expanded and Compact modes**, all three workspaces share the same **Hero Card + list/workspace** rhythm (**Dictate** blue mic orb, **Voice Notes** red **Record Hero Card** with inline audio source/import/options, and **Assistant** `Run Command` box). In **Compact Mode (`⌘\`)** (`< 640pt`) Wipa switches to a streamlined 2-row top chrome, and whenever the active content pane narrows below `640pt` (including half-screen Expanded windows `640–850pt` with the sidebar open), Settings, Library, Usage & Cost, Dictate, and Assistant automatically adapt to stacked pickers, 2×2 grids, and single-column cards.

All external model weights live outside `Wipa.app` in `~/Library/Application Support/Wipa/Models/`.

### 6.1 Local ASR Models (OpenThai 2.0 Streaming + Local Whisper Multilingual + Diarization)
Manage models directly inside **Settings (`⌘,`) > AI & Models > Speech (ASR)** with **1-Click Install / Update / Delete** (or via CLI scripts):
```bash
./scripts/setup-openthai-asr.sh      # OpenThai 2.0 Streaming (Thai + Diarization, ~650 MB)
./scripts/setup-local-whisper.sh     # Local Whisper Multilingual (Offline TH + EN, ~550 MB)
./scripts/run-openthai-asr.sh        # Manual start (optional)
```
- **Two Local Models in One Sidecar:**
  - **OpenThai 2.0 ASR Streaming** (`openthai2.0-asr-streaming/`): real-time WebSocket `/v1/live` — fastest for Thai-only dictation and diarized Thai meetings.
  - **Local Whisper Multilingual** (`whisper-multilingual/`): `sherpa-onnx-whisper-turbo` via `POST /v1/transcribe` (`engine=whisper`) — best for 100% offline mixed Thai + English and English speech (lazy-loaded on first use).
- **Smart Bilingual Auto-Routing:** When ASR is set to **Auto** and Audio Language is **Auto (Thai + English)** or **English**, Wipa automatically routes to **Local Whisper Multilingual** if installed; otherwise it uses **OpenThai 2.0 Streaming** (or Apple Speech if the sidecar is offline).
- **Auto-Managed Sidecar Lifecycle:** Enable **Auto-start Local ASR** in Settings so `Wipa.app` automatically starts the local ASR sidecar on launch and shuts it down cleanly on quit.
- Verify health manually at `http://127.0.0.1:18081/health` (`"ready": true`, `"whisper_ready": true`, `"diarization_ready": true`).

### 6.2 Slide OCR (OpenThai OCR / Typhoon OCR / Apple Vision)
Configure in **Settings (`⌘,`) > AI & Models > Slide OCR**:
- **Auto (Recommended):** Uses OpenThai OCR / Typhoon OCR when your local Ollama / `llama-server` / vLLM endpoint is running, and seamlessly falls back to **Apple Vision On-Device** when offline (with automatic CPU `.accurate` retry and language-corrected `Apple Vision (Fast)` fallback badge if macOS Vision `.accurate` fails).
- Compatible OpenAI-style Vision OCR models:
  - `iapp/openthai2.0-ocr-markdown` / `iapp/openthai2.1-ocr-markdown`
  - `scb10x/typhoon-ocr-7b` / `typhoon-ai/typhoon-ocr1.5-2b`

### 6.3 AI Usage & Cost Control (`Settings ⌘,` > AI & Models > 4. Usage & Cost)
- Automatically records every LLM, ASR, Vision OCR, and CLI call into a local **SQLite3 WAL ledger** (`~/Library/Application Support/Wipa/usage.db`), including Gemini audio-modality input tokens and Anthropic 1.25x cache-creation tokens.
- Tracks three billing modes: **API Metered** (actual token/audio cost from provider responses, including remote OpenThai endpoints), **Local Free** (`$0` plus estimated cloud savings), and **CLI Plan** (`agy`, `claude`, `codex`, `thClaws`).
- **Monthly Budget Guard:** Set a monthly budget directly in your chosen display currency (`THB ฿` or `USD $`), enable **Hard Budget Cap** (blocks paid LLM + Slide OCR APIs when reached), optionally enable **Auto-Fallback to Local**, and receive proactive **80% / 100%** banners & macOS notifications.
- **Cost Visibility Everywhere:** View monthly spend in the **Toolbox** footer and **Main Sidebar**, see per-item cost badges on every **Dictation** card and **Meeting Note** row, and preview **pre-flight estimated API costs** before clicking **Summarize** or **Translate**.
- Adjust the `1 USD = ฿...` exchange rate inline or override model prices locally via `~/Library/Application Support/Wipa/pricing_override.json` (see `docs/COST_CONTROL.md`).

### 6.4 Sandboxed Wasm Plugins (`Settings ⌘,` > Integrations > Wasm Plugins)
- Runs external ABI v1 `.wasm` plugins inside a pure-Rust **`wasmi` sandbox** with strict **Fuel Metering** (stops infinite loops), **Memory Caps**, and **Zero Network / Filesystem access** by default.
- Drop custom plugin folders (`manifest.json` + `plugin.wasm`) into `~/Library/Application Support/Wipa/Plugins/` and click **Rescan** or **Test Run** right inside Settings.
- Ships with an example 60 KB plugin (**Thai Executive Brief Formatter**) bundled automatically when built with `./scripts/build-core.sh && ./scripts/build-macos.sh`.

---

## 7. Keyboard Shortcuts Reference

| Shortcut | Action |
|---|---|
| **Right `⌥` (Hold)** | Hold-to-Talk: hold to speak, release to polish & paste |
| **Right `⌥` (Double-Tap)** | Hands-Free Lock: tap twice to lock, tap once to paste |
| **`⌥D`** | Toggle Quick Dictate (or Voice Edit if text is selected) |
| **`⌥A`** | Trigger Wipa Assistant voice command |
| **`⌥S`** | Capture slide snapshot during active meeting (works globally) |
| **`Esc`** | Cancel active dictation or voice command without pasting |
| **`⌘1` – `⌘5`** | Switch views: Quick Dictate / Voice Notes / Assistant / Library (Dictionary, Snippets, Voiceprints) / Settings |
| **`⌘,`** | Open Settings |
| **`⌘⇧R`** | Start Meeting Recording (Mic + System Audio) |
| **`⌘⇧H`** | Add highlight bookmark while recording |
| **`⌘I`** | Import meeting audio file |
| **`⌘⇧E`** | Export current meeting summary to Markdown + slides |
| **`⌘?`** | Open in-app Quick Guide & Shortcuts |

---

## 8. Troubleshooting

1. **macOS says *"Wipa.app is damaged and can't be opened"* on a preview build:**
   - Preview builds are ad-hoc signed (not yet notarized). Run `xattr -cr /Applications/Wipa.app` once in Terminal, then open Wipa normally.
2. **Auto-Paste (`⌘V`) or Hold-to-Talk stops working after updating or rebuilding `Wipa.app`:**
   - Ad-hoc builds change the app's code signature hash. Open **System Settings > Privacy & Security > Accessibility**, remove (`-`) the old `Wipa` entry, and add (`+`) the new `Wipa.app`.
3. **System audio, Screen OCR, or slide capture fails:**
   - Grant permission to `Wipa` in **System Settings > Privacy & Security > Screen & System Audio Recording** and relaunch Wipa.
4. **Inspecting Diagnostic Logs:**
   - Open **`Help > Open Diagnostic Log (wipa.log)`** or **Settings (`⌘,`) > Diagnostics** (`~/Library/Logs/Wipa/wipa.log`).
