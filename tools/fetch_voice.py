"""Download the coach's voice model (about 91 MB) into ios/KokoroVoice. Run once per clone."""
import json
import urllib.request
from pathlib import Path

REPO = "FluidInference/kokoro-82m-coreml"
OUT = Path(__file__).resolve().parents[1] / "ios" / "KokoroVoice"
# Path in the repo -> folder the FluidAudio package looks in.
WANTED = {f"ANE/{n}": "kokoro-82m-coreml/ANE" for n in (
    "KokoroAlbert.mlmodelc", "KokoroPostAlbert.mlmodelc", "KokoroAlignment.mlmodelc", "KokoroProsody_v2.mlmodelc",
    "KokoroNoise_v2.mlmodelc", "KokoroVocoder.mlmodelc", "KokoroTail_v2.mlmodelc", "vocab.json", "af_heart.bin")}
WANTED |= {n: "kokoro" for n in ("G2PEncoder.mlmodelc", "G2PDecoder.mlmodelc", "g2p_vocab.json", "us_lexicon_cache.json")}

with urllib.request.urlopen(f"https://huggingface.co/api/models/{REPO}") as reply:
    files = [f["rfilename"] for f in json.load(reply)["siblings"]]
for wanted, folder in WANTED.items():
    matches = [f for f in files if f == wanted or f.startswith(wanted + "/")]
    if not matches:
        raise SystemExit(f"{wanted} is no longer in {REPO}")
    for name in matches:
        target = OUT / folder / (name.removeprefix("ANE/"))
        if target.exists():
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        print(name)
        part = target.with_name(target.name + ".part")
        urllib.request.urlretrieve(f"https://huggingface.co/{REPO}/resolve/main/{name}", part)
        part.rename(target)
print("done")
