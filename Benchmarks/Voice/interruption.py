"""Paired replay. Every detector gets the same 16 kHz mic and assistant playback clock."""
import tempfile
from pathlib import Path
import numpy as np
from detectors import point
from synthesis import System, Phonon, read

# Labels apply to intent, not duration. Hold out entire phrases, including all voices and noise variants.
PHRASES = {
    True: ["Wait, I meant Friday.", "No, that's the wrong one.", "Stop.",
           "Can I ask you something?", "Actually, change the date.", "Hang on.",
           "Let me finish.", "No, go back.", "Sorry, one more thing.",
           "That's enough.", "I have a different question.", "Hold on a second."],
    False: ["Uh huh.", "Right.", "I see.", "Mmm hmm.", "Yeah.", "Okay.",
            "That makes sense.", "Got it.", "Of course.", "Ah.", "Sure.", "Interesting."]
}


def replay(models, playback):
    rng = np.random.default_rng(81)
    lead = 25600
    size = lead + 15360
    echo = np.resize(playback, size)
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "test.wav"
        for voice, adapter in enumerate([System(), Phonon()]):
            for target, lines in PHRASES.items():
                for i, text in enumerate(lines):
                    adapter.render(text, path)
                    spoken = read(path)
                    start = np.flatnonzero(abs(spoken) > .01)
                    if not len(start):
                        raise ValueError("Silent fixture")
                    user = spoken[start[0]:][:size-lead]
                    mic = np.zeros(size, np.float32)
                    mic[lead:lead+len(user)] = user
                    for condition, data in enumerate([mic, mic + 0.07 * echo + rng.normal(0, .003, size)]):
                        yield score(models, data, target, f"int-{voice}-{target}-{i}-{condition}", i % 3 == 2, lead)
        for i in range(12):
            background = np.roll(echo, i * 2048) * (0.01 + .005*i) + rng.normal(0, .002, size)
            yield score(models, background, False, f"noise-{i}", i % 3 == 2, lead)


def score(models, mic, target, key, holdout, lead):
    traces = {}
    for model in models:
        # The simulated bot owns the floor until the marked onset. The benchmark
        # isolates intent prediction after onset from the separate onset detector.
        points = model.interrupt(mic.astype(np.float32))
        traces[model.name] = [point(t-lead//16, p, cost) for t, p, cost in points if t > lead//16]
    return dict(id=key, positive=target, holdout=holdout, traces=traces)


if __name__ == "__main__":
    import json
    import torch
    from fetch import ROOT
    from detectors import TurnMini, Backchannel
    torch.set_num_threads(1)
    rows = list(replay([Backchannel(), TurnMini()], read(ROOT / "Replay/sample-1-1.wav")))
    (ROOT / "interruptions.json").write_text(json.dumps(rows))
    print(len(rows))
