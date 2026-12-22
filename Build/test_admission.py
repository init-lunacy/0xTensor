"""Exercise both real HTTP handlers with socketpairs and disposable gate files."""
import contextlib
import fcntl
import io
import json
import os
from pathlib import Path
import socket
import socketserver
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / 'Service/app'), str(ROOT / 'Resources/Routing')]
from lifecycle import Admission
import server
import apex


class AdmissionTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / 'launch'
        self.path.write_bytes(b'closed\n')
        self.path.chmod(0o600)
        self.owner = self.path.open('r+b', buffering=0)
        self.gates = []

    def tearDown(self):
        for gate in self.gates:
            if gate.pin is not None:
                os.close(gate.pin)
        self.owner.close()
        self.tmp.cleanup()

    def gate(self, path=None):
        with patch.dict(os.environ, {'TENSOR_ADMISSION': str(path or self.path)}):
            value = Admission()
        self.gates.append(value)
        return value

    def mark(self, value):
        fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
        self.owner.seek(0)
        self.owner.write(value)
        self.owner.truncate()
        os.fsync(self.owner.fileno())
        fcntl.flock(self.owner, fcntl.LOCK_UN)

    def exchange(self, router, gate, body=None, method='POST', headers=None, respond=None):
        body = body if body is not None else json.dumps({'messages': [{'role': 'user', 'content': 'Check the result'}], 'mode': 'local', 'reasoning_effort': 'low'}).encode()
        head = {'Host': f'{router.HOST}:{router.PORT}', 'Content-Type': 'application/json', 'Content-Length': str(len(body)), **(headers or {})}
        path = '/v1/models' if method == 'GET' else '/v1/chat/completions'
        request = (f'{method} {path} HTTP/1.0\r\n' + ''.join(f'{k}: {v}\r\n' for k,v in head.items()) + '\r\n').encode() + (body if method == 'POST' else b'')
        client, peer = socket.socketpair()
        client.settimeout(3)
        errors = []
        def run():
            try:
                router.Handler(peer, (router.HOST, 1), None)
            except BaseException as e:
                errors.append(e)
            finally:
                peer.close()
        def answer(payload, emit, check, **kw):
            emit({'choices': [{'delta': {'content': 'answer'}}]})
        with patch.object(router, 'ADMISSION', gate), patch.object(router, 'respond', respond or answer):
            t = threading.Thread(target=run)
            t.start()
            client.sendall(request)
            result = b''
            while True:
                part = client.recv(65536)
                if not part:
                    break
                result += part
            client.close()
            t.join(3)
            self.assertFalse(t.is_alive())
            self.assertEqual(errors, [])
        return result

    @staticmethod
    def status(response):
        return int(response.split(b'\r\n', 1)[0].split()[1])

    def test_candidate_closed_and_cli_metadata_opaque(self):
        for router in (server, apex):
            gate = self.gate()
            for marker in (b'closed\n', b'open\ninvalid', b'', b'open'):
                self.mark(marker)
                self.assertEqual(self.status(self.exchange(router, gate)), 503)
            fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with patch.object(router, 'local', side_effect=AssertionError('candidate backend exposed')):
                response = self.exchange(router, gate, method='GET')
            self.assertEqual(self.status(response), 200)
            self.assertEqual(json.loads(response.split(b'\r\n\r\n')[1]), {'object':'list','data':[],'admission':'closed'})
            self.assertNotIn(str(self.path).encode(), response)
            fcntl.flock(self.owner, fcntl.LOCK_UN)

    def test_open_models_binding_and_stale_posts(self):
        self.mark(b'open\n')
        for router in (server, apex):
            gate = self.gate()
            data = {'data': [{'id': 'fixture', 'input_modalities': ['text']}]}
            with patch.object(router, 'local', return_value=contextlib.nullcontext(io.BytesIO(json.dumps(data).encode()))):
                response = self.exchange(router, gate, method='GET')
            model = json.loads(response.split(b'\r\n\r\n')[1])['data'][0]
            self.assertEqual(model['binding'], gate.binding)
            self.assertEqual(model['id'], 'fixture')
            for binding, expected in ((gate.binding, 200), ('old-launch', 409), (None, 409)):
                response = self.exchange(router, gate, body=json.dumps({'model_binding': binding}).encode())
                self.assertEqual(self.status(response), expected)
                if expected == 409:
                    self.assertNotIn(b'text/event-stream', response)
            self.assertEqual(self.status(self.exchange(router, gate)), 200)
            newer = self.gate()
            self.assertNotEqual(newer.binding, gate.binding)
            self.assertEqual(self.status(self.exchange(router, newer, body=json.dumps({'model_binding':gate.binding}).encode())), 409)

    def test_old_tab_must_refresh_before_using_replacement(self):
        self.mark(b'open\n')
        for router in (server, apex):
            gate = self.gate()
            browser = {'Origin': f'http://{router.HOST}:{router.PORT}'}
            old = self.exchange(router, gate, headers=browser)
            self.assertEqual(self.status(old), 409)
            self.assertIn('draft', json.loads(old.split(b'\r\n\r\n')[1])['error']['message'])
            body = json.dumps({'model_binding': gate.binding}).encode()
            self.assertEqual(self.status(self.exchange(router, gate, body=body, headers=browser)), 200)
            self.assertEqual(self.status(self.exchange(router, gate)), 200)

    def test_body_validation_before_stream_headers(self):
        self.mark(b'open\n')
        for router in (server, apex):
            gate = self.gate()
            for body in (b'{', b'[]', b'null', b'\xff'):
                response = self.exchange(router, gate, body=body)
                self.assertEqual(self.status(response), 400)
                self.assertNotIn(b'text/event-stream', response)
            for n, expected in (('NaN',400), ('0',413), (str(128*1024*1024+1),413)):
                self.assertEqual(self.status(self.exchange(router, gate, headers={'Content-Length':n})), expected)

    def test_admission_covers_incomplete_body_before_http_200(self):
        self.mark(b'open\n')
        for router in (server, apex):
            gate = self.gate()
            entered = threading.Event()
            enter = gate.enter
            @contextlib.contextmanager
            def observed_enter():
                with enter() as admitted:
                    entered.set()
                    yield admitted
            client, peer = socket.socketpair()
            client.settimeout(2)
            body = b'{"messages":[]}'
            head = (f'POST /v1/chat/completions HTTP/1.0\r\nHost: {router.HOST}:{router.PORT}\r\nContent-Type: application/json\r\nContent-Length: {len(body)}\r\n\r\n').encode()
            def run():
                try:
                    router.Handler(peer, (router.HOST, 1), None)
                finally:
                    peer.close()
            with patch.object(router, 'ADMISSION', gate), patch.object(gate, 'enter', observed_enter), patch.object(router, 'respond', lambda *a, **kw: None):
                t = threading.Thread(target=run)
                t.start()
                try:
                    client.sendall(head)
                    self.assertTrue(entered.wait(2))
                    with self.assertRaises(BlockingIOError):
                        fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
                    # The handler is blocked on the body and has emitted no status.
                    import select
                    self.assertEqual(select.select([client], [], [], 0)[0], [])
                    client.sendall(body)
                    response = b''
                    while True:
                        part = client.recv(65536)
                        if not part:
                            break
                        response += part
                    self.assertEqual(self.status(response), 200)
                finally:
                    client.close()
                    t.join(3)
                    self.assertFalse(t.is_alive())
            fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
            fcntl.flock(self.owner, fcntl.LOCK_UN)

    def test_missing_replaced_symlink_and_nonprivate_fail_closed(self):
        gate = self.gate()
        self.path.unlink()
        for stage in ('missing','replaced'):
            if stage == 'replaced':
                self.path.write_bytes(b'open\n');self.path.chmod(0o600)
            with gate.enter() as admitted:
                self.assertFalse(admitted)
        link = Path(self.tmp.name)/'link'
        link.symlink_to(self.path)
        with self.gate(link).enter() as admitted:
            self.assertFalse(admitted)
        self.path.chmod(0o644)
        with self.gate().enter() as admitted:
            self.assertFalse(admitted)
        with patch.dict(os.environ, {'TENSOR_ADMISSION': ''}):
            empty = Admission()
        with empty.enter() as admitted:
            self.assertFalse(admitted)

    def test_unmanaged_legacy_and_fresh_binding(self):
        with patch.dict(os.environ):
            os.environ.pop('TENSOR_ADMISSION', None)
            first, second = Admission(), Admission()
        self.assertNotEqual(first.binding, second.binding)
        for router in (server, apex):
            self.assertEqual(self.status(self.exchange(router, first)), 200)
            self.assertEqual(self.status(self.exchange(router, second, body=json.dumps({'model_binding':first.binding}).encode())), 409)

    def test_separate_thread_readers_hold_until_last_reader(self):
        self.mark(b'open\n')
        gate = self.gate()
        with gate.enter() as first:
            with gate.enter() as second:
                self.assertTrue(first and second)
                with self.assertRaises(BlockingIOError):
                    fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaises(BlockingIOError):
                fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)

    def test_whole_actual_tool_turn_and_stream_completion(self):
        self.mark(b'open\n')
        for router in (server, apex):
            gate = self.gate()
            responses = [[b'data: '+json.dumps({'choices':[{'delta':{'tool_calls':[{'id':'one','function':{'name':'calculate','arguments':'{"expression":"2+2"}'}}]}}]}).encode()], [b'data: '+json.dumps({'choices':[{'delta':{'content':'four'}}]}).encode()]]
            seen = []
            def busy():
                with self.assertRaises(BlockingIOError):
                    fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
                seen.append('held')
            @contextlib.contextmanager
            def local(path, body=None, **kw):
                busy()  # prefill and final generation
                yield responses.pop(0)
            def calc(expression):
                busy()  # backend is idle between generations
                return '4'
            original = router.respond
            def respond(*args, **kw):
                emit = args[1]
                def checked_emit(value):
                    busy();emit(value)
                return original(args[0], checked_emit, *args[2:], **kw)
            write = socketserver._SocketWriter.write
            def checked_write(stream, data):
                if data == b'data: [DONE]\n\n':
                    busy();seen.append('done')
                return write(stream, data)
            with patch.object(router, 'local', local), patch.object(router, 'calc', calc), patch.object(socketserver._SocketWriter, 'write', checked_write):
                response = self.exchange(router, gate, respond=respond)
            self.assertIn(b'four', response)
            self.assertIn(b'[DONE]', response)
            self.assertGreaterEqual(len(seen), 4)
            self.assertIn('done', seen)
            fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
            fcntl.flock(self.owner, fcntl.LOCK_UN)

    def test_cross_process_turn_crash_and_owner_crash_marker(self):
        self.mark(b'open\n')
        code = 'from lifecycle import Admission; g=Admission(); c=g.enter(); print(c.__enter__(),flush=True); input()'
        env = dict(os.environ, TENSOR_ADMISSION=str(self.path), PYTHONPATH=str(ROOT/'Service/app'))
        child = subprocess.Popen([sys.executable,'-B','-c',code], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)
        try:
            self.assertEqual(child.stdout.readline().strip(), 'True')
            with self.assertRaises(BlockingIOError):
                fcntl.flock(self.owner, fcntl.LOCK_EX | fcntl.LOCK_NB)
        finally:
            child.kill();child.communicate(timeout=3)
        # Kernel releases a crashed request's lock; close/commit marker remains durable.
        self.mark(b'closed\n')
        self.owner.close()  # coordinator death must not open an uncommitted candidate
        self.owner = self.path.open('r+b', buffering=0)
        with self.gate().enter() as admitted:
            self.assertFalse(admitted)
        # A delayed request associated with an old inode cannot open a new gate.
        old = self.gate()
        self.path.unlink();self.path.write_bytes(b'open\n');self.path.chmod(0o600)
        with old.enter() as admitted:
            self.assertFalse(admitted)


if __name__ == '__main__':
    unittest.main()
