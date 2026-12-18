"""Check the timing sensitivity of the initial decision, keeping the original run immutable."""
import json
import statistics
import sys
from collections import Counter
from pathlib import Path

folder=Path(__file__).resolve().parents[1]/"Docs/Auto"
raw=Path(sys.argv[1]).read_bytes()
repeat=json.loads(raw)
initial=json.loads((folder/"Run.json").read_bytes())
first=initial["results"][0]
last=repeat["results"][0]
if (not repeat["finished"] or len(repeat["results"]) != 1 or first["trial"] != last["trial"]
    or repeat["suiteSHA256"] != initial["suiteSHA256"]
    or repeat["ramBytes"] != initial["ramBytes"] or repeat["system"] != initial["system"]
    or len(last["samples"]) != 106 or [x["prompt"] for x in first["samples"]] != [x["prompt"] for x in last["samples"]]):
    raise ValueError("Control is incomplete or configuration, prompt order or suite changed")

def measure(row):
    items=row["samples"]
    return sum(x["correct"] for x in items),sum(x["seconds"] for x in items)
winner_id=json.loads((folder/"Decision.json").read_text())["winner"]
decisions=json.loads((folder/"Decision.json").read_text())["rows"]
winner=next(r for r,d in zip(initial["results"],decisions) if d["id"]==winner_id)
correct,time=measure(winner)
start_hits,start=measure(first)
end_hits,end=measure(last)
wins=sum(b["seconds"]<a["seconds"] for a,b in zip(last["samples"],winner["samples"]))
lines=["# Follow-up control", "",
       "After the automated decision, the same 106 turns ran again with the original Max Plus Auto configuration, in the same order. This control used the development build of the Studio loop, just like the finalists. Selection was already complete. This check did not change the recorded score or the default.",
       "", "| Run order | Correct | Original 14 | Total | Median | Median reported tok/s | Thermal readings |", "|---|---:|---:|---:|---:|---:|---|"]
for label,row in zip(["Max Plus Auto · start","Focus + Apex Greedy","Apex 32 + Apex","Max Plus Auto · end"],[*initial["results"],last]):
    items=row["samples"]
    hits,total=measure(row)
    rates=[x["decodeRate"] for x in items if x.get("decodeRate")]
    thermal=", ".join(f"{n} {key}" for key,n in Counter(x["thermal"] for x in items).items())
    lines.append(f"| {label} | {hits}/106 | {sum(x['correct'] for x in items[:14])}/14 | {total:.2f} s | {statistics.median(x['seconds'] for x in items):.2f} s | {statistics.median(rates):.1f} ({len(rates)} replies) | {thermal} |")
lines.extend(["",f"Max Plus Auto changed by {end_hits-start_hits:+d} correct and {(end/start-1)*100:+.1f}% in total time between controls. Against the later control, the selected profile changed by {correct-end_hits:+d} correct and {(time/end-1)*100:+.1f}% in total time. It answered sooner on {wins}/106 paired prompts.", "",
    "Both rounds shared the default engine’s persistent cache. Each profile had a warm-up, and measurements omit model loading and the time spent moving between profiles. Thermal conditions, output length, sampling, prefix reuse, client build and run order can all affect results. The median rate excludes replies without engine speed readings. It is not a common workload across routes.", "",
    "This is a sensitivity check on a repeated, non-blind test set. It cannot establish general model quality or separate the individual causes of every timing difference.",
    "", "[Original comparison](Results.md) · [Second control data](Control.json)"])
(folder/"Control.json").write_bytes(raw)
(folder/"Control.md").write_text("\n".join(lines)+"\n")
print("\n".join(lines[4:12]))

# Keep the recorded first decision intact. Add the independent control as a separate replay.
initial["automatic"]["options"]["recheck"]=True
initial["automatic"]["closingControl"]=last
initial["automatic"]["controlSource"]=repeat["date"]
initial["date"]=repeat["date"]+sum(x["seconds"] for x in last["samples"])
(folder/"Checked.json").write_text(json.dumps(initial,separators=(",",":"))+"\n")
