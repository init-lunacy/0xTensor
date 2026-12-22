"""Trust, request and lifecycle tests for the optional MLX provider; no dependency installation."""
import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parent

def module(name, file):
    spec = importlib.util.spec_from_file_location(name, file)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result

pack = module('mlx_pack_test', ROOT / 'Distribution/MLX.py')
host = module('mlx_host_test', ROOT / 'MLXHost.py')


class PackTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve()
        self.original = pack.LOCK
        self.addCleanup(setattr, pack, 'LOCK', self.original)
        self.cache = self.root / 'cache'
        self.cache.mkdir(mode=0o700)
        pins = []
        for index in range(5):
            name = f'fixture{index}-1-py3-none-any.whl'
            wheel = self.cache / name
            with zipfile.ZipFile(wheel, 'w') as archive:
                archive.writestr(f'fixture{index}/__init__.py', '# verified inert fixture\n')
            pins.append({'name': name, 'url': 'https://files.pythonhosted.org/' + name,
                         'bytes': wheel.stat().st_size, 'sha256': pack.digest(wheel)})
        pack.LOCK = self.root / 'lock.json'
        pack.LOCK.write_text(json.dumps({'version': 1, 'provider': 'fixture', 'wheels': pins}))

    def test_offline_atomic_install_and_reverification(self):
        installed = pack.install(self.root / 'packs', self.cache)
        self.assertEqual(pack.verify(installed), installed / 'site')
        self.assertEqual(pack.install(self.root / 'packs', self.cache), installed)
        (installed / 'site/fixture0/__init__.py').write_text('# tampered')
        with self.assertRaises(ValueError): pack.verify(installed)

    def test_extra_files_and_symlinks_fail_closed(self):
        installed = pack.install(self.root / 'packs', self.cache)
        extra = installed / 'site/extra.py'
        extra.write_text('# extra')
        with self.assertRaises(ValueError): pack.verify(installed)
        extra.unlink()
        target = installed / 'site/fixture0/__init__.py'
        target.unlink(); target.symlink_to(installed / 'site/fixture1/__init__.py')
        with self.assertRaises(ValueError): pack.verify(installed)

    def test_archive_traversal_and_startup_hooks_rejected(self):
        for name in ('../escape.py', '/absolute.py', 'x.pth', 'sitecustomize.py'):
            file = self.root / 'unsafe.zip'
            with zipfile.ZipFile(file, 'w') as archive: archive.writestr(name, 'bad')
            with zipfile.ZipFile(file) as archive:
                with self.assertRaises(ValueError): pack.wheel_entries(archive)

    def test_missing_or_tampered_cached_wheel_never_installs(self):
        next(self.cache.iterdir()).write_bytes(b'tampered')
        with self.assertRaises(ValueError): pack.install(self.root / 'packs', self.cache)
        self.assertEqual(list((self.root / 'packs').iterdir()), [])


class RequestTests(unittest.TestCase):
    def test_memory_ceiling_rejects_above_22gib_before_loading_assets(self):
        with patch.object(host.sys, 'version_info', (3, 13)):
            for limit in ((22 << 30) + 1, 64 << 30, (256 << 20) - 1):
                with self.assertRaisesRegex(ValueError, 'Invalid provider limits'):
                    host.run(None, None, memory_limit=limit)

    def test_prefill_control_is_a_closed_provider_setting(self):
        for value in (128, 256, 512): self.assertEqual(host.validate_prefill(value), value)
        for value in (True, 0, 64, 1024, 256.0, '256', None):
            with self.assertRaises(ValueError): host.validate_prefill(value)

    def test_text_request_and_bounds(self):
        valid = {'messages': [{'role': 'user', 'content': 'hello'}], 'max_tokens': 8, 'stream': True}
        self.assertEqual(host.validate_request(valid)['max_tokens'], 8)
        self.assertEqual(host.validate_request(dict(valid, max_tokens=16384))['max_tokens'], 4096)
        for patch in ({'max_tokens': 0}, {'max_tokens': True}, {'max_tokens': 131073},
                      {'temperature': float('nan')}, {'temperature': 3}, {'stream': 1},
                      {'seed': True}, {'seed': -1}, {'seed': 1 << 32}, {'top_p': 2}, {'min_p': -1},
                      {'top_k': 1.5}, {'repetition_penalty': 0}, {'presence_penalty': 3},
                      {'tools': [{'type': 'function'}]}, {'messages': []},
                      {'messages': [{'role': 'user', 'content': [{'type': 'image_url'}]}]}):
            with self.assertRaises(ValueError): host.validate_request(dict(valid, **patch))

    def test_local_model_code_and_links_rejected(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary).resolve()
            (folder / 'config.json').write_text('{"model_type":"llama"}')
            (folder / 'model.safetensors').write_bytes(b'fixture')
            self.assertEqual(host.validate_model(folder, 1024), folder)
            (folder / 'evil.py').write_text('raise RuntimeError()')
            with self.assertRaises(ValueError): host.validate_model(folder, 1024)
            (folder / 'evil.py').unlink()
            (folder / 'config.json').write_text('{"auto_map":{"AutoModel":"evil.module"}}')
            with self.assertRaises(ValueError): host.validate_model(folder, 1024)


if __name__ == '__main__': unittest.main()
