"""Opt-in, isolated MLX prefix verification with the pinned tiny text fixture."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import statistics
import subprocess
import tempfile
import time
import urllib.request

if __package__:
    from .test_mlx_prefix import KEY, ticket
    from .test_mlx_router import ROOT, unused_port, wait_ready
    from .test_mlx_smoke import MODEL_SHA
else:
    from test_mlx_prefix import KEY, ticket
    from test_mlx_router import ROOT, unused_port, wait_ready
    from test_mlx_smoke import MODEL_SHA


def request(port, messages, scope=None, **options):
    data = dict(messages=messages, stream=True, temperature=0, max_tokens=32, mode='local')
    data.update(options)
    headers = {'Content-Type': 'application/json'}
    if scope:
        headers['X-Tensor-Prefix'] = scope
    return urllib.request.Request(f'http://127.0.0.1:{port}/v1/chat/completions',
                                  data=json.dumps(data).encode(), headers=headers)


def turn(*args, **options):
    query = request(*args, **options)
    start = time.monotonic()
    with urllib.request.urlopen(query, timeout=60) as stream:
        content, usage, first = [], None, None
        for line in stream:
            if not line.startswith(b'data:'):
                continue
            if line[5:].strip() == b'[DONE]':
                break
            event = json.loads(line[5:])
            assert 'error' not in event, event.get('error')
            if event.get('usage'):
                usage = event['usage']
            for choice in event.get('choices', []):
                text = choice.get('delta', {}).get('content')
                if text:
                    first = first or time.monotonic()
                    content.append(text)
        else:
            raise RuntimeError('Missing stream termination')
    assert usage and first
    cached = usage.get('prompt_tokens_details', {}).get('cached_tokens')
    return ''.join(content), cached, usage['prompt_tokens'], (first-start)*1000, (time.monotonic()-start)*1000, usage["completion_tokens"]


def clear(port, sequence):
    query = urllib.request.Request(f'http://127.0.0.1:{port}/prefix/clear', data=b'',
                                  headers={'X-Tensor-Prefix': ticket(sequence, 'clear')})
    with urllib.request.urlopen(query, timeout=3) as response:
        assert json.load(response)['cleared']


def verify(api, router):
    initial = [{'role': 'user', 'content': 'Clouds pass over the mountains. ' * 130 + 'Write a short poem.'}]
    follow = initial + [{'role': 'assistant', 'content': 'The mountain watches.'},
                        {'role': 'user', 'content': 'Continue the poem.'}]
    one = ticket(1)
    assert turn(api, initial, one)[1] == 0
    assert turn(api, initial, one)[1] == 0
    assert turn(api, follow, one)[1] > 0
    assert turn(api, initial, one)[1] == 0
    assert turn(api, follow, 'invalid')[1] is None
    assert turn(api, follow)[1] is None
    turn(api, initial, one)
    assert turn(api, follow, ticket(2))[1] == 0
    two = ticket(2)
    turn(api, initial, two)
    edited = [dict(initial[0], content='Edited. ' + initial[0]['content'])] + follow[1:]
    assert turn(api, edited, two)[1] == 0
    # The Mac app appends a guide on the current turn only. Verify that
    # replay without the guide reuses only unchanged prefill blocks.
    hinted = [dict(initial[0], content=initial[0]['content'] + ' Use a card.' * 200)]
    turn(api, hinted, two, max_tokens=8)
    continued = turn(api, follow, two)
    assert 0 < continued[1] < continued[2] and continued[0] == turn(api, follow)[0]
    for penalty in ['presence_penalty', 'frequency_penalty', 'repetition_penalty', 'seed']:
        value = 42 if penalty == 'seed' else 0.7
        turn(api, initial, two)
        trial = turn(api, follow, two, **{penalty: value})
        control = turn(api, follow, **{penalty: value})
        assert trial[1] is None and trial[0] == control[0]
    with urllib.request.urlopen(request(api, initial, two, max_tokens=256), timeout=30) as partial:
        assert partial.readline().startswith(b'data:')
        clear(api, 2)
        partial.read()
    assert turn(api, follow, two)[1] == 0
    assert turn(api, follow, ticket(3))[1] == 0
    print('Isolation, edits, penalties and in-flight clear passed', flush=True)

    for limit in [32, 128]:
        rows = []
        for index in range(8):
            scope = ticket(limit + index)
            pair = {}
            for enabled in ([False, True] if index % 2 == 0 else [True, False]):
                turn(api, initial, scope if enabled else None, max_tokens=8)
                pair[enabled] = turn(api, follow, scope if enabled else None, max_tokens=limit)
            before, after = pair[False], pair[True]
            assert before[0] == after[0] and before[2] == after[2] and before[5] == after[5] and after[1] > 0
            rows.append([before[3], after[3], before[4], after[4]])
        print(json.dumps(dict(max_output=limit, matched=len(rows), generated=after[5], prompt=after[2], reused=after[1],
                              median_ms=list(map(statistics.median, zip(*rows))), pairs_ms=rows)), flush=True)

    scope = ticket(200)
    first = turn(router, initial, scope, reasoning_effort='none')
    thread = initial + [dict(role='assistant', content=first[0]), follow[-1]]
    second = turn(router, thread, scope, reasoning_effort='none')
    assert first[1] == 0 and second[1] > 0
    assert turn(router, thread, scope, studio_observe=True)[1] is None
    print('Apex follow-up reused', second[1], 'of', second[2], 'tokens. Studio bypass passed.')


def main(args):
    assert hashlib.sha256((args.model/'model.safetensors').read_bytes()).hexdigest() == MODEL_SHA
    api, router = unused_port(), unused_port()
    while api == router:
        router = unused_port()
    python = args.core / 'runtime/python/bin/python3'
    host = (args.packaged or ROOT / 'Build') / 'MLXHost.py'
    apex = (args.packaged or ROOT / 'Resources') / 'Routing/apex.py'
    with tempfile.TemporaryFile('w+') as log:
        processes = []
        try:
            processes.append(subprocess.Popen([python, '-I', '-B', host, '--pack', args.pack, '--model', args.model,
                '--port', str(api), '--memory-limit', str(2 << 30), '--prefill-step-size', str(args.step)],
                env=dict(os.environ, TENSOR_MLX_PREFIX_KEY=KEY.hex()), cwd=args.core, stdout=log, stderr=log))
            wait_ready(processes[-1], api, 'ready', log)
            processes.append(subprocess.Popen([python, '-I', '-B', ROOT/'Build/test_mlx_router.py', '--router-worker',
                '--text-only', '--apex', apex, '--api-port', str(api), '--listen-port', str(router)],
                cwd=args.core, stdout=log, stderr=log))
            wait_ready(processes[-1], router, 'v1/models', log)
            verify(api, router)
        finally:
            for process in reversed(processes):
                process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('core', 'pack', 'model', 'packaged'):
        parser.add_argument('--' + name, type=lambda path: Path(path).resolve(), required=name != 'packaged')
    parser.add_argument('--step', type=int, default=256)
    main(parser.parse_args())
