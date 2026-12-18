"""Check how pilot rankings transfer across the two recorded M4 screens."""

import json
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Docs/Auto"


def load(file, prefix):
    raw = json.loads((ROOT / file).read_text())["automatic"]["pilots"]
    scores = {}
    for row in raw:
        samples = row["samples"]
        if len(samples) != 8 or not all(s["prompt"].startswith(prefix) for s in samples):
            raise ValueError("Unexpected pilot fixture")
        key = json.dumps(row["trial"], sort_keys=True)
        if key in scores:
            raise ValueError("Duplicate profile")
        hits = sum(s["correct"] for s in samples)
        mean = statistics.mean(s["seconds"] for s in samples)
        first = statistics.median(s["firstText"] for s in samples)
        peak = max(s["peakGiB"] for s in samples)
        points = 50 * hits / 8 + 35 / (1 + mean / 2) + 10 / (1 + first) + 5 / (1 + peak / 16)
        scores[key] = (hits, mean, points)
    return scores


def compare(a, b):
    pairs = [(x, y) for i, x in enumerate(a) for y in list(a)[:i]]
    out = {"profiles": len(a)}
    for col, metric in enumerate(("hits", "latency", "utility")):
        products = [(a[x][col] - a[y][col]) * (b[x][col] - b[y][col]) for x, y in pairs]
        total = sum(p != 0 for p in products)
        out[metric] = {
            "nonTiedPairs": total,
            "sameOrder": sum(p > 0 for p in products) / total if total else None,
        }

    def top(s):
        return set(sorted(s, key=lambda k: -s[k][2])[:3])

    out["sharedTopThree"] = len(top(a) & top(b))
    return out


if __name__ == "__main__":
    easy = load("FullGrid/Run.json", "pilot-")
    hard = load("Adaptive/RoundTwoCheckpoint.json", "screen1-")
    if easy.keys() != hard.keys() or len(easy) != 37:
        raise ValueError("Mismatched panels")
    print(json.dumps(compare(easy, hard), indent=2))
