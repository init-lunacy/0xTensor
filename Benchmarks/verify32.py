"""Paired ceiling and cost diagnostics for the frozen 3.2 experiment."""

import json
import sys
from pathlib import Path

from verify_curve import contrast, verified

HARD = ("recipes", "stress", "conflict", "transfer")
ROOT = Path(__file__).resolve().parents[1] / "Docs/Auto/Studio32"


def grouped(rows, method):
    result = {}
    for row in rows:
        if row["method"] != method:
            continue
        block = result.setdefault(row["instance"], {})
        if row["terrain"] in block:
            raise ValueError("Duplicate case")
        block[row["terrain"]] = row
    return result


def compare(blocks, other):
    if blocks.keys() != other.keys():
        raise ValueError("Unpaired blocks")
    for key, left in blocks.items():
        if left.keys() != other[key].keys():
            raise ValueError("Unpaired problems")
        for terrain, row in left.items():
            if row["ceilingCount"] != other[key][terrain]["ceilingCount"]:
                raise ValueError("Different domain sizes")
    return contrast(blocks, other)


def check(root):
    methods = ("3.1", "3.2")
    expected = [
        "Standard",
        "Timed",
        "Warm",
        "Large",
        "Deep",
        "Extended",
        "Cap4",
        "Cap8",
        "Cap32",
        "Cap64",
        "Cap128",
    ]
    expected.extend(["Full-16", "Full-64", "Full-128"])
    for name in HARD:
        expected.extend([name, f"{name}-64", f"{name}-128", f"Repeat-{name}"])
    tables = {}
    output = {"rows": 0, "against31": {}, "doubling": {}}
    for name in expected:
        folder = root / name
        summary = json.loads((folder / "summary.json").read_text())
        rows = verified(folder)
        output["rows"] += len(rows)
        if len(rows) != sum(m["all"]["cases"] for m in summary["results"].values()):
            raise ValueError("Incomplete experiment")
        for row in rows:
            if not 0 <= row["selected"] <= row["found"] <= row["optimum"]:
                raise ValueError("Inconsistent ceiling")
            if (
                not len(set(row["order"]))
                == len(row["order"])
                == row["pilots"]
                <= summary["pilotBudget"]
            ):
                raise ValueError("Invalid pilot trace")
        base, current = [grouped(rows, m) for m in methods]
        if name in ("Cap4", "Cap8"):
            for key, block in base.items():
                for terrain, a in block.items():
                    if dict(a, method="3.2") != current[key][terrain]:
                        raise ValueError("Short-run regression")
        output["against31"][name] = compare(base, current)
        tables[name] = current
        if name.endswith(("-64", "-128")) and not name.startswith("Full-"):
            tables[name + "Guarded"] = grouped(rows, "3.2-guarded")
    for a, b in [
        ("Cap64", "Cap128"),
        ("Deep", "Extended"),
        ("Cap64", "Deep"),
        ("Cap128", "Extended"),
    ]:
        output["doubling"][a + " -> " + b] = compare(tables[a], tables[b])
    output["doubling"]["fullSpace"] = compare(tables["Full-64"], tables["Full-128"])
    for test in HARD:
        for suffix in ("", "Guarded"):
            a, b = (tables[f"{test}-{n}{suffix}"] for n in (64, 128))
            output["doubling"][test + suffix] = compare(a, b)
    bounds = json.loads((root / "Bounds.json").read_text())
    if len(bounds) != 9 or any(
        r["successCount"] != r["slots"] or r["visited"] != r["budget"] for r in bounds
    ):
        raise ValueError("Hidden-world verification failed")
    return output


if __name__ == "__main__":
    print(
        json.dumps(
            check(Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT), indent=2, sort_keys=True
        )
    )
