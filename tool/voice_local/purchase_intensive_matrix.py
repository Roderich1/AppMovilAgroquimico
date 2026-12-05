"""Matriz CPU sobre un corpus reservado. Cada perfil recibe la misma pista."""

import argparse
import json
from pathlib import Path
import random
import subprocess
import tempfile

from purchase_audio_benchmark import pcm


PROFILES = (
    ("reference", "trim", 4, 5),
    ("raw", "raw", 4, 5),
    ("threads2", "trim", 2, 5),
    ("threads6", "trim", 6, 5),
    ("threads8", "trim", 8, 5),
    ("beam3", "trim", 4, 3),
)
PROMPT = "bolivianos, dólares, litros, kilos, por litro, cada kilo, en total, Fosfito Claro, Azufre Nube 80, Potasio Valle."
BASE_CATALOG_PROMPT = (
    "bolivianos, dólares, litro, litros, kilo, kilos, por litro, el litro, "
    "por kilo, el kilo, en total, por un total de, Fosfito Claro, Azufre Nube 80, Potasio Valle."
)
ROTATED_CATALOG_PROMPT = (
    "bolivianos, dólares, litros, mililitros, kilos, gramos, precio unitario, "
    "por litro, cada litro, por kilo, cada kilo, en total, total de la línea, "
    "herbicida, fertilizante, Potasio Valle, Azufre Nube 80, Fosfito Claro"
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("probe", "model", "audio", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--voice", default="helena")
    parser.add_argument("--catalog-only", action="store_true")
    args = parser.parse_args()
    files = sorted(args.audio.glob(f"e??_{args.voice}.wav"))
    if len(files) != 5:
        parser.error("La reserva requiere cinco dictados de la misma voz")

    with tempfile.TemporaryDirectory(prefix="agro-voice-matrix-") as temp:
        root = Path(temp)
        hint = root / "prompt.txt"
        for source in files:
            (root / f"{source.stem}.pcm").write_bytes(pcm(source).tobytes())
        manifest = root / "profiles.tsv"

        def run(work, vocabulary=PROMPT):
            hint.write_text(vocabulary, encoding="utf-8")
            manifest.write_text("".join(
                f"{label}-{source.stem}\t{(root / (source.stem + '.pcm')).as_posix()}\t"
                f"{threads}\t{mode}\t{beam}\n"
                for label, mode, threads, beam, source in work
            ), encoding="utf-8")
            with subprocess.Popen(
                [str(args.probe.resolve()), str(args.model.resolve()), str(hint), str(manifest)],
                stdout=subprocess.PIPE, encoding="utf-8",
            ) as process:
                items = [json.loads(line) for line in process.stdout]
                if process.wait() != 0:
                    raise RuntimeError("Falló la inferencia")
                return items

        cases = [(*profile, source) for profile in PROFILES for source in files]
        random.Random(213).shuffle(cases)
        cold = run([(*PROFILES[0], files[0])])[0]
        if args.catalog_only:
            warm = []
            for label, vocabulary in (("catalogbase", BASE_CATALOG_PROMPT), ("catalogrot", ROTATED_CATALOG_PROMPT)):
                series = [(label, "trim", 4, 5, source) for source in files]
                warm.extend(run([series[0], *series], vocabulary)[1:])
        else:
            warm = run([(*PROFILES[0], files[0]), *cases])[1:]
        args.output.write_text(json.dumps({"cold": cold, "warm": warm}, ensure_ascii=False, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
