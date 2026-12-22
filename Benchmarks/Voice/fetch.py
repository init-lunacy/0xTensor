"""Fetch pinned benchmark-only assets, verifying LFS SHA256 or Git blob IDs."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1] / ".build/voice2"
ASSETS = ROOT / "assets"


def fetch(entry):
    name, (url, digest) = entry
    output = ASSETS / name
    output.parent.mkdir(parents=True, exist_ok=True)
    candidate = output if output.exists() else output.with_suffix(".partial")
    if candidate != output:
        subprocess.run(["curl", "-fsSL", "--retry", "2", "--max-time", "150",
                        "--proto", "=https", url, "-o", candidate], check=True)
    data = candidate.read_bytes()
    fingerprint = (hashlib.sha256(data) if len(digest) == 64 else
                   hashlib.sha1(f"blob {len(data)}\0".encode() + data))
    if fingerprint.hexdigest() != digest:
        raise ValueError(f"Hash mismatch for {name}")
    if candidate != output:
        candidate.replace(output)
    print("verified", name, flush=True)


if __name__ == "__main__":
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(fetch, json.loads((HERE / "assets.json").read_text()).items()))
