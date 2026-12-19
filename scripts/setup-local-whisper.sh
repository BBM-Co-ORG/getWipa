#!/bin/bash
set -euo pipefail

MODELS_ROOT="${HOME}/Library/Application Support/Wipa/Models"
VENV_DIR="${MODELS_ROOT}/.venv"
WHISPER_DIR="${MODELS_ROOT}/whisper-multilingual"
MODEL_NAME="${1:-sherpa-onnx-whisper-turbo}"
ARCHIVE_URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/${MODEL_NAME}.tar.bz2"

mkdir -p "${MODELS_ROOT}" "${WHISPER_DIR}"

if [ ! -x "${VENV_DIR}/bin/python" ]; then
  echo "==> Setting up isolated Python environment at ${VENV_DIR}..."
  if command -v uv >/dev/null 2>&1; then
    uv venv "${VENV_DIR}" --python 3.12 || uv venv "${VENV_DIR}"
    uv pip install --python "${VENV_DIR}/bin/python" fastapi uvicorn python-multipart websockets numpy sherpa-onnx huggingface_hub
  else
    python3 -m venv "${VENV_DIR}"
    "${VENV_DIR}/bin/pip" install --upgrade pip
    "${VENV_DIR}/bin/pip" install fastapi uvicorn python-multipart websockets numpy sherpa-onnx huggingface_hub
  fi
fi

echo "==> Downloading Local Whisper Multilingual (${MODEL_NAME}) into external folder:"
echo "    ${WHISPER_DIR}"
ARCHIVE_PATH="${WHISPER_DIR}/${MODEL_NAME}.tar.bz2"
curl -L --progress-bar -o "${ARCHIVE_PATH}" "${ARCHIVE_URL}"
tar -xjf "${ARCHIVE_PATH}" -C "${WHISPER_DIR}"
rm -f "${ARCHIVE_PATH}"

echo ""
echo "==> Done! Local Whisper Multilingual model installed at: ${WHISPER_DIR}"
echo "    Restart Local ASR in Wipa Settings (or run ./scripts/run-openthai-asr.sh),"
echo "    then select 'Local Whisper Multilingual (Offline Thai + English)' as your ASR Engine."
