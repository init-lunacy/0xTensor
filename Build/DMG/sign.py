#!/usr/bin/env python3
"""Inside-out signing. Ad hoc leaves upstream Sparkle signatures intact."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("app", type=Path)
args = parser.parse_args()
app = args.app.resolve()
identity = os.environ.get("SIGNING_IDENTITY", "")
if identity and not identity.startswith("Developer ID Application:"):
    parser.error("SIGNING_IDENTITY must be a Developer ID Application identity")
identity = identity or "-"
print("Signing mode: " + ("Developer ID" if identity != "-" else "AD HOC — not notarized"), flush=True)
base = ["codesign", "--force", "--options", "runtime", "--sign", identity]
if identity != "-":
    base += ["--timestamp"]
magic = {b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca", b"\xca\xfe\xba\xbf", b"\xbf\xba\xfe\xca"}

def sign(path, outer=False):
    command = base.copy()
    # Ad hoc signatures have no team identifier. Hardened library validation would
    # reject the helper's own signed dylibs. Keep the upstream ad hoc runtime mode
    # for the helper only. Developer ID builds use a single team throughout.
    if identity == "-" and path == app / "Contents/Frameworks/llama/llama-server":
        command = ["codesign", "--force", "--sign", "-"]
    if outer:
        command += ["--entitlements", str(Path(__file__).resolve().parents[1] / "MaxPlus.entitlements")]
    elif identity != "-":
        command += ["--preserve-metadata=entitlements"]
    subprocess.run(command + [str(path)], check=True)

# Files before containers, nested bundles before their parents. Never follow links.
paths = sorted(app.rglob("*"), key=lambda p: len(p.parts), reverse=True)
for path in paths:
    if path.is_symlink() or not path.is_file():
        continue
    if identity == "-" and "Sparkle.framework" in path.relative_to(app).parts:
        continue
    with path.open("rb") as stream:
        is_code = stream.read(4) in magic
    if is_code:
        sign(path)
if identity != "-":
    for path in paths:
        if not path.is_symlink() and path.is_dir() and path.suffix in {".framework", ".xpc", ".app", ".bundle"}:
            sign(path)
llama = app / "Contents/Frameworks/llama"
if llama.is_dir():
    if any(p.is_symlink() or not p.is_file() for p in llama.iterdir()):
        raise SystemExit("Bundled llama must contain only flat regular files")
    manifest = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(llama.iterdir())}
    (app / "Contents/Resources/Llama.json").write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n")
sign(app, outer=True)
subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
if llama.is_dir():
    subprocess.run([str(llama / "llama-server"), "--version"], check=True, timeout=30,
                   env={"PATH": "/usr/bin:/bin"}, stdout=subprocess.DEVNULL)
