"""Measure a full 128-pilot run against the original stopping policy."""

import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from verify_curve import verified

ROOT = Path(__file__).resolve().parent.parent


def fresh(batch):
    raw = b"".join(json.dumps(r).encode() + b"\n" for r in batch)
    return subprocess.check_output([ROOT / ".build/Pressure", "--full"], input=raw)


def main():
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "Docs/Auto/Studio31"
    (root / "Pressure").mkdir(exist_ok=True)
    for name in ("stress128", "conflict128", "Curve128"):
        rows = [r for r in verified(root / name) if r["method"] == "3.1"]
        if len(rows) != (768 if name == "Curve128" else 256):
            raise ValueError("Missing original results")
        with ThreadPoolExecutor(max_workers=5) as pool:
            result = b"".join(pool.map(fresh, [rows[i : i + 8] for i in range(0, len(rows), 8)]))
        if len(result.splitlines()) != len(rows):
            raise ValueError("Partial replay")
        (root / "Pressure" / (name + "-full.jsonl")).write_bytes(result)
        print(name, len(rows), flush=True)


if __name__ == "__main__":
    main()
