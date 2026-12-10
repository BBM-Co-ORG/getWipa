🌐 **English** | [ภาษาไทย](USER_GUIDE_MACOS.th.md)

# Wipa — Complete User Guide (English)

**Wipa** is a native macOS **Voice Intelligence** application unifying Quick Dictate, Bot-Free Meeting Intelligence, and a macOS Voice Assistant — built for mixed Thai-English workflows with live **English / Thai** UI switching and optional offline AI models.

---

## Table of Contents
1. [Installation & macOS Permissions](#1-installation--macos-permissions)
2. [Quick Dictate](#2-quick-dictate)
3. [Bot-Free Voice Notes & Meetings](#3-bot-free-voice-notes--meetings)
4. [Wipa Assistant](#4-wipa-assistant)
5. [External Local AI Models (OpenThai ASR, Diarization & Slide OCR)](#5-external-local-ai-models-openthai-asr-diarization--slide-ocr)
6. [Keyboard Shortcuts Reference](#6-keyboard-shortcuts-reference)
7. [Troubleshooting](#7-troubleshooting)

---

## 1. Installation & macOS Permissions

### Build & Launch (macOS 14+)
```bash
./scripts/build-macos.sh
open build/Wipa.app
```

### Recommended macOS Permissions (`Settings ⌘,` > Permissions)
| Permission | Purpose |
|---|---|
| **Microphone** | Quick Dictate, meeting recording, and voice commands |
| **Accessibility** | Auto-Paste (`⌘V`), clipboard preservation, App-Aware Smart Tone, Voice Edit Selection, and Hold-to-Talk |
| **Screen & System Audio Recording** | Bot-free system audio capture (`ScreenCaptureKit`) and slide screenshots |
| **Apple Speech Recognition** | Offline transcription in On-Device mode |

### Switching App & Menu Language (English / Thai)
- Change language live in **Settings (`⌘,`) > App & Menu Language** or via the top Menu Bar **`View > Language`**.
- Supports **System Default**, **English**, and **ภาษาไทย (Thai)**.
- If you switch to a different language than the one macOS launched with, click **Restart Now** in Settings so all native macOS system submenus (`Edit / Window / About`) switch 100%.

---

## 2. Quick Dictate

### Two Ways to Trigger (Both Active Simultaneously)
1. **Hold-to-Talk (Recommended):**
   - Press and hold **Right `⌥ Option`**, speak naturally, and **release to polish & paste immediately**.
   - **Hands-Free Lock (Double-Tap):** Double-tap **Right `⌥`** to lock recording for longer thoughts; tap once again to finish and paste.
   - Change the Hold-to-Talk key to `Fn / Globe`, Right `⌘`, or Right `⌃` in **Settings (`⌘,`)**.
2. **Toggle Hotkey:**
   - Press **`⌥D`** to start listening and press **`⌥D`** again to finish and paste.
3. **Instant Cancel:** Press **`Esc`** (or click **`✕`** on the Floating HUD) to discard without pasting.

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
- **Fast Polish Mode (`Fast ⚡`):** Short clean utterances polish locally in **`< 0.1s`**, while longer or complex sentences use fast model routing.
- **Preserve Clipboard:** Automatically snapshots and restores your previous clipboard contents after Auto-Paste (`⌘V`).
- **Personal Dictionary & Voice Snippets (`⌘4`):**
  - Teach Wipa custom names, acronyms, and project terminology.
  - Create multi-line **Voice Snippets** with dynamic variables (`{{date}}`, `{{time}}`, `{{weekday}}`, `{{iso_date}}`). Exact trigger phrases expand instantaneously in `< 0.05s`.

---

## 3. Bot-Free Voice Notes & Meetings

### 3 Bot-Free Audio Sources
| Mode | Best For |
|---|---|
| **Mic + System** | Online meetings (Zoom, Google Meet, Teams, Slack Huddle) — works even with headphones, zero bots joining the call |
| **System Only** | Lectures, YouTube videos, podcasts, or clean system audio without microphone room noise |
| **Mic Only** | In-person meetings or voice memos |

### Floating Meeting Mini-Bar
- When recording starts (or press **`⌘⇧R`**), the main Wipa window auto-collapses into a compact draggable Liquid Glass bar at the top of the screen:
  - **`⏸ / ▶`** Pause / Resume
  - **`★`** Bookmark Highlight (`⌘⇧H`)
  - **`📷 Slide ▾`** Capture Slide (`⌥S`) + Mode/Window picker
  - **`✕`** Cancel & discard recording (always asks confirmation first)
  - **`■ Stop`** Stop recording, restore main window, and generate summary
  - **`⤢ / ⤡`** Toggle show/hide main Wipa window

### 3-Mode Slide Capture & Pluggable Slide OCR
- Press **`⌥S`** from any app (or click the arrow next to `Slide`):
  1. **Full Screen (Hide Wipa)** — instant 1-click capture with Wipa's windows hidden automatically
  2. **Selected Window** — target a specific app window (e.g., Chrome, Zoom, Keynote)
  3. **Drag to Crop Region** — interactive crosshair selection (muted shutter sound, `Esc` to cancel)
- Each capture pops a **Live Thumbnail Preview Toast** right beneath the mini-bar with quick Preview and Undo/Delete buttons.
- Captured slides are automatically OCR'd (or re-processed anytime via **Slide OCR** in the Slides tab) using **OpenThai OCR / Typhoon OCR** or offline **Apple Vision On-Device**, feeding slide text and numbers into the meeting summary, search bar, and **Ask Wipa**.

### Post-Meeting Intelligence
- **Offline Voiceprint Speaker Diarization:** Separates `Speaker 1, 2, 3...` locally using Pyannote 3.0 + TitaNet.
- **1-Click Speaker Rename:** Click any speaker badge (`Speaker 1 ✎`) to rename across the entire transcript and summary at once.
- **Click-to-Seek Audio:** Click any **`▶ 00:45`** timestamp badge in the transcript or on a slide card to jump playback directly to that moment.
- **1-Click Export (`Export ▾` or `⌘⇧E`):**
  - Copy clean summary for **LINE / Slack**
  - Copy or export full **Markdown** (`.md` + slide PNGs copied into `assets/`) to `~/Documents/WipaNotes`
  - **Draft Follow-Up Email** in Apple Mail with summary, action items, and slide attachments
  - Batch-send all Action Items to **Wipa Assistant** in one click

---

## 4. Wipa Assistant

Press **`⌥A`** globally or open **Wipa Assistant (`⌘3`)** to run macOS actions by voice or text:
- Create tasks on the Wipa Task Board
- Add **Apple Reminders**
- Schedule **Apple Calendar** events
- Draft emails in **Apple Mail**
- Save Markdown notes to `~/Documents/WipaNotes`
- Run **macOS Shortcuts** or call **Webhooks** (n8n, Make, or custom APIs)

---

## 5. External Local AI Models (OpenThai ASR, Diarization & Slide OCR)

All model weights live externally in `~/Library/Application Support/Wipa/Models/` to keep `Wipa.app` small and easy to update.

### 5.1 OpenThai 2.0 Streaming ASR + Offline Speaker Diarization
```bash
./scripts/setup-openthai-asr.sh
./scripts/run-openthai-asr.sh
```
- Verify health at `http://127.0.0.1:18081/health` (`"ready": true`, `"diarization_ready": true`).
- Provides live WebSocket `/v1/live`, batch `/v1/transcribe`, and diarized `/v1/transcribe_diarized`.

### 5.2 Slide OCR (OpenThai OCR / Typhoon OCR / Apple Vision)
Configure in **Settings (`⌘,`) > Slide OCR Engine**:
- **Auto (Recommended):** Uses OpenThai OCR / Typhoon OCR when your local Ollama / `llama-server` / vLLM endpoint is running, and seamlessly falls back to **Apple Vision On-Device** when offline.
- Compatible OpenAI-style Vision OCR models:
  - `iapp/openthai2.0-ocr-markdown` / `iapp/openthai2.1-ocr-markdown`
  - `scb10x/typhoon-ocr-7b` / `typhoon-ai/typhoon-ocr1.5-2b`

---

## 6. Keyboard Shortcuts Reference

| Shortcut | Action |
|---|---|
| **Right `⌥` (Hold)** | Hold-to-Talk: hold to speak, release to polish & paste |
| **Right `⌥` (Double-Tap)** | Hands-Free Lock: tap twice to lock, tap once to paste |
| **`⌥D`** | Toggle Quick Dictate (or Voice Edit if text is selected) |
| **`⌥A`** | Trigger Wipa Assistant voice command |
| **`⌥S`** | Capture slide snapshot during active meeting (works globally) |
| **`Esc`** | Cancel active dictation or voice command without pasting |
| **`⌘1` – `⌘5`** | Switch tabs: Dictate / Meetings / Assistant / Dictionary / Settings |
| **`⌘,`** | Open Settings |
| **`⌘⇧R`** | Start Meeting Recording (Mic + System Audio) |
| **`⌘⇧H`** | Add highlight bookmark while recording |
| **`⌘I`** | Import meeting audio file |
| **`⌘⇧E`** | Export current meeting summary to Markdown + slides |
| **`⌘?`** | Open in-app Quick Guide & Shortcuts |

---

## 7. Troubleshooting

1. **Auto-Paste (`⌘V`) or Hold-to-Talk stops working after rebuilding `Wipa.app`:**
   - Ad-hoc builds change the app's code signature hash. Open **System Settings > Privacy & Security > Accessibility**, remove (`-`) the old `Wipa` entry, and add (`+`) the newly built `build/Wipa.app`.
2. **System audio or slide capture fails:**
   - Grant permission to `Wipa` in **System Settings > Privacy & Security > Screen & System Audio Recording** and relaunch Wipa.
3. **Inspecting Diagnostic Logs:**
   - Open **`Help > Open Diagnostic Log (wipa.log)`** or check `~/Library/Logs/Wipa/wipa.log` in Settings.
