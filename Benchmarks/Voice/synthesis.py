"""Render fixed, non-personal speech into files. Never play audio during a run."""
import json
import subprocess
import time
import statistics
import tempfile
from pathlib import Path
import numpy as np
import soundfile as sf
from scipy.signal import resample_poly
from fetch import ASSETS, ROOT

LINES = [
    "Absolutely. Let me check those numbers before we decide.",
    "At nine thirty on Thursday, the first train leaves from platform twelve.",
    "Do you want the quick version, or should we walk through it together?",
    "I understand. Take your time. We can pick this up whenever you're ready."
]


def read(path):
    x, rate = sf.read(path, dtype="float32")
    if x.ndim == 2:
        x = x.mean(axis=1)
    return resample_poly(x, 16000, rate) if rate != 16000 else x


class System:
    name = "Apple · Samantha"

    def __init__(self, voice="Samantha"):
        self.voice = voice

    def render(self, text, path):
        tmp = path.with_suffix(".aiff")
        subprocess.run(["/usr/bin/say", "-v", self.voice, "-o", tmp, text], check=True)
        sf.write(path, read(tmp), 16000)
        tmp.unlink()


class Phonon:
    name = "Phonon 31M"

    def __init__(self, weights=ASSETS / "phonon-31m-en"):
        self.weights = weights

    def render(self, text, path):
        subprocess.run([ROOT / "ptts", "--model", self.weights, "--lang", "en", "--device", "cpu",
                        "--threads", "1", "-t", "0", "--seed", "42", "-o", path, text], check=True)


class Kokoro:
    name = "Kokoro · Heart"

    def __init__(self):
        from kokoro_onnx import Kokoro
        from detectors import runtime
        self.model = Kokoro.from_session(runtime("kokoro-v1.0.int8.onnx"), str(ASSETS / "voices-v1.0.bin"))

    def render(self, text, path):
        samples, rate = self.model.create(text, voice="af_heart", lang="en-us")
        sf.write(path, samples, rate)


class Pocket:
    name = "Pocket TTS · Alba"

    def __init__(self):
        import pocket_tts
        import re
        from pocket_tts import TTSModel
        folder = ASSETS / "pocket"
        source = (Path(pocket_tts.__file__).parent / "config/english.yaml").read_text()
        for key, file in [("weights_path_without_voice_cloning", "model.safetensors"),
                          ("tokenizer_path", "tokenizer.json")]:
            source = re.sub(rf"{key}: hf://\S+", f"{key}: {json.dumps(str(folder / file))}", source)
        # Only the non-cloning pack is installed. The loader's offline fallback
        # disables the reference encoder when using this variant.
        config = ROOT / "english-local.yaml"
        config.write_text(source)
        self.model = TTSModel.load_model(config=config, temp=0.3)
        self.voice = self.model.get_state_for_audio_prompt(folder / "alba.safetensors")

    def render(self, text, path):
        import torch
        torch.manual_seed(42)
        samples = self.model.generate_audio(self.voice, text)
        sf.write(path, samples.detach().numpy().reshape(-1), self.model.sample_rate)


def measure(factory, output, index):
    start = time.monotonic()
    adapter = factory()
    setup = 1000 * (time.monotonic() - start)
    times, factors, files = [], [], []
    with tempfile.TemporaryDirectory() as tmp:
        wav = Path(tmp) / "render.wav"
        for i in [0, *range(len(LINES)), *reversed(range(len(LINES)))]:
            before = time.monotonic()
            adapter.render(LINES[i], wav)
            elapsed = time.monotonic() - before
            x = read(wav)
            if not np.isfinite(x).all() or len(x) < 8000 or abs(x).max() < 0.005:
                raise ValueError("Missing or invalid synthesis")
            file = f"sample-{index}-{i}.wav"
            if file not in files:
                files.append(file)
                sf.write(output / file, x, 16000)
            times.append(elapsed * 1000)
            factors.append(elapsed * 16000 / len(x))
    return dict(name=adapter.name, files=files, setup=round(setup, 1), first=round(times[0], 1),
                render=round(statistics.median(times[1:]), 1), rtf=round(statistics.median(factors[1:]), 4))


def voices(output, factories=(System, Phonon, Kokoro, Pocket)):
    import torch
    torch.set_num_threads(1)
    output.mkdir(exist_ok=True, parents=True)
    results = []
    for i, factory in enumerate(factories):
        row = measure(factory, output, i)
        print(row, flush=True)
        results.append(row)
    (ROOT / "voices.json").write_text(json.dumps(results))


if __name__ == "__main__":
    voices(ROOT / "Replay")
