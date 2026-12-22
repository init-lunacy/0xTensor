"""One launch-bound, RAM-only MLX prompt. Generation owns the slot exclusively."""
import base64
import ctypes
import hmac
import os
import re
import threading
import time

MAX_BYTES = 64 << 20
HEADROOM = 512 << 20
IDLE_SECONDS = 90


def launch_key():
    key = os.environ.pop('TENSOR_MLX_PREFIX_KEY', '')
    if os.environ.get('TENSOR_PROOF_COLD_PREFIX') == '1' or not re.fullmatch('[0-9a-f]{64}', key):
        return None
    return bytes.fromhex(key)


def normal_pressure():
    value = ctypes.c_int()
    size = ctypes.c_size_t(ctypes.sizeof(value))
    try:
        rc = ctypes.CDLL(None).sysctlbyname(b'kern.memorystatus_vm_pressure_level',
            ctypes.byref(value), ctypes.byref(size), None, 0)
        return rc == 0 and size.value == ctypes.sizeof(value) and value.value == 1
    except (AttributeError, OSError):
        return False


def eligible(request):
    # mlx_lm computes penalty history from only the tokens passed to this invocation.
    return (request['stream'] and request['seed'] is None and request['repetition_penalty'] == 1
            and request['presence_penalty'] == 0 and request['frequency_penalty'] == 0)


def matched_tokens(previous, prompt, block):
    # A per-turn formatting hint can disappear from the middle of the next
    # template. Reprocess from the first different block, including its tail.
    limit = min(len(previous), len(prompt) - 1)
    matched = 0
    while matched + block <= limit:
        end = matched + block
        if previous[matched:end] != tuple(prompt[matched:end]):
            break
        matched = end
    return matched


class PrefixStore:
    """The launch key never travels over HTTP. Clear is a monotonic revocation,
    even if a request is still in the router or finishes after the user locks."""
    def __init__(self, key):
        self.key = key
        self.lock = threading.Lock()
        self.scope = 0
        self.revoked = 0
        self.entry = None
        self.until = 0

    def authorize(self, ticket, action='use'):
        if not self.key or not ticket or not re.fullmatch(r'[1-9][0-9]{0,18}\.[A-Za-z0-9+/]{43}=', ticket):
            return None
        sequence, tag = ticket.split('.')
        expected = hmac.digest(self.key, f'{action}:{sequence}'.encode(), 'sha256')
        if hmac.compare_digest(tag, base64.b64encode(expected).decode()):
            return int(sequence)
        return None

    def clear(self, ticket):
        sequence = self.authorize(ticket, 'clear')
        if sequence is None:
            return False
        with self.lock:
            self.revoked = max(self.revoked, sequence)
            if self.scope <= self.revoked:
                self.entry = None
        return True

    def take(self, sequence):
        with self.lock:
            if sequence <= self.revoked or sequence < self.scope:
                return None
            previous = self.entry if sequence == self.scope and time.monotonic() < self.until else None
            self.scope, self.entry = sequence, None
            return previous

    def publish(self, sequence, snapshot):
        with self.lock:
            if sequence <= self.revoked or sequence != self.scope:
                return False
            self.until = time.monotonic() + IDLE_SECONDS
            self.entry = snapshot
            return True

    def expire(self, safe, now=None):
        with self.lock:
            if not safe or (time.monotonic() if now is None else now) >= self.until:
                self.entry = None


class Prefill:
    """Only complete prefill blocks. Never trim a recurrent state or retain decode lookahead."""
    def __init__(self, model, prompt, step, previous, messages):
        from mlx_lm.models.cache import KVCache, make_prompt_cache
        self.prompt = prompt
        self.messages = messages
        self.reused = 0
        self.snapshot = None
        self.layers = make_prompt_cache(model)
        self.supported = bool(self.layers) and all(type(x) is KVCache for x in self.layers)
        self.block = max(step, KVCache.step)
        self.target = None
        if self.supported and previous and messages == previous[0] + 2:
            _, tokens, state = previous
            self.reused = matched_tokens(tokens, prompt, self.block)
            if self.reused:
                n = self.reused
                self.layers = [KVCache.from_state((k[..., :n, :], v[..., :n, :], n)) for k, v in state]

    def progress(self, processed, total):
        # The pinned provider calls back after evaluating each prefill block. A
        # full KVCache grows by concatenation, leaving these arrays immutable.
        n = self.reused + processed
        if processed == total or not n or n % self.block or self.snapshot is not None:
            return
        if self.target is None:
            size = sum(x.keys.nbytes + x.values.nbytes for x in self.layers)
            limit = min(len(self.prompt) - 1, MAX_BYTES * n // max(1, size))
            self.target = limit // self.block * self.block
        if n != self.target or not all(x.offset == n and x.keys.shape[2] == x.values.shape[2] == n
                                       for x in self.layers):
            return
        state = tuple((x.keys, x.values) for x in self.layers)
        if sum(k.nbytes + v.nbytes for k, v in state) <= MAX_BYTES:
            self.snapshot = (self.messages, tuple(self.prompt[:n]), state)
