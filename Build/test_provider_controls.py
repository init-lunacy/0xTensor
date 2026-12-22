"""Opt-in isolated provider acknowledgement proof; fixtures only, never product ports.

No model installs or downloads. Native runtime is staged from the pinned local archive.
Reports plumbing and timing observations, not model quality or a verified speed gain.
"""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request

ROOT = Path(__file__).resolve().parent.parent


def load_host():
    spec = importlib.util.spec_from_file_location('proof_host', ROOT / 'Build/LlamaHost.py')
    host = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(host)
    return host


def free_port():
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        port = probe.getsockname()[1]
    assert port not in (8863, 8864)
    return port


def exercise(command, environment, port, expected):
    base = f'http://127.0.0.1:{port}'
    with tempfile.TemporaryFile('w+') as log:
        process = subprocess.Popen(command, env=environment, stdout=log, stderr=log)
        try:
            for _ in range(300):
                if process.poll() is not None:
                    log.seek(0)
                    raise RuntimeError(log.read()[-4000:])
                try:
                    status = json.load(urllib.request.urlopen(base + '/status', timeout=1))
                    break
                except OSError:
                    time.sleep(0.1)
            else:
                raise TimeoutError('Isolated fixture not ready')
            if status['provider_settings'] != expected:
                log.seek(0)
                raise AssertionError(str(status) + '\nNative fixture diagnostics:\n' + log.read()[-12000:])
            # Ordinary production-shaped requests; no studio seed or router policy.
            observations = []
            for index in range(3):
                prompt = 'Reply with one short greeting.'
                if expected['provider'] == 'mlx-lm':
                    prompt = ('This is a synthetic plumbing fixture. ' * 120) + prompt
                payload = {'messages': [{'role': 'user', 'content': prompt}],
                           'max_tokens': 12, 'temperature': 0, 'stream': False}
                started = time.monotonic()
                request = urllib.request.Request(base + '/v1/chat/completions',
                    data=json.dumps(payload).encode(), headers={'Content-Type': 'application/json'})
                result = json.load(urllib.request.urlopen(request, timeout=60))
                assert result['usage']['completion_tokens'] > 0, result
                if expected['provider'] == 'llama.cpp':
                    assert result.get('timings', {}).get('cache_n') == 0, 'Native prefix reuse invalidates fixture'
                else:
                    assert result['usage']['prompt_tokens'] > 512, 'Fixture must exercise every prefill step'
                observations.append({'warmup': index == 0, 'elapsed_ms': round((time.monotonic() - started) * 1000, 3),
                                     'text_sha256': hashlib.sha256(result['choices'][0]['message']['content'].encode()).hexdigest(),
                                     'output_tokens': result['usage']['completion_tokens'],
                                     'timings': result.get('timings', {})})
                later = json.load(urllib.request.urlopen(base + '/status', timeout=2))
                assert later['provider_settings'] == expected, later
                observations[-1]['memory_actual'] = later['memory_actual']
                if 'allocator_fixture' in later:
                    observations[-1]['allocator_fixture'] = later['allocator_fixture']
            return {'settings': expected, 'ordinary_chat': observations}
        finally:
            process.terminate()
            process.wait(timeout=10)
            with socket.socket() as probe:
                assert probe.connect_ex(('127.0.0.1', port)) != 0, 'Isolated listener survived'


def main(args):
    environment = dict(os.environ, TENSOR_PROOF_COLD_PREFIX='1', PYTHONDONTWRITEBYTECODE='1')
    if args.backend == 'llama':
        host = load_host()
        with tempfile.TemporaryDirectory(prefix='tensor-provider-proof-') as temporary:
            contents = Path(temporary) / 'Fixture.app/Contents'
            resources = contents / 'Resources'
            resources.mkdir(parents=True)
            (contents / 'Info.plist').write_bytes(plistlib.dumps({'StudioLlamaBundled': True}))
            subprocess.run(['zsh', str(ROOT / 'Build/Distribution/Llama.zsh'), str(contents.parent)], check=True, cwd=ROOT)
            (resources / 'Llama.json').write_text(json.dumps({
                p.name: host.digest_file(p) for p in (contents / 'Frameworks/llama').iterdir()}))
            for threads in ('2', '4'):
                port = free_port()
                code = ('import importlib.util; '
                    f's=importlib.util.spec_from_file_location("host",{str(ROOT / "Build/LlamaHost.py")!r}); '
                    'm=importlib.util.module_from_spec(s);s.loader.exec_module(m); '
                    f'm.main({str(args.model.resolve())!r},{threads!r},"128","on","64",port={port},resources={str(resources)!r})')
                result = exercise([str(args.python), '-I', '-B', '-c', code], environment, port,
                    {'provider': 'llama.cpp', 'threads': int(threads), 'threads_batch': None,
                     'verification': 'native-startup', 'prefix_cache_policy': 'disabled-for-proof'})
                print(json.dumps(result), flush=True)
    else:
        assert args.pack is not None
        reference_text = None
        for prefill in (128, 256, 512):
            port = free_port()
            command = [str(args.python), '-I', '-B', str(ROOT / 'Build/MLXHost.py'),
                       '--model', str(args.model), '--pack', str(args.pack), '--port', str(port),
                       '--memory-limit', str(2 << 30), '--prefill-step-size', str(prefill)]
            result = exercise(command, environment, port,
                {'provider': 'mlx-lm', 'prefill_step_size': prefill,
                 'verification': 'provider-applied', 'prefix_cache_policy': 'none'})
            texts = [row['text_sha256'] for row in result['ordinary_chat']]
            assert len(set(texts)) == 1, 'Greedy output changed within one configuration'
            if reference_text is None: reference_text = texts[0]
            assert reference_text == texts[0], 'Prefill setting changed greedy fixture output'
            print(json.dumps(result), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--backend', choices=('llama', 'mlx'), required=True)
    parser.add_argument('--python', type=Path, default=Path(sys.executable))
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--pack', type=Path)
    main(parser.parse_args())
