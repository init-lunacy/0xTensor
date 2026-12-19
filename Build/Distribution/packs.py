"""Maintainer utility. Build only the named support assets, never a runtime state directory."""
import ast
import gzip
import hashlib
import json
import sys
import tarfile
from pathlib import Path

here = Path(__file__).resolve().parent
source, out = (Path(arg).resolve() for arg in sys.argv[1:])
out.mkdir(parents=True, exist_ok=True)
models, runtime = {}, {}
service = source / 'Heretic Max Plus/runtime'


def pack(name, files):
    path = out / name
    with path.open("wb") as sink, gzip.GzipFile(filename="", mode="wb", fileobj=sink,
                                                compresslevel=3, mtime=0) as stream:
        with tarfile.open(fileobj=stream, mode="w|") as archive:
            for key, file in sorted(files.items()):
                assert file.is_file() and not file.is_symlink() and '..' not in Path(key).parts, key
                data = file.read_bytes()
                if any(token in data for token in (b'/Users/', b'/private/var/folders/', b'github_pat_', b'BEGIN PRIVATE KEY')):
                    raise ValueError(key)
                info = tarfile.TarInfo(key)
                info.size, info.mode = len(data), 0o700 if key.endswith('/splash') else 0o600
                with file.open("rb") as handle:
                    archive.addfile(info, handle)
    print(name, path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest(), flush=True)


for inventory in (models, runtime):
    inventory['NOTICE.txt'] = here / 'NOTICE.txt'
    inventory['LICENSE'] = service / 'LICENSE'
runtime['THIRD_PARTY_NOTICES'] = service / 'THIRD_PARTY_NOTICES'
runtime['splash.metallib'] = service / 'engine/splash.metallib'
for file in ('splash', 'rank.patch'):
    runtime['adapter/' + file] = source / 'Heretic Trial/runtime/engine' / file
for package in ('sympy', 'mpmath', 'sympy-1.14.0.dist-info/licenses', 'mpmath-1.3.0.dist-info'):
    for item in (service / 'math' / package).rglob('*'):
        if item.is_file() and (item.suffix == '.py' or item.name in ('LICENSE', 'AUTHORS')):
            runtime[str(item.relative_to(service))] = item
pack('Tools.tar.gz', runtime)

for key in ('adapter_model.safetensors', 'adapter_config.json', 'provenance.json', 'NOTICE.txt', 'LICENSE'):
    models['adapter/' + key] = source / 'Heretic Trial/adapter' / key
for profile in ('Heretic Focus', 'Heretic M4', 'Heretic Apex 32'):
    folder = source / profile / 'models' / profile.replace(' ', '-')
    for name in ('config.json', 'model.safetensors.index.json', 'heretic.safetensors'):
        models[profile + '/' + name] = folder / name
models['Model SHA256.txt'] = source / 'Heretic M4/Model SHA256.txt'
models['diagonal.npy'] = source.parent / 'work/max/diagonal.npy'
pins = next(ast.literal_eval(node.value) for node in ast.parse((here.parent / 'Calibrate.py').read_text()).body
            if isinstance(node, ast.Assign) and node.targets[0].id == 'PINS')
for key, digest in pins.items():
    path = source / key
    assert hashlib.sha256(path.read_bytes()).hexdigest() == digest
    if key.startswith('../work/tune/raw/'):
        models['raw/' + path.name] = path
pack('Projections.tar.gz', models)
