"""Install only the pinned Nano files. Source, model and license hashes are checked on every build."""
import argparse
import concurrent.futures
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
CACHE = HERE.parents[1] / ".build/asr/Nano"
SOURCES = CACHE / "swift/Sources/CohereTranscribeCLI"


def ensure(pair):
    name, (url, expected) = pair
    path = CACHE / name
    path.parent.mkdir(exist_ok=True, parents=True)
    candidate = path if path.exists() else path.with_name(path.name + ".partial")
    if path != candidate:
        subprocess.run(["curl", "--proto", "=https", "--retry", "2", "-fsSL", url, "-o", candidate], check=True)
    if candidate.is_symlink() or not candidate.is_file():
        raise ValueError(name)
    digest = hashlib.sha256() if len(expected) == 64 else hashlib.sha1()
    if len(expected) != 64:
        digest.update(f"blob {candidate.stat().st_size}\0".encode())
    with candidate.open("rb") as handle:
        for part in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(part)
    if digest.hexdigest() != expected:
        raise ValueError("Unexpected file checksum: " + name)
    if path != candidate:
        candidate.replace(path)


def install(app, ios=False):
    files = json.loads((HERE / "files.json").read_text())
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(ensure, files.items()))
    dest = app / "Contents/Resources/TranscribeNano"
    binary = app / "Contents/Helpers/NanoSpeech"
    if ios:
        dest = app / "TranscribeNano"
        binary = app / "libTensorNano.a"
    binary.parent.mkdir(parents=True, exist_ok=True)
    for key in files:
        if key.startswith("swift/") or key == "README.md":
            continue
        target = dest / key
        target.parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(CACHE / key, target)
    sources = [SOURCES / f"Cohere{part}.swift" for part in
               ("Aligner", "Assets", "MelExtractor", "Tokenizers", "Transcriber")]
    if ios:
        sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
        subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", "-O", "-sdk", sdk,
                        "-target", "arm64-apple-ios18.0", "-module-name", "TensorNano",
                        "-emit-library", "-static", "-emit-module", "-emit-module-path", app / "TensorNano.swiftmodule",
                        HERE / "Nano.swift", *sources, "-o", binary], check=True)
        return
    subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", "-O",
                    HERE / "Nano.swift", *sources, "-o", binary], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--ios", action="store_true")
    args = parser.parse_args()
    install(args.app, args.ios)
