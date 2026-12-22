"""Portable trust-boundary tests; optional real inference on the pinned tiny public GGUF."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location('llama_host', ROOT / 'Build/LlamaHost.py')
host = importlib.util.module_from_spec(spec)
spec.loader.exec_module(host)
MODEL_SHA = '2eda49203f2f044f3dddf29a7dd7cc861ef5a0340f518a19613d73ba6d9c06b6'


def seal(contents):
    (contents / 'Resources/Llama.json').write_text(json.dumps({
        path.name: host.digest_file(path) for path in (contents / 'Frameworks/llama').iterdir()
    }))


class PortableTrustTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.contents = Path(self.temp.name) / 'Test.app/Contents'
        self.resources = self.contents / 'Resources'
        self.runtime = self.contents / 'Frameworks/llama'
        self.resources.mkdir(parents=True)
        self.runtime.mkdir(parents=True)
        (self.contents / 'Info.plist').write_bytes(plistlib.dumps({'StudioLlamaBundled': True}))
        (self.runtime / 'llama-server').write_bytes(b'fixture server')
        (self.runtime / 'llama-server').chmod(0o755)
        (self.runtime / 'libllama.dylib').write_bytes(b'fixture library')
        seal(self.contents)

    def test_selects_verified_bundle_without_docker(self):
        self.assertEqual(host.verified_binary(self.resources), str(self.runtime / 'llama-server'))

    def test_rejects_changed_library_and_extra_components(self):
        (self.runtime / 'libllama.dylib').write_bytes(b'changed')
        with self.assertRaises(ValueError): host.verified_binary(self.resources)
        seal(self.contents)
        (self.runtime / 'injected.dylib').write_bytes(b'extra')
        with self.assertRaises(ValueError): host.verified_binary(self.resources)

    def test_rejects_links_and_does_not_fallback_when_bundle_missing(self):
        (self.runtime / 'libllama.dylib').unlink()
        (self.runtime / 'libllama.dylib').symlink_to(self.runtime / 'llama-server')
        seal(self.contents)
        with self.assertRaises(ValueError): host.verified_binary(self.resources)
        shutil.rmtree(self.runtime)
        with self.assertRaises(ValueError): host.verified_binary(self.resources)


class ContextTests(unittest.TestCase):
    def test_native_thread_acknowledgement_does_not_echo_requested_values(self):
        self.assertEqual(host.native_threads('system_info: n_threads = 4 (n_threads_batch = 6) / 10 | CPU'), (4, 6))
        self.assertEqual(host.native_threads('I cmn init: llama threadpool init, n_threads = 2'), (2, None))
        for line in ('--threads 4', 'n_threads = 4', 'system_info: n_threads = 0 (n_threads_batch = 4)',
                     'system_info: n_threads = 4 (n_threads_batch = 0)'):
            self.assertIsNone(host.native_threads(line))

    def test_proof_cache_policy_overrides_client_on_every_request(self):
        request = {'messages': [{'role': 'user', 'content': 'hello'}], 'cache_prompt': True}
        self.assertFalse(host.adapt(request, disable_prefix_cache=True)['cache_prompt'])
        self.assertTrue(host.adapt(request)['cache_prompt'])
        self.assertTrue(request['cache_prompt'])
        self.assertNotIn('cache_prompt', host.adapt({'messages': []}))

    def test_reports_effective_native_slot_capacity(self):
        self.assertEqual(host.effective_context({'default_generation_settings': {'n_ctx': 128}}), 128)
        self.assertEqual(host.effective_context({'default_generation_settings': {'n_ctx': 8192}}), 8192)
        self.assertEqual(host.effective_context({'default_generation_settings': {'n_ctx': 32768}}), 8192)
        for props in ({}, {'default_generation_settings': {'n_ctx': 0}},
                      {'default_generation_settings': {'n_ctx': True}},
                      {'default_generation_settings': {'n_ctx': '8192'}}):
            with self.assertRaises(ValueError): host.effective_context(props)


def smoke(model):
    model = Path(model).resolve()
    if host.digest_file(model) != MODEL_SHA:
        raise ValueError('Smoke requires the pinned official stories15M-q8_0.gguf')
    with tempfile.TemporaryDirectory(prefix='maxplus-llama-smoke-') as temp:
        contents = Path(temp) / 'Test.app/Contents'
        resources = contents / 'Resources'
        resources.mkdir(parents=True)
        (contents / 'Info.plist').write_bytes(plistlib.dumps({'StudioLlamaBundled': True}))
        subprocess.run(['zsh', str(ROOT / 'Build/Distribution/Llama.zsh'), str(contents.parent)], check=True, cwd=ROOT)
        seal(contents)
        with socket.socket() as probe:
            probe.bind(('127.0.0.1', 0))
            port = probe.getsockname()[1]
        # Import by absolute file path; the adapter permits no environment override in production.
        command = (
            'import importlib.util; '
            f's=importlib.util.spec_from_file_location("host", {str(ROOT / "Build/LlamaHost.py")!r}); '
            'm=importlib.util.module_from_spec(s); s.loader.exec_module(m); '
            f'm.main({str(model)!r}, "2", "128", "on", "64", port={port}, resources={str(resources)!r})'
        )
        with (Path(temp) / 'server.log').open('w+') as log:
            process = subprocess.Popen([sys.executable, '-I', '-B', '-c', command], stdout=log, stderr=log)
            child_pid = None
            base = f'http://127.0.0.1:{port}/'
            try:
                for _ in range(180):
                    if process.poll() is not None:
                        log.seek(0)
                        raise RuntimeError('Adapter exited: ' + log.read()[-6000:])
                    try:
                        status = json.load(urllib.request.urlopen(base + 'status', timeout=1))
                        assert status['maximum_context_tokens'] == 128, 'Tiny fixture must report its actual native slot capacity'
                        assert status['memory_actual']['current_bytes'] > 1 << 20, status
                        assert status['memory_actual']['peak_bytes'] >= status['memory_actual']['current_bytes']
                        break
                    except OSError: time.sleep(0.2)
                else: raise TimeoutError('Portable model load timed out')
                children = subprocess.check_output(['pgrep', '-P', str(process.pid)], text=True).split()
                assert len(children) == 1, children
                child_pid = int(children[0])
                request = urllib.request.Request(base + 'v1/chat/completions', data=json.dumps({
                    'messages': [{'role': 'user', 'content': 'Once upon a time'}],
                    'max_tokens': 8, 'stream': False, 'temperature': 0,
                }).encode(), headers={'Content-Type': 'application/json'})
                result = json.load(urllib.request.urlopen(request, timeout=30))
                assert result['choices'][0]['message']['content'], result
                assert result['usage']['completion_tokens'] > 0, result
                # Browser-origin requests must not cross the loopback boundary.
                try:
                    urllib.request.urlopen(urllib.request.Request(base + 'status', headers={'Origin': 'https://example.com'}))
                    raise AssertionError('Origin accepted')
                except urllib.error.HTTPError as error: assert error.code == 403
                print(json.dumps({'result': 'PASS', 'port': port, 'model_sha256': MODEL_SHA,
                    'output_tokens': result['usage']['completion_tokens'],
                    'memory_bytes': status['memory_actual']['current_bytes'],
                    'text': result['choices'][0]['message']['content']}))
            finally:
                process.terminate()
                process.wait(timeout=10)
                if child_pid is not None:
                    try: os.kill(child_pid, 0)
                    except ProcessLookupError: pass
                    else: raise AssertionError('Native server survived graceful stop')
                with socket.socket() as probe:
                    assert probe.connect_ex(('127.0.0.1', port)) != 0, 'Adapter listener survived stop'


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--smoke': smoke(sys.argv[2])
    else: unittest.main()
