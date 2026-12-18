"""Summarize matched local probes without using answer text or provider state."""
import json
import math
import statistics
import sys
from pathlib import Path


def panels(path):
    rows = [json.loads(line) for line in path.read_text().splitlines()]
    panels = {}
    for row in rows:
        result = row.get("result", row)
        deployment = result["trial"]["profile"]["deployment"]
        key = (deployment.get("allowance", 100), deployment.get("wideKV", False))
        name = {(100, False): "standard", (50, False): "half", (100, True): "bf16"}[key]
        if "job" not in row:
            name += "-old"
        panels.setdefault(name, []).append(result["samples"])
    return panels


def measurements(group):
    def stats(samples):
        duration = [s["seconds"] for s in samples]
        traces = [s["trace"] for s in samples if "trace" in s]
        return dict(hits=sum(s["correct"] for s in samples), count=len(samples),
                    seconds=round(sum(duration), 3), peakGiB=round(max(s["peakGiB"] for s in samples), 3),
                    p90=round(sorted(duration)[math.ceil(0.9 * len(duration)) - 1], 3),
                    caps=sum(bool(s.get("outputLimit") or s.get("deadline")) for s in samples),
                    budgeted=sum(t["appliedBudgets"] > 0 for t in traces),
                    measured=len(traces),
                    medianFirstDelta=round(statistics.median(t["firstDelta"] for t in traces if "firstDelta" in t), 3))
    return {key: stats(samples) for key, samples in group.items()}


def comparable(group):
    results = {}
    for name, samples in group.items():
        assert len(samples) == len({s["prompt"] for s in samples})
        for s in samples:
            results.setdefault(s["prompt"], {})
            if not (s.get("deadline") or s.get("outputLimit")):
                results[s["prompt"]][name] = s["correct"]
    assert all(len(v) == len(results) for v in group.values())
    return results


def analyze(a, b=None):
    first = comparable(a)
    split = {q for q, scores in first.items() if len(set(scores.values())) == 2}
    report = dict(scores=measurements(a), mixed=len(split), questions=len(first))
    if b is not None:
        second = comparable(b)
        assert first.keys() == second.keys()
        both = [(r[k], second[q][k]) for q, r in first.items() for k in r.keys() & second[q].keys()]
        report.update(repeated=measurements(b), matched=len(both),
                      flipped=sum(x != y for x, y in both),
                      stableMixed=sum(first[q] == second[q] and len(first[q]) == len(a) for q in split))
    return report


def main(root):
    pilots = panels(root / "Pilots.jsonl")
    start = {k: v[0] for k, v in pilots.items() if not k.endswith("-old")}
    repeat = {k: v[1] for k, v in pilots.items() if not k.endswith("-old")}
    legacy = {k[:-4]: v[0] for k, v in pilots.items() if k.endswith("-old")}
    assert len(start) == len(legacy) == 3
    follow, bounded = [{k: v[0]+v[1] for k,v in panels(root / file).items()}
                       for file in ["Follow.jsonl", "Bounded.jsonl"]]
    assert sum(map(len, start.values())) == 24 and sum(map(len, follow.values())) == 36
    original = {k: start[k]+follow[k] for k in start}
    repeats = {k: repeat[k]+bounded[k] for k in start}
    print(json.dumps(dict(earlier=analyze(legacy), pilot=analyze(start,repeat),
                          follow=analyze(follow,bounded), combined=analyze(original,repeats)),
                     sort_keys=True, indent=2))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
