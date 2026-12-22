"""Compare the native frame iterator against the installed WAV renderer, silently."""
from array import array
from contextlib import contextmanager
import json
from pathlib import Path
from statistics import median
import subprocess
import time

import contention
from first_audio import synth
from live import pack, root

work = root / ".build/duplex"


@contextmanager
def worker(native):
    command = ([work/"probe", pack/"phonon-31m-en"] if native else
               [pack/"python/bin/python3", "-I", "-B", "-S", root/"Build/Live/voice.py", pack, "phonon"])
    proc = subprocess.Popen(["/usr/sbin/taskpolicy", "-c", "utility", *command],
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    try:
        yield proc
    finally:
        proc.terminate()
        proc.wait(timeout=10)


def stream(proc, phrase, origin):
    proc.stdin.write(json.dumps(phrase).encode()+b"\n")
    proc.stdin.flush()
    pcm = bytearray()
    times = []
    gap = 0
    while True:
        header = proc.stdout.read(4)
        length = int.from_bytes(header, "big")
        if len(header) != 4 or length % 2 or len(pcm)+length > 1152000:
            raise RuntimeError("Invalid PCM packet")
        if not length:
            break
        frame = proc.stdout.read(length)
        if len(frame) != length:
            raise RuntimeError("Truncated packet")
        t = (time.monotonic()-origin)*1000
        times.append(t)
        gap = max(gap, t-times[0]-len(pcm)/48)
        pcm.extend(frame)
    if not times:
        raise RuntimeError("Empty response")
    onset = next(i for i,x in enumerate(array("h", pcm)) if abs(x) >= 328)
    return dict(first=times[0], total=times[-1], packets=len(times), gap=gap,
                onset=onset/24, audio=pcm, size=len(pcm))


def compare():
    results = []
    with worker(True) as native, worker(False) as legacy:
        for phrase in contention.PHRASES + contention.PHRASES[::-1]:
            current = stream(native, phrase, time.monotonic())
            original = synth(legacy, phrase, time.monotonic())
            audio = array("h", current.pop("audio"))
            control = array("h", original.pop("audio"))
            if len(audio) != len(control):
                raise RuntimeError("Duration differs")
            current.update(wav=original["audio_ms"], delta=max(abs(x-y) for x,y in zip(audio, control)))
            results.append(current)
    (work/"frames.json").write_text(json.dumps(results, indent=2))
    print("cold", results[0], "warm", {k: median(row[k] for row in results[1:]) for k in results[0]})
    if max(s["delta"] for s in results) > 1 or any(s["gap"] or s["packets"] < 2 for s in results):
        raise RuntimeError("PCM or delivery check failed")


if __name__ == "__main__":
    compare()
