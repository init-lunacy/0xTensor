"""Plain Max Plus versus one cold, short-lived Phonon worker after each reply."""

import argparse
import json
import os
from pathlib import Path
import random
import statistics
import subprocess
import time

import contention as engine
from live import admission, pack
from streaming import stream


def compact(helper, text):
    start = time.monotonic()
    command = ["/usr/sbin/taskpolicy", "-c", "utility", helper, pack / "phonon-31m-en"]
    env = dict(PATH="/usr/bin:/bin", HOME=os.environ["HOME"], TMPDIR=os.environ.get("TMPDIR", "/tmp"),
               LANG="en_US.UTF-8", MallocSpaceEfficient="1")
    with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env) as worker:
        try:
            audio = stream(worker, text, start)
            if audio["packets"] < 2:
                raise RuntimeError("No streaming evidence")
            return audio
        finally:
            if worker.poll() is None:
                worker.terminate()
            worker.wait(timeout=8)


def summarize(rows, sentences):
    groups = {}
    for row in rows:
        if row["sentences"] == sentences:
            key = row["block"] // 2, row["id"]
            groups.setdefault(key, {})[row["worker"]] = row
    pairs = [(group["none"], group["compact"]) for group in groups.values()]
    if len(pairs) != 16:
        raise RuntimeError("Incomplete crossover")

    def median(group, side, field="rate"):
        return statistics.median(pair[side][field] for pair in group)

    def ratio(group):
        return median(group, 1) / median(group, 0)

    rng = random.Random(2026)
    lower = sorted(ratio(rng.choices(pairs, k=len(pairs))) for _ in range(5000))[249]
    exact = sum(a["correct"] and b["correct"] and a["digest"] == b["digest"] for a, b in pairs)
    gaps = sum(b["gap_ms"] > 0 for _, b in pairs)
    return dict(pairs=len(pairs), correct=exact, underruns=gaps, lower95=lower, ratio=ratio(pairs),
                baseline=median(pairs, 0), voice=median(pairs, 1),
                ttft=[median(pairs, i, "first") for i in range(2)],
                passes=exact == len(pairs) and gaps == 0 and lower >= 0.95)


def run(helper, report, continuity=None):
    original = engine.PHRASES[:]
    previous = engine.check
    engine.check = lambda: admission(wait_seconds=120)
    try:
        engine.request(0)
        for block, enabled in enumerate([False, True, True, False] * 2):
            engine.check()
            name = "compact" if enabled else "none"
            print("block", block, name, flush=True)
            for j in range(8):
                index = (j + 3 * (block // 2)) % 8
                count = 1 if j % 2 == 0 else 3
                engine.PHRASES[:] = [" ".join((original * 2)[k:k+count]) for k in range(8)]
                launched = False

                def on_text(_text, _start):
                    nonlocal launched
                    if not launched:
                        continuity.stdin.write(b"cycle\n")
                        continuity.stdin.flush()
                        launched = True

                row = engine.request(index, on_text if enabled and continuity else None)
                if enabled and continuity:
                    if not launched:
                        raise RuntimeError("Missing continuity overlap")
                    row["draft_ms"], row["turn_ms"] = map(float, continuity.stdout.readline().split())
                row.update(block=block, sentences=count * 2, worker=name)
                if enabled:
                    engine.check()
                    state = engine.get(8864, "/status")
                    audio = compact(helper, original[index])
                    row.update(surplus=state["memory_governor"]["host_headroom_bytes"],
                               pressure=state["memory_pressure"], packets=audio["packets"],
                               gap_ms=audio["gap"], first_buffer_ms=audio["first"])
                report["samples"].append(row)
                engine.check()
        report["results"] = {n: summarize(report["samples"], n) for n in (2, 6)}
        report["status"] = "complete"
    finally:
        engine.PHRASES[:] = original
        engine.check = previous


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--helper", type=Path,
                        default=Path.home() / "Applications/0xTensor Continuity.app/Contents/Helpers/Phonon")
    parser.add_argument("--continuity", type=Path, help="Silent Swift edit and recovery probe")
    args = parser.parse_args()
    report = dict(status="incomplete", samples=[])
    try:
        if args.continuity:
            with subprocess.Popen([args.continuity], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
                try:
                    run(args.helper, report, worker)
                finally:
                    worker.stdin.close()
        else:
            run(args.helper, report)
        print(report["results"])
        if not all(item["passes"] for item in report["results"].values()):
            raise SystemExit(1)
    except Exception as error:
        report["blocked"] = str(error)
        raise
    finally:
        args.output.write_text(json.dumps(report, indent=2))
