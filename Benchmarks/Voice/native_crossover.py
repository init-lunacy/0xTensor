"""Crossover with only the selected worker resident. No playback or microphone."""
import argparse
import hashlib
from array import array
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import statistics as stats
import time

import contention as engine
from first_audio import summarize, synth
from live import admission as check_resources
from streaming import stream, worker


def admission():
    return check_resources(wait_seconds=90)


def measure(index, proc, native, overlap, pool):
    ready = future = None

    def observe(answer, origin):
        nonlocal ready, future
        if ready is None and ". " in answer:
            ready = (answer.partition(". ")[0] + ".", origin, (time.monotonic()-origin)*1000)
            if native and overlap:
                future = pool.submit(stream, proc, *ready[:2])

    row = engine.request(index, observe)
    if not ready:
        raise RuntimeError("No complete sentence")
    if not future:
        future = pool.submit(stream if native else synth, proc, *ready[:2])
    result = future.result(timeout=15)
    audio = array("h", result["audio"])
    row["gap_ms"] = result.get("gap", 0)
    row["packets"] = result.get("packets", 1)
    row.update(audio_ms=result["first"] if native else result["audio_ms"],
               sentence_ms=ready[2], pcm=hashlib.sha256(audio).hexdigest(),
               native=native, onset_ms=next(i/24 for i,x in enumerate(audio) if abs(x)>=328))
    return row, audio


def run(args, samples):
    engine.check = admission
    engine.request(0)
    phrases = engine.PHRASES[:]
    pairs = {2: [], 6: []}
    pending = {}
    with ThreadPoolExecutor(max_workers=1) as pool:
        for block, native in enumerate([False, True, True, False]*args.rounds):
            admission()
            with worker(native) as proc:
                (stream if native else synth)(proc, "Let me check the numbers.", time.monotonic())
                for j in range(8):
                    i = (j + 3*(block//2)) % 8
                    n = 1 if j % 2 == 0 else 3
                    engine.PHRASES[:] = [" ".join((phrases*2)[k:k+n]) for k in range(8)]
                    row, audio = measure(i, proc, native, args.overlap, pool)
                    row.update(block=block, sentences=n*2)
                    samples.append(row)
                    if i not in pending:
                        pending[i] = (row, audio)
                    else:
                        other, old = pending.pop(i)
                        if len(old) != len(audio):
                            raise RuntimeError("Duration mismatch")
                        row["pcm_peak_delta"] = other["pcm_peak_delta"] = max(abs(x-y) for x,y in zip(old,audio))
                        pairs[n*2].append((other,row) if native else (row,other))
                    admission()
    results = {}
    for n, group in pairs.items():
        summary = summarize(group)
        summary["native"] = summary.pop("early")
        summary["wav"] = summary.pop("serial")
        summary["onset_in_pcm_ms"] = stats.median(b["onset_ms"] for a,b in group)
        summary["underruns"] = sum(b["gap_ms"] > 0 for a,b in group)
        summary["passes"] &= all(b["packets"] > 1 and b["gap_ms"] == 0 for a,b in group)
        results[n] = summary
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--overlap", action="store_true")
    parser.add_argument("--rounds", type=int, default=2)
    args = parser.parse_args()
    report = dict(status="incomplete", samples=[], overlap=args.overlap)
    try:
        report.update(results=run(args, report["samples"]), status="complete")
        print(report["results"])
    finally:
        args.output.write_text(json.dumps(report, indent=2))
