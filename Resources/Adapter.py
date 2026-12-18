"""Use the validated rank-304 host exclusively for the original Heretic adapter."""
import hashlib
import os
from pathlib import Path
import shutil
import sys
import tempfile


HOST = "4f4f6f4e9b64c092264988a6e33b08d968fa15bf9a75ec7e219d08fb49f1f44f"
CONFIG = "b875dc3b0ce654411cfb7b22b804039290cc1567dba36becda8d6074f2a6ba2c"
TENSORS = "c608b501cbe1e55f75cea8d61e617278ad7321132e6cbb3a0261a3cb34cf7f28"


def verify(path, expected):
    with path.open("rb") as handle:
        if hashlib.file_digest(handle, "sha256").hexdigest() != expected:
            raise SystemExit(f"Unexpected Heretic adapter file: {path.name}")


def prepare(runtime, trial, cache):
    verify(trial / "adapter/adapter_config.json", CONFIG)
    verify(trial / "adapter/adapter_model.safetensors", TENSORS)
    # Splash locates Metal libraries beside its executable. Each profile has
    # its own private directory. Never modify either original runtime.
    host = cache / "rank304"
    if not host.exists():
        with tempfile.TemporaryDirectory(dir=cache) as stage:
            folder = Path(stage) / "rank304"
            folder.mkdir(mode=0o700)
            binary = folder / "splash"
            shutil.copyfile(trial / "runtime/engine/splash", binary)
            verify(binary, HOST)
            binary.chmod(0o700)
            for name in ("splash.metallib", "host-step.metallib"):
                (folder / name).symlink_to(runtime / "engine" / name)
            folder.rename(host)
    if host.is_symlink() or (host / "splash").is_symlink():
        raise SystemExit("Unexpected adapter host link")
    verify(host / "splash", HOST)
    for name in ("splash.metallib", "host-step.metallib"):
        if (host / name).resolve(strict=True) != (runtime / "engine" / name).resolve(strict=True):
            raise SystemExit("Unexpected adapter Metal library")
    return host / "splash"


if __name__ == "__main__":
    root = Path.cwd()
    runtime = {"tuned": root, "stock": root.parent / "Swift Local"}[sys.argv.pop(1)] / "runtime"
    trial = root.parent / "Heretic Trial"
    binary = prepare(runtime, trial, Path(os.environ["SPLASH_DATA_DIR"]))
    sys.path.insert(0, str(runtime))
    from install import launcher, paths

    paths.BINARY = binary
    raise SystemExit(launcher.main(sys.argv[1:] + ["--lora", str(trial / "adapter")]))
