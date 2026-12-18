"""Verify the paired budget sweep, including trace digests and incremental gain."""

import hashlib
import json
import random
import sys
from pathlib import Path


def verified(folder):
    raw = (folder / "traces.jsonl").read_bytes()
    summary = json.loads((folder / "summary.json").read_text())
    if hashlib.sha256(raw).hexdigest() != summary["traceSHA256"]:
        raise ValueError(f"Trace digest mismatch for {folder}")
    return [json.loads(line) for line in raw.splitlines()]


def blocks(rows, method):
    grouped = {}
    for row in rows:
        if row["method"] != method:
            continue
        i = row["instance"]
        values = grouped.setdefault(i, {})
        if row["terrain"] in values:
            raise ValueError("Duplicate case")
        values[row["terrain"]] = row
    if len(grouped) != 96 or any(len(v) != 8 for v in grouped.values()):
        raise ValueError("Missing case")
    return grouped


def contrast(a, b):
    pairs = []
    for i in sorted(a):
        gain = denominator = extra = earlier = 0
        for family in sorted(a[i]):
            left, right = a[i][family], b[i][family]
            if left["optimum"] != right["optimum"]:
                raise ValueError("Different objective surfaces")
            gain += right["selected"] - left["selected"]
            denominator += left["optimum"]
            extra += right["seconds"] - left["seconds"]
            earlier += left["seconds"]
        pairs.append((gain, denominator, extra, earlier))
    rng = random.Random(14091)

    def ratio(sample, start):
        return 100 * sum(x[start] for x in sample) / sum(x[start + 1] for x in sample)

    samples = sorted(ratio(rng.choices(pairs, k=len(pairs)), 0) for _ in range(5000))
    return {
        "gainPoints": ratio(pairs, 0),
        "paired95": [samples[125], samples[4874]],
        "timeChangePercent": ratio(pairs, 2),
    }


if __name__ == "__main__":
    root = (
        Path(sys.argv[1])
        if len(sys.argv) > 1
        else Path(__file__).resolve().parent.parent / "Docs/Auto/Studio31"
    )
    previous = None
    outcomes = {}
    for n in (4, 8, 16, 32, 64, 128):
        rows = verified(root / ("Blind" if n == 16 else f"Curve{n}"))
        current = blocks(rows, "3.1")
        outcomes[n] = {
            "against30": contrast(blocks(rows, "3.0"), current),
            "againstCoordinate": contrast(blocks(rows, "coordinate"), current),
        }
        if previous is not None:
            outcomes[n]["doubling"] = contrast(previous, current)
        previous = current
    print(json.dumps(outcomes, indent=2, sort_keys=True))
