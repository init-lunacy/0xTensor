"""Private, bounded text-only MLX-LM provider. Run with the trusted CPython: -I -B."""
import argparse
import ctypes
import importlib.util
import json
import os
from pathlib import Path
import queue
import select
import signal
import socket
import sys
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MODEL_ID = 'swift-heretic-max'
MAX_BODY = 2 << 20
PREFILL_STEPS = (128, 256, 512)


def validate_prefill(value):
    if type(value) is not int or value not in PREFILL_STEPS:
        raise ValueError('Unsupported prefill step size')
    return value


def provider_helper(file='Distribution/MLX.py'):
    file = Path(__file__).parent / file
    spec = importlib.util.spec_from_file_location(file.stem, file)
    helper = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(helper)
    return helper


def process_memory():
    class Usage(ctypes.Structure):
        _fields_ = [('uuid', ctypes.c_uint8 * 16)] + [(name, ctypes.c_uint64) for name in (
            'user', 'system', 'idle', 'interrupt', 'pageins', 'wired', 'resident', 'footprint', 'start', 'exit')]
    usage = Usage()
    if ctypes.CDLL(None).proc_pid_rusage(os.getpid(), 0, ctypes.byref(usage)) != 0:
        raise OSError('Cannot measure provider memory')
    return max(usage.resident, usage.footprint)


def validate_request(data):
    if not isinstance(data, dict): raise ValueError('Expected a text chat request')
    messages = data.get('messages')
    if not isinstance(messages, list) or not 0 < len(messages) <= 256:
        raise ValueError('Provide 1–256 text messages')
    if data.get('tools') or any(not isinstance(m, dict) or m.get('role') not in ('system', 'user', 'assistant')
            or not isinstance(m.get('content'), str) or m.get('tool_calls') for m in messages):
        raise ValueError('This provider supports text-only chat without tools')
    maximum = data.get('max_tokens', data.get('max_completion_tokens', 1024))
    if isinstance(maximum, bool) or not isinstance(maximum, int) or not 1 <= maximum <= 131072:
        raise ValueError('Invalid output-token limit')
    maximum = min(maximum, 4096)
    temperature = data.get('temperature', 0.7)
    if isinstance(temperature, bool) or not isinstance(temperature, (int, float)) or not 0 <= temperature <= 2:
        raise ValueError('Invalid temperature')
    if not isinstance(data.get('stream', False), bool): raise ValueError('Invalid stream setting')
    sampling = {}
    for key, default, lower, upper in [('top_p', 1.0, 0, 1), ('min_p', 0.0, 0, 1),
            ('presence_penalty', 0.0, -2, 2), ('frequency_penalty', 0.0, -2, 2),
            ('repetition_penalty', 1.0, 0.01, 2)]:
        value = data.get(key, default)
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not lower <= value <= upper:
            raise ValueError('Invalid sampling setting')
        sampling[key] = value
    top_k = data.get('top_k', 0)
    seed = data.get('seed')
    if isinstance(top_k, bool) or not isinstance(top_k, int) or not 0 <= top_k <= 100000:
        raise ValueError('Invalid top_k')
    if seed is not None and (isinstance(seed, bool) or not isinstance(seed, int) or not 0 <= seed < 1 << 32):
        raise ValueError('Invalid seed')
    sampling.update(top_k=top_k, seed=seed)
    return {'messages': [{'role': m['role'], 'content': m['content']} for m in messages],
            'max_tokens': maximum, 'temperature': temperature, 'stream': data.get('stream', False), **sampling}


def validate_model(folder, limit):
    folder = Path(folder).absolute()
    if not folder.is_dir() or folder.is_symlink(): raise ValueError('Select a verified local MLX model directory')
    total = 0
    for path in folder.rglob('*'):
        if path.is_symlink() or path.suffix in ('.py', '.pyc', '.pkl', '.pickle', '.bin', '.pt', '.pth'):
            raise ValueError('Model folders cannot contain code, links or pickle weights')
        if path.is_file(): total += path.stat().st_size
    if total > limit: raise ValueError('Model files exceed the provider memory budget')
    if not (folder / 'config.json').is_file() or not any(folder.glob('*.safetensors')):
        raise ValueError('Expected a local MLX safetensors model')
    config = json.loads((folder / 'config.json').read_text())
    if config.get('auto_map') or config.get('vision_config') or config.get('audio_config'):
        raise ValueError('This provider supports built-in text model architectures only')
    return folder


class Job:
    def __init__(self, request, count_only, connection):
        self.request, self.count_only, self.connection = request, count_only, connection
        self.events = queue.Queue()
        self.cancelled = threading.Event()

    def alive(self):
        if self.cancelled.is_set(): return False
        try:
            readable, _, _ = select.select([self.connection], [], [], 0)
            if readable and self.connection.recv(1, socket.MSG_PEEK | socket.MSG_DONTWAIT) == b'':
                self.cancelled.set()
        except OSError: self.cancelled.set()
        return not self.cancelled.is_set()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def permitted(self):
        return self.headers.get('Host') == f'127.0.0.1:{self.server.server_port}' and self.headers.get('Origin') is None
    def send_json(self, value, status=200):
        payload = json.dumps(value).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)
    def do_GET(self):
        if not self.permitted(): return self.send_error(403)
        if self.path == '/ready': return self.send_json({'ready': True})
        if self.path == '/v1/models': return self.send_json({'data': [{'id': MODEL_ID, 'object': 'model'}]})
        if self.path == '/status':
            return self.send_json({'weights': {'released': False, 'restoring': False},
                'active_requests': [{}] if self.server.gate.locked() else [],
                'memory_actual': {'current_bytes': self.server.current, 'peak_bytes': self.server.peak},
                'memory_governor': {'limit_bytes': self.server.memory_limit},
                'maximum_context_tokens': self.server.context, 'thermal_state': 'unreported',
                'memory_pressure': 'unreported', 'metrics': self.server.metrics,
                'provider_settings': self.server.provider_settings})
        return self.send_error(404)
    def do_POST(self):
        if not self.permitted(): return self.send_error(403)
        if self.path == '/prefix/clear':
            if not self.server.prefixes.clear(self.headers.get('X-Tensor-Prefix')):
                return self.send_error(403)
            return self.send_json({'cleared': True})
        if self.path == '/cancel':
            if self.server.active is not None: self.server.active.cancelled.set()
            return self.send_json({'cancelled': self.server.active is not None})
        if self.path not in ('/v1/chat/completions', '/v1/chat/completions/count_tokens'):
            return self.send_error(404)
        if not self.server.gate.acquire(blocking=False): return self.send_json({'error': {'message': 'Engine busy'}}, 429)
        job = None
        started = False
        try:
            length = int(self.headers.get('Content-Length', '0'))
            if not 0 < length <= MAX_BODY: raise ValueError('Request exceeds text limits')
            self.connection.settimeout(15)
            request = validate_request(json.loads(self.rfile.read(length)))
            job = Job(request, self.path.endswith('count_tokens'), self.connection)
            job.scope = self.server.prefixes.authorize(self.headers.get('X-Tensor-Prefix'))
            self.server.active = job
            self.server.jobs.put(job)
            pieces, metadata = [], None
            while True:
                try: event = job.events.get(timeout=0.2)
                except queue.Empty:
                    if not job.alive() or self.server.stopping.is_set(): return
                    continue
                if event['kind'] == 'error':
                    if not started: return self.send_json({'error': {'message': event['message']}}, 400)
                    self.wfile.write(b'data: ' + json.dumps({'error': {'message': event['message']}}).encode() + b'\n\n')
                    self.wfile.flush()
                    break
                if event['kind'] == 'count': return self.send_json({'input_tokens': event['tokens']})
                if request['stream']:
                    if not started:
                        self.send_response(200)
                        self.send_header('Content-Type', 'text/event-stream')
                        self.send_header('Cache-Control', 'no-cache')
                        self.end_headers()
                        started = True
                    if event['kind'] == 'token':
                        chunk = {'id': event['id'], 'model': MODEL_ID, 'object': 'chat.completion.chunk',
                            'choices': [{'index': 0, 'delta': {'content': event['text']}, 'finish_reason': event.get('finish_reason')}]}
                        self.wfile.write(b'data: ' + json.dumps(chunk).encode() + b'\n\n')
                        self.wfile.flush()
                elif event['kind'] == 'token': pieces.append(event['text'])
                if event['kind'] == 'done':
                    if request['stream'] and started:
                        summary = {'id': event['id'], 'model': MODEL_ID, 'object': 'chat.completion.chunk',
                            'choices': [], 'usage': {'prompt_tokens': event['prompt_tokens'],
                                'completion_tokens': event['tokens'], 'total_tokens': event['prompt_tokens'] + event['tokens']},
                            'timings': {'predicted_n': event['tokens'], 'predicted_per_second': event['tokens_per_second']}}
                        if 'cached' in event:
                            summary['usage']['prompt_tokens_details'] = {'cached_tokens': event['cached']}
                        self.wfile.write(b'data: ' + json.dumps(summary).encode() + b'\n\n')
                        self.wfile.flush()
                    metadata = event
                    break
            if request['stream'] and started:
                self.wfile.write(b'data: [DONE]\n\n'); self.wfile.flush()
            elif metadata:
                self.send_json({'id': metadata['id'], 'model': MODEL_ID, 'object': 'chat.completion',
                    'choices': [{'index': 0, 'message': {'role': 'assistant', 'content': ''.join(pieces)},
                                 'finish_reason': metadata['finish_reason']}],
                    'usage': {'prompt_tokens': metadata['prompt_tokens'], 'completion_tokens': metadata['tokens'],
                              'total_tokens': metadata['prompt_tokens'] + metadata['tokens']}})
        except (ValueError, TypeError, KeyError, OSError) as error:
            if not started:
                try: self.send_json({'error': {'message': 'Invalid text request'}}, 400)
                except OSError: pass
        finally:
            if job is not None:
                job.cancelled.set()
                # The main MLX thread releases this gate only after GPU work is synchronized.
            else: self.server.gate.release()


def run(pack, model_folder, port=8864, context=8192, memory_limit=22 << 30, prefill_step_size=256):
    prefill_step_size = validate_prefill(prefill_step_size)
    if sys.version_info[:2] != (3, 13): raise ValueError('The MLX provider requires the bundled CPython 3.13')
    if not 1024 <= port <= 65535 or not 256 <= context <= 8192 or not 256 << 20 <= memory_limit <= 22 << 30:
        raise ValueError('Invalid provider limits')
    prefix = provider_helper('MLXPrefix.py')
    prefixes = prefix.PrefixStore(prefix.launch_key())
    def safe_to_keep():
        return current + prefix.HEADROOM + prefix.MAX_BYTES < memory_limit and prefix.normal_pressure()

    helper = provider_helper()
    site = helper.verify(pack)
    model_folder = validate_model(model_folder, memory_limit)
    os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', TOKENIZERS_PARALLELISM='false',
                      HF_HUB_DISABLE_TELEMETRY='1', MLXLM_USE_MODELSCOPE='False')
    sys.path.insert(0, str(site))
    import mlx.core as mx
    from mlx_lm import load, stream_generate
    from mlx_lm.sample_utils import make_sampler, make_logits_processors
    mx.set_memory_limit(memory_limit)
    mx.set_cache_limit(min(memory_limit // 8, 256 << 20))
    stopping = threading.Event()
    current, peak = process_memory(), 0
    server = None
    def terminate(*_):
        stopping.set()
        if server is not None and server.active is not None: server.active.cancelled.set()
    signal.signal(signal.SIGTERM, terminate)
    signal.signal(signal.SIGINT, terminate)
    def watchdog():
        nonlocal current, peak
        while not stopping.wait(0.1):
            try: current = process_memory()
            except OSError: os._exit(70)
            peak = max(peak, current)
            if server is not None: server.current, server.peak = current, peak
            if current > memory_limit: os._exit(71)
    watcher = threading.Thread(target=watchdog, daemon=True)
    watcher.start()
    try:
        model, tokenizer, config = load(str(model_folder), tokenizer_config={'trust_remote_code': False, 'local_files_only': True},
                                        trust_remote_code=False, return_config=True)
        actual_context = config.get('max_position_embeddings', config.get('n_positions', config.get('max_sequence_length')))
        if not isinstance(actual_context, int) or actual_context < 256: raise ValueError('Unsupported model context')
        context = min(context, actual_context)
        with ThreadingHTTPServer(('127.0.0.1', port), Handler) as server:
            server.daemon_threads = True
            server.jobs, server.gate = queue.Queue(), threading.Lock()
            server.active, server.stopping = None, stopping
            server.prefixes = prefixes
            server.current, server.peak = process_memory(), max(peak, process_memory())
            server.memory_limit = memory_limit
            server.context, server.metrics = context, {}
            server.provider_settings = {'provider': 'mlx-lm', 'prefill_step_size': prefill_step_size,
                'verification': 'provider-applied', 'prefix_cache_policy': 'scoped' if prefixes.key else 'none'}
            serving = threading.Thread(target=server.serve_forever, kwargs={'poll_interval': 0.1}, daemon=True)
            serving.start()
            try:
                while not stopping.is_set():
                    try: job = server.jobs.get(timeout=0.1)
                    except queue.Empty:
                        if prefixes.entry is not None:
                            prefixes.expire(safe_to_keep())
                        continue
                    prefill = None
                    generation = {}
                    generator = None
                    terminal = None
                    try:
                        if not job.alive(): continue
                        prompt = tokenizer.apply_chat_template(job.request['messages'], tokenize=True, add_generation_prompt=True)
                        if not isinstance(prompt, list) or not all(isinstance(token, int) for token in prompt):
                            raise ValueError('Unsupported chat template')
                        if job.count_only:
                            terminal = {'kind': 'count', 'tokens': len(prompt)}; continue
                        if len(prompt) + job.request['max_tokens'] > context:
                            raise ValueError('Request exceeds this model’s context window')
                        identifier = 'chatcmpl-' + uuid.uuid4().hex
                        request = job.request
                        if request['seed'] is not None: mx.random.seed(request['seed'])
                        if job.scope and prefix.eligible(request) and safe_to_keep():
                            prefill = prefix.Prefill(model, prompt, prefill_step_size,
                                                     prefixes.take(job.scope), len(request['messages']))
                            if prefill.supported:
                                generation = dict(prompt_cache=prefill.layers, prompt_progress_callback=prefill.progress)
                            else:
                                prefill = None
                        elif prefixes.entry is not None:
                            prefixes.expire(False)
                        suffix = prompt[prefill.reused:] if prefill else prompt
                        generator = stream_generate(model, tokenizer, suffix, max_tokens=request['max_tokens'],
                            sampler=make_sampler(temp=request['temperature'], top_p=request['top_p'],
                                                 min_p=request['min_p'], top_k=request['top_k']),
                            logits_processors=make_logits_processors(repetition_penalty=request['repetition_penalty'],
                                presence_penalty=request['presence_penalty'], frequency_penalty=request['frequency_penalty']),
                            prefill_step_size=prefill_step_size, **generation)
                        last = None
                        for response in generator:
                            if stopping.is_set() or not job.alive(): break
                            last = response
                            job.events.put({'kind': 'token', 'id': identifier, 'text': response.text,
                                            'finish_reason': response.finish_reason})
                        if last is not None and last.finish_reason and job.alive() and not stopping.is_set():
                            server.metrics = {'decode_output_tokens': last.generation_tokens,
                                              'decode_tokens_per_second': last.generation_tps}
                            terminal = {'kind': 'done', 'id': identifier, 'tokens': last.generation_tokens,
                                'prompt_tokens': len(prompt), 'tokens_per_second': last.generation_tps,
                                'finish_reason': last.finish_reason or 'stop'}
                        else: terminal = {'kind': 'error', 'message': 'Response stopped'}
                    except Exception:
                        terminal = {'kind': 'error', 'message': 'The local model could not complete this text request'}
                    finally:
                        try:
                            if generator is not None: generator.close()
                            mx.synchronize()
                            if prefill and terminal and terminal['kind'] == 'done':
                                terminal['cached'] = prefill.reused
                                if prefill.snapshot and job.alive() and safe_to_keep():
                                    prefixes.publish(job.scope, prefill.snapshot)
                            generation.clear()
                            prefill = generator = None
                            mx.clear_cache()
                        except Exception:
                            terminal = {'kind': 'error', 'message': 'The local provider needs to restart'}
                            stopping.set()
                        finally:
                            server.active = None
                            server.gate.release()
                            if terminal is not None: job.events.put(terminal)
                            # Do not pin the last request or logits in the idle worker frame.
                            job = request = prompt = suffix = response = last = None
            finally:
                stopping.set(); server.shutdown(); serving.join(timeout=3)
    finally: stopping.set(); watcher.join(timeout=1)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    location = parser.add_mutually_exclusive_group(required=True)
    location.add_argument('--pack', type=Path)
    location.add_argument('--home', type=Path)
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--port', type=int, default=8864)
    parser.add_argument('--context', type=int, default=8192)
    parser.add_argument('--memory-limit', type=int, default=22 << 30)
    parser.add_argument('--prefill-step-size', type=int, choices=PREFILL_STEPS, default=256)
    args = parser.parse_args()
    pack = args.pack if args.pack is not None else args.home / provider_helper().pack_name()
    run(pack, args.model, args.port, args.context, args.memory_limit, args.prefill_step_size)
