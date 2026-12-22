"""Headless exploratory Splash pairs. No Studio campaign, promotion or installation."""

import argparse
import json
import os
import re
import secrets
import signal
import subprocess
import sys
from contextlib import ExitStack
from pathlib import Path
from tempfile import TemporaryDirectory
from time import monotonic, sleep

sys.path.insert(0, str(Path(__file__).resolve().parent))
import splash
from splash_trace import measure

SETTING = {"verification": "auto", "format": "int8", "gpu": 100, "stage": "pilot"}
WARM = {"id": "warm", "prompt": "Reply only with the word OAK.", "expected": "OAK", "tool": False}


def schedule(models, fresh):
    """Only request policy varies within a launch. Mirror model, policy and task order."""
    for reverse in (False, True):
        for index in reversed(range(len(models))) if reverse else range(len(models)):
            policies = ("short", "review")
            if bool(index % 2) != reverse:
                policies = policies[::-1]
            for group in [(p,) for p in policies] if fresh else [policies]:
                yield models[index], group, reverse


def cases(path):
    items = json.loads(path.read_bytes())
    if not items or len({x["id"] for x in items}) != len(items):
        raise ValueError("Empty or duplicate cases")
    for x in items:
        if (
            not re.fullmatch("[a-zA-Z0-9_-]{1,64}", x["id"])
            or x["id"] == "warm"
            or not isinstance(x["tool"], bool)
            or not isinstance(x["prompt"], str)
            or not isinstance(x["expected"], str)
            or not x["prompt"]
            or not x["expected"]
        ):
            raise ValueError("Invalid synthetic case")
    return items


def status(port):
    s = splash.get(port, "status")
    splash.verify_status(s, SETTING, diagnostic=True)
    if s["weights"]["released"] or s["weights"]["restoring"]:
        raise RuntimeError("Provider released or restoring")
    return s


def batch(core, port, fixture, reverse, policies):
    sys.path.insert(0, str(Path(core) / "app"))
    import server

    server.API = int(port)
    items = cases(Path(fixture))
    if reverse == "1":
        items.reverse()

    def snapshot():
        return status(server.API)

    for policy in policies:
        salt = secrets.token_hex(16)
        for item in [WARM, *items]:
            result = measure(server, snapshot, item, policy, salt)
            if item is WARM and (
                not result["correct"] or result["counts"]["reused_tokens"] or len(result["calls"]) != 1
            ):
                raise RuntimeError("Cold namespace check failed")
            print(json.dumps(dict(policy=policy, **result), allow_nan=False), flush=True)


def guard(battery, starting=False):
    splash.production_check(allow_warning=not starting)
    power = subprocess.check_output(["/usr/bin/pmset", "-g", "batt"], text=True)
    mode = subprocess.check_output(["/usr/bin/pmset", "-g"], text=True)
    charge = re.search(r"(\d+)%", power)
    expected = "'Battery Power'" if battery else "'AC Power'"
    if (
        expected not in power.splitlines()[0]
        or (battery and (not charge or int(charge[1]) < 60))
        or not re.search(r"lowpowermode\s+0\b", mode)
    ):
        raise RuntimeError("Unstable power, low battery or low power mode")
    return int(charge[1]) if charge else None


def launch(args, folder, policies, reverse, deadline):
    charge = guard(args.battery, starting=True)
    port = splash.free_port()
    if port in (*splash.PRODUCTION, 8863):
        raise RuntimeError("Reserved port")
    started = monotonic()
    try:
        with TemporaryDirectory(prefix="studio-pair-") as tmp, ExitStack() as stack:
            env = dict(
                os.environ,
                SPLASH_DATA_DIR=tmp,
                TMPDIR=tmp,
                HF_HUB_OFFLINE="1",
                PYTHONDONTWRITEBYTECODE="1",
            )
            for key in ("SPLASH_API_KEY", "TENSOR_MLX_PREFIX_KEY", "TENSOR_PROOF_COLD_PREFIX"):
                env.pop(key, None)
            log = stack.enter_context((folder / "engine.log").open("x"))
            provider = splash.spawn(stack, splash.launcher(args, SETTING, port), env, args.core, log)
            splash.wait_ready(
                provider, port, "ready", min(deadline, started + 150), lambda: guard(args.battery)
            )
            initial = status(port)
            identity = initial["identity"]
            if initial["requests"]["submitted"] != 0:
                raise RuntimeError("Fresh engine required")
            meta = {
                "model": args.model.name,
                "policies": policies,
                "reverse": reverse,
                "battery": charge,
                "setup": monotonic() - started,
                "instance": initial["instance"]["id"],
                "layout": identity["cache"]["loaded_model_layout_sha256"],
                "target": identity["kv"]["target_model_sha256"],
                "build": identity["cache"]["build_id"],
            }
            output = stack.enter_context((folder / "samples.jsonl").open("x"))
            command = [
                str(args.python),
                "-I",
                "-B",
                str(Path(__file__).resolve()),
                "batch",
                str(args.core),
                str(port),
                str(args.fixture),
                str(int(reverse)),
                *policies,
            ]
            child = splash.spawn(stack, command, env, args.core, output)
            while child.poll() is None:
                guard(args.battery)
                if provider.poll() is not None or monotonic() >= deadline:
                    raise RuntimeError("Time or process limit")
                status(port)
                sleep(1)
            if child.returncode:
                raise RuntimeError("Incomplete measurement")
            end = status(port)
            if end["identity"] != identity or end["instance"]["id"] != meta["instance"]:
                raise RuntimeError("Engine changed")
            meta.update(completed=end["requests"]["completed"], end_battery=guard(args.battery))
    finally:
        if splash.listening(port):
            raise RuntimeError("Isolated listener remained after cleanup")
    meta.update(wall=monotonic() - started)
    splash.write(folder / "launch.json", meta)
    print(folder.name, meta["model"], policies, round(meta["wall"], 1), flush=True)


def run(args):
    os.umask(0o077)
    args.python = args.core / "runtime/python/bin/python3"
    plan = list(schedule(args.models, args.fresh))
    if len({p.name for p in args.models}) != len(args.models):
        raise ValueError("Model folders must have distinct names")
    items = cases(args.fixture)
    print(
        len(plan),
        "launches,",
        len(items) * 4 * len(args.models),
        "scored turns, diagnostic only",
        flush=True,
    )
    if not args.run:
        return
    guard(args.battery, starting=True)
    args.evidence.mkdir(parents=True, exist_ok=False)
    digest = splash.digest(args.fixture)
    start = monotonic()
    for i, (model, policies, reverse) in enumerate(plan):
        for _ in range(30):
            try:
                splash.host_check()
                break
            except RuntimeError:
                guard(args.battery)
                sleep(1)
        if monotonic() - start > 545 or digest != splash.digest(args.fixture):
            raise RuntimeError("Budget or fixture changed")
        args.model = model
        folder = args.evidence / str(i + 1)
        folder.mkdir()
        launch(args, folder, policies, reverse, start + 590)
    guard(args.battery)
    if digest != splash.digest(args.fixture):
        raise RuntimeError("Fixture changed")
    from explore_report import summarize

    report = summarize(args.evidence, plan, items)
    report.update(
        seconds=monotonic() - start,
        fixture=digest,
        battery=args.battery,
        fresh=args.fresh,
        diagnostic_only=True,
    )
    splash.write(args.evidence / "summary.json", report)


if __name__ == "__main__":
    if sys.argv[1:2] == ["batch"]:
        batch(*sys.argv[2:6], sys.argv[6:])
    else:
        parser = argparse.ArgumentParser(description=__doc__)
        for name in ("core", "draft", "fixture", "evidence"):
            parser.add_argument("--" + name, required=True, type=lambda s: Path(s).resolve())
        parser.add_argument(
            "--model", required=True, type=lambda s: Path(s).resolve(), dest="models", action="append"
        )
        parser.add_argument("--fresh", action="store_true", help="Launch a new worker for each policy")
        parser.add_argument("--battery", action="store_true", help="Battery-only, at least 60 percent")
        parser.add_argument("--run", action="store_true")
        signal.signal(signal.SIGTERM, splash.interrupted)
        run(parser.parse_args())
