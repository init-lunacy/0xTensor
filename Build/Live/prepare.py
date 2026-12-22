"""Stage the optional voice pack from Voice Lab's verified local cache. Never fetch during a call."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import tarfile

project = Path(__file__).resolve().parents[2]
lab = project/"Benchmarks/Voice"
cache = project/".build/voice2"
dest = Path.home()/"Library/Application Support/0xTensor/Voices-v1"
if dest.exists():
    raise SystemExit("Voice pack already exists")
os.umask(0o077)
stage = dest.with_name(dest.name + ".partial")
stage.mkdir(parents=True)
files = json.loads((lab/"assets.json").read_text())
for name, (_, expected) in files.items():
    if not name.startswith(("pocket/", "phonon-31m-en/", "kokoro-", "voices-", "ptts.")):
        continue
    origin = cache/"assets"/name
    data = origin.read_bytes()
    digest = hashlib.sha256(data) if len(expected)==64 else hashlib.sha1(f"blob {len(data)}\0".encode()+data)
    if digest.hexdigest() != expected:
        raise ValueError(name)
    del data
    if name == "ptts.tar.gz":
        with tarfile.open(origin) as src:
            (stage/"ptts").write_bytes(src.extractfile("ptts-0.10.0-aarch64-apple-darwin/ptts").read())
            (stage/"ptts").chmod(0o700)
    else:
        (stage/name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(origin,stage/name)
shutil.copytree(cache/"env/lib/python3.13/site-packages",stage/"packages",
                ignore=shutil.ignore_patterns("__pycache__", "*.pyc", "pip", "transformers", "sklearn"))
config = (stage/"packages/pocket_tts/config/english.yaml").read_text()
for key, file in [("weights_path_without_voice_cloning","model.safetensors"),
                  ("tokenizer_path","tokenizer.json")]:
    config = re.sub(rf"{key}: hf://\S+", f"{key}: {json.dumps(str(dest/'pocket'/file))}", config)
(stage/"english.yaml").write_text(config)
# Use the private interpreter independently of the Max Plus engine.
shutil.copytree(project.parent/"Heretic Max Plus/runtime/python",stage/"python",symlinks=True,
                ignore=shutil.ignore_patterns("site-packages","__pycache__","*.pyc"))
stage.rename(dest)
print("Staged local voice pack")
