#!/usr/bin/env python3
"""
Lightweight local OpenThai 2.0 ASR Streaming + Offline Speaker Diarization server for Wipa (วิภา).
Implements:
  - GET    /health
  - POST   /v1/transcribe                  (batch audio file transcription)
  - POST   /v1/transcribe_diarized         (sync voiceprint speaker diarization + per-turn Thai ASR)
  - POST   /v1/transcribe_diarized/jobs    (async job for long recordings — avoids HTTP timeouts)
  - POST   /v1/diarize_only                (sync voiceprint speaker diarization timestamps only — zero ASR re-run)
  - GET    /v1/jobs/{job_id}               (poll job progress & fetch final diarized result)
  - DELETE /v1/jobs/{job_id}               (cancel a running diarization job)
  - GET    /v1/voiceprints                 (list saved local voiceprint profiles)
  - POST   /v1/voiceprints/enroll          (enroll/update a voiceprint profile from audio or segment timestamps)
  - PATCH  /v1/voiceprints/{profile_id}    (rename a voiceprint profile)
  - DELETE /v1/voiceprints/{profile_id}    (delete a voiceprint profile)
  - WS     /v1/live                        (real-time 16kHz 16-bit mono PCM streaming)
  - WS     /v1/stream                      (single-utterance streaming)

All model weights are stored EXTERNALLY at:
  ~/Library/Application Support/Wipa/Models/
(Never bundled inside Wipa.app!)
"""

import asyncio
import hmac
import json
import logging
import os
import subprocess
import tempfile
import threading
import time
import uuid
import wave
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Callable, Optional

import numpy as np
from fastapi import Body, Depends, FastAPI, File, Form, Header, HTTPException, Request, UploadFile, WebSocket, WebSocketDisconnect
from fastapi.responses import JSONResponse

try:
    import sherpa_onnx
except ImportError:
    sherpa_onnx = None

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [Wipa-ASR] %(levelname)s %(message)s",
)
logger = logging.getLogger("wipa.asr")

MODELS_ROOT = Path(
    os.environ.get(
        "WIPA_MODELS_ROOT",
        Path.home() / "Library/Application Support/Wipa/Models",
    )
)
MODEL_DIR = Path(
    os.environ.get(
        "WIPA_OPENTHAI_ASR_DIR",
        MODELS_ROOT / "openthai2.0-asr-streaming",
    )
)
WHISPER_DIR = Path(
    os.environ.get(
        "WIPA_WHISPER_ASR_DIR",
        MODELS_ROOT / "whisper-multilingual",
    )
)
DIARIZATION_DIR = Path(
    os.environ.get(
        "WIPA_DIARIZATION_DIR",
        MODELS_ROOT / "speaker-diarization",
    )
)
VOICEPRINTS_PATH = Path(
    os.environ.get(
        "WIPA_VOICEPRINTS_PATH",
        Path.home() / "Library/Application Support/Wipa/voiceprints.json",
    )
)
API_TOKEN = os.environ.get("WIPA_API_TOKEN", "").strip()


def _is_valid_token(candidate: Optional[str]) -> bool:
    if not API_TOKEN:
        return True
    if not candidate:
        return False
    return hmac.compare_digest(candidate.strip(), API_TOKEN)


def _extract_bearer_token(authorization: Optional[str]) -> Optional[str]:
    if not authorization:
        return None
    parts = authorization.strip().split(" ", 1)
    if len(parts) == 2 and parts[0].lower() == "bearer":
        return parts[1].strip()
    return None


def _require_http_auth(authorization: Optional[str] = Header(default=None)):
    if not _is_valid_token(_extract_bearer_token(authorization)):
        raise HTTPException(status_code=401, detail="Invalid or missing WIPA_API_TOKEN")

_recognizer = None
_load_error: Optional[str] = None
_whisper_recognizers: dict[str, object] = {}
_whisper_lock = threading.Lock()
_whisper_error: Optional[str] = None
_diarizer = None
_diarization_error: Optional[str] = None
_embedding_extractor = None
_embedding_error: Optional[str] = None
_voiceprints_lock = threading.Lock()
_MAX_SAMPLES_PER_PROFILE = 12


def _find_file(directory: Path, patterns: list[str]) -> Optional[Path]:
    for pat in patterns:
        matches = sorted(directory.glob(pat))
        if matches:
            return matches[0]
    return None


def get_recognizer():
    global _recognizer, _load_error
    if _recognizer is not None:
        return _recognizer
    if sherpa_onnx is None:
        _load_error = "sherpa-onnx is not installed. Run scripts/setup-openthai-asr.sh first."
        raise RuntimeError(_load_error)
    if not MODEL_DIR.exists():
        _load_error = f"Model directory not found: {MODEL_DIR}. Run scripts/setup-openthai-asr.sh first."
        raise RuntimeError(_load_error)

    encoder = _find_file(MODEL_DIR, ["encoder*int8*.onnx", "encoder*.onnx"])
    decoder = _find_file(MODEL_DIR, ["decoder*int8*.onnx", "decoder*.onnx"])
    joiner = _find_file(MODEL_DIR, ["joiner*int8*.onnx", "joiner*.onnx"])
    tokens = _find_file(MODEL_DIR, ["tokens.txt", "*.txt"])

    if not all([encoder, decoder, joiner, tokens]):
        _load_error = (
            f"Missing OpenThai ONNX transducer files in {MODEL_DIR}. "
            f"Found encoder={encoder}, decoder={decoder}, joiner={joiner}, tokens={tokens}"
        )
        raise RuntimeError(_load_error)

    logger.info("Loading OpenThai 2.0 ASR Streaming ONNX model from %s ...", MODEL_DIR)
    _recognizer = sherpa_onnx.OnlineRecognizer.from_transducer(
        tokens=str(tokens),
        encoder=str(encoder),
        decoder=str(decoder),
        joiner=str(joiner),
        num_threads=int(os.environ.get("WIPA_ASR_THREADS", "2")),
        sample_rate=16000,
        feature_dim=128,
        decoding_method="greedy_search",
        blank_penalty=0.0,
        provider="cpu",
        model_type="",
    )
    _load_error = None
    logger.info("OpenThai 2.0 ASR Streaming recognizer ready!")
    return _recognizer


def _resolve_whisper_models() -> tuple[Optional[Path], Optional[Path], Optional[Path]]:
    if not WHISPER_DIR.exists():
        return None, None, None
    search_dirs = [WHISPER_DIR] + [p for p in sorted(WHISPER_DIR.iterdir()) if p.is_dir()]
    for directory in search_dirs:
        encoder = _find_file(directory, ["*encoder*.int8.onnx", "*encoder*.onnx"])
        decoder = _find_file(directory, ["*decoder*.int8.onnx", "*decoder*.onnx"])
        tokens = _find_file(directory, ["*tokens.txt", "tokens.txt"])
        if encoder and decoder and tokens:
            return encoder, decoder, tokens
    return None, None, None


def _normalize_whisper_language(language: Optional[str]) -> str:
    raw = (language or "").strip().lower()
    if not raw or raw == "auto":
        return ""
    if raw.startswith("th"):
        return "th"
    if raw.startswith("en"):
        return "en"
    return raw.split("-")[0]


def get_whisper_recognizer(language: str = ""):
    global _whisper_error
    lang = _normalize_whisper_language(language)
    with _whisper_lock:
        if lang in _whisper_recognizers:
            return _whisper_recognizers[lang]
        if sherpa_onnx is None or not hasattr(sherpa_onnx.OfflineRecognizer, "from_whisper"):
            _whisper_error = "sherpa-onnx Whisper support is not installed. Run scripts/setup-local-whisper.sh first."
            raise RuntimeError(_whisper_error)
        encoder, decoder, tokens = _resolve_whisper_models()
        if not all([encoder, decoder, tokens]):
            _whisper_error = (
                f"Local Whisper multilingual models not found in {WHISPER_DIR}. "
                "Run scripts/setup-local-whisper.sh first."
            )
            raise RuntimeError(_whisper_error)
        logger.info("Loading Local Whisper Multilingual ONNX model (lang=%r) from %s ...", lang or "auto", encoder.parent)
        rec = sherpa_onnx.OfflineRecognizer.from_whisper(
            encoder=str(encoder),
            decoder=str(decoder),
            tokens=str(tokens),
            language=lang,
            task="transcribe",
            num_threads=int(os.environ.get("WIPA_WHISPER_THREADS", os.environ.get("WIPA_ASR_THREADS", "4"))),
            decoding_method="greedy_search",
            provider="cpu",
        )
        _whisper_recognizers[lang] = rec
        _whisper_error = None
        logger.info("Local Whisper Multilingual recognizer ready (lang=%r)!", lang or "auto")
        return rec


def _decode_whisper_samples(recognizer, samples: np.ndarray) -> str:
    if len(samples) == 0:
        return ""
    # Whisper processes up to 30s per window; chunk longer audio into 28s windows cleanly.
    window = 16000 * 28
    parts: list[str] = []
    for start in range(0, len(samples), window):
        chunk = samples[start : start + window]
        if len(chunk) < 160:
            continue
        stream = recognizer.create_stream()
        # Thai UTF-8 BPE takes ~2-3 tokens per character (~15-30 tokens/sec); sherpa-onnx defaults to 6,
        # which truncates Thai speech mid-word unless raised.
        if hasattr(stream, "set_option"):
            stream.set_option("max_tokens_per_second", os.environ.get("WIPA_WHISPER_MAX_TOKENS_PER_SEC", "40"))
        stream.accept_waveform(16000, chunk)
        recognizer.decode_stream(stream)
        piece = stream.result.text.strip()
        if piece:
            parts.append(piece)
    return " ".join(parts).strip()


def _resolve_diarization_models() -> tuple[Optional[Path], Optional[Path]]:
    if not DIARIZATION_DIR.exists():
        return None, None
    seg = _find_file(
        DIARIZATION_DIR,
        [
            "sherpa-onnx-pyannote-segmentation-3-0/model.onnx",
            "sherpa-onnx-pyannote-segmentation-3-0/model.int8.onnx",
            "*segmentation*/model*.onnx",
        ],
    )
    emb = _find_file(
        DIARIZATION_DIR,
        [
            "nemo_en_titanet_small.onnx",
            "*titanet*.onnx",
            "*3dspeaker*.onnx",
        ],
    )
    return seg, emb


def get_diarizer(num_speakers: int = -1, threshold: float = 0.5):
    global _diarizer, _diarization_error
    if sherpa_onnx is None or not hasattr(sherpa_onnx, "OfflineSpeakerDiarization"):
        _diarization_error = "sherpa-onnx OfflineSpeakerDiarization is not available."
        raise RuntimeError(_diarization_error)

    seg, emb = _resolve_diarization_models()
    if not seg or not emb:
        _diarization_error = f"Speaker diarization models missing in {DIARIZATION_DIR}. Run scripts/setup-openthai-asr.sh."
        raise RuntimeError(_diarization_error)

    threads = int(os.environ.get("WIPA_DIARIZATION_THREADS", "2"))
    config = sherpa_onnx.OfflineSpeakerDiarizationConfig(
        segmentation=sherpa_onnx.OfflineSpeakerSegmentationModelConfig(
            pyannote=sherpa_onnx.OfflineSpeakerSegmentationPyannoteModelConfig(
                model=str(seg)
            ),
            num_threads=threads,
            provider="cpu",
        ),
        embedding=sherpa_onnx.SpeakerEmbeddingExtractorConfig(
            model=str(emb),
            num_threads=threads,
            provider="cpu",
        ),
        clustering=sherpa_onnx.FastClusteringConfig(
            num_clusters=num_speakers if num_speakers > 0 else -1,
            threshold=float(threshold),
        ),
        min_duration_on=0.35,
        min_duration_off=0.45,
    )

    if _diarizer is None:
        logger.info("Loading Speaker Diarization models (seg=%s, emb=%s) ...", seg.name, emb.name)
        _diarizer = sherpa_onnx.OfflineSpeakerDiarization(config)
        _diarization_error = None
        logger.info("Speaker Diarization engine ready!")
    else:
        _diarizer.set_config(config)

    return _diarizer


def get_embedding_extractor():
    global _embedding_extractor, _embedding_error
    if _embedding_extractor is not None:
        return _embedding_extractor
    if sherpa_onnx is None or not hasattr(sherpa_onnx, "SpeakerEmbeddingExtractor"):
        _embedding_error = "sherpa-onnx SpeakerEmbeddingExtractor is not available."
        raise RuntimeError(_embedding_error)

    _, emb = _resolve_diarization_models()
    if not emb:
        _embedding_error = f"Speaker embedding model missing in {DIARIZATION_DIR}. Run scripts/setup-openthai-asr.sh."
        raise RuntimeError(_embedding_error)

    threads = int(os.environ.get("WIPA_DIARIZATION_THREADS", "2"))
    config = sherpa_onnx.SpeakerEmbeddingExtractorConfig(
        model=str(emb),
        num_threads=threads,
        provider="cpu",
    )
    logger.info("Loading Speaker Embedding Extractor (%s) ...", emb.name)
    _embedding_extractor = sherpa_onnx.SpeakerEmbeddingExtractor(config)
    _embedding_error = None
    logger.info("Speaker Embedding Extractor ready (dim=%d)!", _embedding_extractor.dim)
    return _embedding_extractor


def _l2_normalize(vec: np.ndarray) -> Optional[np.ndarray]:
    arr = np.asarray(vec, dtype=np.float32).reshape(-1)
    norm = float(np.linalg.norm(arr))
    if not np.isfinite(norm) or norm < 1e-8:
        return None
    return arr / norm


def _load_voiceprints_unlocked() -> list[dict]:
    if not VOICEPRINTS_PATH.exists():
        return []
    try:
        raw = json.loads(VOICEPRINTS_PATH.read_text(encoding="utf-8"))
        if isinstance(raw, dict) and isinstance(raw.get("profiles"), list):
            return raw["profiles"]
        if isinstance(raw, list):
            return raw
    except Exception as exc:
        logger.warning("Failed to read voiceprints from %s: %s", VOICEPRINTS_PATH, exc)
    return []


def _save_voiceprints_unlocked(profiles: list[dict]) -> None:
    VOICEPRINTS_PATH.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = VOICEPRINTS_PATH.with_suffix(".json.tmp")
    payload = {"version": 1, "profiles": profiles}
    tmp_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp_path.replace(VOICEPRINTS_PATH)


def _public_profile(p: dict) -> dict:
    return {
        "id": p["id"],
        "name": p["name"],
        "sample_count": int(p.get("sample_count", len(p.get("embeddings", [])))),
        "created_at": p.get("created_at", 0.0),
        "updated_at": p.get("updated_at", 0.0),
    }


def _extract_embedding_from_samples(samples: np.ndarray) -> Optional[np.ndarray]:
    if samples is None or len(samples) < int(16000 * 0.6):
        return None
    extractor = get_embedding_extractor()
    stream = extractor.create_stream()
    stream.accept_waveform(16000, np.asarray(samples, dtype=np.float32))
    stream.input_finished()
    if not extractor.is_ready(stream):
        return None
    emb = extractor.compute(stream)
    return _l2_normalize(np.asarray(emb, dtype=np.float32))


def _extract_cluster_embedding(samples: np.ndarray, segments: list[tuple[float, float]]) -> Optional[np.ndarray]:
    """Extract an L2-normalized embedding representing a speaker from their cleanest segments."""
    total_len = len(samples)
    if total_len < int(16000 * 0.6):
        return None

    # Sort segments longest-first so we extract from the cleanest speech turns
    valid_spans = []
    for start, end in segments:
        s_idx = max(0, int(start * 16000))
        e_idx = min(total_len, int(end * 16000))
        if e_idx > s_idx:
            valid_spans.append((e_idx - s_idx, s_idx, e_idx))

    if not valid_spans:
        return None

    valid_spans.sort(reverse=True)

    # Extract embeddings from up to 6 longest segments (>= 1.2s each), capping each at 8s
    embs: list[np.ndarray] = []
    weights: list[float] = []
    for length, s_idx, e_idx in valid_spans[:6]:
        if length < int(16000 * 1.2) and len(embs) > 0:
            break
        capped_e = min(e_idx, s_idx + int(16000 * 8.0))
        vec = _extract_embedding_from_samples(samples[s_idx:capped_e])
        if vec is not None:
            embs.append(vec)
            weights.append(float(capped_e - s_idx))

    # Fallback: concatenate short segments if none individually yielded an embedding
    if not embs:
        chunks = [samples[s_idx:e_idx] for _, s_idx, e_idx in valid_spans[:10]]
        concat = np.concatenate(chunks)[: int(16000 * 12.0)]
        vec = _extract_embedding_from_samples(concat)
        if vec is not None:
            return vec
        return None

    weighted = np.zeros_like(embs[0], dtype=np.float32)
    for vec, w in zip(embs, weights):
        weighted += vec * w
    return _l2_normalize(weighted)


def _match_clusters_to_voiceprints(
    cluster_embeddings: dict[int, np.ndarray],
    threshold: float = 0.58,
) -> dict[int, dict]:
    """Greedy 1-to-1 best-match assignment of diarized clusters to saved voiceprint profiles."""
    if not cluster_embeddings:
        return {}
    with _voiceprints_lock:
        profiles = _load_voiceprints_unlocked()
    if not profiles:
        return {}

    candidates: list[tuple[float, int, dict]] = []
    for raw_spk, c_vec in cluster_embeddings.items():
        for prof in profiles:
            centroid = prof.get("centroid")
            if not centroid:
                continue
            p_cent = _l2_normalize(np.asarray(centroid, dtype=np.float32))
            if p_cent is None or p_cent.shape != c_vec.shape:
                continue
            centroid_sim = float(np.dot(c_vec, p_cent))

            # Also check best individual sample similarity (helps across mic vs Zoom audio conditions)
            best_sample_sim = centroid_sim
            for s_emb in prof.get("embeddings", []):
                s_vec = _l2_normalize(np.asarray(s_emb, dtype=np.float32))
                if s_vec is not None and s_vec.shape == c_vec.shape:
                    sim = float(np.dot(c_vec, s_vec))
                    if sim > best_sample_sim:
                        best_sample_sim = sim

            score = max(centroid_sim, 0.5 * centroid_sim + 0.5 * best_sample_sim)
            if score >= threshold:
                candidates.append((score, raw_spk, prof))

    # Greedy 1-to-1 assignment by highest score so two distinct speakers don't get the same profile
    candidates.sort(key=lambda x: x[0], reverse=True)
    matched: dict[int, dict] = {}
    used_profiles: set[str] = set()
    for score, raw_spk, prof in candidates:
        pid = prof["id"]
        if raw_spk in matched or pid in used_profiles:
            continue
        matched[raw_spk] = {
            "id": pid,
            "name": prof["name"],
            "confidence": round(score, 3),
        }
        used_profiles.add(pid)
    return matched


def _enroll_voiceprint_vectors(
    name: str,
    new_vectors: list[np.ndarray],
    profile_id: Optional[str] = None,
) -> dict:
    clean_name = name.strip()
    if not clean_name:
        raise ValueError("Voiceprint profile name cannot be empty.")
    if not new_vectors:
        raise ValueError("Could not extract a valid voiceprint from the provided audio (need at least ~1s of clear speech).")

    now = time.time()
    with _voiceprints_lock:
        profiles = _load_voiceprints_unlocked()
        target = None
        if profile_id:
            target = next((p for p in profiles if p["id"] == profile_id), None)
        if target is None:
            target = next((p for p in profiles if p["name"].strip().lower() == clean_name.lower()), None)

        if target is None:
            vecs = [v.tolist() for v in new_vectors[:_MAX_SAMPLES_PER_PROFILE]]
            centroid = _l2_normalize(np.mean(np.asarray(vecs, dtype=np.float32), axis=0))
            target = {
                "id": uuid.uuid4().hex,
                "name": clean_name,
                "embeddings": vecs,
                "centroid": centroid.tolist(),
                "sample_count": len(vecs),
                "created_at": now,
                "updated_at": now,
            }
            profiles.append(target)
        else:
            existing = target.get("embeddings", [])
            for v in new_vectors:
                existing.append(v.tolist())
            if len(existing) > _MAX_SAMPLES_PER_PROFILE:
                existing = existing[-_MAX_SAMPLES_PER_PROFILE:]
            centroid = _l2_normalize(np.mean(np.asarray(existing, dtype=np.float32), axis=0))
            target["name"] = clean_name
            target["embeddings"] = existing
            target["centroid"] = centroid.tolist()
            target["sample_count"] = len(existing)
            target["updated_at"] = now

        _save_voiceprints_unlocked(profiles)
        return _public_profile(target)


def _create_configured_stream(recognizer):
    stream = recognizer.create_stream()
    lang = os.environ.get("WIPA_ASR_LANGUAGE", "th-mix")
    stream.set_option("language", lang)
    return stream


@asynccontextmanager
async def lifespan(app: FastAPI):
    try:
        await asyncio.to_thread(get_recognizer)
    except Exception as exc:
        logger.error("Failed to preload OpenThai ASR model: %s", exc)
    try:
        await asyncio.to_thread(get_diarizer)
    except Exception as exc:
        logger.warning("Speaker Diarization preload skipped/failed: %s", exc)
    try:
        await asyncio.to_thread(get_embedding_extractor)
    except Exception as exc:
        logger.warning("Speaker Embedding Extractor preload skipped/failed: %s", exc)
    yield


app = FastAPI(title="Wipa OpenThai 2.0 ASR + Diarization Server", lifespan=lifespan)


@app.get("/health")
def health():
    files_present = MODEL_DIR.exists() and any(MODEL_DIR.glob("*.onnx"))
    ready = _recognizer is not None
    w_enc, w_dec, w_tok = _resolve_whisper_models()
    whisper_ready = (
        len(_whisper_recognizers) > 0
        or (
            all([w_enc, w_dec, w_tok])
            and sherpa_onnx is not None
            and hasattr(sherpa_onnx.OfflineRecognizer, "from_whisper")
        )
    )
    seg, emb = _resolve_diarization_models()
    diarization_ready = _diarizer is not None or (seg is not None and emb is not None)
    voiceprints_ready = _embedding_extractor is not None or (
        emb is not None and sherpa_onnx is not None and hasattr(sherpa_onnx, "SpeakerEmbeddingExtractor")
    )
    with _voiceprints_lock:
        vp_count = len(_load_voiceprints_unlocked())
    return {
        "status": "ok" if (ready or whisper_ready) else ("error" if _load_error else "loading"),
        "ready": ready,
        "whisper_ready": whisper_ready,
        "diarization_ready": diarization_ready,
        "voiceprints_ready": voiceprints_ready,
        "voiceprint_count": vp_count,
        "async_jobs": True,
        "files_present": files_present,
        "auth_required": bool(API_TOKEN),
        "model_dir": str(MODEL_DIR),
        "whisper_dir": str(WHISPER_DIR),
        "diarization_dir": str(DIARIZATION_DIR),
        "sherpa_onnx_installed": sherpa_onnx is not None,
        "error": _load_error,
        "whisper_error": _whisper_error,
        "diarization_error": _diarization_error,
    }


def _decode_audio_to_float32_16k(raw_bytes: bytes, suffix: str) -> np.ndarray:
    with tempfile.NamedTemporaryFile(suffix=suffix, delete=True) as tmp_in:
        tmp_in.write(raw_bytes)
        tmp_in.flush()
        with tempfile.NamedTemporaryFile(suffix=".wav", delete=True) as tmp_out:
            cmd_af = [
                "/usr/bin/afconvert",
                "-f", "WAVE",
                "-d", "LEI16@16000",
                "-c", "1",
                tmp_in.name,
                tmp_out.name,
            ]
            res = subprocess.run(cmd_af, capture_output=True)
            if res.returncode != 0:
                subprocess.run(
                    ["ffmpeg", "-y", "-i", tmp_in.name, "-ar", "16000", "-ac", "1", "-f", "wav", tmp_out.name],
                    check=True,
                    capture_output=True,
                )
            with wave.open(tmp_out.name, "rb") as wf:
                frames = wf.readframes(wf.getnframes())
            pcm = np.frombuffer(frames, dtype=np.int16).astype(np.float32) / 32768.0
            return pcm


def _decode_full_samples(recognizer, samples: np.ndarray) -> str:
    stream = _create_configured_stream(recognizer)
    step = 8000
    for i in range(0, len(samples), step):
        stream.accept_waveform(16000, samples[i : i + step])
        while recognizer.is_ready(stream):
            recognizer.decode_stream(stream)
    tail = np.zeros(int(16000 * 0.5), dtype=np.float32)
    stream.accept_waveform(16000, tail)
    stream.input_finished()
    while recognizer.is_ready(stream):
        recognizer.decode_stream(stream)
    return recognizer.get_result(stream).strip()


def _format_ts(seconds: float) -> str:
    total = max(0, int(seconds))
    return f"{total // 60:02d}:{total % 60:02d}"


class _JobCancelledError(Exception):
    pass


_jobs: dict[str, dict] = {}
_jobs_lock = threading.Lock()
_JOB_TTL_SECONDS = 3600.0


def _prune_old_jobs() -> None:
    now = time.time()
    with _jobs_lock:
        stale = [
            jid
            for jid, job in _jobs.items()
            if job["status"] in ("completed", "failed", "cancelled")
            and (now - job.get("updated_at", now)) > _JOB_TTL_SECONDS
        ]
        for jid in stale:
            _jobs.pop(jid, None)


def _update_job(job_id: str, **fields) -> None:
    with _jobs_lock:
        job = _jobs.get(job_id)
        if job is not None:
            job.update(fields)
            job["updated_at"] = time.time()


def _diarize_and_transcribe(
    samples: np.ndarray,
    num_speakers: int,
    threshold: float,
    speaker_prefix: str,
    progress_callback: Optional[Callable[[str, float, int, int], None]] = None,
    cancel_event: Optional[threading.Event] = None,
    match_voiceprints: bool = True,
    voiceprint_threshold: float = 0.58,
) -> dict:
    def _check_cancel():
        if cancel_event is not None and cancel_event.is_set():
            raise _JobCancelledError("Job cancelled by client")

    def _report(stage: str, progress: float, completed: int = 0, total: int = 0):
        if progress_callback is not None:
            progress_callback(stage, max(0.0, min(1.0, progress)), completed, total)

    _check_cancel()
    _report("diarizing", 0.08, 0, 0)

    recognizer = get_recognizer()
    diarizer = get_diarizer(num_speakers=num_speakers, threshold=threshold)

    _check_cancel()
    raw_result = diarizer.process(samples)
    raw_segments = list(raw_result.sort_by_start_time())

    _check_cancel()
    _report("transcribing", 0.32, 0, len(raw_segments))

    if not raw_segments:
        text = _decode_full_samples(recognizer, samples)
        label = f"{speaker_prefix} 1" if speaker_prefix else "Speaker 1"
        matched_vp = None
        if match_voiceprints and text:
            try:
                emb = _extract_embedding_from_samples(samples[: int(16000 * 12.0)])
                if emb is not None:
                    matches = _match_clusters_to_voiceprints({0: emb}, threshold=voiceprint_threshold)
                    matched_vp = matches.get(0)
                    if matched_vp:
                        label = matched_vp["name"]
            except Exception as exc:
                logger.warning("Single-speaker voiceprint match skipped: %s", exc)
        seg = {
            "speaker": label,
            "speaker_id": 1,
            "start": 0.0,
            "end": round(len(samples) / 16000.0, 2),
            "timestamp": "00:00",
            "text": text,
            "voiceprint_matched": matched_vp is not None,
        }
        if matched_vp:
            seg["voiceprint_id"] = matched_vp["id"]
            seg["voiceprint_confidence"] = matched_vp["confidence"]
        _report("completed", 1.0, 1, 1)
        return {
            "diarized": False,
            "speaker_count": 1 if text else 0,
            "matched_speakers": {label: matched_vp} if matched_vp else {},
            "segments": [seg] if text else [],
            "text": f"[00:00] {label}: {text}" if text else "",
        }

    # Merge adjacent segments belonging to the same speaker with tiny pauses (< 0.8s)
    merged: list[dict] = []
    for seg in raw_segments:
        spk = int(seg.speaker)
        start = float(seg.start)
        end = float(seg.end)
        if merged and merged[-1]["raw_speaker"] == spk and (start - merged[-1]["end"]) <= 0.8:
            merged[-1]["end"] = max(merged[-1]["end"], end)
        else:
            merged.append({"raw_speaker": spk, "start": start, "end": end})

    # Optional Voiceprint Matching: identify known speakers before labeling segments
    voiceprint_matches: dict[int, dict] = {}
    if match_voiceprints:
        try:
            with _voiceprints_lock:
                has_profiles = len(_load_voiceprints_unlocked()) > 0
            if has_profiles:
                _check_cancel()
                _report("matching_voiceprints", 0.34, 0, len(merged))
                cluster_spans: dict[int, list[tuple[float, float]]] = {}
                for item in merged:
                    cluster_spans.setdefault(item["raw_speaker"], []).append((item["start"], item["end"]))
                cluster_embeddings: dict[int, np.ndarray] = {}
                for raw_spk, spans in cluster_spans.items():
                    _check_cancel()
                    vec = _extract_cluster_embedding(samples, spans)
                    if vec is not None:
                        cluster_embeddings[raw_spk] = vec
                voiceprint_matches = _match_clusters_to_voiceprints(
                    cluster_embeddings,
                    threshold=voiceprint_threshold,
                )
                if voiceprint_matches:
                    logger.info(
                        "Voiceprint matches: %s",
                        ", ".join(f"cluster {k} -> {v['name']} ({v['confidence']:.2f})" for k, v in voiceprint_matches.items()),
                    )
        except _JobCancelledError:
            raise
        except Exception as exc:
            logger.warning("Voiceprint matching failed (continuing with generic labels): %s", exc)

    # Re-index speakers in order of first appearance (or use matched Voiceprint name)
    speaker_map: dict[int, int] = {}
    unmatched_counter = 0
    unmatched_num_map: dict[int, int] = {}
    prefix = speaker_prefix.strip() or "Speaker"
    final_segments: list[dict] = []
    total_len = len(samples)
    total_merged = max(1, len(merged))

    _report("transcribing", 0.36, 0, total_merged)

    for idx, item in enumerate(merged):
        _check_cancel()
        pad = int(0.15 * 16000)
        s_idx = max(0, int(item["start"] * 16000) - pad)
        e_idx = min(total_len, int(item["end"] * 16000) + pad)
        if e_idx - s_idx < int(0.25 * 16000):
            _report("transcribing", 0.36 + 0.62 * ((idx + 1) / total_merged), idx + 1, total_merged)
            continue

        slice_samples = samples[s_idx:e_idx]
        text = _decode_full_samples(recognizer, slice_samples)
        _report("transcribing", 0.36 + 0.62 * ((idx + 1) / total_merged), idx + 1, total_merged)
        if not text:
            continue

        raw_spk = item["raw_speaker"]
        if raw_spk not in speaker_map:
            speaker_map[raw_spk] = len(speaker_map) + 1
        spk_num = speaker_map[raw_spk]

        vp_match = voiceprint_matches.get(raw_spk)
        if vp_match:
            label = vp_match["name"]
        else:
            if raw_spk not in unmatched_num_map:
                unmatched_counter += 1
                unmatched_num_map[raw_spk] = unmatched_counter
            label = f"{prefix} {unmatched_num_map[raw_spk]}"

        # Merge again if consecutive non-empty turns belong to same speaker
        if final_segments and final_segments[-1]["speaker_id"] == spk_num and (item["start"] - final_segments[-1]["end"]) <= 1.2:
            final_segments[-1]["end"] = round(item["end"], 2)
            final_segments[-1]["text"] = (final_segments[-1]["text"] + " " + text).strip()
        else:
            seg_obj = {
                "speaker": label,
                "speaker_id": spk_num,
                "start": round(item["start"], 2),
                "end": round(item["end"], 2),
                "timestamp": _format_ts(item["start"]),
                "text": text,
                "voiceprint_matched": vp_match is not None,
            }
            if vp_match:
                seg_obj["voiceprint_id"] = vp_match["id"]
                seg_obj["voiceprint_confidence"] = vp_match["confidence"]
            final_segments.append(seg_obj)

    full_text = "\n".join(f"[{s['timestamp']}] {s['speaker']}: {s['text']}" for s in final_segments)
    _report("completed", 1.0, total_merged, total_merged)
    matched_summary = {v["name"]: v for v in voiceprint_matches.values()}
    return {
        "diarized": True,
        "speaker_count": len(speaker_map),
        "matched_speakers": matched_summary,
        "segments": final_segments,
        "text": full_text,
    }


@app.post("/v1/transcribe", dependencies=[Depends(_require_http_auth)])
async def transcribe_file(
    file: UploadFile = File(...),
    engine: str = Form("openthai"),
    language: str = Form("auto"),
):
    try:
        raw = await file.read()
        suffix = Path(file.filename or "audio.m4a").suffix or ".m4a"
        samples = await asyncio.to_thread(_decode_audio_to_float32_16k, raw, suffix)
        engine_norm = (engine or "openthai").strip().lower()
        if engine_norm == "whisper":
            whisper_rec = await asyncio.to_thread(get_whisper_recognizer, language)
            text = await asyncio.to_thread(_decode_whisper_samples, whisper_rec, samples)
            logger.info("POST /v1/transcribe (whisper, lang=%s) -> %d samples -> %d chars", language, len(samples), len(text))
            return {"text": text, "engine": "whisper"}
        recognizer = await asyncio.to_thread(get_recognizer)
        text = await asyncio.to_thread(_decode_full_samples, recognizer, samples)
        logger.info("POST /v1/transcribe (openthai) -> %d samples -> %d chars", len(samples), len(text))
        return {"text": text, "engine": "openthai"}
    except Exception as exc:
        logger.exception("POST /v1/transcribe failed")
        return JSONResponse(status_code=500, content={"error": str(exc)})


def _diarize_only(
    samples: np.ndarray,
    num_speakers: int,
    threshold: float,
    speaker_prefix: str,
    match_voiceprints: bool = True,
    voiceprint_threshold: float = 0.58,
) -> dict:
    """Run Pyannote 3.0 + TitaNet speaker diarization (and optional voiceprint matching)
    without running ASR — used to align speaker labels onto live-transcribed segments."""
    diarizer = get_diarizer(num_speakers=num_speakers, threshold=threshold)
    raw_result = diarizer.process(samples)
    raw_segments = list(raw_result.sort_by_start_time())

    if not raw_segments:
        label = f"{speaker_prefix} 1" if speaker_prefix else "Speaker 1"
        matched_vp = None
        if match_voiceprints and len(samples) > 1600:
            try:
                emb = _extract_embedding_from_samples(samples[: int(16000 * 12.0)])
                if emb is not None:
                    matches = _match_clusters_to_voiceprints({0: emb}, threshold=voiceprint_threshold)
                    matched_vp = matches.get(0)
                    if matched_vp:
                        label = matched_vp["name"]
            except Exception as exc:
                logger.warning("Single-speaker voiceprint match skipped: %s", exc)
        return {
            "diarized": False,
            "speaker_count": 1 if len(samples) > 0 else 0,
            "segments": [
                {
                    "speaker": label,
                    "speaker_id": 1,
                    "start": 0.0,
                    "end": round(len(samples) / 16000.0, 2),
                    "voiceprint_matched": matched_vp is not None,
                }
            ] if len(samples) > 0 else [],
        }

    merged: list[dict] = []
    for seg in raw_segments:
        spk = int(seg.speaker)
        start = float(seg.start)
        end = float(seg.end)
        if merged and merged[-1]["raw_speaker"] == spk and (start - merged[-1]["end"]) <= 0.8:
            merged[-1]["end"] = max(merged[-1]["end"], end)
        else:
            merged.append({"raw_speaker": spk, "start": start, "end": end})

    voiceprint_matches: dict[int, dict] = {}
    if match_voiceprints:
        try:
            with _voiceprints_lock:
                has_profiles = len(_load_voiceprints_unlocked()) > 0
            if has_profiles:
                cluster_spans: dict[int, list[tuple[float, float]]] = {}
                for item in merged:
                    cluster_spans.setdefault(item["raw_speaker"], []).append((item["start"], item["end"]))
                cluster_embeddings: dict[int, np.ndarray] = {}
                for raw_spk, spans in cluster_spans.items():
                    vec = _extract_cluster_embedding(samples, spans)
                    if vec is not None:
                        cluster_embeddings[raw_spk] = vec
                voiceprint_matches = _match_clusters_to_voiceprints(
                    cluster_embeddings,
                    threshold=voiceprint_threshold,
                )
        except Exception as exc:
            logger.warning("Diarize-only voiceprint matching failed: %s", exc)

    speaker_map: dict[int, int] = {}
    speaker_labels: dict[int, str] = {}
    generic_counter = 0
    for item in merged:
        raw_spk = item["raw_speaker"]
        if raw_spk not in speaker_map:
            speaker_map[raw_spk] = len(speaker_map) + 1
            if raw_spk in voiceprint_matches:
                speaker_labels[raw_spk] = voiceprint_matches[raw_spk]["name"]
            else:
                generic_counter += 1
                speaker_labels[raw_spk] = f"{speaker_prefix} {generic_counter}" if speaker_prefix else f"Speaker {generic_counter}"

    out_segments = []
    for item in merged:
        raw_spk = item["raw_speaker"]
        matched_vp = voiceprint_matches.get(raw_spk)
        out_segments.append({
            "speaker": speaker_labels[raw_spk],
            "speaker_id": speaker_map[raw_spk],
            "start": round(item["start"], 2),
            "end": round(item["end"], 2),
            "voiceprint_matched": matched_vp is not None,
        })

    return {
        "diarized": True,
        "speaker_count": len(speaker_map),
        "segments": out_segments,
    }


@app.post("/v1/diarize_only", dependencies=[Depends(_require_http_auth)])
async def diarize_only(
    file: UploadFile = File(...),
    num_speakers: int = Form(-1),
    threshold: float = Form(0.5),
    speaker_prefix: str = Form("Speaker"),
    match_voiceprints: bool = Form(True),
    voiceprint_threshold: float = Form(0.58),
):
    try:
        raw = await file.read()
        suffix = Path(file.filename or "audio.m4a").suffix or ".m4a"
        samples = await asyncio.to_thread(_decode_audio_to_float32_16k, raw, suffix)
        result = await asyncio.to_thread(
            _diarize_only,
            samples,
            num_speakers,
            threshold,
            speaker_prefix,
            match_voiceprints,
            voiceprint_threshold,
        )
        logger.info(
            "POST /v1/diarize_only -> %.1fs audio -> %d speakers, %d spans",
            len(samples) / 16000.0,
            result["speaker_count"],
            len(result["segments"]),
        )
        return result
    except Exception as exc:
        logger.exception("POST /v1/diarize_only failed")
        return JSONResponse(status_code=500, content={"error": str(exc)})


@app.post("/v1/transcribe_diarized", dependencies=[Depends(_require_http_auth)])
async def transcribe_diarized(
    file: UploadFile = File(...),
    num_speakers: int = Form(-1),
    threshold: float = Form(0.5),
    speaker_prefix: str = Form("Speaker"),
    match_voiceprints: bool = Form(True),
    voiceprint_threshold: float = Form(0.58),
):
    try:
        raw = await file.read()
        suffix = Path(file.filename or "audio.m4a").suffix or ".m4a"
        samples = await asyncio.to_thread(_decode_audio_to_float32_16k, raw, suffix)
        result = await asyncio.to_thread(
            _diarize_and_transcribe,
            samples,
            num_speakers,
            threshold,
            speaker_prefix,
            None,
            None,
            match_voiceprints,
            voiceprint_threshold,
        )
        logger.info(
            "POST /v1/transcribe_diarized -> %.1fs audio -> %d speakers, %d segments",
            len(samples) / 16000.0,
            result["speaker_count"],
            len(result["segments"]),
        )
        return result
    except Exception as exc:
        logger.exception("POST /v1/transcribe_diarized failed")
        return JSONResponse(status_code=500, content={"error": str(exc)})


async def _run_diarization_job(
    job_id: str,
    raw_bytes: bytes,
    suffix: str,
    num_speakers: int,
    threshold: float,
    speaker_prefix: str,
    cancel_event: threading.Event,
    match_voiceprints: bool = True,
    voiceprint_threshold: float = 0.58,
) -> None:
    def _on_progress(stage: str, progress: float, completed: int, total: int):
        status = "transcribing" if stage == "transcribing" else ("diarizing" if stage in ("diarizing", "matching_voiceprints") else stage)
        _update_job(
            job_id,
            status=status,
            stage=stage,
            progress=round(progress, 4),
            completed_segments=completed,
            total_segments=total,
        )

    try:
        if cancel_event.is_set():
            raise _JobCancelledError("Job cancelled before decoding")

        _update_job(job_id, status="decoding", stage="decoding", progress=0.02)
        samples = await asyncio.to_thread(_decode_audio_to_float32_16k, raw_bytes, suffix)
        duration_sec = round(len(samples) / 16000.0, 2)
        _update_job(job_id, duration_seconds=duration_sec, progress=0.06)

        result = await asyncio.to_thread(
            _diarize_and_transcribe,
            samples,
            num_speakers,
            threshold,
            speaker_prefix,
            _on_progress,
            cancel_event,
            match_voiceprints,
            voiceprint_threshold,
        )
        _update_job(
            job_id,
            status="completed",
            stage="completed",
            progress=1.0,
            result=result,
        )
        logger.info(
            "Async job %s completed -> %.1fs audio -> %d speakers, %d segments",
            job_id,
            duration_sec,
            result["speaker_count"],
            len(result["segments"]),
        )
    except _JobCancelledError:
        _update_job(job_id, status="cancelled", stage="cancelled", error="Cancelled by client")
        logger.info("Async job %s cancelled", job_id)
    except Exception as exc:
        logger.exception("Async job %s failed", job_id)
        _update_job(job_id, status="failed", stage="failed", error=str(exc))


@app.post("/v1/transcribe_diarized/jobs", dependencies=[Depends(_require_http_auth)])
async def create_diarization_job(
    file: UploadFile = File(...),
    num_speakers: int = Form(-1),
    threshold: float = Form(0.5),
    speaker_prefix: str = Form("Speaker"),
    match_voiceprints: bool = Form(True),
    voiceprint_threshold: float = Form(0.58),
):
    _prune_old_jobs()
    raw = await file.read()
    suffix = Path(file.filename or "audio.m4a").suffix or ".m4a"
    job_id = uuid.uuid4().hex
    cancel_event = threading.Event()
    now = time.time()

    with _jobs_lock:
        _jobs[job_id] = {
            "job_id": job_id,
            "status": "queued",
            "stage": "queued",
            "progress": 0.0,
            "completed_segments": 0,
            "total_segments": 0,
            "duration_seconds": 0.0,
            "result": None,
            "error": None,
            "created_at": now,
            "updated_at": now,
            "_cancel_event": cancel_event,
        }

    logger.info(
        "POST /v1/transcribe_diarized/jobs -> created job %s (file=%s, bytes=%d, match_vp=%s)",
        job_id,
        file.filename or "audio",
        len(raw),
        match_voiceprints,
    )
    asyncio.create_task(
        _run_diarization_job(
            job_id=job_id,
            raw_bytes=raw,
            suffix=suffix,
            num_speakers=num_speakers,
            threshold=threshold,
            speaker_prefix=speaker_prefix,
            cancel_event=cancel_event,
            match_voiceprints=match_voiceprints,
            voiceprint_threshold=voiceprint_threshold,
        )
    )
    return {"job_id": job_id, "status": "queued"}


# MARK: - Voiceprint Profile Registry API

@app.get("/v1/voiceprints", dependencies=[Depends(_require_http_auth)])
def list_voiceprints():
    with _voiceprints_lock:
        profiles = _load_voiceprints_unlocked()
    return {
        "profiles": [_public_profile(p) for p in profiles],
        "count": len(profiles),
    }


@app.post("/v1/voiceprints/enroll", dependencies=[Depends(_require_http_auth)])
async def enroll_voiceprint(
    file: UploadFile = File(...),
    name: str = Form(...),
    profile_id: str = Form(""),
    segments_json: str = Form(""),
):
    try:
        raw = await file.read()
        suffix = Path(file.filename or "audio.m4a").suffix or ".m4a"
        samples = await asyncio.to_thread(_decode_audio_to_float32_16k, raw, suffix)

        def _extract_and_save() -> dict:
            vectors: list[np.ndarray] = []
            if segments_json.strip():
                try:
                    segs = json.loads(segments_json)
                    spans = [
                        (float(s["start"]), float(s["end"]))
                        for s in segs
                        if isinstance(s, dict) and "start" in s and "end" in s and float(s["end"]) > float(s["start"])
                    ]
                    if spans:
                        # Extract up to 3 representative embeddings from longest spans
                        spans.sort(key=lambda sp: sp[1] - sp[0], reverse=True)
                        total_len = len(samples)
                        for start, end in spans[:3]:
                            s_idx = max(0, int(start * 16000))
                            e_idx = min(total_len, int(end * 16000))
                            capped_e = min(e_idx, s_idx + int(16000 * 8.0))
                            vec = _extract_embedding_from_samples(samples[s_idx:capped_e])
                            if vec is not None:
                                vectors.append(vec)
                        if not vectors:
                            vec = _extract_cluster_embedding(samples, spans)
                            if vec is not None:
                                vectors.append(vec)
                except Exception as exc:
                    logger.warning("Invalid segments_json for voiceprint enroll: %s", exc)

            if not vectors:
                # Whole-file enrollment: slice up to 3 chunks of 6s each
                dur = len(samples) / 16000.0
                if dur <= 8.0:
                    vec = _extract_embedding_from_samples(samples)
                    if vec is not None:
                        vectors.append(vec)
                else:
                    step = int(16000 * 6.0)
                    for i in range(0, min(len(samples), step * 3), step):
                        chunk = samples[i : i + step]
                        vec = _extract_embedding_from_samples(chunk)
                        if vec is not None:
                            vectors.append(vec)

            return _enroll_voiceprint_vectors(
                name=name,
                new_vectors=vectors,
                profile_id=profile_id.strip() or None,
            )

        profile = await asyncio.to_thread(_extract_and_save)
        logger.info("Enrolled voiceprint '%s' (id=%s, samples=%d)", profile["name"], profile["id"], profile["sample_count"])
        return {"profile": profile}
    except ValueError as exc:
        return JSONResponse(status_code=400, content={"error": str(exc)})
    except Exception as exc:
        logger.exception("POST /v1/voiceprints/enroll failed")
        return JSONResponse(status_code=500, content={"error": str(exc)})


@app.patch("/v1/voiceprints/{profile_id}", dependencies=[Depends(_require_http_auth)])
def rename_voiceprint(profile_id: str, payload: dict = Body(...)):
    new_name = str(payload.get("name", "")).strip()
    if not new_name:
        raise HTTPException(status_code=400, detail="New name cannot be empty")
    with _voiceprints_lock:
        profiles = _load_voiceprints_unlocked()
        target = next((p for p in profiles if p["id"] == profile_id), None)
        if target is None:
            raise HTTPException(status_code=404, detail="Voiceprint profile not found")
        target["name"] = new_name
        target["updated_at"] = time.time()
        _save_voiceprints_unlocked(profiles)
        return {"profile": _public_profile(target)}


@app.delete("/v1/voiceprints/{profile_id}", dependencies=[Depends(_require_http_auth)])
def delete_voiceprint(profile_id: str):
    with _voiceprints_lock:
        profiles = _load_voiceprints_unlocked()
        new_profiles = [p for p in profiles if p["id"] != profile_id]
        if len(new_profiles) == len(profiles):
            raise HTTPException(status_code=404, detail="Voiceprint profile not found")
        _save_voiceprints_unlocked(new_profiles)
    return {"deleted": True, "id": profile_id}


@app.get("/v1/jobs/{job_id}", dependencies=[Depends(_require_http_auth)])
def get_diarization_job(job_id: str):
    with _jobs_lock:
        job = _jobs.get(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found")
        payload = {
            "job_id": job["job_id"],
            "status": job["status"],
            "stage": job["stage"],
            "progress": job["progress"],
            "completed_segments": job["completed_segments"],
            "total_segments": job["total_segments"],
            "duration_seconds": job["duration_seconds"],
            "error": job["error"],
        }
        if job["status"] == "completed":
            payload["result"] = job["result"]
        return payload


@app.delete("/v1/jobs/{job_id}", dependencies=[Depends(_require_http_auth)])
def cancel_diarization_job(job_id: str):
    with _jobs_lock:
        job = _jobs.get(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found")
        ev: threading.Event = job["_cancel_event"]
        ev.set()
        if job["status"] not in ("completed", "failed"):
            job["status"] = "cancelled"
            job["stage"] = "cancelled"
            job["updated_at"] = time.time()
        return {"job_id": job_id, "status": job["status"]}


def _step_stream_chunk(recognizer, stream, pcm_bytes: bytes) -> str:
    pcm_int16 = np.frombuffer(pcm_bytes, dtype=np.int16)
    samples = pcm_int16.astype(np.float32) / 32768.0
    stream.accept_waveform(16000, samples)
    while recognizer.is_ready(stream):
        recognizer.decode_stream(stream)
    return recognizer.get_result(stream).strip()


def _finish_stream(recognizer, stream) -> str:
    tail = np.zeros(int(16000 * 0.45), dtype=np.float32)
    stream.accept_waveform(16000, tail)
    stream.input_finished()
    while recognizer.is_ready(stream):
        recognizer.decode_stream(stream)
    return recognizer.get_result(stream).strip()


async def _handle_ws(ws: WebSocket):
    if API_TOKEN:
        header_token = _extract_bearer_token(ws.headers.get("authorization"))
        query_token = ws.query_params.get("token")
        if not (_is_valid_token(header_token) or _is_valid_token(query_token)):
            await ws.close(code=1008, reason="Unauthorized")
            return
    await ws.accept()
    logger.info("WebSocket client connected")
    try:
        recognizer = await asyncio.to_thread(get_recognizer)
    except Exception as exc:
        logger.error("WebSocket recognizer error: %s", exc)
        await ws.send_text(json.dumps({"error": str(exc)}, ensure_ascii=False))
        await ws.close(code=1011)
        return

    stream = _create_configured_stream(recognizer)
    last_text = ""
    total_bytes = 0

    try:
        while True:
            msg = await ws.receive()
            if msg.get("type") == "websocket.disconnect":
                break

            if msg.get("bytes"):
                chunk = msg["bytes"]
                total_bytes += len(chunk)
                text = await asyncio.to_thread(_step_stream_chunk, recognizer, stream, chunk)
                if text != last_text:
                    last_text = text
                    await ws.send_text(json.dumps({"text": text, "is_final": False}, ensure_ascii=False))

            elif msg.get("text"):
                try:
                    payload = json.loads(msg["text"])
                except Exception:
                    payload = {}
                if payload.get("type") == "eof":
                    final_text = await asyncio.to_thread(_finish_stream, recognizer, stream)
                    logger.info("WebSocket EOF: received %d bytes -> %d chars", total_bytes, len(final_text))
                    await ws.send_text(json.dumps({"text": final_text, "is_final": True}, ensure_ascii=False))
                    await ws.close(code=1000)
                    return
    except WebSocketDisconnect:
        logger.info("WebSocket disconnected (received %d bytes)", total_bytes)
    except Exception as exc:
        logger.exception("WebSocket streaming error")
        try:
            await ws.send_text(json.dumps({"error": str(exc)}, ensure_ascii=False))
            await ws.close(code=1011)
        except Exception:
            pass


@app.post("/v1/speaker_embedding", dependencies=[Depends(_require_http_auth)])
async def extract_speaker_embedding_raw(request: Request):
    """Fast (~20-40ms) 192-dim TitaNet speaker embedding extraction from raw 16kHz mono Float32 PCM bytes
    for real-time speaker-change detection in Live Video & Meeting Subtitles."""
    raw = await request.body()
    if not raw or len(raw) < 4 * 8000:  # require at least 0.5s of audio
        return JSONResponse({"embedding": None})
    trim_len = (len(raw) // 4) * 4
    samples = np.frombuffer(raw[:trim_len], dtype=np.float32).copy()
    try:
        vec = await asyncio.to_thread(_extract_embedding_from_samples, samples)
        if vec is None:
            return JSONResponse({"embedding": None})
        return JSONResponse({"embedding": [round(float(x), 5) for x in vec.tolist()]})
    except Exception as exc:
        logger.debug("Live speaker embedding skipped: %s", exc)
        return JSONResponse({"embedding": None})


@app.websocket("/v1/live")
async def ws_live(ws: WebSocket):
    await _handle_ws(ws)


@app.websocket("/v1/stream")
async def ws_stream(ws: WebSocket):
    await _handle_ws(ws)
