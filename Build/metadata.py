"""Generate the app metadata and pin the trusted local Max Plus installation."""
import hashlib
import json
from pathlib import Path
import plistlib
import sys

contents = Path(sys.argv[1]) / "Contents"
backend = Path(sys.argv[2]).resolve()
plist = dict(
    CFBundleExecutable="MaxPlus",
    CFBundleIdentifier="local.heretic.MaxPlus.Studio35",
    CFBundleName="Max Plus Studio 3.5",
    CFBundleDisplayName="Max Plus Studio 3.5",
    CFBundlePackageType="APPL",
    CFBundleShortVersionString="3.5",
    CFBundleVersion="15",
    CFBundleIconFile="Max.icns",
    NSPrincipalClass="NSApplication",
    NSHighResolutionCapable=True,
    LSMinimumSystemVersion="26.0",
    NSAppTransportSecurity={"NSAllowsLocalNetworking": True},
    NSDocumentsFolderUsageDescription="Max Plus uses its local engine and model files in your Codex folder.",
    NSMicrophoneUsageDescription="Use the microphone when you start on-device dictation.",
    NSSpeechRecognitionUsageDescription="Recognize speech on this Mac without cloud transcription.",
    MaxPlusDirectory=str(backend),
)
llama = Path("/Applications/Docker.app/Contents/Resources/model-runner/bin/com.docker.llama-server")
if llama.is_file():
    plist["StudioLlamaSHA"] = hashlib.sha256(llama.read_bytes()).hexdigest()
(contents/"Info.plist").write_bytes(plistlib.dumps(plist))
paths = ["Start Heretic Max Plus.command", "app/engine", "runtime/install/launcher.py",
         "runtime/python/bin/python3", "runtime/engine/splash", "runtime/engine/splash.metallib",
         "app/navigate.cjs", "app/chat.html","app/controls.js"]
paths += [str(p.relative_to(backend)) for p in sorted((backend/"app").glob("*.py"))]
hashes = {name: hashlib.sha256((backend/name).read_bytes()).hexdigest() for name in paths}
(contents/"Resources/Backend.json").write_text(json.dumps(hashes, indent=2))


stock = backend.parent / "Swift Local"
for name, directory in [("StudioRuntime", backend), ("StudioStock", stock)]:
    helpers = {
        str(path.relative_to(directory)): hashlib.sha256(path.read_bytes()).hexdigest()
        for area in ["install", "server"]
        for path in sorted((directory / "runtime" / area).rglob("*.py"))
    }
    if not helpers:
        raise ValueError("Missing runtime scripts")
    (contents / f"Resources/{name}.json").write_text(json.dumps(helpers, sort_keys=True))
stock_paths = ["runtime/install/launcher.py","runtime/python/bin/python3","runtime/engine/splash","runtime/engine/splash.metallib"]
(contents/"Resources/Stock.json").write_text(json.dumps(
    {name: hashlib.sha256((stock/name).read_bytes()).hexdigest() for name in stock_paths}, indent=2))
