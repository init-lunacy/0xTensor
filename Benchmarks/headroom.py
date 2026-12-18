"""Offline proposal extension on the exact 128-pilot problem instances."""

import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from pressure_report import group
from verify_curve import contrast, verified


def run(batch):
    raw = b"".join(json.dumps(row).encode() + b"\n" for row in batch)
    return subprocess.check_output(
        [Path(__file__).resolve().parents[1] / ".build/Headroom"], input=raw
    )


def main(root):
    if (root / "Expanded/128").is_dir():
        rows = [r for r in verified(root / "Expanded/128")
                if r["method"] == "3.3" and r["ceilingCount"] == 591360]
        expected = 36
    else:
        rows = [r for r in verified(root / "Full-128") if r["method"] == "3.2"]
        expected = 192
    if len(rows) != expected:
        raise ValueError("Incomplete pilot records")
    with ThreadPoolExecutor(max_workers=5) as pool:
        raw = b"".join(pool.map(run, [rows[i : i + 4] for i in range(0, len(rows), 4)]))
    output = {}
    records = list(map(json.loads, raw.splitlines()))
    previous = None
    caps = [64, 128, 192, 256, 384, 512]
    if (root / "Expanded/128").is_dir():
        caps.extend([768, 1024])
    for cap in caps:
        data = [dict(r, selected=r["found"]) for r in records if r["pilots"] == cap]
        if len(data) != len(rows):
            raise ValueError("Missing case")
        current = group(data)
        output[cap] = {
            "found": 100 * sum(r["found"] for r in data) / sum(r["optimum"] for r in data),
            "seconds": sum(r["seconds"] for r in data) / len(data),
            "increment": contrast(previous, current) if previous else None,
        }
        previous = current
    (root / "Headroom.jsonl").write_bytes(raw)
    (root / "Headroom.json").write_text(json.dumps(output, indent=2) + "\n")
    print(output)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
