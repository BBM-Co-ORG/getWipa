🌐 **English** | [ภาษาไทย](README.th.md)

# Wipa (วิภา) — Voice Intelligence for macOS

**Wipa** is a native macOS app (Swift + SwiftUI) crafted with a **Quiet Luminance & Liquid Glass** aesthetic that unifies three voice-driven workflows in one lightweight app — with native Thai-English intelligence, live **English / Thai** UI switching, and optional offline local AI models.

📖 **[Read the Complete macOS User Guide (English)](docs/USER_GUIDE_MACOS.md)** · **[อ่านคู่มือ macOS ภาษาไทย](docs/USER_GUIDE_MACOS.th.md)**

---

## Key Capabilities (v0.4.0-preview.11)

### 1. Quick Dictate (`Right ⌥` Hold-to-Talk / `⌥D`)
- **Hold-to-Talk & Hands-Free Lock:** Hold **Right `⌥`** (configurable to `Fn`, Right `⌘`, or Right `⌃`) to speak and release to polish & paste instantly — or double-tap to lock hands-free recording. Press `Esc` anytime to cancel.
- **App-Aware Smart Tone & AI Prompt Mode:** Reads the active macOS app, window title, and text near your cursor to automatically adapt tone: Casual for LINE/Slack, Formal for Mail/Docs, Technical for VS Code/Terminal/Xcode, and structured **AI Prompt** formatting for interactive AI chats & coding agents.
- **Voice Edit Selection:** Highlight text in any app and speak an edit command (e.g., *"translate to polite Thai"*, *"summarize into 3 bullets"*) to replace it in place.
- **Fast Polish Mode (`Fast ⚡`) & Thai/EN Backtrack:** Strips fillers and mid-sentence self-corrections, pastes short replies in `< 0.1s`, automatically **preserves your previous clipboard**, and plays subtle audio earcons.
- **Voice Snippets & Voice Auto-Submit:** Expand multi-line templates with dynamic `{{date}}`, `{{time}}`, `{{weekday}}`, and `{{iso_date}}` variables in `< 0.05s`, and say *"send it"* / *"ส่งเลย"* at the end of a prompt to auto-press Enter.

### 2. Bot-Free Voice Notes & Meetings (`⌘⇧R`)
- **3 Bot-Free Audio Modes:** **Mic + System**, **System Only** (via Apple `ScreenCaptureKit` — works even with headphones), and **Mic Only**.
- **Auto Meeting Detection, Silence Guard & Cost-Safety Caps:** Automatically detects active calls (Zoom, Google Meet, Microsoft Teams, Slack Huddle, FaceTime, Discord) via `CoreAudio` mic-in-use + window matching to prompt recording, and triggers a **10-second auto-stop countdown** on sustained silence (`3 / 5 / 10 min`) or Whisper silence-hallucination loops. Includes a configurable **Max Recording Duration Cap** (`2 / 4 / 6 / 8 hrs`) and automatically skips paid LLM auto-summarization on unattended auto-stops or >2h recordings so you can trim quiet tails first.
- **Live Dual-Language Subtitles (Videos & Meetings):** Watch any playing video (YouTube, courses, VLC movies — zero disk writes) or join live calls with a draggable always-on-top rolling 2–3 turn bilingual subtitle bar (**Original + Target**: `TH`, `EN`, `JA`, `KO`, `ZH`, `VI`, `ES`, `FR`, `DE`) with full wrap & auto-scroll, configurable pause split (`0.6s–3.0s`), and real-time **TitaNet speaker-change badges (`S1/S2/...`)**. Combines **Apple Speech Streaming (~1s, instant language switch)** or **Local Whisper** (for `Auto` / noisy movies) with **Apple On-Device Translation (~0.15s, free offline)** or **Wipa AI**, complete with an optional **3-stage latency strip** (`Audio → ASR → Trans`), bilingual history, and 1-click Save to Library.
- **Floating Meeting Mini-Bar:** Auto-collapses the main window into a draggable Liquid Glass floating bar (Horizontal or Vertical) with a tightly-sized click-through child drawer for **Live Transcript**, toggleable **Live Slide Gallery** (newest-first thumbnails), Pause/Resume, Highlight (`⌘⇧H`), Cancel with confirmation, and Stop & Summarize.
- **Auto & 3-Mode Slide Capture (`⌥S`), Selective Framing (`No Chrome` / `Slide Area`), Live Monitor & Pluggable Slide OCR:** Capture **Full Screen (multi-monitor picker, auto-hiding Wipa)**, **Selected Window** (with visual thumbnail picker, conservative title-aware re-binding, and Space/occlusion blank-frame guards), or **Lock Slide Area** (window-anchored normalized crop that strips Chrome tabs, Zoom toolbars, and audience panels for both Auto Slide and manual captures). Includes a **Live Watching Monitor Strip** in the floating gallery, explicit **Star / Unstar** marking, fast full-slide flip commit, and off-main-thread `dHash` deduplication. Automatically extracts slide text/tables/figures via **OpenThai OCR / Typhoon OCR**, **Gemini Vision**, **Claude Vision**, or offline **Apple Vision On-Device**, feeding slide content into summaries, search, and **Ask Wipa**.
- **Local Speaker Diarization, Range Re-Transcribe & Smooth Playback:** Offline voiceprint diarization (Pyannote 3.0 + TitaNet) separates `Speaker 1, 2, 3...`, 1-click batch speaker rename updates the whole transcript and summary, non-blocking background reprocessing lets you browse existing notes while live progress runs, and a pinned Transcript toolbar + `LazyVStack` provides instant tab switching, **Pause/Resume & ±10s Rewind/Forward**, Now-Playing auto-scroll, **per-segment / time-range Re-transcribe**, and **multi-select batch Delete (with confirmation) & Re-transcribe** (`Shift+Click` range & `Select to End`).
- **1-Click Export (`⌘⇧E`):** Copy formatted summaries for LINE/Slack, export Markdown with embedded slide PNG assets to `~/Documents/WipaNotes`, or draft a follow-up email with slide attachments in Apple Mail.

### 3. Wipa Assistant (`⌥A`), Usage & Cost Metering, and Sandboxed Wasm Plugins
- Execute local macOS workflows by voice or text: Wipa Task Board, **Apple Reminders**, **Apple Calendar**, **Apple Mail** drafts, Markdown Notes, **macOS Shortcuts**, and **Webhooks** (n8n / Make / custom backends).
- **AI Usage & Cost Control (SQLite WAL — see [`docs/COST_CONTROL.md`](docs/COST_CONTROL.md)):** Tracks every LLM, ASR, Vision OCR, and CLI call (including Gemini audio input tokens and Anthropic 1.25× cache creation) with currency-aware `THB / USD` budget input, editable `USD → THB` rate, **Hard Monthly Budget Cap** across LLM & Slide OCR, **Auto-Fallback to Local**, proactive **80% / 100%** alerts, output token caps (`8192`), **Toolbox & Sidebar spend pills**, per-item cost badges on every **Dictation** & **Meeting Note**, and **pre-flight cost estimates** on Summarize/Translate menus.
- **Sandboxed Wasm Plugin Runtime (`wasmi`):** Run external ABI v1 `.wasm` plugins with fuel metering, memory caps, and zero network/filesystem access directly from **Settings > Integrations > Wasm Plugins**.

---

## Supported Speech, OCR & AI Engines
- **Speech-to-Text & Diarization (ASR):** **OpenThai 2.0 ASR Streaming** (WebSocket `/v1/live` + offline Pyannote/TitaNet `/v1/transcribe_diarized`), **Local Whisper Multilingual** (`sherpa-onnx-whisper-turbo` for 100% offline mixed Thai + English, with 1-Click Install / Update / Delete in Settings), Apple Speech On-Device (automatic chunking for long audio), Gemini Audio API, and OpenAI Whisper.
- **Slide OCR:** OpenThai OCR (`iapp/openthai2.0-ocr-markdown`, `2.1`), Typhoon OCR (`scb10x/typhoon-ocr-7b`, `1.5-2b`) via Ollama / llama.cpp / vLLM, **Gemini Vision**, **Claude Vision**, and offline **Apple Vision On-Device**.
- **LLM Polishing & Per-Task Routing:** Route **Quick Text**, **Meeting Summary**, and **Wipa Assistant** independently across **Antigravity CLI (`agy`)**, **Claude Code CLI (`claude -p`)**, **Codex CLI (`codex exec`)**, **OpenThai 2.0 (Ollama / vLLM)**, **Google Gemini API**, **Anthropic Claude API**, **OpenAI API**, **OpenAI/Anthropic-Compatible APIs**, and offline **On-Device** mode.

---

## Download Preview Releases

| Platform | Status | Download |
| :--- | :--- | :--- |
| **macOS** (Apple Silicon, macOS 14+) | **Preview Available (`v0.4.0-preview.11`)** | [GitHub Releases](https://github.com/BBM-Co-ORG/getWipa/releases) |
| **Windows / Android / iOS** | Planned | Coming soon |

### Installing macOS Preview
1. Download the latest `.dmg` or `.zip` from **[GitHub Releases](https://github.com/BBM-Co-ORG/getWipa/releases)**.
2. Open the `.dmg` and drag **Wipa.app** into **Applications** (or unzip `Wipa-*.zip` and move `Wipa.app` to `/Applications`).
3. Because this preview build is ad-hoc signed (not yet notarized by Apple), remove the quarantine flag once before launching:
   ```bash
   xattr -cr /Applications/Wipa.app
   open /Applications/Wipa.app
   ```

---

## Build & Run from Source (macOS 14+)

```bash
./scripts/build-macos.sh
open build/Wipa.app
```

### Optional: Install Local Offline ASR Models (OpenThai 2.0 + Local Whisper Multilingual)
You can install, update, or delete local ASR models directly in **Settings (`⌘,`) > AI & Models > Speech (ASR)** with 1 click, or run the scripts below. All external model weights are stored outside the repository and outside `Wipa.app` at `~/Library/Application Support/Wipa/Models/`.

```bash
./scripts/setup-openthai-asr.sh      # OpenThai 2.0 Streaming (Thai + Diarization, ~650 MB)
./scripts/setup-local-whisper.sh     # Local Whisper Multilingual (Offline Thai + English, ~550 MB)
./scripts/run-openthai-asr.sh        # Optional manual start (Wipa auto-starts & stops it when enabled)
```

> All user data, API keys, recordings, and downloaded models remain outside the repo in `~/Library/Application Support/Wipa/`.

---

## Documentation
- **[macOS User Guide & Keyboard Shortcuts (English)](docs/USER_GUIDE_MACOS.md)**
- **[คู่มือการใช้งาน macOS ฉบับสมบูรณ์ (ภาษาไทย)](docs/USER_GUIDE_MACOS.th.md)**
- [Brand Identity & UI Design Guide](docs/BRAND_GUIDE.md)
- [Architecture & Cross-Platform Core Guide](docs/ARCHITECTURE.md)
- [Platform Capability Matrix](docs/PLATFORM_MATRIX.md)
- [Product Backlog](docs/BACKLOG.md)
- [Versioning & Release Policy](docs/RELEASE_POLICY.md)
- [macOS Changelog](macos/CHANGELOG.md) · [Android Changelog](android/CHANGELOG.md)

---

## Built on Open Shoulders — Architecture Story & Credits

Wipa was born from a simple belief: **great voice tools shouldn't force you to choose between native speed, Thai-English fluency, and privacy.** Rather than reinventing every AI model from scratch or locking users into a single cloud, Wipa is engineered as a **zero-dependency native Swift macOS app** that orchestrates the best of Thailand's and the world's open-source speech, OCR, and AI ecosystems — while keeping all downloaded model weights strictly external in `~/Library/Application Support/Wipa/Models/`.

We proudly recognize and link back to the teams and communities whose work makes Wipa possible:

| Layer | Project / Provider | Role in Wipa |
| :--- | :--- | :--- |
| **Native OS** | [Apple macOS Frameworks](https://developer.apple.com/documentation/) (`SwiftUI`, `ScreenCaptureKit`, `AVFoundation`, `Speech`, `Translation`, `Vision`) | Zero-dependency native Swift app, bot-free system audio capture, on-device Speech streaming, on-device Translation (macOS 15+), & Vision OCR fallback |
| **Thai Open AI** | [OpenThaiGPT / iApp](https://huggingface.co/iapp) · [ohmeet-com Sherpa-ONNX Packaging](https://huggingface.co/ohmeet-com/openthai2.0-asr-streaming-sherpa-onnx-560ms-int8) | Real-time Thai-English streaming ASR (`OpenThai 2.0`), local `OpenThai OCR`, and `OpenThai 2.0` LLM |
| **Thai Slide OCR** | [Typhoon OCR by SCB 10X](https://opentyphoon.ai) (`scb10x/typhoon-ocr`) | High-accuracy pluggable Vision OCR for Thai-English slides and tables |
| **Offline Speech & Voiceprint** | [k2-fsa / sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) · [pyannote.audio 3.0](https://github.com/pyannote/pyannote-audio) · [NVIDIA NeMo TitaNet](https://github.com/NVIDIA/NeMo) | Fast CPU/ONNX speech streaming, speaker segmentation, and offline cross-meeting Voiceprint Profiles |
| **Local Sidecar & Runtimes** | [FastAPI](https://github.com/fastapi/fastapi) · [Uvicorn](https://github.com/encode/uvicorn) · [NumPy](https://numpy.org) · [Hugging Face Hub](https://github.com/huggingface/huggingface_hub) · [Ollama](https://ollama.com) · [llama.cpp](https://github.com/ggml-org/llama.cpp) · [vLLM](https://github.com/vllm-project/vllm) | Isolated local WebSocket/HTTP ASR sidecar and OpenAI-compatible local LLM/OCR runtimes |
| **Optional BYO Cloud & CLI** | [Google Gemini API](https://ai.google.dev) · [OpenAI API & Codex CLI](https://openai.com) · [Anthropic Claude Code CLI](https://www.anthropic.com) | User-configured cloud APIs and local developer CLIs (never required; keys stay on your Mac) |

> **Attribution & License Note:** Wipa's own source code is licensed under [Apache-2.0](LICENSE). All third-party models, libraries, and APIs remain the property of their respective authors and are governed by their own licenses. See [NOTICE](NOTICE) for full attributions.

---

## License

Copyright © 2026 **BBM Co., Ltd.**  
Licensed under the **[Apache License 2.0](LICENSE)**. See [NOTICE](NOTICE) for attribution details.
