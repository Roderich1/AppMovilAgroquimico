#!/usr/bin/env bash
# Deja los modelos de voz local listos para empaquetar en el APK.
#
#   bash tool/voice_local/fetch_voice_models.sh [base|small|both|none]
#   AGRO_VOICE_VAD=0 bash tool/voice_local/fetch_voice_models.sh both  # comparación sin Silero
#
#   both  (por defecto) Vosk small-es 0.42 + Whisper base q5_1 (revisión por
#                       frases de aplicación y planificación) + Whisper small
#                       q5_1 (turno entero de la compra, F09 2026-11-10)
#   base                Vosk + Whisper base: la compra por voz NO estará
#                       disponible (necesita small)
#   small               Vosk + Whisper small como revisión
#   none                sólo Vosk, sin segunda pasada
#   small y both incluyen Silero para Compra por voz por defecto.
#
# Es la ÚNICA forma de elegir los modelos empaquetados: la app lee el
# manifiesto (nombre y variante) y no cambia de modelo por su cuenta. Con
# `both`, la revisión por frases sigue siendo base (ADR-005, provisional) y
# small viaja como alternativa, que es la que usa la compra en turno entero.
#
# Descarga desde las fuentes oficiales SÓLO durante la preparación, verifica el
# SHA-256 fijado (el mismo que registró el banco híbrido el 2026-09-07) y escribe
# en `android/app/voice-models/voice/` (ignorado por git) los archivos y un
# `manifest.json` con el tamaño y el SHA-256 de cada uno. La app verifica cada
# archivo contra ese manifiesto al copiarlo; nunca descarga nada.
set -euo pipefail

REVIEW=${1:-both}
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
CACHE="${AGRO_VOICE_CACHE:-${LOCALAPPDATA:-$HOME/.cache}/AgroVoiceModels/dl}"
command -v cygpath >/dev/null && CACHE=$(cygpath -u "$CACHE")
OUT="$HERE/android/app/voice-models/voice"
mkdir -p "$CACHE"

VOSK=vosk-model-small-es-0.42
VOSK_URL=https://alphacephei.com/vosk/models/$VOSK.zip
VOSK_SHA=09b239888f633ef2f0b4e09736e3d9936acfd810bc65d53fad45261762c6511f
declare -A WHISPER_SHA=(
  [base]=422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898
  [small]=ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb
)

fetch() { # archivo url sha
  local file="$CACHE/$1"
  if [ ! -f "$file" ]; then
    echo "descargando $2"
    curl -sSfL -o "$file.part" "$2" && mv "$file.part" "$file"
  fi
  local got
  got=$(sha256sum < "$file" | awk '{print $1}')
  if [ "$got" != "$3" ]; then
    echo "SHA-256 NO coincide para $1: esperado $3, obtenido $got" >&2
    rm -f "$file"
    exit 1
  fi
  echo "verificado $1 $got"
}

fetch "$VOSK.zip" "$VOSK_URL" "$VOSK_SHA"
VAD_FILE=
VAD_URL=
VAD_DEFAULT=0
case "$REVIEW" in
  small|both) VAD_DEFAULT=1 ;;
esac
if [ "${AGRO_VOICE_VAD:-$VAD_DEFAULT}" = 1 ]; then
  VAD_FILE=ggml-silero-v6.2.0.bin
  VAD_URL=https://huggingface.co/ggml-org/whisper-vad/resolve/9ffd54a1e1ee413ddf265af9913beaf518d1639b/$VAD_FILE
  fetch "$VAD_FILE" "$VAD_URL" 2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987
fi
ALT=
case "$REVIEW" in
  base|small)
    GGML=ggml-$REVIEW-q5_1.bin
    fetch "$GGML" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$GGML" "${WHISPER_SHA[$REVIEW]}" ;;
  both)
    # La revisión por frases sigue siendo base (ADR-005); small viaja como
    # alternativa y la usa la compra en turno entero. Ambos verificados por
    # SHA-256.
    REVIEW=base; ALT=small
    GGML=ggml-base-q5_1.bin
    fetch "$GGML" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$GGML" "${WHISPER_SHA[base]}"
    fetch "ggml-small-q5_1.bin" "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin" "${WHISPER_SHA[small]}" ;;
  none) GGML= ;;
  *) echo "uso: $0 [base|small|both|none]" >&2; exit 2 ;;
esac

rm -rf "$OUT"
mkdir -p "$OUT"
python -I - "$CACHE" "$OUT" "$VOSK" "$GGML" "$REVIEW" "$ALT" "$VAD_FILE" "$VAD_URL" <<'PY'
import hashlib, json, pathlib, shutil, sys, zipfile
cache, out, vosk, ggml, review, alt, vad, vad_url = sys.argv[1:9]
cache, out = pathlib.Path(cache), pathlib.Path(out)

def describe(root):
    files = {}
    for f in sorted(p for p in root.rglob('*') if p.is_file()):
        files[f.relative_to(root).as_posix()] = {
            'size': f.stat().st_size,
            'sha256': hashlib.sha256(f.read_bytes()).hexdigest(),
        }
    return files

with zipfile.ZipFile(cache / f'{vosk}.zip') as z:
    for info in z.infolist():
        name = pathlib.PurePosixPath(info.filename)
        if info.is_dir() or name.parts[0] != vosk or '..' in name.parts:
            continue
        target = out / pathlib.Path(*name.parts)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(z.read(info))
manifest = {
    'vosk': {
        'name': vosk,
        'source': f'https://alphacephei.com/vosk/models/{vosk}.zip',
        'license': 'Apache-2.0',
        'files': describe(out / vosk),
    },
}
if ggml:
    folder = out / f'whisper-{review}-q5_1'
    folder.mkdir()
    shutil.copyfile(cache / ggml, folder / ggml)
    manifest['whisper'] = {
        'name': folder.name,
        # La app la informa en la disponibilidad y decide con ella si el
        # teléfono admite la segunda pasada (`ReviewCapabilityPolicy`).
        'variant': review,
        'file': ggml,
        'source': f'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/{ggml}',
        'license': 'MIT',
        'files': describe(folder),
    }
if alt:
    # Alternativa (F09): misma cuantización, otra variante. La compra en turno
    # entero la carga al transcribir; nunca dos modelos Whisper a la vez.
    alt_ggml = f'ggml-{alt}-q5_1.bin'
    folder = out / f'whisper-{alt}-q5_1'
    folder.mkdir()
    shutil.copyfile(cache / alt_ggml, folder / alt_ggml)
    manifest['whisperAlternatives'] = {
        alt: {
            'name': folder.name,
            'variant': alt,
            'file': alt_ggml,
            'source': f'https://huggingface.co/ggerganov/whisper.cpp/resolve/main/{alt_ggml}',
            'license': 'MIT',
            'files': describe(folder),
        },
    }
if vad:
    folder = out / 'silero-v6.2.0'
    folder.mkdir()
    shutil.copyfile(cache / vad, folder / vad)
    manifest['vad'] = {
        'name': folder.name,
        'file': vad,
        'source': vad_url,
        'license': 'MIT',
        'files': describe(folder),
    }
(out / 'manifest.json').write_text(json.dumps(manifest, indent=1), encoding='utf-8')
entries = [e for e in manifest.values() if 'files' in e] + list(manifest.get('whisperAlternatives', {}).values())
total = sum(f['size'] for e in entries for f in e['files'].values())
print(f'modelos listos en {out}: {total} B')
PY
