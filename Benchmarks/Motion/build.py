"""Compile one frozen UI source tree against this checkout's optimized dependencies."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
release = root / ".build/release"
parser = argparse.ArgumentParser()
parser.add_argument("source", type=Path, help="MaxPlus source directory")
parser.add_argument("output", type=Path)
args = parser.parse_args()
description = json.loads((release / "description.json").read_text())
settings, = [c for k,c in description["swiftCommands"].items() if k.startswith("C.MaxPlus-")]
flags = settings["otherArguments"][:]
# SwiftPM rewrites main for the test runner. The probe provides its own entry point.
i = flags.index("-entry-point-function-name")
del flags[i-1:i+3]
for flag in ["-serialize-diagnostics", "-parseable-output"]:
    if flag in flags:
        flags.remove(flag)
objects = [s for s in shlex.split((release / "MaxPlus.product/Objects.LinkFileList").read_text())
           if "/MaxPlus.build/" not in s]
with tempfile.TemporaryDirectory() as scratch:
    sources = []
    for f in sorted(args.source.rglob("*.swift")):
        if f.name == "MaxPlusApp.swift":
            temp = Path(scratch) / f.name
            temp.write_text(f.read_text().replace("@main enum ApplicationEntry", "enum ApplicationEntry"))
            f = temp
        if f.name == "Engine.swift":
            # No app startup, engine launch or user vault. Bind the view to a verified live process.
            temp = Path(scratch) / f.name
            temp.write_text(f.read_text() + """
extension Engine {
    func attachProbe(_ folder: URL, _ snapshot: EngineStats) {
        root = folder
        phase = .online
        stats = snapshot
    }
}
""")
            f = temp
        sources.append(str(f.resolve()))
    subprocess.run(["swiftc", "-parse-as-library", "-module-name", "MaxPlus", *flags,
                    "-I", str(release/"Modules"), *sources, str(Path(__file__).resolve().with_name("MotionProbe.swift")),
                    *objects, "-o", str(args.output.resolve())], cwd=scratch, check=True)

