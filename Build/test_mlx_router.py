"""Opt-in real text-provider -> Apex -> user API integration. Uses synthetic turns only."""
import argparse
import contextlib
import importlib.util
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parent.parent


def unused_port():
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        port = probe.getsockname()[1]
    assert port not in (8863, 8864)
    return port


def snapshot(folder):
    return {str(path.relative_to(folder)): (path.lstat().st_size, path.lstat().st_mtime_ns)
            for path in folder.rglob('*')}


def router_worker(apex, api, port, text_only):
    os.environ.update(STUDIO_TEXT_ONLY='1' if text_only else '0', STUDIO_CONTEXT='8192', SWIFT_CHAT_PORT=str(port), PYTHONDONTWRITEBYTECODE='1')
    spec = importlib.util.spec_from_file_location('isolated_apex', apex)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    if bool(getattr(module, 'TEXT_ONLY', False)) != text_only: raise RuntimeError('Router capability mismatch')
    module.API, module.PORT = api, port
    with module.ThreadingHTTPServer(('127.0.0.1', port), module.Handler) as server:
        server.daemon_threads = True
        server.serve_forever(poll_interval=0.1)


def http_json(port, path):
    return json.load(urllib.request.urlopen(f'http://127.0.0.1:{port}/{path}', timeout=5))


def turn(port, messages, mode='local', timeout=90, effort='none'):
    body = {'messages': messages, 'mode': mode, 'stream': True, 'studio_seed': 42, 'studio_route': 'apex'}
    if effort is not None: body['reasoning_effort'] = effort
    request = urllib.request.Request(f'http://127.0.0.1:{port}/v1/chat/completions',
        data=json.dumps(body).encode(),
        headers={'Content-Type': 'application/json'})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        raw = response.read()
    assert raw.endswith(b'data: [DONE]\n\n'), 'Router stream did not terminate'
    return [json.loads(line[5:].strip()) for line in raw.splitlines()
            if line.startswith(b'data:') and line[5:].strip() != b'[DONE]']


def wait_ready(process, port, path, log):
    for _ in range(300):
        if process.poll() is not None:
            # Only infrastructure errors, never request/response logs.
            log.seek(0); raise RuntimeError('Isolated process exited: ' + log.read()[-3000:])
        try: return http_json(port, path)
        except OSError: time.sleep(0.2)
    raise TimeoutError('Isolated endpoint did not become ready')


def exercise(args, backend):
    python = args.core / 'runtime/python/bin/python3'
    helpers = args.packaged or ROOT / 'Build'
    resources = args.packaged or ROOT / 'Resources'
    if args.packaged: args.llama_resources = resources
    if backend == 'llama':
        import hashlib
        assert hashlib.sha256(args.gguf_model.read_bytes()).hexdigest() == 'bda484992f9655d22504b14e57985257fa6a86937c61f957cf99c10a3bcae169', 'Use the pinned SmolLM2 instruct Q4 fixture'
    api_port, user_port = unused_port(), unused_port()
    while api_port == user_port: user_port = unused_port()
    with tempfile.TemporaryFile('w+') as provider_log, tempfile.TemporaryFile('w+') as router_log:
        if backend == 'mlx':
            command = [str(python), '-I', '-B', str(helpers / 'MLXHost.py'), '--model', str(args.mlx_model),
                       '--home', str(args.mlx_home), '--port', str(api_port), '--context', '8192',
                       '--memory-limit', str(2 << 30)]
        else:
            code = ('import importlib.util; '
                f's=importlib.util.spec_from_file_location("host",{str(helpers / "LlamaHost.py")!r}); '
                'm=importlib.util.module_from_spec(s);s.loader.exec_module(m);'
                f'm.main({str(args.gguf_model)!r},"2","128","on","64",port={api_port},resources={str(args.llama_resources)!r})')
            command = [str(python), '-I', '-B', '-c', code]
        provider = subprocess.Popen(command, cwd=args.core, stdout=provider_log, stderr=provider_log)
        router = None
        try:
            wait_ready(provider, api_port, 'ready', provider_log)
            router = subprocess.Popen([str(python), '-I', '-B', str(Path(__file__).resolve()),
                '--router-worker', '--apex', str(resources / 'Routing/apex.py'),
                '--api-port', str(api_port), '--listen-port', str(user_port)] + (['--text-only'] if backend == 'mlx' else []), cwd=args.core,
                stdout=router_log, stderr=router_log)
            models = wait_ready(router, user_port, 'v1/models', router_log)
            assert models['data'][0]['id'] == 'swift-heretic-max', models
            status = http_json(api_port, 'status')
            assert status['maximum_context_tokens'] == 8192, status
            assert status['memory_governor']['limit_bytes'] == (2 if backend == 'mlx' else 22) << 30
            assert status['memory_actual']['current_bytes'] > 1 << 20
            events = turn(user_port, [{'role':'user','content':'Write one short welcoming sentence.'}])
            errors = [event['error']['message'] for event in events if 'error' in event]
            if errors:
                provider_log.seek(0)
                diagnostics = [line.strip() for line in provider_log.read().splitlines() if any(key in line for key in ('n_ctx', 'fit:', 'context size', 'n_ctx_train'))]
                print(json.dumps({'backend':backend,'native_context_diagnostics':diagnostics[-20:]}),flush=True)
                raise AssertionError(backend + ' routed request failed: ' + '; '.join(errors))
            choices = [choice for event in events for choice in event.get('choices', [])]
            assert not any(choice.get('delta', {}).get('tool_calls') for choice in choices)
            content_characters = sum(len(choice.get('delta', {}).get('content') or '') for choice in choices)
            assert content_characters > 0, 'No routed model content'
            if backend == 'mlx':
                # Text-only mode must refuse tools/web without a planner or network request.
                blocked = turn(user_port, [{'role':'user','content':'Find a web page about penguins.'}], mode='web')
                assert any('error' in event for event in blocked), 'Web mode was not rejected'
                assert not any(choice.get('delta', {}).get('content') for event in blocked for choice in event.get('choices', []))
            else:
                # A deterministic app-owned calculator shortcut must still function without
                # asking this tiny story model to invent a tool call.
                calculated = turn(user_port, [{'role':'user','content':'Calculate 6 * 7. Answer only the integer.'}], effort=None)
                answer = ''.join(choice.get('delta', {}).get('content') or '' for event in calculated for choice in event.get('choices', []))
                assert answer.strip() == '42', 'Local calculator shortcut did not produce its exact result'
            # Synthetic multi-turn history is intentionally over the provider context.
            history = []
            for index in range(24):
                history.extend([{'role':'user','content':('synthetic context detail ' * 700)},
                                {'role':'assistant','content':'Synthetic acknowledgement.'}])
            history.append({'role':'user','content':'Write one short greeting.'})
            long_events = turn(user_port, history, timeout=120)
            long_errors = [event['error']['message'] for event in long_events if 'error' in event]
            long_content = sum(len(choice.get('delta', {}).get('content') or '') for event in long_events for choice in event.get('choices', []))
            report = {'backend': backend, 'result':'PASS routed chat and ' + ('text-only refusal' if backend == 'mlx' else 'local calculator'),
                'api_port':api_port, 'user_port':user_port, 'context':status['maximum_context_tokens'],
                'content_characters':content_characters, 'memory_bytes':status['memory_actual']['current_bytes'],
                'long_history_succeeded': bool(long_content) and not long_errors,
                'long_history_error':long_errors[:1]}
            print(json.dumps(report), flush=True)
        finally:
            for process in (router, provider):
                if process is None: continue
                if process.poll() is None: process.terminate()
                try: process.wait(timeout=15)
                except subprocess.TimeoutExpired: process.kill(); process.wait(timeout=5)
            for port in (api_port,user_port):
                with socket.socket() as probe: assert probe.connect_ex(('127.0.0.1',port)) != 0


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--router-worker', action='store_true')
    parser.add_argument('--apex', type=Path)
    parser.add_argument('--text-only', action='store_true')
    parser.add_argument('--api-port', type=int)
    parser.add_argument('--listen-port', type=int)
    parser.add_argument('--packaged', type=Path, help='Run the exact signed app Contents/Resources payload')
    parser.add_argument('--core', type=Path)
    parser.add_argument('--mlx-home', type=Path)
    parser.add_argument('--mlx-model', type=Path)
    parser.add_argument('--gguf-model', type=Path)
    parser.add_argument('--llama-resources', type=Path)
    parser.add_argument('--backend', choices=['mlx','llama','both'], default='both')
    args = parser.parse_args()
    if args.router_worker:
        assert args.api_port not in (8863,8864) and args.listen_port not in (8863,8864)
        router_worker(args.apex,args.api_port,args.listen_port,args.text_only)
    else:
        if args.core is None: parser.error('--core is required')
        for name in ('packaged','core','mlx_home','mlx_model','gguf_model','llama_resources'):
            value = getattr(args,name)
            if value is not None: setattr(args,name,value.resolve())
        before = snapshot(args.core)
        try:
            for backend in ('mlx','llama') if args.backend == 'both' else (args.backend,): exercise(args,backend)
        finally:
            assert snapshot(args.core) == before, 'Verified installation files changed'
