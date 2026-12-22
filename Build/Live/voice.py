"""Local-only, one voice per process. JSON lines in, length-prefixed mono 24 kHz PCM16 out."""
import json
import os
from pathlib import Path
import signal
import struct
import sys
import tempfile

ROOT = Path(sys.argv[1])
sys.path.insert(0, str(ROOT / "packages"))
for key in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "VECLIB_MAXIMUM_THREADS"):
    os.environ[key] = "1"
os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")
def stop(*_):
    raise SystemExit(0)


signal.signal(signal.SIGTERM, stop)


def heart():
    import onnxruntime as ort
    from kokoro_onnx import Kokoro
    options = ort.SessionOptions()
    options.intra_op_num_threads = options.inter_op_num_threads = 1
    options.enable_cpu_mem_arena = False
    session = ort.InferenceSession(str(ROOT/"kokoro-v1.0.int8.onnx"), sess_options=options,
                                   providers=["CPUExecutionProvider"])
    model = Kokoro.from_session(session, str(ROOT/"voices-v1.0.bin"))
    return lambda text: model.create(text, voice="af_heart", lang="en-us")[0]


def alba():
    import torch
    from pocket_tts import TTSModel
    torch.set_num_threads(1)
    model = TTSModel.load_model(config=ROOT/"english.yaml", temp=0.3)
    state = model.get_state_for_audio_prompt(ROOT/"pocket/alba.safetensors")
    assert model.sample_rate == 24000

    def render(text):
        torch.manual_seed(42)
        return model.generate_audio(state, text).detach().numpy().reshape(-1)
    return render


def command_voice(name):
    import subprocess
    import wave
    def render(text):
        with tempfile.TemporaryDirectory() as work:
            output = Path(work)/"voice.wav"
            if name == "samantha":
                cmd = ["/usr/bin/say", "-v", "Samantha", "--file-format=WAVE", "--data-format=LEI16@24000",
                       "-o", output]
            else:
                cmd = [ROOT/"ptts", "--model", ROOT/"phonon-31m-en", "--lang", "en", "--device", "cpu",
                       "--threads", "1", "-t", "0", "--seed", "42", "-o", output, "--", text]
            # Keep a pipe open so communicate wakes on EOF. With just a timeout,
            # waitpid polling can leave a finished WAV idle for up to 50 ms.
            subprocess.run(cmd, input=text.encode() if name == "samantha" else b"", check=True,
                           stdout=subprocess.PIPE, timeout=12)
            with wave.open(str(output)) as wav:
                if (wav.getframerate(), wav.getnchannels(), wav.getsampwidth()) != (24000, 1, 2):
                    raise ValueError("Unexpected audio format")
                return wav.readframes(24 * 24000)
    return render


def main():
    render = {"alba": alba, "heart": heart, "samantha": lambda: command_voice("samantha"),
              "phonon": lambda: command_voice("phonon")}[sys.argv[2]]()
    for line in sys.stdin.buffer:
        text = json.loads(line)
        if not isinstance(text, str) or not 0 < len(text) <= 512:
            raise ValueError("Invalid utterance length")
        data = render(text)
        if not isinstance(data, bytes):
            import numpy as np
            samples = np.asarray(data).reshape(-1)
            if not 0 < len(samples) <= 24 * 24000 or not np.isfinite(samples).all():
                raise ValueError("Invalid audio")
            data = (np.clip(samples, -1, 1) * 32767).astype("<i2").tobytes()
        sys.stdout.buffer.write(struct.pack(">I", len(data)) + data)
        sys.stdout.buffer.flush()


if __name__ == "__main__":
    main()
