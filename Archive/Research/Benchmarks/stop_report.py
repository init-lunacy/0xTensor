"""Compare pilot-only continuation rules with both fixed policies."""

import json
import sys
from pathlib import Path

from pressure_report import measure
from verify_curve import verified


def compare(root, name):
    def records(suffix):
        path = root / "Pressure" / f"{name}-{suffix}.jsonl"
        return [json.loads(line) for line in path.read_text().splitlines()]

    base = [r for r in verified(root / name) if r["method"] == "3.1"]
    signals, forced = records("signals"), records("full")
    if not len(base) == len(signals) == len(forced):
        raise ValueError("Incomplete paired continuation")
    result = {}
    for key in ("weakTime", "weakScore", "weakBoth", "lowContrast", "unconditional"):
        output = []
        count = 0
        for x, y, z in zip(base, signals, forced):
            if (x["instance"], x["terrain"]) != (y["instance"], y["terrain"]):
                raise ValueError("Unmatched pilot signals")
            if x["stopsEarly"] and x["pilots"] < 128 and (key == "unconditional" or y[key]):
                output.append(z)
                count += 1
            else:
                output.append(dict(x, retained=x["selected"]))
        score = measure(base, output, stages=False)
        # No intermediate labels were recorded on unchanged prefixes.
        result[key] = {k: score[k] for k in ("retained", "seconds", "delta")}
        result[key]["extended"] = count
    return result


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    print(
        json.dumps(
            {s: compare(folder, s) for s in ("Curve128", "stress128", "conflict128")},
            indent=2,
            sort_keys=True,
        )
    )
