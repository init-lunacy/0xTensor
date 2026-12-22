"""Offline, data-only model intake. The signed host supplies the runtime."""

import ctypes
import hashlib
import json
import os
import shutil
import signal
import sys
import tempfile
from pathlib import Path


def require(ok, message):
    if not ok:
        raise ValueError(message)


def digest(path):
    require(path.is_file() and not path.is_symlink(), "Missing or linked weight file")
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def clone(source, output):
    require(source.is_file() and not source.is_symlink(), "Select regular local model files.")
    if ctypes.CDLL(None).clonefile(os.fsencode(source), os.fsencode(output), 0):
        shutil.copyfile(source, output)
    output.chmod(0o600)


def folder(source, output):
    require(source.is_dir() and not source.is_symlink(), "Select an unpacked model directory.")
    output.mkdir(mode=0o700)
    for file in sorted(source.iterdir()):
        if file.suffix in (".safetensors", ".json", ".txt", ".model", ".jinja", ".tiktoken"):
            clone(file, output / file.name)
    require(
        (output / "config.json").is_file() and any(output.glob("*.safetensors")),
        "Missing config.json or safetensors weights.",
    )
    for index in output.glob("*.index.json"):
        for name in json.loads(index.read_text()).get("weight_map", {}).values():
            require(
                Path(name).name == name and (output / name).is_file(),
                "Unsafe or missing weight shard.",
            )


def splash(target, draft, runtime, temp):
    sys.path.insert(0, str(runtime))
    from install import families, local, models

    scratch = temp / "headers"
    scratch.mkdir()
    _, found = local._inspect(target, None, False, scratch)
    facts = families.option_report(json.loads(models.run_engine(["families"], "family report")))[
        found.family.name
    ]
    require(
        facts["max_context_tokens"] >= 65536 and "int8" in facts["kv_formats"],
        "This chat service requires 64K context and INT8 KV.",
    )
    local.prepare_local_model(target, draft, models_dir=temp / "check")
    return (
        found.family.name,
        "nvfp4" in facts["kv_formats"],
        "--state-format" not in facts["unusable"],
    )


def intake(source, draft, runtime, root, *, native_mlx=False):
    return publish(source, draft, runtime, root, native_mlx=native_mlx)[0]


def publish(source, draft, runtime, root, *, native_mlx=False):
    require(source.is_absolute() and not source.is_symlink(), "Select a local model.")
    require(all(not p.is_symlink() for p in [root, *root.parents]), "Unsafe model directory.")
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    require(root.stat().st_uid == os.getuid(), "Invalid owner.")
    with tempfile.TemporaryDirectory(dir=root) as directory:
        temp = Path(directory)
        stage = temp / "asset"
        stage.mkdir(mode=0o700)
        gguf = source.is_file() and source.suffix == ".gguf"
        if gguf:
            target = stage / "model.gguf"
            clone(source, target)
            with target.open("rb") as f:
                header = f.read(8)
                count = int.from_bytes(f.read(8), "little")
                metadata = f.read(8 << 20)
            require(
                header[:4] == b"GGUF"
                and 2 <= int.from_bytes(header[4:], "little") <= 3
                and count > 0
                and b"general.architecture" in metadata
                and b"adapter.type" not in metadata
                and b"split.count" not in metadata,
                "Choose a single complete GGUF model, without adapters or split shards.",
            )
        else:
            target = stage / "target"
            folder(source, target)
        family, nvfp4, recurrent = "GGUF", False, False
        if native_mlx:
            require(not gguf and not draft, "MLX-LM requires a text-only MLX directory.")
            config = json.loads((target / "config.json").read_text())
            require(isinstance(config, dict) and not any(config.get(k) for k in ("auto_map", "vision_config", "audio_config")),
                    "MLX-LM supports built-in text architectures only.")
            family = "MLX-LM"
        elif draft:
            folder(draft, stage / "draft")
            family, nvfp4, recurrent = splash(target, stage / "draft", runtime, temp)
        else:
            require(gguf, "MLX requires a matching DFlash2 folder.")
        files = {}
        for path in sorted(stage.rglob("*")):
            if path.is_file():
                files[str(path.relative_to(stage))] = {
                    "bytes": path.stat().st_size,
                    "sha": digest(path),
                }
        record = {
            "files": files,
            "family": family,
            "nvfp4": nvfp4,
            "recurrent": recurrent,
            "gguf": gguf,
            "splash": bool(draft),
        }
        manifest = json.dumps(record, sort_keys=True).encode()
        key = hashlib.sha256(manifest).hexdigest()
        dest = root / key
        (stage / "asset.json").write_bytes(manifest)
        created = None
        if dest.exists():
            require(
                not dest.is_symlink() and digest(dest / "asset.json") == key,
                "Existing import is damaged.",
            )
            for name, meta in files.items():
                path = dest / name
                require(
                    path.resolve() == path and digest(path) == meta["sha"],
                    "Imported weights changed.",
                )
        else:
            created = stage.stat().st_ino
            result = ctypes.CDLL(None).renamex_np(os.fsencode(stage), os.fsencode(dest), 4)
            require(result == 0, "Unable to publish isolated import.")
        return key, created


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    try:
        require(len(sys.argv) == 4, "Choose target, draft and runtime.")
        store = Path.home() / "Library/Application Support/Heretic Max Plus/Studio35/Models"
        key, created = publish(
            Path(sys.argv[1]),
            None if sys.argv[2] in ("-", "--mlx-lm") else Path(sys.argv[2]),
            Path(sys.argv[3]),
            store, native_mlx=sys.argv[2] == "--mlx-lm",
        )
        print("IMPORTED " + key + (f" {created}" if created is not None else ""))
    except (OSError, ValueError, TypeError, RuntimeError, LookupError, OverflowError) as error:
        print("ERROR " + str(error)[:500])
        sys.exit(1)
