# Wipa Local ASR (OpenThai 2.0 + Whisper Multilingual) & Diarization Server Contract

Implementation: `scripts/openthai_asr_server.py` (FastAPI + `sherpa-onnx`).
Default local URL on macOS: `http://127.0.0.1:18081`.
External models directory: `~/Library/Application Support/Wipa/Models/` (`openthai2.0-asr-streaming/`, `whisper-multilingual/`, `speaker-diarization/`).

## Authentication (Optional)

- By default (`WIPA_API_TOKEN` unset), authentication is disabled for zero-friction local macOS usage.
- When `WIPA_API_TOKEN` is set (recommended when exposing over LAN, Tailscale, or Cloud for Android clients):
  - **HTTP endpoints** (`/v1/transcribe`, `/v1/transcribe_diarized`): require header `Authorization: Bearer <token>`.
  - **WebSocket endpoints** (`/v1/live`, `/v1/stream`): accept either header `Authorization: Bearer <token>` or query parameter `?token=<token>`.
  - `GET /health` remains accessible without auth so clients can probe reachability and check `"auth_required": true|false`.

## Endpoints

### 1. `GET /health`
Returns server and model readiness (OpenThai Streaming, Local Whisper Multilingual, Diarization, and Voiceprints).
```json
{
  "status": "ok",
  "ready": true,
  "whisper_ready": true,
  "diarization_ready": true,
  "voiceprints_ready": true,
  "voiceprint_count": 0,
  "async_jobs": true,
  "files_present": true,
  "auth_required": false,
  "model_dir": "...",
  "whisper_dir": "...",
  "diarization_dir": "...",
  "sherpa_onnx_installed": true,
  "error": null,
  "whisper_error": null,
  "diarization_error": null
}
```

### 2. `POST /v1/transcribe`
Batch transcription of an uploaded audio file (`.m4a`, `.wav`, `.mp3`, `.ogg`, etc.).
- Content-Type: `multipart/form-data`
- Fields:
  - `file` (binary audio, required)
  - `engine` (string, optional, default `"openthai"`): `"openthai"` (Thai Zipformer) or `"whisper"` (Local Whisper Multilingual — auto-chunks audio > 28s into 28s windows)
  - `language` (string, optional, default `"auto"`): used when `engine="whisper"` (`"auto"` = auto-detect Thai/English, `"th"`/`"th-TH"`, `"en"`/`"en-US"`)
- Response (`200 OK`):
```json
{
  "text": "ข้อความที่ถอดเสียงได้",
  "engine": "openthai"
}
```

### 3. `POST /v1/transcribe_diarized`
Offline voiceprint speaker diarization (Pyannote 3.0 + TitaNet) + per-turn OpenThai ASR.
- Content-Type: `multipart/form-data`
- Fields:
  - `file` (binary audio, required)
  - `num_speakers` (int, default `-1` = auto-detect)
  - `threshold` (float, default `0.5`)
  - `speaker_prefix` (string, default `"Speaker"`)
- Response (`200 OK`):
```json
{
  "diarized": true,
  "speaker_count": 2,
  "segments": [
    {
      "speaker": "Speaker 1",
      "speaker_id": 1,
      "start": 0.42,
      "end": 5.18,
      "timestamp": "00:00",
      "text": "สวัสดีครับ เริ่มประชุมกันเลยนะครับ"
    }
  ],
  "text": "[00:00] Speaker 1: สวัสดีครับ เริ่มประชุมกันเลยนะครับ"
}
```

### 4. `WS /v1/live` and `WS /v1/stream`
Real-time streaming ASR for Quick Dictate / Android Voice Keyboard (IME).
- **Client → Server (Binary frames):** Raw PCM audio chunks — **16 kHz, 16-bit signed little-endian (`PCM_16BIT`), mono (1 channel)**. Recommended chunk size: 1,600–3,200 bytes (50–100 ms).
- **Client → Server (Text frame to finalize):**
  ```json
  { "type": "eof" }
  ```
- **Server → Client (Text frames):**
  - Partial update:
    ```json
    { "text": "สวัสดีครับ วันนี้", "is_final": false }
    ```
  - Final result (after `eof`, server closes with code `1000`):
    ```json
    { "text": "สวัสดีครับ วันนี้เราจะคุยเรื่อง...", "is_final": true }
    ```
  - Error:
    ```json
    { "error": "..." }
    ```
