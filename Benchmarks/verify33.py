"""Audit archived traces and recompute paired summaries. No inference service required."""
import json
import statistics
import sys
from pathlib import Path

from run import paired, summarize
from verify_curve import verified


def main(root):
    folders = sorted(f.parent for f in root.rglob("summary.json"))
    assert len(folders) == 27
    total = 0
    for folder in folders:
        document = json.loads((folder / "summary.json").read_text())
        rows = verified(folder)
        methods = list(document["results"])
        counts = set()
        for method in methods:
            sample = [x for x in rows if x["method"] == method]
            assert document["results"][method]["all"] == summarize(sample)
            cases = {(r["instance"], r["terrain"], r["optimum"]) for r in sample}
            assert len(cases) == len(sample)
            counts.add(frozenset(cases))
        assert len(counts) == 1
        for r in rows:
            assert len(r["order"]) == len(set(r["order"])) == r["pilots"] <= document["pilotBudget"]
            assert 0 <= r["selected"] <= r["found"] + 1e-7 <= r["optimum"] + 2e-7
            if document["history"]:
                assert r["persisted"] == 6
        total += len(rows)

    horizons = {}
    for folder in (root, root / "Repeat"):
        inputs = [r for r in verified(folder / "Expanded/128")
                  if r["ceilingCount"] == 591360 and r["method"] == "3.3"]
        rows = list(map(json.loads, (folder / "Headroom.jsonl").read_text().splitlines()))
        assert len(inputs) == 36 and len(rows) == 36 * 8
        for r in inputs:
            key = (r["terrain"], r["instance"])
            assert key not in horizons
            steps = [s for s in rows if (s["terrain"], s["instance"]) == key]
            assert [s["pilots"] for s in steps] == [64, 128, 192, 256, 384, 512, 768, 1024]
            assert all(s["optimum"] == r["optimum"] for s in steps)
            assert all(x["found"] <= y["found"] <= r["optimum"] + 1e-7
                       for x, y in zip(steps, steps[1:]))
            if r["pilots"] == 128:
                assert steps[1]["found"] == r["found"]
            horizons[key] = steps
    extension = {}
    for column in zip(*horizons.values()):
        cap = column[0]["pilots"]
        extension[cap] = dict(
            found=100 * sum(x["found"] for x in column) / sum(x["optimum"] for x in column),
            simulatedSeconds=statistics.mean(x["seconds"] for x in column),
            exact=sum(abs(x["found"] - x["optimum"]) < 1e-7 for x in column),
        )
    late = json.loads((root / "Extension.json").read_text())
    pending = {key for key, rows in horizons.items() if rows[-1]["optimum"] - rows[-1]["found"] > 1e-7}
    assert len(pending) == late["unresolved"]
    for rows in late["extended"]:
        key = (rows[0]["terrain"], rows[0]["instance"])
        pending.remove(key)
        assert [r["pilots"] for r in rows] == [1536, 2048]
        for r in rows:
            last = horizons[key][-1]
            assert (r["terrain"], r["instance"]) == key and r["optimum"] == last["optimum"]
            assert last["found"] <= r["found"] <= r["optimum"] + 1e-7
            horizons[key].append(r)
    assert not pending
    for cap in [1024, 1536, 2048]:
        results = [max((x for x in rows if x["pilots"] <= cap), key=lambda x: x["pilots"])
                   for rows in horizons.values()]
        share = 100 * sum(r["found"] for r in results) / sum(r["optimum"] for r in results)
        assert abs(late["results"][str(cap)]["discovered"] - share) < 1e-8
        assert late["results"][str(cap)]["exact"] == sum(
            abs(r["optimum"] - r["found"]) < 1e-7 for r in results)
    transfer = {}
    for cap in (16, 64, 128):
        first = "transfer" if cap == 16 else f"transfer-{cap}"
        rows = verified(root / "Matched" / first) + verified(root / "Matched" / f"timing-{cap}")
        a, b = [[r for r in rows if r["method"] == m] for m in ["3.2", "3.3"]]
        transfer[cap] = {**paired(a, b), "previous": summarize(a)["retained"],
                         "current": summarize(b)["retained"], "cases": len(a)}
    info = json.loads((root / "Matched/Information.json").read_text())
    assert len(info) == 36 and all(x["cases"] == 1024 for x in info)
    by_policy = {}
    for method in ("fixed", "familyOnly", "adaptive"):
        scores = [x for x in info if x["policy"] == method and x["items"] == 20]
        by_policy[method] = {k: 100 * statistics.mean(x[k] for x in scores)
                             for k in ("rankAgreement", "selectionRegret", "pairSeparation")}
    print(json.dumps(dict(campaigns=total, transfer=transfer, diagnostic=extension, extended=late["results"],
                          questionSelection=by_policy), indent=2))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
