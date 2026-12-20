#!/bin/zsh
# Embed the pinned upstream arm64 runtime; signing and post-sign hashes belong to sign.py.
set -euo pipefail
[[ $# == 1 && -d "$1/Contents/Resources" ]] || { print -u2 'Usage: Llama.zsh app-path'; exit 2; }
cd "${0:A:h:h:h}"
python3 - "$1" <<'PY'
import hashlib
import os
from pathlib import Path, PurePosixPath
import shutil
import sys
import tarfile
import tempfile

archive = Path('.build/components/llama.tar.gz')
def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as source:
        for block in iter(lambda: source.read(1 << 20), b''):
            value.update(block)
    return value.hexdigest()

expected = '4e5908c1dcbea76e7465485be630e2799a56dab5015f1fbed447546a7f7c40d5'
if not archive.is_file() or digest(archive) != expected:
    raise SystemExit('Missing or changed pinned llama.cpp b13526 arm64 archive in .build/components/llama.tar.gz')
app = Path(sys.argv[1]).resolve()
frameworks = app / 'Contents/Frameworks'
frameworks.mkdir(exist_ok=True)
if frameworks.is_symlink():
    raise SystemExit('Frameworks must not be a symlink')
target = frameworks / 'llama'
if target.is_symlink():
    raise SystemExit('llama destination must not be a symlink')
with tempfile.TemporaryDirectory(prefix='llama-stage-', dir=frameworks) as tmp:
    stage = Path(tmp) / 'llama'
    stage.mkdir()
    with tarfile.open(archive, 'r:gz') as bundle:
        members = {member.name: member for member in bundle.getmembers()}
        selected = [m for m in members.values() if len(PurePosixPath(m.name).parts) == 2
                    and (m.name.endswith('.1.dylib') or PurePosixPath(m.name).name in
                         ('llama-server', 'libllama-server-impl.dylib', 'LICENSE'))]
        names = {PurePosixPath(m.name).name for m in selected}
        if not {'llama-server', 'LICENSE', 'libllama.1.dylib', 'libggml-metal.1.dylib'} <= names:
            raise SystemExit('Incomplete llama.cpp release')
        for member in selected:
            original = member
            visited = set()
            while member.issym():
                if member.name in visited or '/' in member.linkname or member.linkname in ('.', '..'):
                    raise SystemExit('Unsafe llama.cpp symlink')
                visited.add(member.name)
                member = members[str(PurePosixPath(member.name).parent / member.linkname)]
            if not member.isfile() or member.size > 256 << 20:
                raise SystemExit('Unsafe llama.cpp archive entry')
            destination = stage / PurePosixPath(original.name).name
            if destination.name == 'LICENSE':
                destination = app / 'Contents/Resources/llama-LICENSE'
            with bundle.extractfile(member) as source, destination.open('wb') as output:
                shutil.copyfileobj(source, output)
            destination.chmod(0o644 if destination.name == 'llama-LICENSE' else 0o755)
    if target.exists():
        shutil.rmtree(target)
    os.replace(stage, target)
print('Embedded llama.cpp b13526 (arm64); sign inner binaries before generating Resources/Llama.json')
PY
