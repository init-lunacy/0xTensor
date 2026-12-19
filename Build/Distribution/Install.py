"""Assemble the fixed, signed release layout privately and publish it in one rename."""
import ctypes
import fcntl
import json
import os
import shutil
import signal
import struct
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from pathlib import Path

RESOURCES = Path(__file__).resolve().parent
sys.path.insert(0, str(RESOURCES))
from Downloads import check_cancelled, digest, download, emit, request_cancel

TARGET = "Swift-Qwen4-35B-A3B-MLX-Imprint"
INDEX = "model.safetensors.index.json"
PROFILES = ("Heretic M4", "Heretic Focus", "Heretic Apex 32")


def clone(source, destination):
    if source.is_symlink() or not source.is_file():
        raise ValueError("Invalid source file.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    if ctypes.CDLL(None, use_errno=True).clonefile(os.fsencode(source), os.fsencode(destination), 0):
        raise ValueError("Model sharing requires free space on the Mac’s internal APFS volume.")


def unpack(archive, folder):
    with tarfile.open(archive, "r:gz") as files:
        for entry in files:
            check_cancelled()
            if not entry.isfile():
                raise ValueError("Unexpected component in the support package.")
            files.extract(entry, folder, filter="data")


def strip_projections(source, destination, replaced):
    """Copy contiguous tensor runs, dropping exactly the projections supplied separately."""
    with source.open("rb") as src, destination.open("xb") as out:
        length = int.from_bytes(src.read(8), "little")
        if not 0 < length < 64 << 20:
            raise ValueError("Invalid model header.")
        header = json.loads(src.read(length))
        keep, runs, offset = {}, [], 0
        for key, item in header.items():
            if key == "__metadata__":
                keep[key] = item
            elif key not in replaced:
                start, end = item["data_offsets"]
                keep[key] = dict(item, data_offsets=[offset, offset + end - start])
                offset += end - start
                if runs and runs[-1][1] == start:
                    runs[-1][1] = end
                else:
                    runs.append([start, end])
        raw = json.dumps(keep, separators=(",", ":")).encode()
        padded = ((len(raw) + 71) // 64) * 64 - 8
        out.write(struct.pack("<Q", padded) + raw.ljust(padded))
        for start, end in runs:
            src.seek(8 + length + start)
            while start < end:
                check_cancelled()
                block = src.read(min(16 << 20, end - start))
                if not block:
                    raise ValueError("Truncated model data.")
                out.write(block)
                start += len(block)


def make_profiles(outputs, edits):
    source = outputs / "Swift Local/models" / TARGET
    base = outputs / "Heretic M4/models/Heretic-M4"
    index = json.loads((source / INDEX).read_text())["weight_map"]
    ranks = json.loads((edits / "adapter/adapter_config.json").read_text())["rank_pattern"]
    replaced = {key + "." + suffix for key in ranks for suffix in ("weight", "scales", "biases")}
    changed = {index[key] for key in replaced}
    for name in PROFILES:
        folder = outputs / name / "models" / name.replace(" ", "-")
        folder.parent.mkdir(parents=True)
        (edits / name).rename(folder)
        for file in sorted(source.iterdir()):
            if file.name in ("config.json", INDEX):
                continue
            target = folder / file.name
            if folder == base and file.name in changed:
                emit("Building shared model layers…", file=file.name)
                strip_projections(file, target, replaced)
            else:
                clone(file if folder == base else base / file.name, target)
    manifest = edits / "Model SHA256.txt"
    for line in manifest.read_text().splitlines():
        expected, name = line.split(None, 1)
        if (name in changed or name == "heretic.safetensors") and digest(base / name) != expected:
            raise ValueError("Reconstructed weights failed verification.")
    manifest.rename(outputs / "Heretic M4" / manifest.name)
    (edits / "adapter").rename(outputs / "Heretic Trial/adapter")
    work = outputs.parent / "work"
    (work / "max").mkdir(parents=True)
    (work / "tune").mkdir()
    (edits / "diagonal.npy").rename(work / "max/diagonal.npy")
    (edits / "raw").rename(work / "tune/raw")


def install_tools(outputs, stock, files):
    local = outputs / "Heretic Max Plus"
    shutil.copytree(RESOURCES / "Service", local)
    runtime = local / "runtime"
    subprocess.run(["/bin/cp", "-cR", stock, runtime], check=True)
    subprocess.run(["/bin/cp", "-cR", stock, outputs / "Swift Local/runtime"], check=True)
    tools = local / "tools"
    unpack(RESOURCES / "Tools.tar.gz", tools)
    (tools / "math").rename(runtime / "math")
    (tools / "splash.metallib").replace(runtime / "engine/splash.metallib")
    trial = outputs / "Heretic Trial/runtime"
    trial.mkdir(parents=True)
    (tools / "adapter").rename(trial / "engine")
    (trial / "engine/splash").chmod(0o700)
    with zipfile.ZipFile(files["browser.whl"]) as wheel:
        for name in wheel.namelist():
            if name.startswith("playwright/driver/") or name.endswith(("/LICENSE", "/NOTICE")):
                wheel.extract(name, tools)
    with zipfile.ZipFile(files["headless.zip"]) as browser:
        browser.extractall(tools)
    for name in ("playwright/driver/node", "chrome-headless-shell-mac-arm64/chrome-headless-shell"):
        (tools / name).chmod(0o700)
    emit("Checking local tools…")
    subprocess.run([runtime / "python/bin/python3", "-I", "-B", "-c",
                    "import sys;sys.path.insert(0,'app');import server,verify;"
                    "assert server.calc('6*7')=='42';assert '42' in str(verify.compute('symbolic','simplify(6*7)'))"],
                   cwd=local, check=True, stdout=subprocess.DEVNULL)
    subprocess.run([tools / "playwright/driver/node", "-e", "require('./tools/playwright/driver/package')"],
                   cwd=local, check=True, stdout=subprocess.DEVNULL)


def install(home, stock):
    os.umask(0o077)
    if home.resolve() != home or home.stat().st_uid != os.getuid():
        raise ValueError("Invalid installation directory.")
    with (home / "install.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        final = home / "Local-v1"
        if final.exists():
            raise ValueError("This installation already exists. Reopen 0xTensor.")
        cache = home / "Downloads"
        files = download(json.loads((RESOURCES / "Catalog.json").read_text()), cache)
        with tempfile.TemporaryDirectory(dir=home, prefix=".assembly-") as temp:
            stage = Path(temp) / "Local-v1"
            outputs = stage / "outputs"
            models = outputs / "Swift Local/models"
            for path, file in files.items():
                if "/" in path:
                    clone(file, models / path)
            emit("Installing Metal engines and tools…")
            install_tools(outputs, stock, files)
            edits = stage / "Projections"
            unpack(files["Projections.tar.gz"], edits)
            make_profiles(outputs, edits)
            emit("Finishing setup…")
            stage.rename(final)
        for path in set(files.values()):
            path.unlink(missing_ok=True)
        emit("Ready", ready=True)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, request_cancel)
    try:
        install(Path(sys.argv[1]), Path(sys.argv[2]))
    except Exception as error:
        message = str(error) if isinstance(error, ValueError) else "Setup couldn’t finish. Check disk space and try again."
        emit(message, failed=True)
        print(repr(error), file=sys.stderr)
        sys.exit(1)
