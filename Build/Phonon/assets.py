"""Stage only the pinned Voice Lab checkpoint, license and synthetic probe prompts."""
import hashlib
import json
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[2]
lab = root/"Benchmarks/Voice"
sys.path.insert(0, str(lab))
from contention import PHRASES

stage = root/".build/duplex"
model = stage/"phonon-31m-en"
model.mkdir(exist_ok=True, parents=True)
manifest = json.loads((lab/"assets.json").read_text())
for name, (_, expected) in manifest.items():
    if not name.startswith("phonon-31m-en/"):
        continue
    data = (root/".build/voice2/assets"/name).read_bytes()
    digest = (hashlib.sha256(data) if len(expected) == 64 else
              hashlib.sha1(f"blob {len(data)}\0".encode() + data))
    if digest.hexdigest() != expected:
        raise ValueError(f"Unverified checkpoint file {name}")
    (stage/name).write_bytes(data)
(stage/"phrases.json").write_text(json.dumps(PHRASES))
