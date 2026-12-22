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
import sys
import shutil
from datetime import datetime, timezone
sys.path.insert(0,str(Path(__file__).resolve().parents[2] / 'Build'))
from test_provider_controls import ROOT, free_port, load_host
from test_mlx_router import wait_ready


def main(args):
    host = load_host()
    environment = dict(os.environ, TENSOR_PROOF_COLD_PREFIX='1', STUDIO_CONTEXT='8192',
                       STUDIO_IMPORTED='1', PYTHONDONTWRITEBYTECODE='1')
    environment.pop('TENSOR_MLX_PREFIX_KEY', None)
    questions = json.loads((ROOT / 'Resources/Lab/screening.json').read_text())[:8]
    (ROOT / '.build/proof').mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='tensor-screen-', dir=ROOT / '.build' / 'proof') as temporary:
        resources = args.resources
        digest = host.digest_file(args.model / 'model.safetensors' if args.backend == 'mlx' else args.model)
        assert digest == ('ec569c771e56424636be99625aba9031abc525a68a5f4ab16d678eca96fef12c' if args.backend == 'mlx' else 'bda484992f9655d22504b14e57985257fa6a86937c61f957cf99c10a3bcae169')
        assert len(questions)==8
        engine = host.digest_file(resources / ('MLXHost.py' if args.backend == 'mlx' else 'Llama.json'))
        if args.evidence:
            args.evidence.mkdir(parents=True, exist_ok=True)
            identities = {name: host.digest_file(resources / name) for name in ('LlamaHost.py', 'MLXHost.py', 'Routing/apex.py')}
            identities['screen_binary'] = host.digest_file(args.screen_binary)
            (args.evidence / 'identities.json').write_text(json.dumps(dict(backend=args.backend, model_sha256=digest, files=identities, utc=datetime.now(timezone.utc).isoformat(), conditions='serial isolated fresh processes; mandatory Swift host headroom; no activation'), indent=2))
        for block, setting in enumerate((256, 512, 256) if args.backend == 'mlx' else (4, 6, 4)):
            api_port, user_port = free_port(), free_port()
            while api_port == user_port: user_port = free_port()
            code = ('import importlib.util; '
                f's=importlib.util.spec_from_file_location("host",{str(resources / "LlamaHost.py")!r}); '
                'm=importlib.util.module_from_spec(s);s.loader.exec_module(m); '
                f'm.main({str(args.model.resolve())!r},{str(setting)!r},"128","on","64",port={api_port},resources={str(resources)!r})')
            started = time.monotonic()
            router = None
            with tempfile.TemporaryFile('w+') as provider_log, tempfile.TemporaryFile('w+') as router_log:
                command = ([str(args.python), '-I', '-B', str(resources / 'MLXHost.py'), '--pack', str(args.pack), '--model', str(args.model), '--port', str(api_port), '--memory-limit', str(2 << 30), '--prefill-step-size', str(setting)] if args.backend == 'mlx' else [str(args.python), '-I', '-B', '-c', code])
                provider = subprocess.Popen(command, env=environment,
                    cwd=args.core, stdout=provider_log, stderr=provider_log)
                try:
                    wait_ready(provider, api_port, 'ready', provider_log)
                    status = json.load(urllib.request.urlopen(f'http://127.0.0.1:{api_port}/status'))
                    assert status['provider_settings']['prefill_step_size' if args.backend == 'mlx' else 'threads'] == setting, status
                    assert status['provider_settings']['prefix_cache_policy'] == ('none' if args.backend == 'mlx' else 'disabled-for-proof'), status
                    router = subprocess.Popen([str(args.python), '-I', '-B', str(ROOT / 'Build/test_mlx_router.py'),
                        '--router-worker', *(['--text-only'] if args.backend == 'mlx' else []), '--apex', str(resources / 'Routing/apex.py'),
                        '--api-port', str(api_port), '--listen-port', str(user_port)],
                        env=environment, cwd=args.core, stdout=router_log, stderr=router_log)
                    wait_ready(router, user_port, 'v1/models', router_log)
                    subprocess.run([str(args.screen_binary), temporary, str(api_port), str(user_port),
                                    digest,engine,str(time.monotonic()-started), args.backend],check=True,cwd=ROOT,timeout=180)
                    if args.evidence:
                        args.evidence.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(Path(temporary) / 'partial.json', args.evidence / ('native-' + args.backend + '-campaign.json'))
                    if (Path(temporary) / 'terminal.txt').exists(): break
                finally:
                    if args.evidence:
                        partial = Path(temporary) / 'partial.json'
                        if partial.exists(): shutil.copy2(partial, args.evidence / ('native-' + args.backend + '-campaign.json'))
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
    parser.add_argument('--evidence', type=lambda p: Path(p).resolve())
    parser.add_argument('--backend', choices=('llama', 'mlx'), required=True)
    parser.add_argument('--pack', type=Path)
    parser.add_argument('--resources', type=lambda p: Path(p).resolve(), required=True)
    parser.add_argument('--screen-binary', type=lambda p: Path(p).resolve(), default=ROOT / '.build/studio5-provider-screen')
    args = parser.parse_args()
    args.model = args.model.resolve()
    if args.pack: args.pack = args.pack.resolve()
    if args.backend == 'mlx' and args.pack is None: parser.error('MLX needs --pack')
    args.python, args.core = args.python.resolve(), args.core.resolve()
    main(args)
