"""Run on an isolated, booted test simulator after building the Mac and phone debug targets."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import shlex
import subprocess
import time

root = Path(__file__).resolve().parents[2]
debug = root / ".build/debug"
bundle = "io.github.init-lunacy.0xtensor.iphone"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--live", action="store_true", help="Verify a live call with silent synthetic input")
parser.add_argument("--speech", action="store_true", help="Include synthetic encrypted PCM and the real Nano helper")
parser.add_argument("device")
parser.add_argument("output", type=Path)
args = parser.parse_args()
output = args.output.resolve()
output.mkdir(parents=True, exist_ok=False)


def sim(*cmd):
    return subprocess.check_output(["xcrun", "simctl", cmd[0], args.device, *cmd[1:]], text=True).strip()


def shot(name):
    sim("io", "screenshot", str(output / (name + ".png")))


def compile_host():
    commands = json.loads((debug / "description.json").read_text())["swiftCommands"]
    flags = next(v["otherArguments"] for k, v in commands.items() if k.startswith("C.MaxPlus-"))
    objects = shlex.split((debug / "MaxPlus.product/Objects.LinkFileList").read_text())
    modules = [v for v in flags if v.startswith("-fmodule-map-file=")]
    app = output / "PhoneSmoke.app/Contents"
    (app / "MacOS").mkdir(parents=True)
    backend = Path(os.environ.get("TENSOR_MOTION_INSTALLATION",
                                  Path.home() / "Library/Application Support/0xTensor/Local-v1/outputs/Heretic Max Plus")).resolve()
    info = dict(CFBundleIdentifier="local.0xtensor.fixture", CFBundleExecutable="PhoneSmoke",
                CFBundlePackageType="APPL", MaxPlusDirectory=str(backend))
    (app / "Info.plist").write_bytes(plistlib.dumps(info))
    binary = app / "MacOS/PhoneSmoke"
    subprocess.run(["swiftc", "-swift-version", "6", "-parse-as-library", "-target",
                    flags[flags.index("-target") + 1], "-I", debug / "Modules",
                    *[s for m in modules for s in ("-Xcc", m)],
                    Path(__file__).with_name("PhoneSmoke.swift"), *objects, "-o", binary], check=True)
    if args.speech or args.live:
        if args.live:
            bundle_path = Path(os.environ.get("LIVE_BUNDLE", root/".build/voice8/0xTensor.app")).resolve()/"Contents"
            (app/"Helpers").symlink_to(bundle_path/"Helpers")
            (app/"Resources").mkdir()
            (app/"Resources/TranscribeNano").symlink_to(bundle_path/"Resources/TranscribeNano")
            (app/"Resources/LiveSpeech.py").symlink_to(bundle_path/"Resources/LiveSpeech.py")
        else:
            subprocess.run(["python3", root/"Build/Transcription/prepare.py", app.parent], check=True)
    return binary


if args.live:
    # Only the local voice assets belong in the test home. Keep user settings and history out.
    voices = Path(os.environ.get("TENSOR_TEST_VOICES", Path.home() / "Library/Application Support/0xTensor/Voices-v1"))
    if not (voices / "python/bin/python3").is_file() or not (voices / "phonon-31m-en").is_dir():
        raise RuntimeError("Live fixture needs the installed voice pack")
    shelf = output / "Library/Application Support/0xTensor"
    shelf.mkdir(parents=True)
    (shelf / "Voices-v1").symlink_to(voices.resolve(), target_is_directory=True)

binary = compile_host()
sim("install", str(root / ".build/phone-build/Build/Products/Debug-iphonesimulator/Tensor.app"))
sim("launch", bundle)
time.sleep(7)
shot("Welcome")
sim("terminate", bundle)
fixture = Path(sim("get_app_container", bundle, "data")) / "Documents/fixture"
if fixture.exists():
    raise RuntimeError("Use a clean simulator")
stages = ["index", "read", "noTurns", "history", "draft", "sent", "resumed", "handoff", "busy", "complete"]
if args.speech or args.live:
    stages += ["speech", "speechFailed", "spoken", "failed", "opened", "cut"]
    subprocess.run(["say", "-v", "Samantha", "--file-format=WAVE", "--data-format=LEI16@16000",
                    "-o", str(output/"sample.wav"), "What is eighteen plus twenty four? Use digits." if args.live else "Compare Max Plus with Swift Imprint and show the result as a chart."], check=True)
    import wave
    with wave.open(str(output/"sample.wav")) as wav:
        assert wav.getsampwidth() == 2 and wav.getnchannels() == 1 and wav.getframerate() == 16000
        (fixture.parent / "synthetic.pcm").write_bytes(wav.readframes(wav.getnframes()))
for stage in stages:
    (fixture.parent / ("test-" + stage)).unlink(missing_ok=True)
try:
    with subprocess.Popen([binary, fixture, output, "--preview", *(["--live-probe"] if args.live else [])],
                          env={**os.environ, "CFFIXED_USER_HOME": str(output)}) as proc:
        for _ in range(160):
            if fixture.exists() or proc.poll() is not None:
                break
            time.sleep(0.1)
        if not fixture.exists():
            raise RuntimeError("No fixture peer")
        sim("launch", bundle, "--fixture", *(["--live-probe"] if args.live else ["--speech"] if args.speech else []))
        def wait_for(stage, count=260):
            for _ in range(count):
                if (fixture.parent / "test-failed").exists():
                    return False
                if (fixture.parent / ("test-" + stage)).exists():
                    return True
                if proc.poll() is not None:
                    break
                time.sleep(0.1)
            return False
        wait_for("index")
        time.sleep(0.65)
        shot("Chats")
        if args.live:
            if not wait_for("complete", 850) or not wait_for("spoken", 1) or not wait_for("cut", 1):
                code = proc.poll()
                if code is None:
                    proc.terminate()
                raise RuntimeError(f"Missing live audio or cancellation, host exit {code}")
            if proc.wait(timeout=25):
                raise RuntimeError("Live host failed")
            print("Live round trip verified")
            raise SystemExit(0)
        wait_for("sent", 490 if args.speech else 260)
        time.sleep(0.16)
        shot("Sending")
        for _ in range(160):
            if (output / "send.json").exists() or proc.poll() is not None:
                break
            time.sleep(0.5)
        accepted = wait_for("complete", 80) and wait_for("resumed", 1) and wait_for("handoff", 1)
        time.sleep(0.45)
        shot("Reply")
        if proc.wait(timeout=40):
            raise RuntimeError("Mac fixture failed")
        shot("Locked")
        if args.speech and not wait_for("speech", 1):
            raise RuntimeError("No verified transcript")
        if not accepted:
            raise RuntimeError("No reply confirmed on the phone")
finally:
    print("Phone checkpoints", [s for s in stages if (fixture.parent / ("test-" + s)).exists()])
    fixture.unlink(missing_ok=True)
    if args.speech or args.live:
        (fixture.parent / "synthetic.pcm").unlink(missing_ok=True)
