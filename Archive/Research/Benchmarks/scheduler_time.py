"""Alternate two local helper builds on identical synthetic problems."""

import hashlib
import json
import statistics
import subprocess
import sys
import time
from pathlib import Path


def run(binary, method, cap):
    start = time.perf_counter()
    raw = subprocess.check_output([binary, "blind", "4001", "2", str(cap), "0", method, "cold"])
    elapsed = time.perf_counter() - start
    if len(raw.splitlines()) != 16:
        raise ValueError("Missing benchmark case")
    return elapsed, hashlib.sha256(raw).hexdigest()


def timed(old, new, cap):
    cases = {"original": (old, "3.1"), "replay": (new, "3.1"), "current": (new, "3.2")}
    hashes = {key: run(*command, cap)[1] for key, command in cases.items()}
    if hashes["original"] != hashes["replay"]:
        raise ValueError("Baseline drift")
    samples = []
    for round_id in range(9):
        keys = list(cases)
        k = round_id % 3
        block = {}
        for key in keys[k:] + keys[:k]:
            seconds, digest = run(*cases[key], cap)
            if digest != hashes[key]:
                raise ValueError("Non-reproducible helper")
            block[key] = seconds
        samples.append(block)
    return {
        "hashes": hashes,
        "samples": samples,
        "medianSeconds": {k: statistics.median(s[k] for s in samples) for k in cases},
    }


if __name__ == "__main__":
    old, new = map(Path, sys.argv[1:])
    print(json.dumps({n: timed(old, new, n) for n in [16, 64]}, indent=2, sort_keys=True))
