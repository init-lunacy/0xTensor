"""Tie local inference and network reads to the requesting chat tab."""

import contextlib
import contextvars
import select
import socket
import threading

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
