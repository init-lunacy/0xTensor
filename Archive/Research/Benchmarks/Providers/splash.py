"""Isolated real Splash Studio 5 screen. Dry plan by default; --run starts hardware.

No installation, production-port mutation, release request, or profile activation.
"""
import argparse
from contextlib import ExitStack
import errno
import hashlib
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
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
PRODUCTION = (8824, 8834, 8844, 8854, 8864)
HTTP = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def get(port, path):
    with HTTP.open(f'http://127.0.0.1:{port}/{path}', timeout=3) as response:
        return json.load(response)


def listening(port):
    with socket.socket() as probe:
        probe.settimeout(1)
        result = probe.connect_ex(('127.0.0.1', port))
        if result not in (0, errno.ECONNREFUSED):
            raise RuntimeError(f'Cannot establish listener state at {port}: {os.strerror(result)}')
        return result == 0


def free_port():
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0))
        return probe.getsockname()[1]


def host_check(allow_warning=False):
    pressure = subprocess.check_output(
        ['/usr/sbin/sysctl', '-n', 'kern.memorystatus_vm_pressure_level'], text=True).strip()
    if pressure != '1' and not (allow_warning and pressure == '2'):
        raise RuntimeError(f'Host pressure must be normal (1), found {pressure}')


def production_check(allow_warning=False):
    """Fail closed for unknown listeners or any resident/working production engine."""
    host_check(allow_warning)
    snapshots = {}
    for port in PRODUCTION:
        if not listening(port):
            continue
        status = get(port, 'status')
        weights = status.get('weights', {})
        if weights.get('released') is not True or weights.get('restoring') is not False:
            raise RuntimeError(f'Production engine {port} is resident or restoring')
        if status.get('active_requests') != []:
            raise RuntimeError(f'Production engine {port} has requests or unknown activity')
        if status.get('memory_pressure') not in ('normal', 'warning'):
            raise RuntimeError(f'Production engine {port} has unsafe/unknown pressure')
        for section, keys in (
            ('admission', ('waiting', 'restoring', 'suspended')),
            ('frontend', ('active', 'waiting')),
            ('scheduler', ('queued', 'waiting_resources', 'waiting_prefix', 'prefilling', 'decoding', 'waiting_mask')),
        ):
            if any(status.get(section, {}).get(key) != 0 for key in keys):
                raise RuntimeError(f'Production engine {port} has activity in {section}')
        if status.get('admission', {}).get('draining') is not False:
            raise RuntimeError(f'Production engine {port} draining or unknown')
        snapshots[str(port)] = status
    return snapshots


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b''):
            value.update(chunk)
    return value.hexdigest()


def model_identity(folder):
    """Metadata fingerprint, explicitly not a weight-content SHA256."""
    records = []
    for file in sorted(folder.iterdir()):
        if file.suffix in ('.json', '.safetensors') and file.is_file():
            stat = file.stat()
            records.append([file.name, stat.st_size, stat.st_mtime_ns,
                            digest(file) if file.suffix == '.json' else None])
    if not any(row[0].endswith('.safetensors') for row in records):
        raise RuntimeError(f'No safetensors in {folder}')
    return hashlib.sha256(json.dumps(records).encode()).hexdigest(), records


def launcher(args, setting, port):
    return [str(args.python), '-I', '-B', str(args.core / 'runtime/install/launcher.py'), 'serve',
        '--model', 'imprintlabs/Swift-Qwen4-35B-A3B-MLX-Imprint', '--model-dir', str(args.model),
        '--draft-model', str(args.draft), '--offline', '--host', '127.0.0.1', '--port', str(port),
        '--served-model-name', 'swift-heretic-max', '--announce-served-name',
        '--max-context', '64K', '--max-concurrent-requests', '1',
        '--gpu-share', str(setting['gpu']), '--verify-rows', setting['verification'],
        '--weights', 'original', '--max-memory', '22G', '--kv-format', setting['format'],
        '--state-format', 'bf16', '--cached-states', 'exact', '--max-cache-disk', '1G',
        '--cache-history-spacing', '4K', '--default-reasoning-effort', 'high',
        '--strict-thinking', 'auto', '--idle-release', '10m']


def router_worker(core, api, port):
    # Load the original module, changing only network endpoints. Functions retain
    # this module's globals, including API/PORT used by routing and Host checks.
    sys.path.insert(0, str(core / 'app'))
    spec = importlib.util.spec_from_file_location('splash_standard_router', core / 'app/server.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.API, module.PORT = api, port
    with module.ThreadingHTTPServer((module.HOST, port), module.Handler) as server:
        server.serve_forever()


def stop(process):
    # Launcher, Python frontend and native engine share our private process group.
    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        process.wait(timeout=10)
    except subprocess.TimeoutExpired:
        pass
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    process.wait(timeout=5)


def spawn(stack, command, environment, cwd, log):
    process = subprocess.Popen(command, env=environment, cwd=cwd, stdout=log, stderr=log,
                               start_new_session=True)
    stack.callback(stop, process)
    return process


def wait_ready(process, port, path, deadline, guard):
    while time.monotonic() < deadline:
        guard()
        if process.poll() is not None:
            raise RuntimeError(f'Child exited ({process.returncode}); see block logs')
        try:
            return get(port, path)
        except (OSError, ValueError):
            time.sleep(1)
    raise TimeoutError(f'Timeout waiting for {port}/{path}')


def validate_setting(value):
    if (not isinstance(value, dict) or value.get('verification') not in ('auto', 'all')
            or value.get('gpu') not in (90, 100) or value.get('format') not in ('int8', 'nvfp4')
            or value.get('stage') not in ('pilot', 'confirmation')):
        raise RuntimeError(f'Unsupported next block: {value}')
    return value


def verify_status(status, setting, diagnostic=False):
    if (status.get('verify_rows') != setting['verification']
            or status.get('gpu_share', {}).get('percent') != setting['gpu']
            or status.get('identity', {}).get('kv', {}).get('format') != setting['format']
            or status.get('disk', {}).get('persistent') is not False
            or status.get('disk', {}).get('limit_bytes') != 1 << 30):
        raise RuntimeError('Live Splash settings/cache mismatch; see status evidence')
    if status.get('memory_pressure') not in (('normal', 'warning') if diagnostic else ('normal',)):
        raise RuntimeError('Provider memory pressure is not normal')
    if diagnostic and (status['memory_actual']['peak_bytes'] > 22 << 30
                       or status['metrics']['capacity_failures'] or status['metrics']['metal_failures']):
        raise RuntimeError('Diagnostic exceeded the engine limit')
    if status.get('thermal_state') not in ('nominal', 'fair'):
        raise RuntimeError('Provider thermal condition unsafe or unknown')


def write(path, value):
    path.write_text(json.dumps(value, indent=2) + '\n')


def main(args):
    setting = dict(verification='auto', gpu=100, format='int8', stage='pilot')
    if not args.run:
        print(json.dumps(dict(command=launcher(args, setting, 49152),
            policy='fresh private TMPDIR per block; nonpersistent 1GiB disk; standard routing; no production mutation'), indent=2))
        return
    if args.timeout <= 0 or args.max_blocks <= 0:
        raise RuntimeError('Timeout and maximum blocks must be positive')
    if args.evidence.exists():
        raise RuntimeError('Evidence directory already exists; choose a fresh path')
    for file in (args.python, args.screen_binary, args.core / 'app/server.py',
                 args.core / 'runtime/install/launcher.py', args.model / 'config.json', args.draft / 'config.json'):
        if not file.is_file():
            raise RuntimeError(f'Missing required input: {file}')
    before = production_check()
    args.evidence.mkdir(parents=True)
    write(args.evidence / 'production-before.json', before)
    model_hash, records = model_identity(args.model)
    files = [args.core / name for name in ('runtime/install/launcher.py', 'runtime/engine/splash',
                                         'runtime/engine/splash.metallib', 'app/server.py')]
    identities = {str(file): digest(file) for file in files + [args.screen_binary]}
    engine_hash = hashlib.sha256(json.dumps(identities, sort_keys=True).encode()).hexdigest()
    write(args.evidence / 'identities.json', dict(files=identities, model_metadata=records,
          model_metadata_fingerprint=model_hash, weight_content_hashes=False,
          draft_metadata=model_identity(args.draft)[1], diagnostic=args.diagnostic))
    # Use a physical, non-symlink path for SQLite's NOFOLLOW connection.
    workspace = (ROOT / '.build').resolve()
    workspace.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='studio5-splash-', dir=workspace) as campaign:
        for index in range(args.max_blocks):
            block = args.evidence / f'block-{index + 1:02d}'
            block.mkdir()
            api, port = free_port(), free_port()
            while port == api or api in PRODUCTION or port in PRODUCTION or port == 8863 or api == 8863:
                api, port = free_port(), free_port()
            write(block / 'settings.json', setting)
            write(block / 'production-before.json', production_check())
            started = time.monotonic()
            try:
                with tempfile.TemporaryDirectory(prefix='studio5-splash-block-') as scratch, ExitStack() as stack:
                    environment = dict(os.environ, SPLASH_DATA_DIR=scratch, TMPDIR=scratch,
                                       HF_HUB_OFFLINE='1', PYTHONDONTWRITEBYTECODE='1')
                    for name in ('TENSOR_MLX_PREFIX_KEY', 'TENSOR_PROOF_COLD_PREFIX', 'SPLASH_API_KEY', 'SPLASH_DIAGNOSTIC'):
                        environment.pop(name, None)
                    if args.diagnostic:
                        environment['SPLASH_DIAGNOSTIC'] = '1'
                    provider_log = stack.enter_context((block / 'provider.log').open('w'))
                    router_log = stack.enter_context((block / 'router.log').open('w'))
                    command = launcher(args, setting, api)
                    write(block / 'command.json', command)
                    provider = spawn(stack, command, environment, args.core, provider_log)
                    wait_ready(provider, api, 'ready', started + min(160, args.timeout), lambda: production_check(allow_warning=True))
                    status = get(api, 'status')
                    write(block / 'status-before.json', status)
                    production_check(allow_warning=args.diagnostic)
                    verify_status(status, setting, args.diagnostic)
                    router = spawn(stack, [str(args.python), '-I', '-B', str(Path(__file__).resolve()),
                        '--router-worker', str(args.core), str(api), str(port)], environment, args.core, router_log)
                    wait_ready(router, port, 'v1/models', started + min(args.timeout, 180), lambda: production_check(args.diagnostic))
                    next_path = Path(campaign) / 'next.json'
                    next_path.unlink(missing_ok=True)
                    screen_log = stack.enter_context((block / 'screen.log').open('w'))
                    screen = spawn(stack, [str(args.screen_binary), campaign, str(api), str(port), model_hash,
                        engine_hash, str(time.monotonic() - started), 'splash'], environment, ROOT, screen_log)
                    deadline = time.monotonic() + args.timeout
                    while screen.poll() is None:
                        production_check(allow_warning=args.diagnostic)
                        if provider.poll() is not None or router.poll() is not None:
                            raise RuntimeError('Provider/router stopped during screen')
                        verify_status(get(api, 'status'), setting, args.diagnostic)
                        if time.monotonic() >= deadline:
                            raise TimeoutError('Screen timed out')
                        time.sleep(1)
                    if screen.returncode:
                        raise RuntimeError(f'Swift screen exited {screen.returncode}; see {block}')
                    write(block / 'status-after.json', get(api, 'status'))
                    setting = json.loads(next_path.read_text())
            finally:
                for name in ('partial.json', 'next.json', 'terminal.txt', 'report.json'):
                    file = Path(campaign) / name
                    if file.exists():
                        (block / name).write_bytes(file.read_bytes())
                if listening(api) or listening(port):
                    raise RuntimeError('Isolated child listener remains after cleanup')
            for _ in range(30):
                try:
                    host_check()
                    break
                except RuntimeError:
                    production_check(allow_warning=True)
                    time.sleep(1)
            write(block / 'production-after.json', production_check())
            if setting is None:
                break
            validate_setting(setting)
        else:
            raise RuntimeError('Block safety limit reached; partial evidence preserved')
    write(args.evidence / 'production-after.json', production_check())


def interrupted(signum, frame):
    raise KeyboardInterrupt(f'Signal {signum}')


if __name__ == '__main__':
    if len(sys.argv) == 5 and sys.argv[1] == '--router-worker':
        router_worker(Path(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]))
    else:
        parser = argparse.ArgumentParser(description=__doc__)
        parser.add_argument('--core', type=lambda p: Path(p).resolve(), required=True)
        parser.add_argument('--model', type=lambda p: Path(p).resolve(), required=True)
        parser.add_argument('--draft', type=lambda p: Path(p).resolve(), required=True)
        parser.add_argument('--python', type=lambda p: Path(p).resolve())
        parser.add_argument('--screen-binary', type=lambda p: Path(p).resolve(), default=ROOT / '.build/studio5-provider-screen')
        parser.add_argument('--evidence', type=lambda p: Path(p).resolve(), required=True)
        parser.add_argument('--timeout', type=float, default=1200)
        parser.add_argument('--max-blocks', type=int, default=13)
        parser.add_argument('--run', action='store_true')
        parser.add_argument('--diagnostic', action='store_true', help='Record a non-qualifying run under warning pressure. Critical pressure always stops.')
        options = parser.parse_args()
        options.python = options.python or options.core / 'runtime/python/bin/python3'
        for sig in (signal.SIGTERM, signal.SIGHUP):
            signal.signal(sig, interrupted)
        main(options)
