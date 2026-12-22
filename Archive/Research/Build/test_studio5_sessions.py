"""Opt-in Studio 5 synthetic conversation regression; never certifies a chat badge.

Uses only pinned tiny fixtures, fresh processes and random loopback ports. Cold and
normal-policy arms receive identical histories; generated history is separate.
Run from the project: python3 -B Build/test_studio5_sessions.py --backend mlx
--core '../Heretic Max Plus' --model .build/mlx-provider/model --pack <verified-pack>.
"""
import argparse
import contextlib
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

from test_provider_controls import ROOT, free_port, load_host
from test_mlx_prefix import KEY, ticket
from test_mlx_prefix_live import clear, turn
from test_mlx_router import wait_ready
from test_mlx_smoke import MODEL_SHA

VERSION = 'studio5-synthetic-conversation-v1'
INITIAL = [{'role': 'user', 'content': 'Clouds pass over the mountains. ' * 130 + 'Write a short poem.'}]
FOLLOW = INITIAL + [{'role': 'assistant', 'content': 'The mountain watches.'},
                    {'role': 'user', 'content': 'Continue the poem.'}]
CASES = [('first', INITIAL), ('follow', FOLLOW), ('exact-follow', FOLLOW),
         ('changed-prefix', [dict(INITIAL[0], content='Edited. ' + INITIAL[0]['content'])] + FOLLOW[1:]),
         ('correction', FOLLOW + [{'role': 'assistant', 'content': 'Clouds drift.'},
                                 {'role': 'user', 'content': 'Correction: write about rivers instead.'}])]


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1 << 20), b''): h.update(block)
    return h.hexdigest()


def status(port):
    with urllib.request.urlopen(f'http://127.0.0.1:{port}/status', timeout=3) as response:
        return json.load(response)


@contextlib.contextmanager
def fixture(args, cold):
    port = free_port()
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE='1', TENSOR_MLX_PREFIX_KEY=KEY.hex())
    env.pop('TENSOR_PROOF_COLD_PREFIX', None)
    if cold: env['TENSOR_PROOF_COLD_PREFIX'] = '1'
    with tempfile.TemporaryDirectory(prefix='studio5-sessions-') as temporary, tempfile.TemporaryFile('w+') as log:
        if args.backend == 'mlx':
            command = [str(args.core / 'runtime/python/bin/python3'), '-I', '-B', str(ROOT / 'Build/MLXHost.py'),
                       '--pack', str(args.pack), '--model', str(args.model), '--port', str(port),
                       '--context', '8192', '--memory-limit', str(2 << 30), '--prefill-step-size', str(args.step)]
        else:
            host = load_host()
            contents = Path(temporary) / 'Fixture.app/Contents'
            resources = contents / 'Resources'
            resources.mkdir(parents=True)
            (contents / 'Info.plist').write_bytes(plistlib.dumps({'StudioLlamaBundled': True}))
            subprocess.run(['zsh', str(ROOT / 'Build/Distribution/Llama.zsh'), str(contents.parent)],
                           check=True, cwd=ROOT, stdout=subprocess.DEVNULL)
            (resources / 'Llama.json').write_text(json.dumps({p.name: host.digest_file(p)
                for p in (contents / 'Frameworks/llama').iterdir()}))
            code = ('import importlib.util; '
                    f's=importlib.util.spec_from_file_location("host",{str(ROOT / "Build/LlamaHost.py")!r}); '
                    'm=importlib.util.module_from_spec(s);s.loader.exec_module(m); '
                    f'm.main({str(args.model)!r},"2","128","on","64",port={port},resources={str(resources)!r})')
            command = [str(args.core / 'runtime/python/bin/python3'), '-I', '-B', '-c', code]
        process = subprocess.Popen(command, cwd=args.core, env=env, stdout=log, stderr=log)
        try:
            wait_ready(process, port, 'ready', log)
            receipt = status(port)['provider_settings']
            expected = ('none' if args.backend == 'mlx' else 'disabled-for-proof') if cold else (
                'scoped' if args.backend == 'mlx' else 'provider-default')
            if args.backend == 'llama':
                assert receipt['prefix_cache_policy'] == expected, receipt
                assert receipt['threads'] == 2, receipt
            else:
                assert receipt['prefix_cache_policy'] == 'scoped', receipt
                assert receipt['prefill_step_size'] == args.step, receipt
                assert receipt['verification'] == 'provider-applied', receipt
            yield port, receipt
        finally:
            if process.poll() is None:
                process.terminate()
                try: process.wait(timeout=10)
                except subprocess.TimeoutExpired: process.kill(); process.wait(timeout=5)
            with socket.socket() as probe:
                assert probe.connect_ex(('127.0.0.1', port)) != 0, 'Fixture listener survived'


def observe(port, messages, scope):
    text, cached, tokens, first, total, output = turn(port, messages, scope, max_tokens=12, stream_options={'include_usage': True})
    return {'text_sha256': hashlib.sha256(text.encode()).hexdigest(), 'cached_tokens': cached,
            'template_tokens': tokens, 'first_nonempty_ms': first, 'total_ms': total,
            'completion_tokens': output, 'nonempty': bool(text.strip())}, text


def emit(value):
    print(json.dumps(value, sort_keys=True), flush=True)


def run(args):
    if args.backend == 'mlx': assert digest(args.model / 'model.safetensors') == MODEL_SHA
    else: assert digest(args.model) == 'bda484992f9655d22504b14e57985257fa6a86937c61f957cf99c10a3bcae169'
    # Independent arms: no user cache, no live engine, no reused launch peaks.
    reference = {}
    for cold in (True, False):
        with fixture(args, cold) as (port, receipt):
            emit({'workload': VERSION, 'kind': 'launch', 'cold': cold, 'receipt': receipt,
                  'model_sha256': digest(args.model / 'model.safetensors' if args.backend == 'mlx' else args.model),
                  'host_sha256': digest(ROOT / 'Build' / ('MLXHost.py' if args.backend == 'mlx' else 'LlamaHost.py'))})
            warmup, _ = observe(port, [{'role': 'user', 'content': 'Say hello.'}], None)
            emit(dict(warmup, kind='warmup', cold=cold, workload=VERSION))
            scope = ticket(900) if args.backend == 'mlx' and not cold else None
            for identity, messages in CASES:
                row, _ = observe(port, messages, scope)
                if cold: reference[identity] = row
                else:
                    for field in ('text_sha256', 'template_tokens', 'completion_tokens'):
                        assert row[field] == reference[identity][field], (identity, field, row, reference[identity])
                if cold and args.backend == 'llama': assert row['cached_tokens'] in (None, 0), row
                assert row['nonempty']
                assert status(port)['provider_settings'] == receipt, 'Provider receipt changed'
                emit(dict(row, kind='matched', id=identity, cold=cold, workload=VERSION,
                          memory_actual=status(port).get('memory_actual'),
                          history_sha256=hashlib.sha256(json.dumps(messages, sort_keys=True).encode()).hexdigest()))
            # Generated histories are correctness smoke, not a causal timing pair.
            generated, text = observe(port, INITIAL, scope)
            actual = INITIAL + [{'role': 'assistant', 'content': text}, FOLLOW[-1]]
            continued, _ = observe(port, actual, scope)
            emit(dict(continued, kind='generated-history', workload=VERSION, cold=cold))
            if args.backend == 'mlx' and not cold:
                one = ticket(901)
                observe(port, INITIAL, one)
                reused, _ = observe(port, FOLLOW, one)
                assert reused['cached_tokens'] > 0, reused
                isolated, _ = observe(port, FOLLOW, ticket(902))
                assert isolated['cached_tokens'] == 0, isolated
                edited, _ = observe(port, CASES[3][1], one)
                assert edited['cached_tokens'] == 0, edited
                clear(port, 901)
                reset, _ = observe(port, FOLLOW, one)
                assert reset['cached_tokens'] == 0, reset
                assert isolated['text_sha256'] == reused['text_sha256'] == reset['text_sha256']
                emit({'kind': 'isolation-edit-reset', 'passed': True, 'reused_tokens': reused['cached_tokens']})
    emit({'kind': 'result', 'status': 'PASS', 'coverage': 'synthetic matched output and session plumbing',
          'limitations': ['No representative conversation accuracy claim', 'No timing recommendation',
                          'Provider-direct; native UI and Apex routing covered separately',
                          'Cancellation covered by existing test_mlx_smoke.py, not this workload']})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--backend', choices=('llama', 'mlx'), required=True)
    for name in ('core', 'model', 'pack'):
        parser.add_argument('--' + name, type=lambda p: Path(p).resolve(), required=name != 'pack')
    parser.add_argument('--step', type=int, choices=(128, 256, 512), default=256)
    args = parser.parse_args()
    if args.backend == 'mlx' and args.pack is None: parser.error('MLX needs --pack')
    run(args)
