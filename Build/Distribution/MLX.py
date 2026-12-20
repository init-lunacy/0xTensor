"""Install and verify the app-owned optional MLX pack. No pip, hooks or wheel scripts run."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import stat
import tempfile
import urllib.parse
import urllib.request
import zipfile

LOCK = Path(__file__).with_name('MLXLock.json')


def digest(path):
    value = hashlib.sha256()
    with Path(path).open('rb') as source:
        for block in iter(lambda: source.read(1 << 20), b''): value.update(block)
    return value.hexdigest()


def lock():
    data = json.loads(LOCK.read_text())
    if data['version'] != 1 or len(data['wheels']) != 5:
        raise ValueError('Invalid bundled MLX lock')
    for entry in data['wheels']:
        url = urllib.parse.urlsplit(entry['url'])
        if url.scheme != 'https' or url.hostname != 'files.pythonhosted.org' or url.username or url.password:
            raise ValueError('Invalid bundled wheel origin')
        if Path(entry['name']).name != entry['name'] or not entry['name'].endswith('.whl'):
            raise ValueError('Invalid bundled wheel filename')
    return data


def pack_name(): return lock()['provider'] + '-' + digest(LOCK)[:16]


def private_folder(path, create=True):
    path = Path(path).absolute()
    for part in [path] + list(path.parents):
        if part.is_symlink(): raise ValueError('Provider paths cannot contain symlinks')
    if create: path.mkdir(parents=True, exist_ok=True, mode=0o700)
    if path.stat().st_uid != os.getuid() or path.stat().st_mode & 0o077:
        raise ValueError('Provider directory must be owned by you and private (0700)')
    return path


def wheel_entries(archive):
    entries = []
    total = 0
    seen = set()
    for info in archive.infolist():
        name = PurePosixPath(info.filename)
        mode = info.external_attr >> 16
        if (not info.filename or not name.parts or name.is_absolute() or '..' in name.parts or '\\' in info.filename
                or stat.S_ISLNK(mode) or '.data' in name.parts[0] or info.filename in seen):
            raise ValueError('Unsafe wheel entry')
        seen.add(info.filename)
        if info.is_dir(): continue
        total += info.file_size
        if total > 1 << 30 or len(entries) > 20000: raise ValueError('Wheel exceeds pack limits')
        # Wheels do not get to install startup hooks or execute setup code.
        if name.suffix == '.pth' or name.name in ('sitecustomize.py', 'usercustomize.py'):
            raise ValueError('Wheel startup hooks are not supported')
        entries.append(info)
    return entries


def checked_wheels(folder):
    pins = lock()['wheels']
    if {p.name for p in folder.iterdir()} != {e['name'] for e in pins}:
        raise ValueError('MLX wheel inventory changed')
    result = []
    for entry in pins:
        path = folder / entry['name']
        if path.is_symlink() or not path.is_file() or path.stat().st_size != entry['bytes'] or digest(path) != entry['sha256']:
            raise ValueError('MLX wheel failed verification')
        result.append(path)
    return result


def verify(pack):
    pack = Path(pack).absolute()
    private_folder(pack, create=False)
    if {p.name for p in pack.iterdir()} != {'wheels', 'site'}:
        raise ValueError('MLX pack inventory changed')
    wheels, site = pack / 'wheels', pack / 'site'
    if wheels.is_symlink() or site.is_symlink() or not site.is_dir():
        raise ValueError('Unsafe MLX pack')
    expected = {}
    for path in checked_wheels(wheels):
        with zipfile.ZipFile(path) as archive:
            for entry in wheel_entries(archive):
                if entry.filename in expected: raise ValueError('Conflicting wheel files')
                expected[entry.filename] = hashlib.sha256(archive.read(entry)).hexdigest()
    actual = set()
    for path in site.rglob('*'):
        if path.is_symlink(): raise ValueError('MLX components cannot be symlinks')
        if path.is_dir(): continue
        name = path.relative_to(site).as_posix()
        actual.add(name)
        if not path.is_file() or expected.get(name) != digest(path):
            raise ValueError('MLX component failed verification')
    if actual != set(expected): raise ValueError('MLX component inventory changed')
    return site


def install(home, cache, download=False):
    home, cache = private_folder(home), private_folder(cache)
    final = home / pack_name()
    if final.exists(): verify(final); return final
    for entry in lock()['wheels']:
        path = cache / entry['name']
        if path.is_symlink(): raise ValueError('Unsafe MLX cache entry')
        if path.exists() and path.stat().st_size == entry['bytes'] and digest(path) == entry['sha256']: continue
        if not download: raise ValueError('Download the selected optional MLX provider first')
        with tempfile.NamedTemporaryFile(dir=cache, prefix='.wheel-', delete=False) as output:
            temporary = Path(output.name)
            try:
                request = urllib.request.Request(entry['url'], headers={'User-Agent': '0xTensor-Provider/1'})
                with urllib.request.urlopen(request, timeout=60) as source:
                    if urllib.parse.urlsplit(source.url).scheme != 'https': raise ValueError('Insecure wheel redirect')
                    size = 0
                    while block := source.read(1 << 20):
                        size += len(block)
                        if size > entry['bytes']: raise ValueError('Oversized wheel')
                        output.write(block)
                output.flush()
                if size != entry['bytes'] or digest(temporary) != entry['sha256']:
                    raise ValueError('Downloaded wheel failed verification')
                temporary.replace(path)
            finally: temporary.unlink(missing_ok=True)
        print(json.dumps({'message': 'Verified optional provider wheel', 'completed': entry['name']}), flush=True)
    with tempfile.TemporaryDirectory(prefix='.mlx-stage-', dir=home) as temporary:
        stage = Path(temporary) / 'pack'
        stage.mkdir(mode=0o700)
        (stage / 'wheels').mkdir(parents=True, mode=0o700)
        (stage / 'site').mkdir(mode=0o700)
        for entry in lock()['wheels']: shutil.copyfile(cache / entry['name'], stage / 'wheels' / entry['name'])
        for path in checked_wheels(stage / 'wheels'):
            with zipfile.ZipFile(path) as archive:
                for entry in wheel_entries(archive):
                    target = stage / 'site' / entry.filename
                    target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
                    with target.open('xb') as output: output.write(archive.read(entry))
                    target.chmod(0o600)
        verify(stage)
        stage.replace(final)
    return final


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['install', 'verify'])
    parser.add_argument('--home', type=Path, required=True)
    parser.add_argument('--cache', type=Path)
    parser.add_argument('--download', action='store_true')
    args = parser.parse_args()
    if args.action == 'verify': print(verify(args.home))
    else:
        if args.cache is None: parser.error('--cache is required for install')
        print(json.dumps({'ready': True, 'pack': str(install(args.home, args.cache, args.download))}))
