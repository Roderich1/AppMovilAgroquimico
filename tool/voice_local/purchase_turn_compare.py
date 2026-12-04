"""Compare decoding at a fixed prompt and model using synthetic WAV files."""

import argparse
import json
import random
import re
import subprocess
import wave
from pathlib import Path


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("cli", type=Path)
    args.add_argument("model", type=Path)
    args.add_argument("audio", type=Path)
    args.add_argument("results", type=Path)
    config = args.parse_args()
    files = sorted(config.audio.glob("p??_*.wav"))
    if not files:
        args.error("No synthetic purchase WAV files found")

    prompt = (
        "bolivianos, dólares, litro, litros, por litro, el litro, "
        "en total, por un total de, Boro Foliar."
    )
    conditions = [(beam, audio) for audio in files for beam in (1, 3, 5)]
    random.Random(246).shuffle(conditions)
    rows = []
    for beam, audio in conditions:
        with wave.open(str(audio), "rb") as wav:
            audio_ms = round(wav.getnframes() * 1000 / wav.getframerate())
        run = subprocess.run(
            [str(config.cli), "-m", str(config.model), "-f", str(audio),
             "-l", "es", "-t", "4", "-ng", "-nf", "-nt", "-sns", "-bo", "1",
             "-bs", str(beam), "--prompt", prompt],
            text=True, encoding="utf-8", capture_output=True, check=True,
        )
        times = dict(re.findall(
            r"whisper_print_timings:\s+(\w+) time\s*=\s*([\d.]+) ms", run.stderr
        ))
        rows.append({
            "audio": audio.stem, "audioMs": audio_ms, "beam": beam,
            "loadMs": float(times["load"]), "encodeMs": float(times["encode"]),
            "inferenceMs": sum(float(times.get(key, "0")) for key in (
                "mel", "encode", "sample", "decode", "batchd", "prompt",
            )), "text": run.stdout.strip(),
        })
        print(audio.stem, beam, flush=True)
    config.results.write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
