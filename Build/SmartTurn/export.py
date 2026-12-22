"""Pack the pinned Smart Turn v3.2 ONNX weights for Sources/MaxPlus/Voice/SmartTurn.swift.
Usage: python3 export.py smart-turn-v3.2-cpu.onnx SmartTurn.bin   (needs numpy and transformers)
Matrices stay int8 with one scale per output. Everything else is float32, in the order it is read."""
import struct
import sys
import numpy as np

KINDS = {1: np.float32, 2: np.uint8, 3: np.int8, 6: np.int32, 7: np.int64}


def varint(b, i):
    value = shift = 0
    while True:
        c = b[i]
        i += 1
        value |= (c & 127) << shift
        shift += 7
        if c < 128:
            return value, i


def fields(b):
    i = 0
    while i < len(b):
        key, i = varint(b, i)
        kind = key & 7
        if kind == 0:
            value, i = varint(b, i)
        else:
            size, i = varint(b, i) if kind == 2 else ({1: 8, 5: 4}[kind], i)
            value, i = b[i:i + size], i + size
        yield key >> 3, value


def tensor(b):
    shape, kind, raw, name, whole = [], 1, b"", "", []
    for field, value in fields(b):
        if field == 1:
            if isinstance(value, int):
                shape.append(value)
            else:
                i = 0
                while i < len(value):
                    n, i = varint(value, i)
                    shape.append(n)
        elif field == 2:
            kind = value
        elif field == 4:
            raw += value  # Repeated floats, packed or one at a time.
        elif field in (5, 7):
            i = 0
            while not isinstance(value, int) and i < len(value):
                n, i = varint(value, i)
                whole.append(n)
            whole += [value] if isinstance(value, int) else []
        elif field == 8:
            name = value.decode()
        elif field == 9:
            raw = value
    if kind not in KINDS:
        return name, None
    values = np.frombuffer(raw, KINDS[kind]) if raw else np.array(whole, np.uint64).astype(KINDS[kind])
    return name, values.reshape(shape)


def main(source, target):
    from transformers import WhisperFeatureExtractor
    graph = next(v for f, v in fields(open(source, "rb").read()) if f == 7)
    init, nodes = {}, []
    for field, value in fields(graph):
        if field == 5:
            name, array = tensor(value)
            init[name] = array
        elif field == 1:
            parts = list(fields(value))
            nodes.append(([v.decode() for f, v in parts if f == 1], [v.decode() for f, v in parts if f == 2],
                          next(v.decode() for f, v in parts if f == 4)))
    out = bytearray(b"STv3")

    def floats(x):
        assert np.isfinite(np.asarray(x, np.float32)).all()
        out.extend(np.ascontiguousarray(x, np.float32).tobytes())

    def matrix(name, transpose):
        """Row major, input x output. Zero points are zero in this checkpoint."""
        q, scale = init[name + "_quantized"], np.atleast_1d(init[name + "_scale"])
        zero = init[name + "_zero_point"]
        assert zero is not None and not zero.any()
        if transpose:
            q = q.reshape(q.shape[0], -1).T
        floats(np.broadcast_to(scale, q.shape[1]))
        out.extend(np.ascontiguousarray(q, np.int8).tobytes())

    def bias(name):
        floats(init[name] if name in init and init[name] is not None else
               init[name + "_quantized"] * np.float32(init[name + "_quantized_scale"]))

    floats(WhisperFeatureExtractor(chunk_length=8).mel_filters)  # 201 x 80
    for name in ("conv1", "conv2"):
        matrix(f"inner.encoder.{name}.weight", True)
        bias(f"inner.encoder.{name}.bias")
    floats(init["inner.encoder.embed_positions.weight"])
    # Quantized projections lose their names. Follow each one to the bias added after it.
    after = {}
    for inputs, outputs, op in nodes:
        for name in inputs:
            after.setdefault(name, []).append((inputs, outputs, op))
    projections, keys = {}, []
    for inputs, outputs, op in nodes:
        if op != "MatMul" or not inputs[1].endswith("_DequantizeLinear_Output"):
            continue
        weight, name = inputs[1].removesuffix("_DequantizeLinear_Output"), outputs[0]
        if weight + "_quantized" not in init:
            continue
        for _ in range(3):
            step = after[name][0]
            if step[2] == "Add":
                projections[next(x for x in step[0] if x != name)] = weight
                break
            if step[2] not in ("QuantizeLinear", "DequantizeLinear"):
                keys.append(weight)  # k_proj has no bias.
                break
            name = step[1][0]
    for i in range(4):
        layer = f"inner.encoder.layers.{i}."
        floats(init[layer + "self_attn_layer_norm.weight"]); bias(layer + "self_attn_layer_norm.bias")
        for part in ("self_attn.q_proj", None, "self_attn.v_proj", "self_attn.out_proj"):
            matrix(projections[layer + part + ".bias"] if part else keys[i], False)
            if part:
                bias(layer + part + ".bias")
        floats(init[layer + "final_layer_norm.weight"]); bias(layer + "final_layer_norm.bias")
        for part in ("fc1", "fc2"):
            matrix(projections[layer + part + ".bias"], False)
            bias(layer + part + ".bias")
    floats(init["inner.encoder.layer_norm.weight"]); bias("inner.encoder.layer_norm.bias")
    matrix(projections["inner.pool_attention.0.bias"], False); bias("inner.pool_attention.0.bias")
    matrix(projections["inner.pool_attention.2.bias"], False); bias("inner.pool_attention.2.bias")
    matrix("inner.classifier.0.weight", True); bias("inner.classifier.0.bias")
    floats(init["inner.classifier.1.weight"]); bias("inner.classifier.1.bias")
    matrix("inner.classifier.4.weight", True); bias("inner.classifier.4.bias")
    matrix("inner.classifier.6.weight", True); bias("inner.classifier.6.bias")
    open(target, "wb").write(out)
    print(len(out), "bytes,", len(projections), "named projections,", len(keys), "keys")


if __name__ == "__main__":
    main(*sys.argv[1:])
