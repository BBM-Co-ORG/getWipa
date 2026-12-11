# Wipa Product Backlog

Tracked feature enhancements for future releases of **Wipa • วิภา** (macOS & cross-platform roadmap).

---

## Meetings & Voice Intelligence

### 1. Hybrid Meeting Notes (Live User Notes + AI Synthesis)
- **Status:** Backlog (`P1`)
- **Goal:** Let users jot quick bullet points during an active meeting (both in the main window and via a quick-note popover on the Floating Meeting Mini-Bar).
- **Behavior:** After recording finishes, AI synthesizes the user's manual notes as the structural spine and enriches each point with verbatim details, decisions, and figures from the transcript and OCR'd slides.

### 2. Automatic Meeting Detection & Silence Guard
- **Status:** Implemented (`Unreleased` / post-`v0.4.0-preview.1`)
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
