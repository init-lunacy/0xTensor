"""Local compatibility bridge. The native engine is private to this process."""

import ctypes
import http.client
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

BINARY = "/Applications/Docker.app/Contents/Resources/model-runner/bin/com.docker.llama-server"
PORT = 8864


class PrivateConnection(http.client.HTTPConnection):
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(self.timeout)
        self.sock.connect(str(self.host_path))


def adapt(data):
    req = dict(data)
    req["model"] = "swift-heretic-max"
    req.pop("thinking_token_budget", None)
    req.pop("reasoning_effort", None)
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
            self.headers.get("Host") == f"127.0.0.1:{PORT}" and self.headers.get("Origin") is None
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
                    "maximum_context_tokens": 8192,
                    "thermal_state": "unreported",
                    "memory_pressure": "unreported",
                    "metrics": {},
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
            req = adapt(json.loads(self.rfile.read(n)))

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


def main(model, threads, batch, flash, microbatch=None):
    microbatch = batch if microbatch is None else microbatch
    if Path(model).stat().st_size > 22 << 30:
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
        child = subprocess.Popen(
            [
                BINARY,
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
            ]
        )
        try:
            signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
            for _ in range(750):
                if child.poll() is not None:
                    raise RuntimeError("This llama.cpp build rejected the checkpoint.")
                if path.exists():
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
            with ThreadingHTTPServer(("127.0.0.1", PORT), Handler) as srv:
                srv.path = path
                srv.gate = threading.Lock()
                srv.timeout = 0.15
                srv.peak = 0
                while child.poll() is None:
                    srv.current = memory(child.pid)
                    srv.peak = max(srv.peak, srv.current)
                    if srv.peak > 22 << 30:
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


if __name__ == "__main__":
    main(*sys.argv[1:])
