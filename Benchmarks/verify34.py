"""Verify controls independently, then summarize matched campaigns and M4 evidence."""
import itertools
import json
import math
import statistics
import sys
from pathlib import Path

from run import paired, summarize
from verify_curve import verified


def audit(rows):
    previous, current = rows[::2], rows[1::2]
    assert len(previous) == len(current)
    measured, substitutions, cost, axes = 0, 0, 0, 0
    for a, b in zip(previous, current):
        assert a["method"] == "3.3" and b["method"] == "3.4"
        for key in ("instance", "terrain", "order", "persisted", "found", "optimum", "pilots"):
            assert a[key] == b[key], key
        assert len(set(b["order"])) == b["pilots"]
        c = b.get("comparison")
        if not c or not c["order"]:
            assert a["selected"] == b["selected"]
            continue
        ids = c["order"]
        assert len(ids) == 4 and ids == ids[::-1] and len(set(ids)) == 2
        assert set(ids) == {c["reference"], c["challenger"]} <= set(b["order"])
        measured += 1
        cost += c["cost"]
        axes += len(c["changes"]) == 1
        if not c["replace"]:
            assert a["selected"] == b["selected"]
            continue
        substitutions += 1
        e = c["estimate"]
        assert e["questions"] == 8 and e["losses"] == 0 and e["utility"]["lower"] > 0
        assert min(e["orderEffects"] + e["aggregateDeltas"]) > 0 and c["reference"] != 0
    return dict(cases=len(previous), measured=measured, singleSetting=axes, advanced=substitutions,
                retained33=summarize(previous)["retained"], retained34=summarize(current)["retained"],
                averageComparisonCost=cost / max(1, measured),
                simulatedTimeChange=100 * (sum(r["seconds"] for r in current) /
                                           sum(r["seconds"] for r in previous) - 1),
                **paired(previous, current))


def observed(root):
    raw = json.loads((root / "Controller.json").read_text())
    assert raw["finished"] and not raw["plan"]["options"]["protectedRun"]
    rows = [r for r in raw["rows"] if r["job"]["stage"] == "Controlled comparison"]
    assert len(rows) == 4 and all(r["execution"]["reused"] for r in rows)
    ids = [r["job"]["index"] for r in rows]
    assert ids == ids[::-1] and set(ids) == {0, 1}
    assert [r["job"]["block"] for r in rows] == list(range(4))
    screens = [r["job"]["screen"] for r in rows]
    assert screens[0] == screens[1] == screens[2][::-1] == screens[3][::-1]
    other = {s["prompt"] for r in raw["rows"] if "block" not in r["job"] for s in r["result"]["samples"]}
    assert not set(screens[0]).intersection(other | set(raw["plan"]["finalIDs"]))
    by_id = [[{s["prompt"]: s for s in r["result"]["samples"]}
              for r in rows if r["job"]["index"] == i] for i in (0, 1)]
    assert all(set(s) == set(screens[0]) for s in itertools.chain(*by_id))
    totals = []
    for runs, scale in zip(by_id, [100, 50]):
        samples = list(itertools.chain.from_iterable(s.values() for s in runs))
        assert all(s["trace"]["allowance"] == scale and not s.get("deadline") and
                   not s.get("outputLimit") for s in samples)
        totals.append(dict(allowance=scale, hits=sum(s["correct"] for s in samples),
                          seconds=sum(s["seconds"] for s in samples)))
    control, alternate = by_id
    times = sorted(100 * (math.sqrt(math.prod(b[k]["seconds"] / a[k]["seconds"]
                                               for a, b in zip(control, alternate))) - 1)
                   for k in screens[0])
    lost = sum(any(a[k]["correct"] and not b[k]["correct"] for a,b in zip(control, alternate))
               for k in screens[0])
    if (root / "Decision.json").is_file():
        report = json.loads((root / "Decision.json").read_text())
        c = report["study"]["controlled"]
        assert not c["replace"] and c["order"] == ids and "winner" not in report
        e = c["estimate"]
        assert e["questions"] == 8 and e["losses"] == lost
        for key,value in zip(["lower","median","upper"],[times[1], statistics.median(times),times[-2]]):
            assert math.isclose(e["timePercent"][key], value, abs_tol=1e-8)
        p = e["lossRiskUpper"]
        cdf = sum(math.comb(8,i) * p**i * (1-p)**(8-i) for i in range(lost+1))
        assert math.isclose(cdf, 0.05, abs_tol=1e-8)
    return dict(profiles=totals, losses=lost, timePercent=[times[1],statistics.median(times),times[-2]])


def main(root):
    sweep = root / "Sweep"
    calibration = json.loads((sweep / "Calibration.json").read_text())
    assert len(calibration) == 8 and all(0.91 < r["covered"]/r["experiments"] < 0.95 for r in calibration)
    assert next(x for x in calibration if x["condition"] == "oneLostAnswer")["consistentGains"] == 0
    results = {}
    for path in sorted(sweep.glob("*/summary.json")):
        data = verified(path.parent)
        report = json.loads(path.read_text())
        assert len(data) == 2 * report["results"]["3.4"]["all"]["cases"]
        results[path.parent.name] = audit(data)
    assert len(results) == 13
    print(json.dumps(dict(campaigns=2*sum(x["cases"] for x in results.values()), live=observed(root),
                          summary=results), sort_keys=True, indent=2))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
