"""Local compatibility bridge. The native engine is private to this process."""

import ctypes
import http.client
import hashlib
import os
import plistlib
import re
import stat
import json
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

MEMORY_LIMIT = 22 << 30
DOCKER_BINARY = "/Applications/Docker.app/Contents/Resources/model-runner/bin/com.docker.llama-server"


def digest_file(path):
    value = hashlib.sha256()
    with Path(path).open("rb") as source:
        for block in iter(lambda: source.read(1 << 20), b""):
            value.update(block)
    return value.hexdigest()


def verified_binary(resources=None):
    resources = Path(resources) if resources else Path(__file__).resolve().parent
    info = resources.parent / "Info.plist"
    metadata = plistlib.loads(info.read_bytes()) if info.is_file() else {}
    if metadata.get("StudioLlamaBundled") is True:
        folder = resources.parent / "Frameworks/llama"
        if folder.is_symlink() or not folder.is_dir():
            raise ValueError("Bundled llama.cpp is unavailable")
        manifest = json.loads((resources / "Llama.json").read_text())
        if not isinstance(manifest, dict) or "llama-server" not in manifest or not manifest:
            raise ValueError("Invalid llama.cpp manifest")
        entries = list(folder.iterdir())
        if {entry.name for entry in entries} != set(manifest):
            raise ValueError("Bundled llama.cpp inventory changed")
        for name, digest in manifest.items():
            if not isinstance(name, str) or Path(name).name != name or name in (".", ".."):
                raise ValueError("Invalid llama.cpp manifest path")
            path = folder / name
            if path.is_symlink() or not path.is_file() or not isinstance(digest, str):
                raise ValueError("Invalid llama.cpp component")
            if digest_file(path) != digest:
                raise ValueError("Bundled llama.cpp component changed")
        binary = folder / "llama-server"
    else:
        binary = Path(DOCKER_BINARY)
        pin = metadata.get("StudioLlamaSHA")
        if not pin or not binary.is_file():
            raise ValueError("The configured Docker llama.cpp engine is unavailable")
        if digest_file(binary) != pin:
            raise ValueError("The configured Docker llama.cpp engine changed")
    if not os.access(binary, os.X_OK):
        raise ValueError("llama.cpp is not executable")
    return str(binary)
PORT = 8864


class PrivateConnection(http.client.HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(self.timeout)
        self.sock.connect(str(self.host_path))


def effective_context(props):
    value = props.get("default_generation_settings", {}).get("n_ctx")
    if type(value) is not int or not 1 <= value <= 1 << 24:
        raise ValueError("Cannot confirm llama.cpp context capacity")
    return min(value, 8192)


def read_context(path):
    connection = PrivateConnection("localhost", timeout=5)
    connection.host_path = path
    try:
        connection.request("GET", "/props")
        response = connection.getresponse()
        if response.status != 200:
            raise ValueError("Cannot confirm llama.cpp context capacity")
        return effective_context(json.load(response))
    finally:
        connection.close()


def native_threads(line):
    """Observe native configuration, never infer it from launcher arguments."""
    match = re.search(r"system_info: n_threads = (\d+) \(n_threads_batch = (\d+)\)", line)
    if match and all(0 < int(value) <= 65536 for value in match.groups()):
        return tuple(map(int, match.groups()))
    # Newer pinned builds report the initialized pool, without a batch count.
    match = re.search(r"llama threadpool init, n_threads = (\d+)(?:\D|$)", line)
    if match and 0 < int(match[1]) <= 65536:
        return int(match[1]), None
    return None


def adapt(data, disable_prefix_cache=False):
    req = dict(data)
    req["model"] = "swift-heretic-max"
    req.pop("thinking_token_budget", None)
    req.pop("reasoning_effort", None)
    if disable_prefix_cache:
        # Applied to ordinary chat too: a router cannot drop proof isolation.
        req["cache_prompt"] = False
    req["max_tokens"] = min(int(req.get("max_tokens", 4096)), 4096)
    if any(not isinstance(m.get("content", ""), (str, type(None))) for m in req["messages"]):
        raise ValueError("This GGUF adapter supports text only.")
    return req


def memory(pid):
    # Darwin sys/resource.h, rusage_info_v0. Use named fields, including the wakeup counters.
    class Usage(ctypes.Structure):
        _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [
            (field, ctypes.c_uint64)
            for field in (
                "user",
                "system",
                "idle",
                "interrupt",
                "pageins",
                "wired",
                "resident",
                "footprint",
                "start",
                "exit",
            )
        ]

    buf = Usage()
    if ctypes.CDLL(None).proc_pid_rusage(pid, 0, ctypes.byref(buf)) != 0:
        raise OSError("Could not measure llama.cpp memory.")
    return max(buf.resident, buf.footprint)


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def send_json(self, data, status=200):
        payload = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def permitted(self):
        return (
            self.headers.get("Host") == f"127.0.0.1:{self.server.server_port}" and self.headers.get("Origin") is None
        )

    def do_GET(self):
        if not self.permitted():
            return self.send_error(403)
        if self.path == "/ready":
            return self.send_json({"ready": True})
        if self.path == "/v1/models":
            return self.send_json({"data": [{"id": "swift-heretic-max", "object": "model"}]})
        if self.path == "/status":
            srv = self.server
            return self.send_json(
                {
                    "weights": {"released": False, "restoring": False},
                    "active_requests": [{}] if srv.gate.locked() else [],
                    "memory_actual": {"current_bytes": srv.current, "peak_bytes": srv.peak},
                    "memory_governor": {"limit_bytes": MEMORY_LIMIT},
                    "maximum_context_tokens": srv.context,
                    "thermal_state": "unreported",
                    "memory_pressure": "unreported",
                    "metrics": {},
                    "provider_settings": srv.provider_settings,
                }
            )
        self.send_error(404)

    def do_POST(self):
        if not self.permitted() or self.path not in (
            "/v1/chat/completions",
            "/v1/chat/completions/count_tokens",
        ):
            return self.send_error(403)
        if not self.server.gate.acquire(blocking=False):
            return self.send_json({"error": {"message": "Engine busy"}}, 429)
        conn = PrivateConnection("localhost", timeout=600)
        conn.host_path = self.server.path
        started = False
        try:
            n = int(self.headers.get("Content-Length", "0"))
            if not 0 < n <= 2 << 20:
                raise ValueError("Invalid text request")
            req = adapt(json.loads(self.rfile.read(n)), self.server.disable_prefix_cache)

            def call(path, obj):
                conn.request(
                    "POST", path, json.dumps(obj).encode(), {"Content-Type": "application/json"}
                )
                return conn.getresponse()

            if self.path.endswith("count_tokens"):
                text = json.load(call("/apply-template", req))["prompt"]
                tokens = json.load(call("/tokenize", {"content": text, "parse_special": True}))[
                    "tokens"
                ]
                return self.send_json({"input_tokens": len(tokens)})
            response = call(self.path, req)
            started = True
            self.send_response(response.status)
            self.send_header("Content-Type", response.getheader("Content-Type", "application/json"))
            self.end_headers()
            while block := response.read1(8192):
                self.wfile.write(block)
                self.wfile.flush()
        except (ValueError, TypeError, KeyError, OSError, http.client.HTTPException) as exc:
            if not started:
                self.send_json({"error": {"message": str(exc)}}, 400)
        finally:
            conn.close()
            self.server.gate.release()


def main(model, threads, batch, flash, microbatch=None, *, port=PORT, resources=None):
    binary = verified_binary(resources)
    if not isinstance(port, int) or not 1024 <= port <= 65535:
        raise ValueError("Invalid adapter port")
    microbatch = batch if microbatch is None else microbatch
    if Path(model).stat().st_size > MEMORY_LIMIT:
        raise ValueError("GGUF exceeds the 22 GiB engine budget.")
    if (
        threads not in ("2", "4", "6", "8")
        or batch not in ("128", "256", "512")
        or microbatch not in ("64", batch)
        or flash not in ("on", "off")
    ):
        raise ValueError("Invalid llama.cpp settings")
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="studio-") as tmp:
        path = Path(tmp) / "llama.sock"
        disable_prefix_cache = os.environ.get("TENSOR_PROOF_COLD_PREFIX") == "1"
        settings = {"provider": "llama.cpp", "threads": None, "threads_batch": None,
                    "verification": "unreported", "prefix_cache_policy":
                    "disabled-for-proof" if disable_prefix_cache else "provider-default"}
        observed = threading.Event()
        child = subprocess.Popen(
            [
                binary,
                "--model",
                model,
                "--host",
                str(path),
                "--alias",
                "swift-heretic-max",
                "--no-webui",
                "--jinja",
                "--ctx-size",
                "8192",
                "--parallel",
                "1",
                "--gpu-layers",
                "99",
                "--threads",
                threads,
                "--batch-size",
                batch,
                "--ubatch-size",
                microbatch,
                "--flash-attn",
                flash,
            ],
            env={k: v for k, v in os.environ.items() if not k.startswith(("DYLD_", "GGML_", "LLAMA_"))},
            stderr=subprocess.PIPE,
        )
        def observe():
            # Drain continuously; retain no prompts or unbounded native logs.
            for raw in iter(child.stderr.readline, b""):
                line = raw.decode("utf-8", errors="replace")
                values = native_threads(line)
                if values is not None:
                    if values[1] is None and settings['threads'] == values[0]:
                        values = (values[0], settings['threads_batch'])
                    settings.update(threads=values[0], threads_batch=values[1], verification="native-startup")
                    observed.set()
                sys.stderr.write(line)
            child.stderr.close()
        observer = threading.Thread(target=observe, daemon=True)
        observer.start()
        try:
            signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
            for _ in range(750):
                if child.poll() is not None:
                    raise RuntimeError("This llama.cpp build rejected the checkpoint.")
                if path.exists():
                    details = path.lstat()
                    if not stat.S_ISSOCK(details.st_mode) or details.st_uid != os.getuid():
                        raise RuntimeError("Untrusted llama.cpp socket")
                    c = PrivateConnection("localhost", timeout=1)
                    c.host_path = path
                    try:
                        c.request("GET", "/health")
                        if c.getresponse().status == 200:
                            break
                    except OSError:
                        pass
                    finally:
                        c.close()
                time.sleep(0.2)
            else:
                raise RuntimeError("Model load timed out")
            with ThreadingHTTPServer(("127.0.0.1", port), Handler) as srv:
                srv.daemon_threads = True
                srv.path = path
                srv.context = read_context(path)
                observed.wait(timeout=1)
                srv.provider_settings = dict(settings)
                srv.disable_prefix_cache = disable_prefix_cache
                srv.gate = threading.Lock()
                srv.timeout = 0.15
                srv.peak = 0
                while child.poll() is None:
                    srv.current = memory(child.pid)
                    srv.peak = max(srv.peak, srv.current)
                    if srv.peak > MEMORY_LIMIT:
                        raise RuntimeError("Exceeded local memory budget")
                    srv.handle_request()
        finally:
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait()
            observer.join(timeout=1)


if __name__ == "__main__":
    main(*sys.argv[1:])
