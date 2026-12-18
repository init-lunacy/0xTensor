"""Validate stage ceilings, quantify slot costs, compare forced continuation."""

import json
import sys
from pathlib import Path

from verify_curve import contrast, verified


def group(records):
    grouped = {}
    for r in records:
        block = grouped.setdefault(r["instance"], {})
        if r["terrain"] in block:
            raise ValueError("Repeated problem")
        block[r["terrain"]] = r
    return grouped


def measure(baseline, subset, *, stages=True):
    if len(baseline) != len(subset):
        raise ValueError("Missing replay")
    for a, b in zip(baseline, subset):
        if (a["instance"], a["terrain"], a["optimum"]) != (
            b["instance"],
            b["terrain"],
            b["optimum"],
        ):
            raise ValueError("Mismatched replay")
        if not 0 <= b["retained"] <= b["found"] <= b["optimum"]:
            raise ValueError("Impossible gain")
        if stages and not b["retained"] <= b["check"] <= b["cut"] <= b["found"]:
            raise ValueError("Impossible stage gain")
        b["selected"] = b["retained"]
    total = sum(r["optimum"] for r in subset)
    result = {
        k: round(100 * sum(r[k] for r in subset) / total, 4)
        for k in (("found", "cut", "check", "retained") if stages else ("found", "retained"))
    }
    result["seconds"] = sum(r["seconds"] for r in subset) / len(subset)
    result["delta"] = contrast(group(baseline), group(subset))
    return result


def report(root):
    results = {}
    for name in (
        "Blind",
        "Stress",
        "Conflict",
        "Curve64",
        "Curve128",
        "stress64",
        "conflict64",
        "stress128-full",
        "conflict128-full",
        "Curve128-full",
    ):
        full = name.endswith("-full")
        original = [r for r in verified(root / name.split("-")[0]) if r["method"] == "3.1"]
        data = [
            json.loads(line)
            for line in (root / "Pressure" / (name + ".jsonl")).read_text().splitlines()
        ]
        slots = [2] if full else [1, 2, 3]
        if len(data) != len(slots) * len(original):
            raise ValueError("Incomplete experiment")
        results[name] = {
            i: measure(original, [r for r in data if r["finalists"] == i]) for i in slots
        }
        if not full and abs(results[name][2]["delta"]["gainPoints"]) > 1e-7:
            raise ValueError("Control mismatch")
    return results


if __name__ == "__main__":
    print(json.dumps(report(Path(sys.argv[1])), indent=2, sort_keys=True))
