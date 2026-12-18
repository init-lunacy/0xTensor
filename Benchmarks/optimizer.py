"""Audit real screening records only. Never read the protected answers or score a winner."""

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "Docs" / "Auto"


def summarize(rows, start, end):
    ids = {f"screen1-{i:02}" for i in range(start, end + 1)}
    samples = []
    for row in rows:
        selected = [s for s in row["samples"] if s["prompt"] in ids]
        assert len(selected) == len(ids) and {s["prompt"] for s in selected} == ids
        samples.extend(selected)
    return {
        "correct": sum(s["correct"] for s in samples),
        "items": len(samples),
        "seconds": round(sum(s["seconds"] for s in samples), 3),
        "failed_tools": sum(s.get("toolRetries", 0) for s in samples),
    }


def audit():
    old = json.loads((ROOT / "Adaptive/RoundTwoCheckpoint.json").read_text())
    rows = old["automatic"]["pilots"]
    assert len(rows) == 37 and len({json.dumps(r["trial"], sort_keys=True) for r in rows}) == 37
    samples = [s for r in rows for s in r["samples"]]
    total = sum(s["seconds"] for s in samples)
    slow = [s for s in samples if s["seconds"] > 30]
    report = {
        "saved_first_round": {
            "seconds": round(total, 3),
            "over_30_seconds": len(slow),
            "correct_over_30_seconds": sum(s["correct"] for s in slow),
            "possible_seconds_avoided_before_cleanup": round(
                sum(s["seconds"] - 30 for s in slow), 3
            ),
        }
    }
    pairs = json.loads((ROOT / "PolicyPairs.json").read_text())
    policies = ["apex", "finite", "finite", "apex"]
    assert len(pairs) == len(policies)
    for row, route in zip(pairs, policies, strict=True):
        assert row["trial"] == {
            "profile": {
                "policy": route,
                "weights": "focus",
                "runtime": "tuned",
                "compactKV": False,
            },
            "effort": "auto",
        }
        assert len(row["samples"]) == 20
    for route in ("apex", "finite"):
        group = [row for row in pairs if row["trial"]["profile"]["policy"] == route]
        report[route] = {
            "pilot": summarize(group, 1, 8),
            "second_round": summarize(group, 9, 20),
            "combined": summarize(group, 1, 20),
        }
    return report


if __name__ == "__main__":
    print(json.dumps(audit(), indent=2))
