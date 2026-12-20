"""Resumable, content-addressed downloads. Only the signed catalog supplies URLs."""
import hashlib
import json
import shutil
import subprocess
import time
from pathlib import Path
from urllib.parse import urlsplit

HOSTS = {"huggingface.co", "github.com", "storage.googleapis.com", "files.pythonhosted.org"}


# A signal can arrive inside Popen, before the parent owns the child handle.
# Raise only at checkpoints where an active transfer is covered by finally.
_cancelled = False


def request_cancel(*_):
    global _cancelled
    _cancelled = True


def check_cancelled():
    if _cancelled:
        raise SystemExit(130)


def emit(message, **detail):
    check_cancelled()
    print(json.dumps(dict(message=message, **detail)), flush=True)


def digest(path):
    with path.open("rb") as handle:
        checksum = hashlib.sha256()
        while chunk := handle.read(8 << 20):
            check_cancelled()
            checksum.update(chunk)
        return checksum.hexdigest()


def validate(item):
    url, path = urlsplit(item["url"]), Path(item["path"])
    if (url.scheme != "https" or url.netloc not in HOSTS or path.is_absolute()
            or ".." in path.parts or not path.parts or item["bytes"] <= 0
            or len(item["sha256"]) != 64 or any(c not in "0123456789abcdef" for c in item["sha256"])):
        raise ValueError("Invalid download catalog. Reinstall 0xTensor.")


def size(path):
    if path.is_symlink():
        raise ValueError("Unexpected link in the download folder.")
    return path.stat().st_size if path.exists() else 0


def transfer(item, destination, progress):
    expected = item["bytes"]
    if size(destination) == expected and digest(destination) == item["sha256"]:
        return
    if size(destination):
        destination.unlink()
    part = destination.with_suffix(".part")
    for attempt in range(3):
        check_cancelled()
        if size(part) >= expected:
            if size(part) == expected and digest(part) == item["sha256"]:
                part.rename(destination)
                return
            part.unlink()
        # curl also applies this limit to intermediate HTTP redirect bodies.
        # A small config can be shorter than its redirect. Check final bytes below.
        transfer_limit = max(expected, 16 * 1024)
        command = ["/usr/bin/curl", "-q", "--proto", "=https", "--proto-redir", "=https",
                   "-fsSL", "--connect-timeout", "20", "--speed-limit", "1024", "--speed-time", "60",
                   "--max-filesize", str(transfer_limit), "-C", "-", "-o", str(part), item["url"]]
        with subprocess.Popen(command, stderr=subprocess.DEVNULL) as process:
            try:
                while process.poll() is None:
                    check_cancelled()
                    progress(size(part))
                    time.sleep(0.35)
            finally:
                if process.poll() is None:
                    process.terminate()
        check_cancelled()
        if size(part) == expected:
            if digest(part) == item["sha256"]:
                part.rename(destination)
                return
            part.unlink()
        elif process.returncode in (33, 36) and size(part):
            part.unlink()
        time.sleep(1 + attempt)
    raise ValueError("Couldn’t verify " + Path(item["path"]).name + ". Check the connection and resume.")


def download(catalog, cache, reserve=17 << 30):
    cache.mkdir(exist_ok=True)
    if cache.is_symlink():
        raise ValueError("Invalid download folder.")
    total = sum(i["bytes"] for i in catalog)
    needed = 0
    for item in catalog:
        validate(item)
        target = cache / item["sha256"]
        have = max(size(target), size(target.with_suffix(".part")))
        needed += item["bytes"] - min(have, item["bytes"])
    # The caller reserves assembly space independently of remaining download bytes.
    required = needed + reserve
    if shutil.disk_usage(cache).free < required:
        raise ValueError(f"Free up space until {required / 1e9:.1f} GB is available, then resume.")
    done, sources = 0, {}
    for index, item in enumerate(catalog, 1):
        path = cache / item["sha256"]
        def progress(n):
            emit(f"Preparing file {index} of {len(catalog)}", completed=done + n, total=total,
                 file=Path(item["path"]).name)
        progress(size(path))
        transfer(item, path, progress)
        sources[item["path"]] = path
        done += item["bytes"]
    emit("Downloads verified", completed=total, total=total)
    return sources
