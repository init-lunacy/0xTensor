"""Render the debug app's real components against synthetic data, then compare saved PNGs."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("output", type=Path)
parser.add_argument("--continuity", action="store_true", help="Capture pairing and first run with disposable data")
parser.add_argument("--against", type=Path)
parser.add_argument("--window", action="store_true", help="Exercise ordinary model and diagnostics presentation")
args = parser.parse_args()
args.output.mkdir(parents=True, exist_ok=True)
if any(args.output.glob("*.png")):
    parser.error("Use a new directory so missing screenshots cannot be masked by old files")

debug = root / ".build/debug"
commands = json.loads((debug / "description.json").read_text())["swiftCommands"]
flags = next(v["otherArguments"] for k, v in commands.items() if k.startswith("C.MaxPlus-"))
objects = shlex.split((debug / "MaxPlus.product/Objects.LinkFileList").read_text())
modules = [v for v in flags if v.startswith("-fmodule-map-file=")]
def run(name, *arguments):
    binary = debug / ("Interface" + name)
    subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", "-target",
                    flags[flags.index("-target") + 1], "-I", debug / "Modules",
                    *[s for m in modules for s in ("-Xcc", m)],
                    Path(__file__).with_name(name + ".swift"), *objects, "-o", binary], check=True)
    subprocess.run([binary, *arguments, "--preview"], check=True, timeout=100)


if args.window:
    run("WindowSmoke")
run("Snapshots", args.output.resolve(), *(["--continuity"] if args.continuity else []))
images = sorted(args.output.glob("*.png"))
expected = ({"Connect", "Scan", "Verify", "Start", "Sidebar"} if args.continuity else
            {"Library", "Reading", "Search", "RTL", "Recovery", "Settings", "Locked"})
if {path.stem for path in images} != expected:
    raise SystemExit("Incomplete interface capture: expected " + ", ".join(sorted(expected)))
if args.against:
    from PIL import Image, ImageChops
    if {p.name for p in images} != {p.name for p in args.against.glob("*.png")}:
        raise SystemExit("Screenshot set changed")
    failed = []
    for path in images:
        actual = Image.open(path).convert("RGB")
        expected = Image.open(args.against / path.name).convert("RGB")
        if actual.size != expected.size:
            failed.append(path.name)
            continue
        delta = ImageChops.difference(actual, expected)
        bands = delta.split()
        maximum = ImageChops.lighter(bands[0], ImageChops.lighter(bands[1], bands[2]))
        ratio = sum(maximum.histogram()[25:]) / (actual.width * actual.height)
        print(f"{path.stem:20} {ratio:.3%} changed")
        if ratio > 0.001:
            failed.append(path.name)
            delta.save(path.with_suffix(".diff.png"))
    if failed:
        raise SystemExit("Inspect differences in " + ", ".join(failed))
print(f"Verified {len(images)} captures")
