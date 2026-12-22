"""Run only unsolved cases past the last checkpoint. The planner never sees the oracle."""
import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from verify_curve import verified

root = Path(sys.argv[1])
helper = Path(__file__).resolve().parents[1] / ".build/Headroom"


def key(r):
    return (r["instance"], r["terrain"])


def extend(row):
    result = subprocess.check_output([helper, "--extend"], input=json.dumps(row).encode() + b"\n")
    return list(map(json.loads, result.splitlines()))


cases = {}
prefix = {}
for folder in [root, root / "Repeat"]:
    for row in verified(folder / "Expanded/128"):
        if row["method"] == "3.3" and row["ceilingCount"] == 591360:
            cases[key(row)] = row
    for row in map(json.loads, (folder / "Headroom.jsonl").read_text().splitlines()):
        prefix.setdefault(key(row), []).append(row)
assert len(cases) == len(prefix) == 72
unresolved = [case for k, case in cases.items() if case["optimum"] - prefix[k][-1]["found"] > 1e-7]
with ThreadPoolExecutor(max_workers=5) as pool:
    for trajectory in pool.map(extend, unresolved):
        k = key(trajectory[0])
        assert trajectory[:-2] == prefix[k]
        prefix[k] = trajectory
totals = {}
for cap in [1024, 1536, 2048]:
    best = [max(x["found"] for x in v if x["pilots"] <= cap) for v in prefix.values()]
    totals[cap] = dict(discovered=100*sum(best)/sum(r["optimum"] for r in cases.values()),
                       exact=sum(r["optimum"]-x < 1e-7 for r,x in zip(cases.values(),best)))
report = dict(unresolved=len(unresolved), results=totals,
              extended=[prefix[key(r)][-2:] for r in unresolved])
(root / "Extension.json").write_text(json.dumps(report,indent=2)+"\n")
print(totals)
