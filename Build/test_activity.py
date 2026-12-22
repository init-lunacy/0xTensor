"""Exercise both packaged routers without binding ports or launching an engine."""

import contextlib
import json
from pathlib import Path
import socket
import sys
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / "Service/app"), str(ROOT / "Resources/Routing")]
import server
import apex


def delta(values):
    return b"data: " + json.dumps({"choices": [{"delta": values}]}).encode()


class ActivityTests(unittest.TestCase):
    def run_turn(self, router, *, phases, calculate=False, **extra):
        frames = []
        responses = [[delta({"content": "OK"})]]
        if calculate:
            tool = {"id": "1", "function": {"name": "calculate",
                    "arguments": json.dumps({"expression": "2+2"})}}
            responses.insert(0, [delta({"tool_calls": [tool]})])

        @contextlib.contextmanager
        def local(path, request, **options):
            self.assertEqual(path, "/v1/chat/completions")
            self.assertNotIn("work", request)
            yield responses.pop(0)

        body = {"messages": [{"role": "user", "content": "Check the result"}],
                "reasoning_effort": "low", "mode": "local", **extra}
        with patch.object(router, "local", local), patch.object(router, "count_tokens", return_value=16):
            router.respond(body, frames.append, phases=phases)
        self.assertFalse(responses)
        return frames

    def test_header_opts_in_through_both_http_handlers(self):
        body = json.dumps({"mode": "local", "memory": {"notes": ["fixture"]},
                           "messages": [{"role": "user", "content": "Check the result"}]}).encode()
        for router in (server, apex):
            for enabled in (True, False):
                host = f"{router.HOST}:{router.PORT}"
                headers = ("POST /v1/chat/completions HTTP/1.0\r\n"
                           f"Host: {host}\r\nContent-Type: application/json\r\n"
                           f"Content-Length: {len(body)}\r\n")
                if enabled:
                    headers += "X-Tensor-Activity: 1\r\n"
                client, peer = socket.socketpair()
                with client, peer, patch.object(router, "local",
                        return_value=contextlib.nullcontext([delta({"content": "answer"})])):
                    client.settimeout(2)
                    client.sendall((headers + "\r\n").encode() + body)
                    router.Handler(peer, (router.HOST, 1), None)
                    peer.shutdown(socket.SHUT_WR)
                    with client.makefile("rb") as stream:
                        response = stream.read()
                self.assertIn(b"200 OK", response)
                self.assertIn(b'"content": "answer"', response)
                self.assertIn(b"data: [DONE]", response)
                self.assertEqual(b'"work": "memory"' in response, enabled)
                self.assertNotIn(b"fixture", response)

    def test_tool_edges_do_not_change_chat(self):
        for router in (server, apex):
            standard = self.run_turn(router, phases=False, calculate=True)
            active = self.run_turn(router, phases=True, calculate=True)
            self.assertEqual([e["work"] for e in active if "work" in e], ["tool", "thinking"])
            for event in active:
                event.pop("work", None)
            self.assertEqual(standard, [e for e in active if e])

    def test_retrieval_and_images(self):
        def retrieve(query, plan, notice):
            notice("A", work="search")
            notice("B", work="reading")
            return "evidence"

        for router in (server, apex):
            with patch.object(router, "research", retrieve):
                web = self.run_turn(router, phases=True, mode="web")
            self.assertEqual([e["work"] for e in web if "work" in e][:2], ["search", "reading"])
            memory = self.run_turn(router, phases=True, memory={"notes": ["test note"]})
            self.assertIn({"work": "memory"}, memory)
            picture = [{"type": "text", "text": "Check"}, {"type": "image_url", "image_url": {"url": "fixture"}}]
            image = self.run_turn(router, phases=True, messages=[{"role": "user", "content": picture}])
            self.assertIn({"work": "image"}, image)


if __name__ == "__main__":
    unittest.main()
