#!/usr/bin/env bash
# Prepara Whisper Small multilingüe q5_1 y, opcionalmente, Silero VAD.
# AGRO_VOICE_VAD=0 conserva el perfil comparativo sin detector.
set -euo pipefail

if [ "$#" -ne 0 ]; then
  echo "Uso: bash tool/voice_local/fetch_voice_models.sh" >&2
  exit 2
fi

HERE="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${AGRO_VOICE_CACHE:-${LOCALAPPDATA:-$HOME/.cache}/AgroVoiceModels/dl}"
command -v cygpath >/dev/null && CACHE=$(cygpath -u "$CACHE")
mkdir -p "$CACHE"

WHISPER=ggml-small-q5_1.bin
WHISPER_URL=https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$WHISPER
WHISPER_SHA=ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb
VAD=ggml-silero-v6.2.0.bin
VAD_URL=https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/$VAD
VAD_SHA=2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987

fetch() {
  local file="$CACHE/$1"
  if [ ! -f "$file" ]; then
    curl -fsSL -o "$file.part" "$2"
    mv "$file.part" "$file"
  fi
  printf '%s  %s\n' "$3" "$file" | sha256sum --check
}

fetch "$WHISPER" "$WHISPER_URL" "$WHISPER_SHA"
if [ "${AGRO_VOICE_VAD:-1}" = 1 ]; then
  fetch "$VAD" "$VAD_URL" "$VAD_SHA"
else
  VAD=
fi

python -I - "$HERE" "$CACHE" "$WHISPER" "$WHISPER_URL" "$WHISPER_SHA" "$VAD" "$VAD_URL" "$VAD_SHA" <<'PY'
import hashlib
import json
from pathlib import Path
import shutil
import sys
import tempfile

repo, cache, whisper, whisper_url, whisper_sha, vad, vad_url, vad_sha = sys.argv[1:]
repo = Path(repo).resolve()
cache = Path(cache)
out = repo / "android/app/voice-models/voice"
if out.resolve() != out:
    raise SystemExit("El directorio de modelos apunta fuera de la ruta esperada")
out.parent.mkdir(parents=True, exist_ok=True)

with tempfile.TemporaryDirectory(dir=out.parent) as temporary:
    stage = Path(temporary) / "voice"
    stage.mkdir()

    def copy_model(name, filename, url, expected_sha):
        target = stage / name / filename
        target.parent.mkdir()
        shutil.copyfile(cache / filename, target)
        with target.open("rb") as content:
            actual_sha = hashlib.file_digest(content, "sha256").hexdigest()
        if actual_sha != expected_sha:
            raise SystemExit(f"SHA-256 incorrecto: {filename}")
        return {
            "name": name, "file": filename, "source": url, "license": "MIT",
            "files": {filename: {"size": target.stat().st_size, "sha256": actual_sha}},
        }

    manifest = {"whisper": {
        **copy_model("whisper-small-q5_1", whisper, whisper_url, whisper_sha),
        "variant": "small",
    }}
    if vad:
        manifest["vad"] = copy_model("silero-v6.2.0", vad, vad_url, vad_sha)
    (stage / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    if out.exists():
        shutil.rmtree(out)
    stage.rename(out)
print(f"Modelos listos en {out}")
PY
