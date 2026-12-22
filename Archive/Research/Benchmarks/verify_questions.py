"""Solve the rendered prompts independently, including seed boundary cases."""
import collections
import heapq
import json
import re
import subprocess
import sys
from pathlib import Path


def solve(q, family):
    nums = list(map(int, re.findall(r"-?\d+", q)))
    if family == "sequence":
        line = collections.deque(q.split()[2][:-1])
        for n in nums:
            line.rotate(-n)
            line[n], line[0] = line[0], line[n]
        return "".join(line)
    if family == "scheduling":
        workers = [0] * nums[-2]
        for n in nums[:-2]:
            heapq.heapreplace(workers, workers[0] + n)
        return max(workers)
    if family == "records":
        register = dict(re.findall(r"(R\d+)=(\d+)", q))
        return "/".join(register[k] for k in re.findall(r"R\d+", q.splitlines()[0]))
    if family == "program":
        x, *values, factor, mod = nums
        return sum(v * pow(factor, i, mod) for i, v in enumerate(reversed([x] + values))) % mod
    if family == "paths":
        _, _, w, h, a, b = nums
        ways = collections.Counter({(0, 0): 1})
        for x in range(w + 1):
            for y in range(h + 1):
                if (x, y) != (a, b):
                    ways[x, y] += ways[x - 1, y] + ways[x, y - 1]
        return ways[w, h]
    if family == "filtering":
        return "/".join(map(str, heapq.nlargest(3, {i for i in nums[:-1] if i % nums[-1]})))
    if family == "sets":
        low, high, *div = nums
        counts = collections.Counter(x for d in div for x in range(d, high + 1, d))
        return sum(n == 1 for x, n in counts.items() if x >= low)
    if family == "tools":
        k, c, mod, start, end = nums
        return sum((i * (i + k) + c) % mod for i in range(start, end + 1))
    if family == "entailment":
        edges = re.findall(r"All (\w+) objects are (\w+)", q)
        reached = {"jade"}
        for _ in edges:
            reached |= {b for a, b in edges if a in reached}
        return "YES" if re.search(r"membership in (\w+)", q)[1] in reached else "NO"
    if family == "formatting":
        fields = dict(re.findall(r"([A-Z])=(\d+)", q))
        return json.dumps({key: int(fields[idx]) for idx, key in
                           re.findall(r"for ([A-Z]) under (\w+)", q)}, separators=(",", ":"))
    if family == "edits":
        words = q.split("'")[1].split()
        for i in nums:
            words = [words[i - 1]] + words[:i - 1] + words[i:]
        return " ".join(words)
    if family == "ordering":
        return dict(re.findall(r"arrival of (\w+) was after (\w+)", q))[re.search(r"before (\w+)", q)[1]]
    raise ValueError(family)


def main():
    root = Path(__file__).resolve().parents[1]
    helper = sys.argv[1] if len(sys.argv) > 1 else root / ".build/OptimizerBench"
    final = [item for name in ["regression", "extended"]
             for item in json.loads((root / "Resources/Lab" / (name + ".json")).read_text())]
    mode = "bank34" if "--extended" in sys.argv else "questions"
    count = 88 if mode == "bank34" else 80
    total = 0
    for seed in [*range(100), 2**32, 2**63, 2**64 - 1]:
        bank = json.loads(subprocess.check_output([helper, mode, str(seed)]))
        for key in ["id", "q"]:
            assert len({p[key] for p in bank}) == len(bank) == count
            assert not {p[key] for p in bank}.intersection(p[key] for p in final)
        for item in bank:
            family = item["id"].split("-")[-2]
            expected = str(solve(item["q"], family))
            assert item["answer"] == expected, (item, expected)
            assert item.get("tool") == ("Python" if family == "tools" else None)
            total += 1
    print(f"{total} answers independently checked in {total // count} banks, {len(final)} protected items excluded")


if __name__ == "__main__":
    main()
