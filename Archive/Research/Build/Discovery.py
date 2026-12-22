"""Candidate materialization. Only the bundled controller supplies integer recipes."""

import hashlib
import json
import os
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import Calibrate as fit
from Calibrate import np, require

BASE = "01884b27c168fe78a4f1c09283760a584738cebe969d6d19bffb76f68e5103a4"
ERRORS = "caa6b288c96639d7da73cdcf4e0140ffe1cb8717614cc8ec9282e5494e61aab0"
DIAGONAL = "4a4c8efa70463fe15b2d2543f18889e708a61814f5255bbc703be7a523d10a98"
DRAFT = "9b707b7f542bedc150929ccaa303f1d9a86214d9ea8dabdb24f09189373881a1"
DRAFT_CONFIG = "62812584d0cb5a1824a8141d7996cd546a97df952fe785a8e6e0c07e96a0801f"


def tensor(path, name, dtype):
    require(path.is_file() and not path.is_symlink(), "Input tensor file unavailable")
    header, base = fit.header(path)
    item = header[name]
    first, last = item["data_offsets"]
    fmt = {"U32": "<u4", "BF16": "<u2", "F32": "<f4"}[dtype]
    shape = item["shape"]
    require(
        item["dtype"] == dtype
        and len(shape) == 2
        and all(0 < n <= 8192 for n in shape)
        and 0 <= first < last <= path.stat().st_size - base
        and last - first == shape[0] * shape[1] * np.dtype(fmt).itemsize,
        "Invalid source tensor",
    )
    return np.memmap(path, fmt, "r", offset=base + first, shape=tuple(shape))


def floats(bits):
    return (bits.astype("<u4") << 16).view("<f4")


def dequantize(parts):
    packed, scales, biases = parts
    codes = ((packed[..., None] >> (np.arange(8, dtype="u4") * 4)) & 15).astype("f4")
    groups = codes.reshape(*scales.shape, 64)
    return (groups * scales[..., None] + biases[..., None]).reshape(scales.shape[0], -1)


def allocate(rows, high, family):
    """Rank by weighted relative 4-bit loss. Unselected projections retain original bytes."""
    active = [
        r
        for r in rows
        if family == "all" or (("shared_expert" in r["module"]) == (family == "expert"))
    ]
    require(active and 0 <= high <= len(active), "Invalid precision budget")
    ranked = sorted(active, key=lambda r: (-r["weighted_error"] / r["power"], r["module"]))
    return {row["module"]: (8 if i < high else 4) for i, row in enumerate(ranked)}


class Target:
    def __init__(self, high, strength, family):
        require(
            family in ("all", "attention", "expert")
            and 0 < high < (44 if family == "all" else 22)
            and 25 <= strength <= 125,
            "Invalid projection recipe",
        )
        self.high, self.strength, self.family = high, strength, family
        self.name = f"Mix-v1-{high}-{strength}-{family}"

    def prepare(self, outputs, source, mapping, keys):
        ranking = outputs.parent / "work/tune/im4-error.json"
        require(fit.digest(ranking) == ERRORS, "Sensitivity measurements changed")
        rows = json.loads(ranking.read_text())
        require(sorted(r["module"] for r in rows) == keys, "Unknown projection inventory")
        self.bits = allocate(rows, self.high, self.family)
        self.adapter = outputs / "Heretic Trial/adapter/adapter_model.safetensors"
        self.parts = {}
        digest = hashlib.sha256()
        for key in keys:
            parts = []
            for suffix, dtype in [("weight", "U32"), ("scales", "BF16"), ("biases", "BF16")]:
                name = key + "." + suffix
                filename = mapping[name]
                require(Path(filename).name == filename, "Unsafe shard")
                value = tensor(source / filename, name, dtype)
                digest.update(value)
                parts.append(value if dtype == "U32" else floats(value))
            self.parts[key] = parts
        require(digest.hexdigest() == BASE, "Imprint projection fingerprint changed")

    def fit(self, raw, key):
        base = self.parts[key]
        if key not in self.bits:
            return (
                4,
                64,
                base,
                {
                    "module": key,
                    "bits": 4,
                    "group": 64,
                    "strength": 0,
                    "weighted_error": 0.0,
                    "uncalibrated": 0.0,
                    "power": 0.0,
                },
            )
        prefix = "base_model.model." + key + ".lora_"
        a, b = [fit.bf(tensor(self.adapter, prefix + x + ".weight", "F32")) for x in "AB"]
        x = dequantize(base)
        require(
            x.shape == (b.shape[0], a.shape[1]) and b.shape[1] == a.shape[0], "LoRA shape mismatch"
        )
        x = fit.bf(x + (self.strength / 100.0) * (b @ a))
        bits = self.bits[key]
        group = 32 if bits == 8 else 64
        arrays, metrics = fit.fit_tensor(raw, key, bits, group, x)
        metrics.update(bits=bits, group=group, strength=self.strength)
        return bits, group, arrays, metrics


def scale_selector(projection, direction, percent):
    require(
        projection.shape == (256, 2048)
        and direction.shape == (256,)
        and np.isfinite(direction).all()
        and np.all(np.abs(direction - 1) <= 0.101),
        "Invalid draft basis",
    )
    gains = np.clip(1 + (direction - 1) * (percent / 100.0), 0.90, 1.10)
    result = fit.bf(floats(projection) * gains[:, None])
    require(np.isfinite(result).all(), "Invalid selector weights")
    return (result.view("<u4") >> 16).astype("<u2")


def draft(outputs, amount, root):
    require(-100 <= amount <= 100 and amount != 0, "Unsupported draft scale")
    source = outputs / "Swift Local/models/Qwen4-35B-A3B-DFlash2"
    diagonal = outputs.parent / "work/max/diagonal.npy"
    require(fit.digest(diagonal) == DIAGONAL, "Draft calibration basis changed")
    require(
        not source.is_symlink()
        and fit.digest(source / "config.json") == DRAFT_CONFIG
        and fit.digest(source / "model.safetensors") == DRAFT,
        "Source draft changed",
    )
    destination = root / f"Selector-v1-{amount}"
    if destination.exists():
        require(
            not destination.is_symlink() and not (destination / "selector.json").is_symlink(),
            "Unexpected selector link",
        )
        meta = json.loads((destination / "selector.json").read_text())
        require(
            meta["amount"] == amount
            and meta["source"] == DRAFT
            and meta["basis"] == DIAGONAL
            and meta["digest"] == fit.digest(destination / "model.safetensors")
            and fit.digest(destination / "config.json") == DRAFT_CONFIG,
            "Draft integrity failure",
        )
        return
    fit.emit("progress", message="Calibrating DFlash selector", completed=0, total=1)
    with tempfile.TemporaryDirectory(dir=root) as temp:
        stage = Path(temp) / "draft"
        stage.mkdir(mode=0o700)
        for name in ["config.json", "model.safetensors", "LICENSE", "README.md"]:
            require(not (source / name).is_symlink(), "Unexpected draft link")
            fit.clone(source / name, stage / name)
        model = stage / "model.safetensors"
        key = "candidate_selector.hidden_projection.weight"
        original = tensor(model, key, "BF16")
        updated = scale_selector(original, np.load(diagonal, allow_pickle=False), amount)
        require(not np.array_equal(updated, original), "No change in selector")
        with model.open("r+b") as f:
            f.seek(original.offset)
            f.write(updated.tobytes())
            f.flush()
            os.fsync(f.fileno())
        require(np.array_equal(tensor(model, key, "BF16"), updated), "Draft write mismatch")
        meta = {"source": DRAFT, "amount": amount, "digest": fit.digest(model), "basis": DIAGONAL}
        (stage / "selector.json").write_text(json.dumps(meta))
        fit.publish(stage, destination)


def discover(outputs, high, strength, family, amount, root=None):
    require(outputs.is_absolute() and outputs.is_dir(), "Bad model root")
    root = root or Path.home() / "Library/Application Support/Heretic Max Plus/Models"
    require(not any(p.is_symlink() for p in [root, *root.parents]), "Invalid model storage")
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    require(root.stat().st_uid == os.getuid(), "Unexpected model storage owner")
    recipe = None if family == "none" else Target(high, strength, family)
    require(recipe or (high == strength == 0 and amount != 0), "Empty discovery recipe")
    if amount:
        draft(outputs, amount, root)
    if recipe:
        fit.build(outputs, 8, 32, destination_root=root, recipe=recipe)
    else:
        fit.emit("complete", message="Selector ready")


if __name__ == "__main__":
    try:
        fit.signal.signal(fit.signal.SIGTERM, lambda *_: sys.exit(1))
        require(len(sys.argv) == 6, "Expected outputs directory and four recipe fields")
        discover(
            Path(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], int(sys.argv[5])
        )
    except (ValueError, OSError, RuntimeError, LookupError, ArithmeticError, TypeError) as exc:
        fit.emit("error", message=str(exc) or "Discovery failed")
        sys.exit(1)
