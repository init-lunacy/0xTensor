"""Aggregate diagnostic time without counting overlapping observations as savings."""

import json
from collections import Counter, defaultdict


def breakdown(samples):
    calls = [c for s in samples for c in s["calls"]]
    tools = [t for s in samples for t in s["tools"]]
    retries = [t for t in tools if t["failure"]]

    def total(key):
        return sum(s["counts"][key] for s in samples)

    def seconds(phase):
        return sum(c["seconds"] for c in calls if c["phase"] == phase)

    return {
        "turns": len(samples),
        "correct": sum(s["correct"] for s in samples),
        "elapsed": sum(s["seconds"] for s in samples),
        "prefill": total("prefill_wall_ms") / 1000,
        "decode": total("decode_wall_ms") / 1000,
        "decoded": total("decode_output_tokens"),
        "drafts": total("drafted_tokens"),
        "accepted": total("accepted_draft_tokens"),
        "batches": total("decode_batches"),
        "prompt": total("prompt_tokens"),
        "reused": total("reused_tokens"),
        "initial": seconds("initial"),
        "recovery": seconds("recovery"),
        "after_success": seconds("after success"),
        "exposures": sum(c["eligible"] for c in calls),
        "failures": Counter(t["failure"] for t in retries),
        "rejected_call_seconds": sum(
            c["seconds"] for s in samples for c, t in zip(s["calls"][:-1], s["tools"]) if t["failure"]
        ),
        "tool_seconds": sum(t["seconds"] for t in tools if t["seconds"] is not None),
        "unmeasured_attempts": sum(t["seconds"] is None for t in tools),
        "limits": sum(s["limited"] for s in samples),
        "empty": sum(s["empty"] for s in samples),
        "peak": max(s["peak"] for s in samples),
        "pressure": Counter(s["pressure"] for s in samples),
        "thermal": Counter(s["thermal"] for s in samples),
    }


def summarize(root, plan, items):
    groups, identities, seen = defaultdict(list), {}, set()
    setup = warmup = 0
    for i, (model, policies, reverse) in enumerate(plan, 1):
        folder = root / str(i)
        meta = json.loads((folder / "launch.json").read_bytes())
        key = (meta["layout"], meta["target"], meta["build"])
        if (
            meta["model"] != model.name
            or meta["instance"] in seen
            or meta["reverse"] != reverse
            or tuple(meta["policies"]) != policies
            or identities.setdefault(model.name, key) != key
        ):
            raise ValueError("Unexpected worker or grouping")
        seen.add(meta["instance"])
        setup += meta["setup"]
        rows = [json.loads(line) for line in (folder / "samples.jsonl").read_text().splitlines()]
        expected = ["warm"] + [item["id"] for item in (items[::-1] if reverse else items)]
        if [(r["policy"], r["id"]) for r in rows] != [
            (p, k) for p in policies for k in expected
        ] or sum(len(r["calls"]) for r in rows) != meta["completed"]:
            raise ValueError("Incomplete or mixed block")
        for r in rows:
            if r["id"] == "warm":
                if r["counts"]["reused_tokens"] or len(r["calls"]) != 1 or not r["correct"]:
                    raise ValueError("Warm-up unexpectedly reused a prefix")
                warmup += r["seconds"]
            else:
                groups[model.name + " / " + r["policy"]].append(r)
    return {
        "launches": len(seen),
        "setup": setup,
        "warmup": warmup,
        "policies": {k: breakdown(v) for k, v in groups.items()},
    }
