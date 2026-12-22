"""Generate the app metadata and pin the trusted local Max Plus installation."""
import base64
import os
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import sys

contents = Path(sys.argv[1]) / "Contents"
portable = sys.argv[2] == "--portable"
plist = dict(
    CFBundleExecutable="MaxPlus",
    CFBundleIdentifier="local.heretic.MaxPlus.Studio35",
    CFBundleName="0xTensor",
    CFBundleDisplayName="0xTensor",
    CFBundlePackageType="APPL",
    CFBundleShortVersionString="4.0.0",
    CFBundleVersion="23",
    CFBundleIconFile="Max.icns",
    NSPrincipalClass="NSApplication",
    NSHighResolutionCapable=True,
    LSMinimumSystemVersion="26.0",
    NSAppTransportSecurity={"NSAllowsLocalNetworking": True},
    NSLocalNetworkUsageDescription="Connect to a paired iPhone when you turn on local sharing.",
    NSBonjourServices=["_0xtensor._tcp"],
    NSDocumentsFolderUsageDescription="Max Plus uses its local engine and model files in your selected folder.",
    NSMicrophoneUsageDescription="Use the microphone for dictation and live voice on this Mac.",
    NSSpeechRecognitionUsageDescription="Recognize speech on this Mac without cloud transcription.",
)
# Pair the client, router policies and admission protocol with this app.
# Tools, engine and models stay in the existing verified installation.
project = Path(__file__).resolve().parent.parent
resources = contents / "Resources"
routing = resources / "Routing"
routing.mkdir(exist_ok=True)
sources = list((project / "Resources/Routing").glob("*.py"))
sources += [project / "Service/Start Heretic Max Plus.command"]
sources += [project / "Service/app" / name for name in
            ("server.py", "lifecycle.py", "research.py", "chat.html", "controls.js", "controls.css")]
admission = {}
for path in sources:
    shutil.copyfile(path, routing / path.name)
    admission["Routing/" + path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
for name in ("Guardian.zsh", "Managed.zsh"):
    shutil.copyfile(project / "Resources" / name, resources / name)
    admission[name] = hashlib.sha256((resources / name).read_bytes()).hexdigest()
(resources / "RouterAdmission.json").write_text(json.dumps(admission, sort_keys=True))
if portable:
    # Use the reference runtime hashes even when building on a machine with its own installation.
    reference = Path(__file__).parent / "Reference"
    for name in ("Backend", "Stock", "StudioRuntime", "StudioStock"):
        source = "StudioRuntime" if name == "StudioStock" else name
        (contents / f"Resources/{name}.json").write_bytes((reference / f"{source}.json").read_bytes())
    for name in ("ManagedBackendV4.json", "ManagedBackendPreAdmission.json", "ManagedBackendAdmission.json"):
        (contents / "Resources" / name).write_bytes((reference / name).read_bytes())
    managed = json.loads((reference / "Backend.json").read_text())
    service = contents / "Resources/Distribution/Service"
    for path in sorted(service.rglob("*")):
        if path.is_file():
            managed[str(path.relative_to(service))] = hashlib.sha256(path.read_bytes()).hexdigest()
    (contents / "Resources/ManagedBackend.json").write_text(json.dumps(managed, sort_keys=True))
    plist.update(CFBundleIdentifier="io.github.init-lunacy.0xtensor", MaxPlusPortable=True, StudioLlamaBundled=True)
    if key := os.environ.get("SPARKLE_PUBLIC_KEY"):
        if len(base64.b64decode(key, validate=True)) != 32:
            raise ValueError("Invalid Sparkle public key")
        plist.update(SUPublicEDKey=key, SUEnableAutomaticChecks=False,
                     SUFeedURL="https://github.com/init-lunacy/0xTensor/releases/latest/download/appcast.xml",
                     SUAllowsAutomaticUpdates=True, SUEnableSystemProfiling=False, SURequireSignedFeed=True)
    (contents / "Info.plist").write_bytes(plistlib.dumps(plist))
    sys.exit(0)

backend = Path(sys.argv[2]).resolve()
plist["MaxPlusDirectory"] = str(backend)
llama = Path("/Applications/Docker.app/Contents/Resources/model-runner/bin/com.docker.llama-server")
if llama.is_file():
    plist["StudioLlamaSHA"] = hashlib.sha256(llama.read_bytes()).hexdigest()
(contents/"Info.plist").write_bytes(plistlib.dumps(plist))
paths = ["Start Heretic Max Plus.command", "app/engine", "runtime/install/launcher.py",
         "runtime/python/bin/python3", "runtime/engine/splash", "runtime/engine/splash.metallib",
         "app/navigate.cjs", "app/chat.html", "app/controls.js", "app/controls.css"]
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
