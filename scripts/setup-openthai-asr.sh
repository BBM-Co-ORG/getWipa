#!/bin/bash
set -euo pipefail

MODELS_ROOT="${HOME}/Library/Application Support/Wipa/Models"
VENV_DIR="${MODELS_ROOT}/.venv"
MODEL_DIR="${MODELS_ROOT}/openthai2.0-asr-streaming"
REPO_ID="${1:-ohmeet-com/openthai2.0-asr-streaming-sherpa-onnx-560ms-int8}"

mkdir -p "${MODELS_ROOT}" "${MODEL_DIR}"

echo "==> Setting up isolated Python environment at ${VENV_DIR}..."
if command -v uv >/dev/null 2>&1; then
  uv venv "${VENV_DIR}" --python 3.12 || uv venv "${VENV_DIR}"
  uv pip install --python "${VENV_DIR}/bin/python" fastapi uvicorn python-multipart websockets numpy sherpa-onnx huggingface_hub
else
  python3 -m venv "${VENV_DIR}"
  "${VENV_DIR}/bin/pip" install --upgrade pip
  "${VENV_DIR}/bin/pip" install fastapi uvicorn python-multipart websockets numpy sherpa-onnx huggingface_hub
fi

echo "==> Downloading OpenThai 2.0 ASR Streaming (${REPO_ID}) into external folder:"
echo "    ${MODEL_DIR}"
"${VENV_DIR}/bin/python" -c "
from huggingface_hub import snapshot_download
snapshot_download(repo_id='${REPO_ID}', local_dir='${MODEL_DIR}')
print('Download complete!')
"

echo "==> Downloading Local Speaker Diarization models (Pyannote 3.0 + TitaNet ~44 MB)..."
DIAR_DIR="${MODELS_ROOT}/speaker-diarization"
mkdir -p "${DIAR_DIR}"
if [ ! -f "${DIAR_DIR}/sherpa-onnx-pyannote-segmentation-3-0/model.onnx" ]; then
  curl -L -sS -o "${DIAR_DIR}/pyannote-seg.tar.bz2" \
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-segmentation-models/sherpa-onnx-pyannote-segmentation-3-0.tar.bz2"
  tar -xjf "${DIAR_DIR}/pyannote-seg.tar.bz2" -C "${DIAR_DIR}"
  rm -f "${DIAR_DIR}/pyannote-seg.tar.bz2"
fi
if [ ! -f "${DIAR_DIR}/nemo_en_titanet_small.onnx" ]; then
  curl -L -sS -o "${DIAR_DIR}/nemo_en_titanet_small.onnx" \
    "https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/nemo_en_titanet_small.onnx"
fi

echo ""
echo "==> Done! Models stored outside Wipa.app at: ${MODELS_ROOT}"
echo "    Start the local ASR + Diarization server with: ./scripts/run-openthai-asr.sh"
