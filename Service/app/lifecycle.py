"""Tie local inference and network reads to the requesting chat tab."""

import contextlib
import contextvars
import fcntl
import http.client
import json
import os
import select
import socket
import stat
import threading
import uuid

active = contextvars.ContextVar("active", default=None)


class Lifetime:
    def __init__(self, client):
        self.client = client
        self.ended = threading.Event()
        self.lock = threading.Lock()
        self.sockets = set()

    def check(self):
        if self.ended.is_set():
            raise ConnectionResetError("Request cancelled")

    def stop(self):
        self.ended.set()
        with self.lock:
            for s in self.sockets:
                with contextlib.suppress(OSError):
                    s.shutdown(socket.SHUT_RDWR)

    def watch(self):
        while not self.ended.wait(0.18):
            try:
                if not select.select([self.client], [], [], 0)[0]:
                    continue
                if self.client.recv(1, socket.MSG_PEEK):
                    continue
            except (OSError, ValueError):
                pass
            self.stop()
            break

    @contextlib.contextmanager
    def scope(self):
        token = active.set(self)
        threading.Thread(target=self.watch, daemon=True).start()
        try:
            yield self
        finally:
            self.stop()
            active.reset(token)


@contextlib.contextmanager
def connected(conn):
    life = active.get()
    if not life:
        yield
        return
    life.check()
    conn.connect()
    s = conn.sock
    with life.lock:
        life.check()
        life.sockets.add(s)
    try:
        yield
    finally:
        with life.lock:
            life.sockets.discard(s)


class Admission:
    """One launch's gate; the app writes in place while holding LOCK_EX.

    The app creates a private, launch-unique file containing ``closed\n`` before
    starting the router. Only after durable selection commit may it write
    ``open\n`` and unlock. Never replace/reuse that path. Every admitted handler
    opens its own file description and holds LOCK_SH until its last write.
    Unmanaged launchers retain admission without a gate.
    """

    def __init__(self):
        self.path = os.environ.get("TENSOR_ADMISSION")
        self.binding = str(uuid.uuid4())
        self.identity = None
        self.pin = None
        if self.path is not None:
            try:
                self.pin = self._open()
                self.identity = self._identity(self.pin)
            except OSError:
                # A configured but unavailable gate never becomes unmanaged.
                if self.pin is not None:
                    os.close(self.pin)
                self.pin = None

    @staticmethod
    def _identity(fd):
        info = os.fstat(fd)
        return info.st_dev, info.st_ino

    def _open(self):
        # No FIFO/device blocking, symlink following or group-readable control.
        fd = os.open(self.path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
        info = os.fstat(fd)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid()
                or info.st_mode & 0o077):
            os.close(fd)
            raise OSError("Invalid admission file")
        return fd

    @contextlib.contextmanager
    def enter(self):
        if self.path is None:
            yield True
            return
        fd = None
        admitted = False
        try:
            if self.identity is not None:
                fd = self._open()
                if self._identity(fd) == self.identity:
                    fcntl.flock(fd, fcntl.LOCK_SH | fcntl.LOCK_NB)
                    admitted = os.read(fd, 8) == b"open\n"
        except OSError:
            pass
        try:
            yield admitted
        finally:
            if fd is not None:
                os.close(fd)

    @staticmethod
    def unavailable(handler):
        handler.send_response(503)
        handler.send_header("Retry-After", "1")
        handler.send_header("Cache-Control", "no-store")
        handler.end_headers()

    def models(self, handler, local):
        """Keep CLI HTTP readiness while withholding uncommitted model identity."""
        with self.enter() as admitted:
            if admitted:
                try:
                    with local(handler.path) as response:
                        value = json.load(response)
                    if not isinstance(value, dict) or not isinstance(value.get("data"), list):
                        raise ValueError("Invalid model metadata")
                    for model in value["data"]:
                        if not isinstance(model, dict):
                            raise ValueError("Invalid model metadata")
                        model["binding"] = self.binding
                except (OSError, ValueError, TypeError, http.client.HTTPException):
                    return self.unavailable(handler)
            else:
                value = {"object": "list", "data": [], "admission": "closed"}
            handler.headers_for("application/json")
            handler.wfile.write(json.dumps(value).encode())

    def chat(self, handler, respond, **options):
        """Hold admission across body read, tools and final streaming write."""
        with self.enter() as admitted:
            if not admitted:
                return self.unavailable(handler)
            try:
                length = int(handler.headers.get("Content-Length", "0"))
            except ValueError:
                return handler.send_error(400)
            if not 0 < length <= 128 * 1024 * 1024:
                return handler.send_error(413)
            try:
                raw = handler.rfile.read(length)
                if len(raw) != length:
                    return handler.send_error(400)
                payload = json.loads(raw)
                if not isinstance(payload, dict):
                    return handler.send_error(400)
            except (ValueError, UnicodeError):
                return handler.send_error(400)
            # Old browser tabs cannot identify the engine they were composed against.
            # This checks freshness only. Admission above applies to every client.
            browser = handler.headers.get("Origin") or handler.headers.get("Sec-Fetch-Site")
            needs_binding = (browser and self.path is not None) or "model_binding" in payload
            if needs_binding and payload.get("model_binding") != self.binding:
                handler.send_response(409)
                handler.send_header("Content-Type", "application/json")
                handler.send_header("Cache-Control", "no-store")
                handler.end_headers()
                message = "The local model changed. Keep a copy of your draft and reload this tab before sending."
                handler.wfile.write(json.dumps({"error": {"message": message}}).encode())
                return
            handler.headers_for("text/event-stream")

            def send(data):
                handler.wfile.write(b"data: " + json.dumps(data).encode() + b"\n\n")
                handler.wfile.flush()

            try:
                try:
                    with Lifetime(handler.connection).scope() as life:
                        respond(payload, send, life.check, **options)
                except (BrokenPipeError, ConnectionResetError):
                    return
                except (OSError, ValueError, TypeError, IndexError, KeyError,
                        AttributeError, http.client.HTTPException) as error:
                    send({"error": {"message": str(error) or "Unable to reach the local model."}})
                handler.wfile.write(b"data: [DONE]\n\n")
            except OSError:
                pass
