"""Background fixture screen through actual Apex routing. No production ports or installs.

Uses only the first eight existing screening questions. This bounded screen cannot
establish confirmation or authorize applying a profile. Raw answers stay in memory.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import socket
import subprocess
import tempfile
import time
import urllib.request
try:
    from .test_provider_controls import ROOT, free_port, load_host
    from .test_mlx_router import wait_ready
except ImportError:
    from test_provider_controls import ROOT, free_port, load_host
    from test_mlx_router import wait_ready


def turn(port, query):
    request = urllib.request.Request(f'http://127.0.0.1:{port}/v1/chat/completions',
        data=json.dumps({'messages': [{'role': 'user', 'content': query}], 'mode': 'local',
                         'stream': True, 'studio_observe': True}).encode(),
        headers={'Content-Type': 'application/json'})
    started = time.monotonic()
    raw = urllib.request.urlopen(request, timeout=45).read()
    events = [json.loads(line[5:]) for line in raw.splitlines()
              if line.startswith(b'data:') and line[5:].strip() != b'[DONE]']
    errors = [x['error'] for x in events if 'error' in x]
    assert not errors, errors
    text = ''.join(c.get('delta', {}).get('content', '') or '' for x in events for c in x.get('choices', []))
    assert text, 'Missing routed answer'
    return text, round((time.monotonic() - started) * 1000, 3)


def main(args):
    host = load_host()
    environment = dict(os.environ, TENSOR_PROOF_COLD_PREFIX='1', STUDIO_CONTEXT='8192',
                       STUDIO_IMPORTED='1', PYTHONDONTWRITEBYTECODE='1')
    questions = json.loads((ROOT / 'Resources/Lab/screening.json').read_text())[:8]
    with tempfile.TemporaryDirectory(prefix='tensor-screen-') as temporary:
        contents = Path(temporary) / 'Fixture.app/Contents'
        resources = contents / 'Resources'
        resources.mkdir(parents=True)
        (contents / 'Info.plist').write_bytes(plistlib.dumps({'StudioLlamaBundled': True}))
        subprocess.run(['zsh', str(ROOT / 'Build/Distribution/Llama.zsh'), str(contents.parent)],
                       check=True, cwd=ROOT, stdout=subprocess.DEVNULL)
        (resources / 'Llama.json').write_text(json.dumps({p.name: host.digest_file(p)
            for p in (contents / 'Frameworks/llama').iterdir()}))
        for block, threads in enumerate(('4', '6', '4')):
            api_port, user_port = free_port(), free_port()
            while api_port == user_port: user_port = free_port()
            code = ('import importlib.util; '
                f's=importlib.util.spec_from_file_location("host",{str(ROOT / "Build/LlamaHost.py")!r}); '
                'm=importlib.util.module_from_spec(s);s.loader.exec_module(m); '
                f'm.main({str(args.model.resolve())!r},{threads!r},"128","on","64",port={api_port},resources={str(resources)!r})')
            router = None
            with tempfile.TemporaryFile('w+') as provider_log, tempfile.TemporaryFile('w+') as router_log:
                provider = subprocess.Popen([str(args.python), '-I', '-B', '-c', code], env=environment,
                    cwd=args.core, stdout=provider_log, stderr=provider_log)
                try:
                    wait_ready(provider, api_port, 'ready', provider_log)
                    status = json.load(urllib.request.urlopen(f'http://127.0.0.1:{api_port}/status'))
                    assert status['provider_settings']['threads'] == int(threads), status
                    assert status['provider_settings']['prefix_cache_policy'] == 'disabled-for-proof', status
                    router = subprocess.Popen([str(args.python), '-I', '-B', str(ROOT / 'Build/test_mlx_router.py'),
                        '--router-worker', '--apex', str(ROOT / 'Resources/Routing/apex.py'),
                        '--api-port', str(api_port), '--listen-port', str(user_port)],
                        env=environment, cwd=args.core, stdout=router_log, stderr=router_log)
                    wait_ready(router, user_port, 'v1/models', router_log)
                    turn(user_port, 'Reply with one short greeting.')
                    for question in questions:
                        answer, elapsed = turn(user_port, question['q'])
                        normalized = answer.strip().strip('`').strip().rstrip('.')
                        print(json.dumps({'block': block, 'threads': int(threads), 'id': question['id'],
                            'exact_pass': normalized == question['answer'], 'elapsed_ms': elapsed,
                            'answer_sha256': hashlib.sha256(answer.encode()).hexdigest(),
                            'provider_settings': status['provider_settings']}), flush=True)
                finally:
                    for process in (router, provider):
                        if process is not None and process.poll() is None:
                            process.terminate()
                            try: process.wait(timeout=10)
                            except subprocess.TimeoutExpired: process.kill(); process.wait(timeout=5)
                    for port in (api_port, user_port):
                        with socket.socket() as probe: assert probe.connect_ex(('127.0.0.1', port)) != 0


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python', type=Path, required=True)
    parser.add_argument('--core', type=Path, required=True)
    parser.add_argument('--model', type=Path, required=True)
    args = parser.parse_args()
    args.python, args.core = args.python.resolve(), args.core.resolve()
    main(args)
