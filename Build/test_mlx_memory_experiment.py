"""Fixture-only allocator experiment. No production switch, cache snapshots or installs.

Compare fresh processes at matched workload. The adaptive variant changes exactly
one generation-boundary allocator call in an in-memory copy of the provider source.
Unreported OS pressure never authorizes retention. Nothing is written to the host.
"""
import argparse
import inspect
import json
import os
from pathlib import Path
import textwrap
try:
    from .test_provider_controls import ROOT, exercise, free_port
except ImportError:
    from test_provider_controls import ROOT, exercise, free_port


def fixture_boundary_cache(mx, memory_limit):
    # sysctl exports dispatch-level pressure (1 normal, 2 warning, 4 critical),
    # distinct from the kernel's internal 0..4 enum.
    value = ctypes.c_int()
    size = ctypes.c_size_t(ctypes.sizeof(value))
    try:
        ok = ctypes.CDLL(None).sysctlbyname(b'kern.memorystatus_vm_pressure_level',
            ctypes.byref(value), ctypes.byref(size), None, 0) == 0
    except (AttributeError, OSError):
        ok = False
    if ok and size.value == ctypes.sizeof(value) and value.value == 4:
        mx.clear_cache()
        raise RuntimeError('Critical OS pressure: stop fixture')
    retain = (ok and size.value == ctypes.sizeof(value) and value.value == 1
              and memory_limit - process_memory() >= 512 << 20)
    if not retain:
        mx.clear_cache()
    return {'os_pressure': value.value if ok else None,
            'action': 'retained' if retain else 'cleared', 'allocator_bytes': mx.get_cache_memory()}


def main(args):
    source = (ROOT / 'Build/MLXHost.py').read_text()
    assert source.count('                            mx.clear_cache()') == 1
    adaptive = source.replace('                            mx.clear_cache()',
                              '                            server.allocator_fixture = fixture_boundary_cache(mx, memory_limit)')
    adaptive = adaptive.replace("'provider_settings': self.server.provider_settings}",
        "'provider_settings': self.server.provider_settings, 'allocator_fixture': getattr(self.server, 'allocator_fixture', None)}")
    helper = textwrap.dedent(inspect.getsource(fixture_boundary_cache))
    outputs = []
    # Reversed order across two process pairs, never retain across a process.
    for policy in ('clear', 'adaptive', 'adaptive', 'clear'):
        port = free_port()
        code = ('import importlib.util; '
            f's=importlib.util.spec_from_file_location("memory_fixture",{str(ROOT / "Build/MLXHost.py")!r}); '
            'm=importlib.util.module_from_spec(s); '
            f'exec(compile({(adaptive if policy == "adaptive" else source)!r},s.origin,"exec"),m.__dict__); '
            f'exec({helper!r},m.__dict__); '
            f'm.run({str(args.pack.resolve())!r},{str(args.model.resolve())!r},port={port},memory_limit={2 << 30})')
        result = exercise([str(args.python.resolve()), '-I', '-B', '-c', code],
            dict(os.environ, PYTHONDONTWRITEBYTECODE='1'), port,
            {'provider': 'mlx-lm', 'prefill_step_size': 256,
             'verification': 'provider-applied', 'prefix_cache_policy': 'none'})
        result['allocator_policy'] = policy
        outputs.append(result)
        print(json.dumps(result), flush=True)
    texts = {row['text_sha256'] for result in outputs for row in result['ordinary_chat']}
    assert len(texts) == 1, 'Allocator policy changed greedy fixture output'


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python', type=Path, required=True)
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--pack', type=Path, required=True)
    main(parser.parse_args())
