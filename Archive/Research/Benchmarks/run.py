"""Reproducible paired scheduler benchmark. All elapsed workload times are simulated."""

import argparse
import hashlib
import json
import random
import statistics
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEAN = statistics.mean


def summarize(rows):
    total = sum(r["optimum"] for r in rows)

    def share(field):
        return round(100 * sum(r[field] for r in rows) / total, 3) if total else None

    def avg(field):
        return round(MEAN(r[field] for r in rows), 4)

    def median(field):
        data = [r[field] for r in rows if field in r]
        return round(statistics.median(data), 2) if data else None

    positive = [r for r in rows if r["optimum"] > 1e-7]
    pivots = [r["pivotCorrect"] for r in rows if "pivotCorrect" in r]
    return {
        "cases": len(rows),
        "available": round(total, 4),
        "found": share("found"),
        "retained": share("selected"),
        "by1200": share("atTime"),
        "meanRegret": round(MEAN(r["optimum"] - r["selected"] for r in rows), 4),
        "solvable": len(positive),
        "exact": sum(r["selected"] + 1e-7 >= r["optimum"] for r in positive),
        "improved": sum(r["selected"] > 1e-7 for r in positive),
        "firstGainMedian": median("firstGain"),
        "firstOptimumMedian": median("firstOptimum"),
        "plateaus": sum(r["stopsEarly"] for r in rows),
        "missedPlateaus": sum(r["stopsEarly"] and r["optimum"] > r["found"] + 0.5 for r in rows),
        "targetedPivots": sum(pivots),
        "injectedFaults": len(pivots),
        "pilots": avg("pilots"),
        "nonImprovingPilotSeconds": avg("waste"),
        "seconds": avg("seconds"),
        "starts": avg("restarts"),
        "builds": avg("builds"),
    }


def paired(a, b):
    # Resample independent instance blocks. Preserve every family pairing.
    blocks = {}
    win = loss = 0
    for x, y in zip(a, b):
        for k in ("terrain", "instance", "optimum", "ceilingCount"):
            if x[k] != y[k]:
                raise ValueError("Unpaired benchmark records")
        diff = y["selected"] - x["selected"]
        win += int(diff > 1e-7)
        loss += int(diff < -1e-7)
        block = blocks.setdefault(x["instance"], [0.0, 0.0])
        block[0] += diff
        block[1] += x["optimum"]
    rng = random.Random(271828)
    groups = list(blocks.values())
    draws = []
    for _ in range(3000):
        batch = rng.choices(groups, k=len(groups))
        den = sum(r[1] for r in batch)
        if den > 0:
            draws.append(100 * sum(r[0] for r in batch) / den)
    draws.sort()
    ci = (
        [round(draws[int(len(draws) * p)], 3) for p in (0.025, 0.975)]
        if len(groups) >= 8 and draws
        else None
    )
    return {"positive": win, "negative": loss, "ties": len(a) - win - loss, "paired95": ci}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out", type=Path)
    ap.add_argument("--bin", type=Path, default=ROOT / ".build/OptimizerBench")
    ap.add_argument(
        "--split",
        default="develop",
        choices=[
            "develop",
            "validation",
            "blind",
            "stress",
            "expanse",
            "expanded",
            "conflict",
            "transfer",
            "recipes",
        ],
    )
    ap.add_argument("--start", type=int, default=0)
    ap.add_argument("--blocks", type=int, default=24)
    ap.add_argument("--pilots", type=int, default=16)
    ap.add_argument("--finalists", type=int, choices=(1, 2, 3), default=2)
    ap.add_argument("--minutes", type=int, default=0)
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--methods", default="3.0,grid,random,coordinate,bayes,3.1,3.2")
    ap.add_argument("--warm", action="store_true")
    args = ap.parse_args()
    methods = args.methods.split(",")
    if (
        not 1 <= args.blocks <= 1000
        or not 0 <= args.start <= 10000 - args.blocks
        or len(set(methods)) != len(methods)
        or not 1 <= args.workers <= 10
    ):
        ap.error("Invalid repetitions, methods or concurrency")
    args.out.mkdir(parents=True, exist_ok=True)
    exe = args.bin.resolve()
    before = time.monotonic()

    def run(span):
        start, count = span
        command = [
            str(exe),
            args.split,
            str(start),
            str(count),
            str(args.pilots),
            str(args.minutes),
            args.methods,
            "warm" if args.warm else "cold",
        ]
        if args.finalists != 2:
            command.append(str(args.finalists))
        return subprocess.check_output(command)

    spans = [(i + args.start, min(4, args.blocks - i)) for i in range(0, args.blocks, 4)]
    with ThreadPoolExecutor(max_workers=args.workers) as pool:
        raw = b"".join(pool.map(run, spans))
    elapsed = time.monotonic() - before
    rows = [json.loads(line) for line in raw.splitlines()]
    if len(rows) != args.blocks * (
        4 if args.split in ("stress", "expanse", "expanded", "conflict", "transfer", "recipes") else 8
    ) * len(methods):
        raise ValueError("Incomplete tournament")
    for r in rows:
        if not (
            len(set(r["order"])) == r["pilots"] <= args.pilots
            and 0 <= r["selected"] <= r["found"] + 1e-7 <= r["optimum"] + 2e-7
        ):
            raise ValueError("Budget or oracle violation")
    report = {
        "split": args.split,
        "blocks": args.blocks,
        "start": args.start,
        "pilotBudget": args.pilots,
        "finalists": args.finalists,
        "minuteBudget": args.minutes,
        "history": args.warm,
        "traceSHA256": hashlib.sha256(raw).hexdigest(),
        "results": {},
        "comparisons": {},
    }
    baseline = [r for r in rows if r["method"] == methods[0]]
    for method in methods:
        data = [r for r in rows if r["method"] == method]
        summary = summarize(data)
        report["results"][method] = {
            "all": summary,
            "families": {
                f: summarize([r for r in data if r["terrain"] == f])
                for f in sorted({r["terrain"] for r in data})
            },
        }
        comparison = paired(baseline, data)
        report["comparisons"][method] = comparison
        print(
            method,
            *[
                f"{k}={summary[k]}"
                for k in ("found", "retained", "by1200", "exact", "seconds", "missedPlateaus")
            ],
            comparison["paired95"],
        )
    (args.out / "traces.jsonl").write_bytes(raw)
    (args.out / "summary.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print(len(rows), "campaigns", round(elapsed, 2), "real seconds")


if __name__ == "__main__":
    main()
