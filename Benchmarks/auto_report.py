"""Audit recorded Auto runs against their input fixture IDs and replay the decision with the signed scorer."""
import csv
import json
import statistics as stats
import subprocess
import sys
from collections import Counter
from pathlib import Path

root = Path(__file__).resolve().parents[1]
output = root / "Docs/Auto"
data = Path(sys.argv[1]).read_bytes()
run = json.loads(data)
reference = json.loads((output / "Reference.json").read_bytes())
helper = Path(sys.argv[2])
decisions = [subprocess.check_output([helper, "rank"], input=data) for _ in range(3)]
if len(set(decisions)) != 1:
    raise ValueError("Different decisions for the same input")
decision = json.loads(decisions[0])
if reference["results"][0] != run["results"][0] or reference["suiteSHA256"] != run["suiteSHA256"]:
    raise ValueError("Baseline record changed")
if run["plan"]["repetitions"] != 1 or not run["finished"]:
    raise ValueError("This comparison expects one complete pass")
def fixtures(stem):
    return json.loads((root / "Resources/Lab" / (stem + ".json")).read_bytes())
questions = fixtures("regression") + fixtures("extended")
if len(questions) != 106 or len({q["q"] for q in questions + fixtures("pilot")}) != 114:
    raise ValueError("Unexpected coverage or overlapping pilot")
for result in run["results"]:
    if [s["prompt"] for s in result["samples"]] != [q["id"] for q in questions]:
        raise ValueError("Trial order differs")
for result in run["automatic"]["pilots"]:
    if [s["prompt"] for s in result["samples"]] != [q["id"] for q in fixtures("pilot")]:
        raise ValueError("Wrong pilot order")

def label(result):
    t = result["trial"]
    w = t["profile"]["weights"]
    route = t["profile"].get("policy")
    if not route:
        return "Max Plus Auto"
    return ("Apex 32" if w=="apex32" else "Focus") + (" + Apex Greedy" if route=="greedy" else " + Apex")

def summary(row):
    s = row["samples"]
    seconds = [a["seconds"] for a in s]
    n = sum(a["correct"] for a in s)
    return n, sum(seconds), stats.median(seconds)

rows = run["results"]
base = rows[0]["samples"]
labels = list(map(label, rows))
winner = next((label(r) for r,d in zip(rows,decision["rows"]) if d["id"]==decision.get("winner")), "No eligible profile")
header = ["question","category","prompt","expected","required_tool"]
for name in labels:
    header.extend([name+" correct",name+" seconds",name+" first text",name+" peak GiB",name+" reported tok/s",name+" thermal"])
with (output / "Per-question.csv").open("w",newline="") as handle:
    writer=csv.writer(handle)
    writer.writerow(header)
    for i,q in enumerate(questions):
        line=[q["id"],q["category"],q["q"],q.get("answer",q.get("pattern")),q.get("tool","")]
        for r in rows:
            x=r["samples"][i]
            line.extend([x["correct"],x["seconds"],x["firstText"],x["peakGiB"],x.get("decodeRate",""),x["thermal"]])
        writer.writerow(line)

lines=["# Auto Tune on this M4", "", f"**Decision — {winner}.** Each profile completed the same 106 separate Local turns, with Auto reasoning, no conversation history, and no access to the answer key.", "",
       "| Profile | Correct | Total | Median | First text | Peak GiB | Auto points |",
       "|---|---:|---:|---:|---:|---:|---:|"]
for r,d in zip(rows,decision["rows"]):
    n,t,m=summary(r)
    lines.append(f"| {label(r)} | {n}/106 | {t:.2f} s | {m:.2f} s | {d['firstText']:.2f} s | {d['peakGiB']:.2f} | {d['points']:.3f} |")
lines+=["","The eligibility rule protects the baseline hit count and requires a higher weighted score. If accuracy ties, total response time must drop by at least 3%. A gain in accuracy qualifies only at equal or lower total time. The 22 GiB engine ceiling applies throughout. Auto uses mean completion time in its weighted score and reports the median separately.", "",
        "## Accuracy by group", "", "| Group | "+" | ".join(labels)+" |","|---|"+"---:|"*len(labels)]
for category in sorted({q["category"] for q in questions}):
    ids=[i for i,q in enumerate(questions) if q["category"]==category]
    lines.append("| "+category+" | "+" | ".join(f"{sum(r['samples'][i]['correct'] for i in ids)}/{len(ids)}" for r in rows)+" |")
lines+=["","## Changes relative to Max Plus Auto",""]
for r in rows[1:]:
    pairs=list(zip(base,r["samples"]))
    gained=[a["prompt"] for a,b in pairs if not a["correct"] and b["correct"]]
    lost=[a["prompt"] for a,b in pairs if a["correct"] and not b["correct"]]
    shorter=sum(b["seconds"]<a["seconds"] for a,b in pairs)
    rates=[s["decodeRate"] for s in r["samples"] if s.get("decodeRate")]
    change=100*(summary(r)[1]/summary(rows[0])[1]-1)
    lines+=["### "+label(r),"",f"Total time changed by {change:+.1f}%. The challenger finished sooner on {shorter}/106 prompts. The engine reported a rate on {len(rates)}/106 replies. Direct tool answers need no generated tokens.", "",
        "- Newly correct — "+(", ".join(gained) or "none"),
        "- Newly missed — "+(", ".join(lost) or "none"),""]
lines+=["## Pilot selection", "", "| Candidate | Hits | Total | Advanced |", "|---|---:|---:|---|"]
for r in run["automatic"]["pilots"]:
    n,t,m=summary(r)
    lines.append(f"| {label(r)} | {n}/8 | {t:.2f} s | {'Yes' if label(r) in labels else 'No'} |")
lines+=["","## Reproducibility and limits","",
    "The installed 1.1 release ran the baseline in Model Studio. The development build of 1.2 exercised the same measurement loop and the new Auto controller using the recorded baseline. The two finalists were chosen on eight separate pilot questions. The baseline and finalists used tuned Metal, DFlash2, INT8 KV and BF16 state. The different routers, weight variants and temperature settings were the changes under test.",
    "",
    "Measurements include local client checks, tools, prefill and generation. They exclude model switching, startup, warm-up, status reads after each reply, and the pilots. Lower total time can come from bypassing generation for eligible exact operations. It does not imply higher underlying model throughput.",
    "",
    "These are sequential, single-pass results on a familiar benchmark. Cache reuse, thermal conditions and sampling can change the ordering. Items require exact text or the original anchored pattern, plus a specific tool for some questions. A miss can be a formatting or tool miss. The app records outcomes and timings without retaining answer text. General conversation, vision and PDF quality are outside this text test.",
    "",
    "The signed scoring command replayed the saved measurements three times with identical output. It checked the pilot shortlist and rejected incomplete input. The runtime does not promise identical future answers or timings.",
    "",
    "[Per-item data](Per-question.csv) · [Full run](Run.json) · [Baseline](Reference.json) · [Replayed decision](Decision.json)"]
(output/"Run.json").write_bytes(data)
(output/"Decision.json").write_bytes(decisions[0])
(output/"Results.md").write_text("\n".join(lines)+"\n")
print("\n".join(lines[:18]))
