"""Run a fixed set of synthetic recordings with a shared Whisper context."""

import argparse
from array import array
import json
from pathlib import Path
import random
import subprocess
import sys
import tempfile
import wave


RATE = 16000
PROMPT = (
    "bolivianos, dólares, litros, kilos, por litro, el litro, por kilo, el kilo, "
    "en total, Calcio Marino, Azufre Dorado, Sulfato Verde."
)


def pcm(source):
    with wave.open(str(source), "rb") as wav:
        if (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) != (RATE, 1, 2):
            raise ValueError(f"Se requiere PCM16 mono a {RATE} Hz: {source}")
        out = array("h")
        out.frombytes(wav.readframes(wav.getnframes()))
    if sys.byteorder != "little":
        out.byteswap()
    return out


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    for name in ("probe", "model", "audio", "output"):
        cli.add_argument(name, type=Path)
    args = cli.parse_args()
    samples = {path.stem: pcm(path) for path in sorted(args.audio.glob("a??_*.wav"))}
    if not samples:
        cli.error("Faltan los WAV sintéticos a01–a06")
    first = next(value for name, value in samples.items() if name.startswith("a01_"))
    second = next(value for name, value in samples.items() if name.startswith("a02_"))
    samples["a01_padding"] = array("h", [0]) * RATE + first + array("h", [0]) * RATE
    samples["a02_low"] = array("h", (int(v / 32) for v in second))
    noise = random.Random(213)
    samples["signal_noise"] = array("h", (noise.randrange(-50, 51) for _ in range(2 * RATE)))
    samples["signal_zero"] = array("h", [0]) * (2 * RATE)

    with tempfile.TemporaryDirectory(prefix="agro-purchase-audio-") as temp:
        folder = Path(temp)
        for name, content in samples.items():
            (folder / f"{name}.pcm").write_bytes(content.tobytes())
        manifest = folder / "cases.tsv"
        prompt_file = folder / "prompt.txt"
        prompt_file.write_text(PROMPT, encoding="utf-8")

        def run(rows, cold=False):
            manifest.write_text("".join(
                f"{name}\t{folder / (name + '.pcm')}\t{threads}\t{mode}\n"
                for name, threads, mode in rows
            ), encoding="utf-8")
            with subprocess.Popen(
                [str(args.probe.resolve()), str(args.model.resolve()), str(prompt_file), str(manifest)],
                stdout=subprocess.PIPE, text=True, encoding="utf-8",
            ) as process:
                for line in process.stdout:
                    row = json.loads(line)
                    row["cold"] = cold
                    print(row["audio"], row["mode"], row["threads"], flush=True)
                    yield row
                if process.wait() != 0:
                    raise RuntimeError("El comparador de Whisper no terminó")

        # Cada combinación en frío usa un proceso nuevo. La matriz restante comparte pesos.
        rows = []
        for mode in ("raw", "trim"):
            for _ in range(3):
                rows.extend(run([("a01_padding", 4, mode)], cold=True))
        conditions = [(name, threads, mode) for name in samples for threads, mode in ((4, "raw"), (4, "trim"), (2, "trim"))]
        random.Random(213).shuffle(conditions)
        warmed = run([("a01_padding", 4, "raw"), *conditions])
        next(warmed)
        rows.extend(warmed)
    args.output.write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
