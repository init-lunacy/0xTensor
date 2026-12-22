"""Check alternating trials and preserve the sustained-generation measurements."""
from pathlib import Path
import json
from statistics import median

root = Path(__file__).resolve().parents[1]
raw = (root / ".build/sustained.jsonl").read_bytes()
rows = list(map(json.loads,raw.splitlines()))
expected = [(p, start, client)
            for p in range(2) for i,start in enumerate((1,101,201,301))
            for client in (("Mac","Web") if (i+p)%2==0 else ("Web","Mac"))]
if len(rows) != len(expected):
    raise ValueError("Incomplete measurement set")
for row, (p,start,client) in zip(rows,expected):
    reference = ",".join(str(value) for value in range(start,start+64))
    if (row["index"],row["id"],row["client"]) != (p,f"stream-{start}",client):
        raise ValueError("Unexpected trial order")
    if row["correct"] != (row["answer"].strip().strip("*") == reference):
        raise ValueError("Answer score mismatch")
    if not (0 < row["rate"] < 10000 and 0 < row["seconds"] < 1800):
        raise ValueError("Invalid measurement")
lines = [
    "# Sustained generation · 17 December 2026", "",
    "The two clients ran four 64-integer sequences twice on the local Max Plus service, alternating which client went first and reversing that order in pass two. Thinking was off. The grader independently constructs the comma-delimited sequence and checks the entire answer after trimming whitespace and outer Markdown emphasis.", "",
    "| Client | Exact | Median reported tok/s | Median time | Total |",
    "|---|---:|---:|---:|---:|"]
for client in ("Mac","Web"):
    values=[x for x in rows if x["client"]==client]
    rates=[x["rate"] for x in values]
    times=[x["seconds"] for x in values]
    lines.append(f"| {client} | {sum(x['correct'] for x in values)}/8 | {median(rates):.2f} | {median(times):.3f} s | {sum(times):.3f} s |")
lines.extend(["", "These predictable sequences favor speculative decoding. They isolate streaming throughput and cannot predict typical mixed chat or reasoning speeds. The engine reports generation rates. The native test uses the optimized Swift client without SwiftUI drawing. The web test runs the real JavaScript app in a nonpersistent WKWebView. Both share one warm engine and cache.", "",
              "[Raw measurements](Sustained.jsonl) · [Short reasoning comparison](Comparison.md)"])
(root/"Docs/Sustained.jsonl").write_bytes(raw)
(root/"Docs/Sustained.md").write_text("\n".join(lines)+"\n")
