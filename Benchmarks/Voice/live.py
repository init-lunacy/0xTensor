"""Paired Max Plus trials. No playback, microphone, private prompts or network routes beyond localhost."""
import argparse
import json
import os
from pathlib import Path
import random
import statistics as stats
import subprocess
import threading
import time
import contention as baseline

root = Path(__file__).resolve().parents[2]
pack = Path.home()/"Library/Application Support/0xTensor/Voices-v1"


def admission(wait_seconds=30):
    state = baseline.get(8864, "/status")
    # A separate warning-level experiment. The original Voice Lab gate stays unchanged.
    if state["active_requests"] or state["memory_pressure"] not in ("normal", "warning") or state["thermal_state"] != "nominal":
        raise baseline.Blocked("Pressure, temperature or another request")
    for _ in range(wait_seconds):
        if state["memory_governor"]["host_headroom_bytes"] >= 128 * 1048576:
            break
        time.sleep(1)
        state = baseline.get(8864, "/status")
        if state["active_requests"] or state["memory_pressure"] not in ("normal", "warning") or state["thermal_state"] != "nominal":
            raise baseline.Blocked("Pressure, temperature or another request")
    else:
        raise baseline.Blocked("Insufficient reserve for CPU speech")
    if state["weights"]["released"] or state["weights"]["restoring"]:
        raise baseline.Blocked("Warm Max Plus first")
    if baseline.get(8863,"/v1/models")["data"][0]["id"] != baseline.MODEL:
        raise baseline.Blocked("Unexpected model")
    return state["memory_actual"]["current_bytes"]/1048576


def synth(proc, text):
    start = time.monotonic()
    proc.stdin.write(json.dumps(text).encode()+b"\n")
    proc.stdin.flush()
    size = int.from_bytes(proc.stdout.read(4),"big")
    if not 0 < size <= 1152000 or len(proc.stdout.read(size)) != size:
        raise RuntimeError("Missing audio")
    return round(1000*(time.monotonic()-start),2)


def run():
    # Use a longer, matched reply to measure steady decoding as well as startup.
    baseline.PHRASES[:] = [" ".join((baseline.PHRASES*2)[i:i+3]) for i in range(8)]
    baseline.check = admission
    admission()
    baseline.request(6)
    for block, enabled in enumerate([False,True,True,False]*args.rounds):
        proc = None
        try:
            if enabled:
                admission()
                proc = subprocess.Popen([pack/"python/bin/python3","-I","-B","-S",root/"Build/Live/voice.py",
                                         pack,args.voice],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
                report.setdefault("warmup",[]).append(synth(proc, "Absolutely. Let me check those numbers before we decide."))
            for j in range(8):
                i = (j+3*(block//2))%8
                admission()
                times = []
                if proc:
                    thread = threading.Thread(target=lambda:times.append(synth(proc,baseline.PHRASES[i].split(". ")[0]+".")))
                    if args.overlap: thread.start()
                sample = baseline.request(i)
                if proc:
                    if not args.overlap: thread.start()
                    thread.join(30)
                    if not times:
                        raise RuntimeError("Missing synthesis")
                    sample["synthesis_ms"] = times[0]
                sample.update(block=block,voice=enabled)
                report["samples"].append(sample)
                args.output.write_text(json.dumps(report))
                admission()
        finally:
            if proc:
                proc.terminate()
                proc.wait(8)
    paired = {}
    for s in report["samples"]:
        paired.setdefault((s["block"]//2,s["id"]),{})[s["voice"]]=s
    pairs = [(p[False],p[True]) for p in paired.values()]
    rng = random.Random(2026)
    def ratio(p):
        return stats.median(b["rate"] for a,b in p)/stats.median(a["rate"] for a,b in p)
    boot = sorted(ratio(rng.choices(pairs,k=len(pairs))) for _ in range(5000))
    report.update(status="complete", pairs=len(pairs), ratio=ratio(pairs), lower95=boot[249],
                  identical=sum(a["digest"]==b["digest"] for a,b in pairs))
    for flag,name in enumerate(["baseline","active"]):
        group = [p[flag] for p in pairs]
        report[name] = dict(rate=stats.median(s["rate"] for s in group), correct=sum(s["correct"] for s in group),
                            first=stats.median(s["first"] for s in group))
    report["synthesis_ms"]=stats.median(b["synthesis_ms"] for a,b in pairs)
    report["passes"]=report["lower95"]>=report["threshold"] and report["identical"]==len(pairs)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("voice", choices=["phonon","alba","samantha","heart"])
    parser.add_argument("output", type=Path)
    parser.add_argument("--overlap", action="store_true")
    parser.add_argument("--rounds", type=int, default=1)
    args = parser.parse_args()
    report = dict(overlap=args.overlap,status="incomplete",voice=args.voice, samples=[], threshold=0.95)

    try:
        run()
    finally:
        args.output.write_text(json.dumps(report,indent=2))
        print({k:v for k,v in report.items() if k!="samples"})
