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
# Both local builds and the distribution copy pass through this boundary.
contents = app / "Contents"
resources = contents / "Resources"
for stale in ("Helpers/MaxPlusLab", "Helpers/OptimizerBench", "Resources/Calibrate.py",
              "Resources/Discovery.py", "Resources/AgentGuide.md", "Resources/screening.json"):
    if (contents / stale).exists():
        parser.error(f"Obsolete component in bundle: {stale}")
for required in ("Helpers/FormulaRenderer", "Resources/StudioImport.py", "Resources/MLXPrefix.py",
                 "Resources/MLXHost.py", "Resources/LlamaHost.py", "Resources/LiveSpeech.py"):
    if not (contents / required).is_file():
        parser.error(f"Missing component in bundle: {required}")
router = json.loads((resources / "RouterAdmission.json").read_bytes())
for required in ("Guardian.zsh", "Managed.zsh", "Routing/server.py", "Routing/apex.py",
                 "Routing/lifecycle.py", "Routing/chat.html", "Routing/Start Heretic Max Plus.command"):
    if required not in router:
        parser.error(f"Router manifest omits {required}")
for name, digest in router.items():
    path = resources / name
    if resources not in path.resolve().parents or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        parser.error(f"Mismatched router component: {name}")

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
    # codesign treats the principal executable as the whole app. Sign it last,
    # after all helper executables, resource bundles and manifests are ready.
    if path == app / "Contents/MacOS/MaxPlus":
        continue
    if identity == "-" and "Sparkle.framework" in path.relative_to(app).parts:
        continue
    with path.open("rb") as stream:
        is_code = stream.read(4) in magic
    if is_code:
        sign(path)
for path in paths:
    if path.is_symlink() or not path.is_dir():
        continue
    # This resource bundle is next to its SwiftPM helper and must be sealed even for ad hoc builds.
    if path == app / "Contents/Helpers/SwiftMath_SwiftMath.bundle":
        sign(path)
    elif identity != "-" and path.suffix in {".framework", ".xpc", ".app", ".bundle"}:
        if "SwiftMath_SwiftMath.bundle" not in path.parts:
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
