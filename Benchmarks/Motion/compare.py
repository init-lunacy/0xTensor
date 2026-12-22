"""Counterbalanced, within-engine comparison. Run only with an idle local 0xTensor engine."""
import argparse
import math
import json
from pathlib import Path
import random
import re
import statistics as stats
import subprocess
import time


def run(executable, jobs):
    with subprocess.Popen([executable, *map(str, jobs)], stdout=subprocess.PIPE, text=True) as proc:
        samples = []
        while proc.poll() is None:
            counters = subprocess.check_output(["ioreg", "-r", "-c", "AGXAccelerator", "-d", "1"], text=True)
            match = re.search(r'"Device Utilization %"=(\d+)', counters)
            if match:
                samples.append(int(match[1]))
            time.sleep(0.75)
        records = [json.loads(line) for line in proc.stdout]
        if proc.returncode or len(records) != len(jobs) or any(r["ticks"] == 0 for r in records):
            raise RuntimeError("Incomplete UI measurements")
        return records, samples


def measure(folder, out, pairs):
    if pairs < 4 or pairs % 4:
        raise ValueError("Use a multiple of four pairs")
    with out.open("x") as log:
        for arm in "AB":
            run(folder / ("motion-" + arm), [0,1,2])
        for pair in range(pairs):
            order = ("AB","BA","BA","AB")[pair % 4]
            tasks = [(pair+i) % 3 for i in range(3)]
            for arm in order:
                rows, gpu = run(folder / ("motion-" + arm), tasks)
                if any(r["released"] or r["thermal"] in ("serious","critical") for r in rows):
                    raise RuntimeError("Cold or thermally constrained block. Start a new comparison.")
                print(json.dumps(dict(pair=pair,arm=arm,rows=rows,gpu=gpu)),file=log,flush=True)
                print(pair, arm, [round(r["speed"],1) for r in rows],flush=True)


def paired_launches(out):
    """Reject partial files and keep every launch paired with the same tasks in the same order."""
    records = {}
    for line in out.read_text().splitlines():
        record = json.loads(line)
        key = (record["pair"], record["arm"])
        rows = record["rows"]
        if key in records or sorted(r["task"] for r in rows) != [0, 1, 2]:
            raise ValueError("Duplicate launch or missing workload")
        for row in rows:
            if not all(math.isfinite(row[k]) and row[k] > 0
                       for k in ("speed", "effective", "tokens", "ticks")):
                raise ValueError("Missing throughput or display-link samples")
            if not re.fullmatch(r"[0-9a-fA-F]{64}", row["sha"]):
                raise ValueError("Invalid response hash")
        records[key] = record

    count = len(records) // 2
    if count < 4 or count % 4 or set(records) != {(i, arm) for i in range(count) for arm in "AB"}:
        raise ValueError("Expected complete blocks of four paired launches")
    visibility = {row.get("visible", True) for record in records.values() for row in record["rows"]}
    if len(visibility) != 1:
        raise ValueError("Mixed on-screen and background trials")
    a, b = [[records[i, arm] for i in range(count)] for arm in "AB"]
    for left, right in zip(a, b):
        if [r["task"] for r in left["rows"]] != [r["task"] for r in right["rows"]]:
            raise ValueError("Workload order differs within pair")
    return a, b


def report(out):
    a, b = paired_launches(out)
    matched = [(x,y) for left,right in zip(a,b) for x,y in zip(left["rows"],right["rows"])]
    print("mode:", "on-screen" if matched[0][0].get("visible", True) else "hidden layout")
    print("identical replies:",sum(x["sha"]==y["sha"] for x,y in matched),"/",len(matched))
    rng = random.Random(1931)
    # Resample whole paired launches, preserving shared conditions across each set of three tasks.
    samples = [rng.choices(range(len(a)),k=len(a)) for _ in range(10000)]
    for key in ["speed","effective","wall","first","observed","cpu","p95ms","late","tokens","gpu"]:
        if key == "gpu" and not all(record["gpu"] for record in a + b):
            print("gpu unavailable")
            continue

        def average(record):
            if key == "gpu":
                return stats.mean(record["gpu"])
            return stats.mean(row[key] for row in record["rows"])
        left, right = [list(map(average,arm)) for arm in [a,b]]
        if min(left) <= 0:
            print(key,stats.mean(left),stats.mean(right))
            continue
        def ratio(ids):
            return 100*(sum(right[i] for i in ids)/sum(left[i] for i in ids)-1)
        values = sorted(ratio(ids) for ids in samples)
        print(f"{key:12} {stats.mean(left):8.4f} {stats.mean(right):8.4f} {ratio(range(len(a))):+.2f}% [{values[249]:+.2f},{values[9749]:+.2f}]")
    for i in range(3):
        print("workload",i,[[round(stats.mean(r[k] for r in rows),3) for k in ['speed','effective','first']]
                              for rows in [[p[arm] for p in matched if p[0]['task']==i] for arm in range(2)]])

        for arm, label in enumerate("AB"):
            rows = [pair[arm] for pair in matched if pair[0]["task"] == i]
            summary = {}
            # "first" begins after request preparation. The residual includes
            # startup, security checks, view publication and the observer tick.
            for field in ("first", "observed", "wall", "p95ms"):
                values = sorted(r[field] for r in rows)
                summary[field] = [round(v, 4) for v in
                                  (stats.median(values), values[math.ceil(0.95 * len(values)) - 1])]
            print(f"  {label} median/p95", summary)


if __name__ == "__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("results",type=Path)
    parser.add_argument("--pairs",type=int,default=8)
    parser.add_argument("--measure",action="store_true")
    args=parser.parse_args()
    if args.measure:
        measure(Path(".build"),args.results,args.pairs)
    report(args.results)

