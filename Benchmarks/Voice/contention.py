"""A failed, interrupted, or underpowered trial never authorizes a configuration."""
import hashlib
import http.client
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from fetch import ROOT

MODEL = "swift-heretic-max"
PHRASES = [
    "A quiet river passes through the valley and turns east near an old stone bridge.",
    "We took the early train on Tuesday and reached the small station before the rain.",
    "Each folder contains a copy of the report and a list of changes from last week.",
    "The northern trail winds past a pond and a line of birch trees before the hill.",
    "On a clear morning the little islands appear just above the edge of the lake.",
    "Please keep the blue notebook in the desk and put the spare pencils in a box.",
    "A group of students built a paper tower and measured its height with a ruler.",
    "The first light of spring fell across the garden and warmed the old brick path."
]


class Blocked(Exception):
    pass


def get(port, path):
    c = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        c.request("GET", path)
        return json.load(c.getresponse())
    finally:
        c.close()


def check():
    state = get(8864, "/status")
    headroom = state["memory_governor"]["host_headroom_bytes"] / 1048576
    if state["active_requests"] or state["thermal_state"] != "nominal" or state["memory_pressure"] != "normal":
        raise Blocked(f"Busy or constrained · {state['thermal_state']} thermal · {state['memory_pressure']} memory")
    if state["weights"]["released"] or state["weights"]["restoring"]:
        raise Blocked("Warm Max Plus before measuring")
    if headroom < 512:
        raise Blocked(f"Only {int(headroom)} MiB above reserve")
    if get(8863, "/v1/models")["data"][0]["id"] != MODEL:
        raise Blocked("Max Plus is not selected")
    return state["memory_actual"]["current_bytes"] / 1048576


def request(index, on_text=None):
    memory = check()
    prompt = PHRASES[index] + " " + PHRASES[(index + 3) % len(PHRASES)]
    body = dict(model=MODEL, stream=True, stream_options={"include_usage": True},
                temperature=0, reasoning_effort="none", mode="local",
                messages=[dict(role="user", content="Repeat verbatim, without commentary:\n" + prompt)])
    first = rate = None
    answer = ""
    start = time.monotonic()
    c = http.client.HTTPConnection("127.0.0.1", 8863, timeout=30)
    try:
        c.request("POST", "/v1/chat/completions", json.dumps(body), {"Content-Type": "application/json"})
        response = c.getresponse()
        if response.status != 200:
            raise Blocked("Engine declined probe")
        for line in response:
            if not line.startswith(b"data:"):
                continue
            if line[5:].strip() == b"[DONE]":
                break
            event = json.loads(line[5:])
            for choice in event.get("choices", []):
                piece = choice.get("delta", {}).get("content") or ""
                if piece and first is None:
                    first = time.monotonic() - start
                answer += piece
                if piece and on_text:
                    on_text(answer, start)
            if "metrics" in event:
                rate = event["metrics"]["request_latency"]["stream_tokens_per_second"]
        else:
            raise Blocked("Missing final event")
        if not rate or not first or not answer:
            raise Blocked("Missing rate or response")
        return dict(id=index, digest=hashlib.sha256(answer.encode()).hexdigest(),
                    correct=answer.strip() == prompt, first=first*1000, rate=rate,
                    elapsed=(time.monotonic()-start)*1000, memory=memory)
    finally:
        c.close()


def worker(folder):
    import os
    import psutil
    from detectors import Backchannel
    from routing import MiniLM
    from synthesis import read, Phonon
    import numpy as np
    mic = read(ROOT / "Replay/sample-0-1.wav")
    brain, intent, voice = MiniLM(), Backchannel(), Phonon()
    pid = psutil.Process()
    with tempfile.TemporaryDirectory() as tmp:
        while not (folder / "stop").exists():
            start = time.monotonic()
            for tick, _, _ in intent.interrupt(mic):
                if (folder / "stop").exists():
                    return
                if tick == 40:
                    brain.predict("Compare the cost of both routes")
                    voice.render("Consider the two options.", Path(tmp) / "warm.wav")
                rss = pid.memory_info().rss
                if rss > 400 * 1048576:
                    raise Blocked("Worker over budget")
                (folder / "pulse.tmp").write_text(str(rss))
                os.replace(folder / "pulse.tmp", folder / "pulse")
                time.sleep(max(0, start + tick / 1000 - time.monotonic()))


def measure(report):
    import psutil
    # Keep the driver identical in all blocks. Unload every voice adapter for A.
    check()
    request(0)
    for block, loaded in enumerate([False, True, True, False]):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            proc = None
            try:
                if loaded:
                    check()
                    proc = subprocess.Popen([sys.executable, __file__, "--worker", tmp])
                    for _ in range(400):
                        if proc.poll() is not None:
                            raise Blocked("Voice worker exited")
                        if (folder / "pulse").exists():
                            break
                        time.sleep(.05)
                    else:
                        raise Blocked("Voice worker unavailable")
                for i in range(len(PHRASES)):
                    row = request((i + (3 if block >= 2 else 0)) % len(PHRASES))
                    if proc:
                        heartbeat = folder / "pulse"
                        if proc.poll() is not None or time.time()-heartbeat.stat().st_mtime > 1.5:
                            raise Blocked("Voice work stalled")
                        row["workerMiB"] = round(psutil.Process(proc.pid).memory_info().rss / 1048576)
                    report["samples"].append(dict(row, block=block))
                    check()
            finally:
                if proc:
                    (folder / "stop").touch()
                    try:
                        proc.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        proc.terminate()
                        proc.wait()
    report["status"] = "complete"


if __name__ == "__main__":
    if sys.argv[1:2] == ["--worker"]:
        worker(Path(sys.argv[2]))
    else:
        report = dict(status="incomplete", samples=[], workload="Pipecat + MiniLM + Phonon CPU")
        path = ROOT / "contention.json"
        path.write_text(json.dumps(report))
        try:
            measure(report)
        except (Blocked, OSError, KeyError, ValueError, http.client.HTTPException) as exc:
            report["status"] = "Blocked · " + str(exc)
        finally:
            path.write_text(json.dumps(report))
            print(report["status"], len(report["samples"]))
