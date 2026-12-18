"""Generate a tiny zero-weight GGUF for adapter plumbing only. No accuracy claims."""

import json
import struct
import subprocess
import sys
import tempfile
import time
import urllib.request
from pathlib import Path


def toy(path):
    def u(v):
        return struct.pack("<I", v)

    def q(v):
        return struct.pack("<Q", v)

    def string(v):
        b = v.encode()
        return q(len(b)) + b

    fields = []

    def field(k, t, v):
        fields.append(string(k) + u(t) + v)

    field("general.architecture", 8, string("llama"))
    for k, v in [
        ("context_length", 8192),
        ("block_count", 1),
        ("embedding_length", 32),
        ("feed_forward_length", 64),
        ("attention.head_count", 1),
        ("attention.head_count_kv", 1),
        ("rope.dimension_count", 32),
    ]:
        field("llama." + k, 4, u(v))
    field("llama.attention.layer_norm_rms_epsilon", 6, struct.pack("<f", 1e-5))
    field("tokenizer.ggml.model", 8, string("llama"))
    vocab = ["<unk>", "<s>", "</s>"] + [f"<0x{i:02X}>" for i in range(256)] + ["▁"]
    field("tokenizer.ggml.tokens", 9, u(8) + q(260) + b"".join(map(string, vocab)))
    field("tokenizer.ggml.scores", 9, u(6) + q(260) + bytes(260 * 4))
    field(
        "tokenizer.ggml.token_type",
        9,
        u(5) + q(260) + b"".join(map(u, [2, 3, 3] + [6] * 256 + [1])),
    )
    for k, i in [("bos", 1), ("eos", 2), ("unknown", 0)]:
        field(f"tokenizer.ggml.{k}_token_id", 4, u(i))
    field(
        "tokenizer.chat_template",
        8,
        string("{% for m in messages %}{{ m['content'] }}{% endfor %}"),
    )
    tensors = {
        "token_embd": [32, 260],
        "output_norm": [32],
        "output": [32, 260],
        "blk.0.attn_norm": [32],
        "blk.0.ffn_norm": [32],
    }
    for k in ("q", "k", "v", "output"):
        tensors["blk.0.attn_" + k] = [32, 32]
    for k in ("gate", "up", "down"):
        tensors["blk.0.ffn_" + k] = [64, 32] if k == "down" else [32, 64]
    data = b"GGUF" + u(3) + q(len(tensors)) + q(len(fields)) + b"".join(fields)
    offset = 0
    for name, dims in tensors.items():
        data += string(name + ".weight") + u(len(dims)) + b"".join(map(q, dims)) + u(0) + q(offset)
        offset += dims[0] * dims[-1] * 4 if len(dims) == 2 else dims[0] * 4
    path.write_bytes(data + bytes((-len(data)) % 32 + offset))


def main():
    host = "http://127.0.0.1:8864/"
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "fixture.gguf"
        toy(path)
        process = subprocess.Popen(
            [
                sys.executable,
                "-I",
                "-B",
                str(Path(__file__).with_name("LlamaHost.py")),
                str(path),
                "4",
                "512",
                "on",
                "64",
            ]
        )
        try:
            for _ in range(120):
                if process.poll() is not None:
                    raise RuntimeError("Bridge exited")
                try:
                    status = json.load(urllib.request.urlopen(host + "status", timeout=2))
                    assert status["memory_actual"]["peak_bytes"] > 1 << 20
                    break
                except OSError:
                    time.sleep(0.25)
            else:
                raise TimeoutError()
            request = urllib.request.Request(
                host + "v1/chat/completions",
                data=json.dumps(
                    {
                        "messages": [{"role": "user", "content": "Hello"}],
                        "max_tokens": 2,
                        "stream": True,
                    }
                ).encode(),
                headers={"Content-Type": "application/json"},
            )
            result = urllib.request.urlopen(request, timeout=15).read()
            assert b"[DONE]" in result
            print("PASS GGUF load, memory and stream")
        finally:
            process.terminate()
            process.wait(timeout=10)


if __name__ == "__main__":
    main()
