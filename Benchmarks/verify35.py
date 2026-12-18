"""Verify the recorded discovery choice and the matched replication traces."""
from pathlib import Path
import hashlib
import json
import sys

from run import paired, summarize


def read(root, name):
    return json.loads((root / name).read_text())


def main(root):
    dev = read(root, "Development.json")
    p = read(root, "Proposal.json")
    digest = hashlib.sha256(json.dumps(p, separators=(",", ":"), sort_keys=True,
                                       ensure_ascii=False).replace("/", r"\/").encode()).hexdigest()
    check = read(root, "Check.json")
    assert check["id"] == digest and check["method"] == "paired-v1"
    assert check["comparison"]["cases"] == 96

    def objective(i):
        stats = dev["results"][i]["comparison"]
        assert stats["cases"] == 24
        return stats["proposed"] - stats["baseline"] - 0.1 * stats["costPercent"]

    index = max(range(len(dev["proposals"])), key=objective)
    assert index == dev["chosen"] and dev["proposals"][index] == p
    assert dev["results"][index]["id"] == digest

    records = list(map(json.loads, (root / "Replication.jsonl").read_text().splitlines()))
    assert len(records) == 480 and all(row["id"] == digest for row in records)
    results = {}
    for budget, blocks in [(16, 16), (64, 4)]:
        subset = [row for row in records if row["budget"] == budget]
        ref = [row["reference"] for row in subset]
        proposed = [row["proposal"] for row in subset]
        for group in [ref, proposed]:
            assert len(group) == 24 * blocks
            for i in range(blocks):
                assert len({row["terrain"] for row in group if row["instance"] == i}) == 24
            for row in group:
                assert row["order"][0] == 0 and row["persisted"] == 0
                assert len(set(row["order"])) == len(row["order"]) == row["pilots"] <= budget
                assert 0 <= row["selected"] <= row["found"] + 1e-7 <= row["optimum"] + 2e-7
        changed = sum(a["order"] != b["order"] for a, b in zip(ref, proposed))
        assert changed
        results[budget] = dict(cases=len(ref), changed=changed, baseline=summarize(ref)["retained"],
                               proposed=summarize(proposed)["retained"],
                               costPercent=100*(sum(r["seconds"] for r in proposed)
                                                / sum(r["seconds"] for r in ref)-1),
                               **paired(ref, proposed))
    print(json.dumps(results, indent=2, sort_keys=True))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
