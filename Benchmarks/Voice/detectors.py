"""Adapters emit causal probabilities. A time is the last input available, never an earlier frame."""
from time import perf_counter
import numpy as np
import onnxruntime as ort
from fetch import ASSETS


def runtime(path):
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = opts.inter_op_num_threads = 1
    opts.execution_mode = ort.ExecutionMode.ORT_SEQUENTIAL
    return ort.InferenceSession(str(ASSETS / path), sess_options=opts, providers=["CPUExecutionProvider"])


def timed(samples, run):
    start = perf_counter()
    value = run(samples)
    return value, (perf_counter() - start) * 1000


class SmartTurn:
    name = "Smart Turn 3.2"

    def __init__(self):
        from transformers import WhisperFeatureExtractor
        self.extract = WhisperFeatureExtractor(chunk_length=8)
        self.network = runtime("smart-turn-v3/smart-turn-v3.2-cpu.onnx")

    def predict(self, samples):
        recent = samples[-128000:]
        x = np.pad(recent, (128000 - len(recent), 0))
        features = self.extract(x, sampling_rate=16000, return_tensors="np",
                                do_normalize=True).input_features
        return float(self.network.run(None, {"input_features": features})[0].item())

    def endpoint(self, samples):
        return [timed(np.pad(samples, (0, ms * 16)), self.predict) for ms in TICKS]


TICKS = (160, 320, 480, 640)


class TurnMini:
    name = "Turn-1 Mini v2"

    def __init__(self):
        from p99turn import Turn1MiniV2
        self.model = Turn1MiniV2(weights=ASSETS / "turn-1-mini", device="cpu")

    def endpoint(self, samples):
        s = self.model.stream()
        s.push([np.pad(samples, (-len(samples) % 2560, 0))])
        return [timed(np.zeros(2560, np.float32), lambda x: float(s.push([x])["eot"][0][-1]))
                for _ in TICKS]

    def interrupt(self, samples):
        s = self.model.stream()
        active = np.ones(8, dtype=np.float32)

        def push(x):
            return max(s.push([x], rest_activity=active)["int"][0])

        for i in range(0, len(samples) - 2559, 2560):
            confidence, cost = timed(samples[i:i + 2560], push)
            yield (i + 2560) // 16, confidence, cost


class Backchannel:
    name = "Pipecat backchannel"

    def __init__(self):
        self.network = runtime("backchannel-detector/backchannel-fp32.onnx")

    def interrupt(self, samples):
        states = {v.name: np.zeros(v.shape, np.float32) for v in self.network.get_inputs()[2:]}
        for i in range(0, len(samples) - 639, 640):
            bot = np.zeros((1, 2, 8), np.float32)
            bot[0, :, 0] = 1
            bot[0, :, 1:3] = min(1, (i / 16000 + 0.04) / 5)
            inputs = dict(states, chunk=samples[None, i:i + 640], bot_state=bot)
            outputs, cost = timed(inputs, lambda x: self.network.run(None, x))
            states = dict(zip(states, outputs[3:]))
            yield (i + 640) // 16, float(outputs[0][0, :, 2:4].sum(axis=1).max()), cost


def point(ms, probability, compute):
    p = float(probability)
    if not 0 <= p <= 1:
        raise ValueError("Invalid classifier score")
    return [int(ms), round(p, 6), round(compute, 3)]


def human_endpoints(models, limit=120):
    import io
    import hashlib
    from scipy.signal import resample_poly
    import pyarrow.parquet as pq
    import soundfile as sf

    source = pq.ParquetFile(ASSETS / "speech.parquet")
    rows = []
    for batch in source.iter_batches(batch_size=64):
        for row in batch.to_pylist():
            if row["language"] == "eng" and row["synthetic"] is False:
                rows.append(row)
    rows.sort(key=lambda r: hashlib.sha256(r["id"].encode()).digest())
    for label in (False, True):
        seen = set()
        for row in rows:
            if row["endpoint_bool"] != label or row["id"] in seen:
                continue
            samples, rate = sf.read(io.BytesIO(row["audio"]["bytes"]), dtype="float32")
            if samples.ndim == 2:
                samples = samples.mean(axis=1)
            if rate != 16000:
                samples = resample_poly(samples, 16000, rate)
            # Keep the annotated clip boundary. Append identical post-pause silence to both engines.
            item = dict(id="end-" + str(int(label)) + "-" + str(len(seen)), positive=label,
                        holdout=len(seen) % 3 == 2, traces={})
            for model in models:
                points = model.endpoint(samples)
                item["traces"][model.name] = [point(ms, p, cost) for ms, (p, cost) in zip(TICKS, points, strict=True)]
            yield item
            seen.add(row["id"])
            if len(seen) == limit:
                break
        if len(seen) < limit:
            raise ValueError("Not enough distinct endpoint clips")
