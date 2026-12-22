"""Synthetic tokenization and optional MLX prefix probes. No production cache."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import statistics
import sys
import time

ROOT = Path(__file__).resolve().parent


def snapshot_probe(folder, messages):
    """One synthetic session, exact templated prefix, independent branches, RAM only."""
    import mlx.core as mx
    from mlx_lm import load
    from mlx_lm.models.cache import KVCache, make_prompt_cache

    mx.set_memory_limit(1 << 30)
    mx.set_cache_limit(64 << 20)
    model, tokenizer = load(str(folder), trust_remote_code=False,
                            tokenizer_config={'trust_remote_code': False, 'local_files_only': True})

    def encode(turns):
        return tuple(tokenizer.apply_chat_template(turns, tokenize=True, add_generation_prompt=True))

    prefix = encode(messages)
    cache = make_prompt_cache(model)
    if not cache or not all(type(layer) is KVCache for layer in cache):
        raise ValueError('Only standard attention KV caches are eligible')
    model(mx.array([prefix]), cache=cache)
    snapshot = tuple(layer.keys_and_values() for layer in cache)
    mx.eval(snapshot)
    del cache
    size = sum(array.nbytes for pair in snapshot for array in pair)
    if size > 64 << 20:
        raise ValueError('Snapshot exceeds the fixture budget')

    def eligible(ids):
        return len(ids) > len(prefix) and ids[:len(prefix)] == prefix

    changed = encode([{'role': 'user', 'content': 'Edited.' + messages[0]['content']}])
    if eligible(changed):
        raise ValueError('Changed prompt incorrectly matched')
    durations = {False: [], True: []}
    restore = []
    matches = 0
    for index in range(10):
        ids = encode(messages + [{'role': 'assistant', 'content': 'Hello!'},
                                 {'role': 'user', 'content': f'Say hello to visitor {index}.'}])
        if not eligible(ids):
            raise ValueError('Template changed the prefix')
        answers = []
        for reuse in ((True, False) if index % 2 else (False, True)):
            mx.clear_cache()
            start = time.perf_counter_ns()
            if reuse:
                branch = [KVCache.from_state((mx.array(k), mx.array(v), len(prefix))) for k, v in snapshot]
                mx.eval([layer.keys_and_values() for layer in branch])
                if index >= 2:
                    restore.append((time.perf_counter_ns() - start) / 1e6)
            else:
                branch = make_prompt_cache(model)
            remaining = ids[len(prefix):] if reuse else ids
            tokens = []
            for _ in range(8):
                logits = model(mx.array([remaining]), cache=branch)
                tokens.append(mx.argmax(logits[0, -1]).item())
                remaining = [tokens[-1]]
            if index >= 2:
                durations[reuse].append((time.perf_counter_ns() - start) / 1e6)
            answers.append(tokens)
            del branch, logits
        matches += int(answers[0] == answers[1])
    start = time.perf_counter_ns()
    del snapshot
    mx.clear_cache()
    print(json.dumps({'kind': 'synthetic-kv-branch', 'pairs': 10, 'matches': matches,
                      'warmup_pairs': 2, 'reused_tokens': len(prefix), 'bytes': size,
                      'drop_and_clear_ms': (time.perf_counter_ns() - start) / 1e6,
                      'restore_ms': statistics.median(restore),
                      'fresh_ms': statistics.median(durations[False]),
                      'restored_ms': statistics.median(durations[True]),
                      'production_cache_enabled': False}))


def main(args):
    spec = importlib.util.spec_from_file_location('mlx_host_probe', ROOT / 'MLXHost.py')
    host = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(host)
    sys.path.insert(0, str(host.provider_helper().verify(args.pack)))
    os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', TOKENIZERS_PARALLELISM='false')
    from mlx_lm.utils import load_tokenizer
    tokenizer = load_tokenizer(args.model, tokenizer_config_extra={'trust_remote_code': False, 'local_files_only': True})
    messages = [{'role': 'user', 'content': ('This is a synthetic plumbing fixture. ' * 120) + 'Reply with one short greeting.'}]
    def tokenize():
        return tokenizer.apply_chat_template(messages, tokenize=True, add_generation_prompt=True)
    reference = tuple(tokenize())
    observations = []
    for _ in range(100):
        started = time.perf_counter_ns()
        result = tokenize()
        observations.append((time.perf_counter_ns() - started) / 1e6)
        assert tuple(result) == reference
    print(json.dumps({'kind': 'synthetic-repeated-tokenization-cost', 'iterations': 100,
        'tokens': len(reference), 'median_ms': statistics.median(observations),
        'mean_ms': statistics.mean(observations), 'production_cache_enabled': False,
        'reason': 'Standalone probe without a native chat scope. Use test_mlx_prefix_live.py for the provider path.'}))


    if args.snapshot:
        snapshot_probe(host.validate_model(args.model, 1 << 30), messages)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pack', type=Path, required=True)
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--snapshot', action='store_true', help='Also test prefix reuse with a small local MLX fixture')
    main(parser.parse_args())
