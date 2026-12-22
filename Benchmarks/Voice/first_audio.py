"""Silent streaming test. Time to first PCM starts with the local HTTP request."""
import argparse
from array import array
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import random
import statistics as stats
import subprocess
import time

import contention as engine
from live import admission, pack, root


def synth(proc, sentence, origin):
    proc.stdin.write(json.dumps(sentence).encode() + b"\n")
    proc.stdin.flush()
    size = int.from_bytes(proc.stdout.read(4), "big")
    if not 0 < size <= 1152000:
        raise RuntimeError("Invalid audio")
    pcm = proc.stdout.read(size)
    if len(pcm) != size:
        raise RuntimeError("Incomplete audio")
    return dict(audio_ms=(time.monotonic()-origin)*1000, pcm=hashlib.sha256(pcm).hexdigest(), audio=pcm)


def trial(index, early, pool, proc):
    future = None
    ready = None

    def observe(answer, start):
        nonlocal future, ready
        # The controlled prompts contain only simple, period-delimited sentences.
        if ready is None and ". " in answer:
            ready = (answer.partition(". ")[0]+".", start, (time.monotonic()-start)*1000)
            if early:
                future = pool.submit(synth, proc, *ready[:2])

    sample = engine.request(index, observe)
    if ready is None:
        raise RuntimeError("Missing sentence boundary")
    if future is None:
        future = pool.submit(synth, proc, *ready[:2])
    sample.update(future.result(timeout=20), early=early, sentence_ms=ready[2])
    return sample


def summarize(pairs):
    def ratio(group):
        return stats.median(b["rate"] for a,b in group)/stats.median(a["rate"] for a,b in group)
    rng = random.Random(2026)
    boot = sorted(ratio(rng.choices(pairs,k=len(pairs))) for _ in range(5000))
    match = sum(a["digest"] == b["digest"] for a,b in pairs)
    exact_pcm = sum(a["pcm"] == b["pcm"] for a,b in pairs)
    peak = max(b["pcm_peak_delta"] for a,b in pairs)
    correct = sum(a["correct"] and b["correct"] for a,b in pairs)
    saved = stats.median(a["audio_ms"]-b["audio_ms"] for a,b in pairs)
    result = dict(pairs=len(pairs), identical=match, correct=correct, ratio=ratio(pairs),
                  lower95=boot[249], saved_ms=saved, before_done=sum(b["audio_ms"] < b["elapsed"] for a,b in pairs),
                  exact_pcm=exact_pcm, peak_delta=peak,
                  passes=match == correct == len(pairs) and peak <= 1 and boot[249] >= .95 and saved > 0)
    for i, key in enumerate(("serial","early")):
        result[key] = {k: stats.median(p[i][k] for p in pairs)
                       for k in ("rate","first","sentence_ms","elapsed","audio_ms")}
    return result


def run(args, samples):
    engine.check = admission
    phrases = engine.PHRASES.copy()
    admission()
    engine.request(0)
    command = ["/usr/sbin/taskpolicy","-c",args.qos,pack/"python/bin/python3","-I","-B","-S",
               root/"Build/Live/voice.py", pack, "phonon"]
    proc = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    try:
        synth(proc,"This is a warmup.",time.monotonic())
        with ThreadPoolExecutor(max_workers=1) as pool:
            for block in range(2 * args.rounds):
                for j in range(len(phrases)):
                    i = (j + 3*block) % len(phrases)
                    length = 1 if (i + block) % 2 == 0 else 3
                    engine.PHRASES[:] = [" ".join((phrases*2)[k:k+length]) for k in range(len(phrases))]
                    # Pair nearby requests and reverse who gets the warmer cache.
                    first = (j//2 + block) % 2 == 1
                    audio = []
                    for early in (first, not first):
                        sample = trial(i, early, pool, proc)
                        audio.append(array("h",sample.pop("audio")))
                        samples.append(dict(sample, block=block, sentences=2*length))
                        admission()
                    # Repeating the unchanged Phonon CLI can vary by one PCM16 unit.
                    if len(audio[0]) != len(audio[1]):
                        raise RuntimeError("Audio duration changed")
                    peak = max(abs(x-y) for x,y in zip(*audio))
                    for sample in samples[-2:]:
                        sample["pcm_peak_delta"] = peak
    finally:
        proc.terminate()
        proc.wait(timeout=10)
    groups = {}
    for s in samples:
        groups.setdefault((s["block"],s["id"]),{})[s["early"]] = s
    pairs = [(p[False],p[True]) for p in groups.values()]
    return {str(n): summarize([(a,b) for a,b in pairs if a["sentences"] == n]) for n in (2,6)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--rounds", type=int, default=2)
    parser.add_argument("--qos", choices=("utility","background"), default="utility")
    args = parser.parse_args()
    report = dict(status="incomplete", samples=[], qos=args.qos)
    try:
        report.update(results=run(args, report["samples"]), status="complete")
        print(report["results"])
    finally:
        args.output.write_text(json.dumps(report, indent=2))
