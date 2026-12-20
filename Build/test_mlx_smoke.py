"""Run an isolated real MLX chat smoke using an already downloaded, pinned tiny model."""
import argparse
import hashlib
import json
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
MODEL_SHA = 'ec569c771e56424636be99625aba9031abc525a68a5f4ab16d678eca96fef12c'


def main(python, pack, model):
    assert hashlib.sha256((model / 'model.safetensors').read_bytes()).hexdigest() == MODEL_SHA
    with socket.socket() as probe:
        probe.bind(('127.0.0.1', 0)); port = probe.getsockname()[1]
    base = f'http://127.0.0.1:{port}/'
    def get(path): return json.load(urllib.request.urlopen(base + path, timeout=3))
    def post(path, value, timeout=30):
        return urllib.request.urlopen(urllib.request.Request(base + path, data=json.dumps(value).encode(),
            headers={'Content-Type': 'application/json'}), timeout=timeout)
    with tempfile.TemporaryFile('w+') as log:
        process = subprocess.Popen([str(python), '-I', '-B', str(ROOT / 'Build/MLXHost.py'),
            '--pack', str(pack), '--model', str(model), '--port', str(port), '--context', '1024',
            '--memory-limit', str(2 << 30)], stdout=log, stderr=log)
        try:
            for _ in range(240):
                if process.poll() is not None:
                    log.seek(0); raise RuntimeError(log.read()[-6000:])
                try:
                    assert get('ready')['ready']; break
                except OSError: time.sleep(0.25)
            else: raise TimeoutError('MLX load timeout')
            request = {'messages': [{'role': 'user', 'content': 'Say hello in five words.'}],
                       'max_tokens': 16, 'temperature': 0}
            counts = json.load(post('v1/chat/completions/count_tokens', request))
            assert counts['input_tokens'] > 0
            result = json.load(post('v1/chat/completions', request))
            assert result['choices'][0]['message']['content'], result
            assert result['usage']['prompt_tokens'] == counts['input_tokens']
            assert result['usage']['completion_tokens'] > 0
            # Seeded non-greedy generation must replay identically on this provider/version.
            seeded = dict(request, temperature=0.7, seed=42, top_p=0.95, top_k=20)
            seeded_first = json.load(post('v1/chat/completions', seeded))
            seeded_second = json.load(post('v1/chat/completions', seeded))
            assert seeded_first['choices'] == seeded_second['choices'], 'Seeded replay changed'
            completed_stream = post('v1/chat/completions', dict(request, stream=True)).read()
            events = [json.loads(line[6:]) for line in completed_stream.splitlines()
                      if line.startswith(b'data: ') and line != b'data: [DONE]']
            assert events[-1]['usage']['completion_tokens'] == result['usage']['completion_tokens']
            assert events[-1]['timings']['predicted_per_second'] > 0
            stream = post('v1/chat/completions', dict(request, stream=True, max_tokens=128))
            first = stream.readline()
            assert first.startswith(b'data: '), first
            while stream.readline().strip(): pass
            status = get('status')
            assert status['active_requests'], status
            cancelled = json.load(post('cancel', {}))
            assert cancelled['cancelled']
            stream.close()
            for _ in range(100):
                status = get('status')
                if not status['active_requests']: break
                time.sleep(0.1)
            else: raise AssertionError('Cancellation did not drain active work')
            # Closing the client alone also cancels inference.
            stream = post('v1/chat/completions', dict(request, stream=True, max_tokens=128))
            assert stream.readline().startswith(b'data: ')
            stream.close()
            for _ in range(100):
                if not get('status')['active_requests']: break
                time.sleep(0.1)
            else: raise AssertionError('Disconnect did not cancel inference')
            again = json.load(post('v1/chat/completions', dict(request, max_tokens=4)))
            assert again['usage']['completion_tokens'] > 0
            try:
                urllib.request.urlopen(urllib.request.Request(base + 'status', headers={'Origin':'https://example.com'}))
                raise AssertionError('Origin accepted')
            except urllib.error.HTTPError as error: assert error.code == 403
            assert status['memory_actual']['current_bytes'] > 1 << 20
            print(json.dumps({'result': 'PASS MLX', 'port': port, 'input_tokens': counts['input_tokens'],
                'output_tokens': result['usage']['completion_tokens'], 'memory': status['memory_actual'],
                'text': result['choices'][0]['message']['content'], 'cancel_and_reuse': True}))
        finally:
            process.terminate(); process.wait(timeout=15)
            with socket.socket() as probe: assert probe.connect_ex(('127.0.0.1', port)) != 0
        # A separate fresh process must fail closed when native footprint exceeds its budget.
        with socket.socket() as probe:
            probe.bind(('127.0.0.1', 0)); limited_port = probe.getsockname()[1]
        limited = subprocess.Popen([str(python), '-I', '-B', str(ROOT / 'Build/MLXHost.py'),
            '--pack', str(pack), '--model', str(model), '--port', str(limited_port),
            '--memory-limit', str(256 << 20)], stdout=log, stderr=log)
        try:
            assert limited.wait(timeout=45) == 71, 'Memory ceiling did not terminate the provider'
            print(json.dumps({'result': 'PASS MLX memory ceiling', 'limit_bytes': 256 << 20, 'exit': 71}))
        finally:
            if limited.poll() is None: limited.kill(); limited.wait(timeout=5)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python', type=Path, required=True)
    parser.add_argument('--pack', type=Path, required=True)
    parser.add_argument('--model', type=Path, required=True)
    args = parser.parse_args()
    main(args.python.resolve(), args.pack.resolve(), args.model.resolve())
