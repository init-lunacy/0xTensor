"""Compare verified historical Studio screens with matched budgets and probes."""

import json
import subprocess
import sys
from pathlib import Path


def describe(run):
    rows = run["rows"]
    pilot = [r for r in rows if r["job"]["stage"] == "Search"]
    finalists = [r["job"]["index"] for r in rows if r["job"]["stage"] == "Validation"]
    if len(finalists) != 1:
        raise ValueError("Expected a single screening leader.")
    answers = [s for r in rows for s in r["result"]["samples"]]
    lead = [s for r in rows if r["job"]["index"] == finalists[0] for s in r["result"]["samples"]]
    if len(lead) != 20 or len({s["prompt"] for s in lead}) != 20:
        raise ValueError("Incomplete follow-up.")
    setup = sum(r["setupSeconds"] for r in rows)
    measured = sum(s["seconds"] for s in answers)
    return {
        "pilots": len(pilot),
        "replies": len(answers),
        "setup": setup,
        "repliesSeconds": measured,
        "total": setup + measured,
        "leader": finalists[0],
        "leaderHits": sum(s["correct"] for s in lead),
        "leaderSeconds": sum(s["seconds"] for s in lead),
    }


def compare(lab, files):
    inputs = []
    for file in files:
        data = Path(file).read_bytes()
        report = json.loads(subprocess.check_output([lab, "studio-rank"], input=data))
        if report["unstable"] or report.get("winner"):
            raise ValueError("Only stable screening runs are comparable.")
        run = json.loads(data)
        plan = run["plan"]
        options = plan["options"]
        if options["protectedRun"]:
            raise ValueError("Expected a screening-only experiment.")
        inputs.append(
            (
                plan["bankHash"],
                plan["suiteHash"],
                plan["goals"],
                [
                    plan["device"][k]
                    for k in (
                        "chip",
                        "bytes",
                        "system",
                        "cores",
                        "gpuCores",
                        "power",
                        "lowPower",
                        "modelHash",
                    )
                ],
                [
                    options[k]
                    for k in ("axes", "budget", "source", "backends", "finalists", "method", "seed")
                ],
                describe(run),
            )
        )
    (a, b) = inputs
    if a[:-1] != b[:-1] or a[-1]["replies"] != b[-1]["replies"]:
        raise ValueError("Different workloads, machines or budgets.")
    old, new = a[-1], b[-1]
    return {
        "baseline": old,
        "challenger": new,
        "secondsSaved": old["total"] - new["total"],
        "timeReductionPercent": 100 * (1 - new["total"] / old["total"]),
    }


if __name__ == "__main__":
    print(json.dumps(compare(sys.argv[1], sys.argv[2:]), indent=2, sort_keys=True))
