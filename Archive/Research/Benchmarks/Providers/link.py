"""Run with python3 replay.py /path/to/project after a local Swift debug build."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess
from tempfile import TemporaryDirectory


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('project', type=Path)
    project = parser.parse_args().project.resolve()
    source = Path(__file__).resolve().parent
    debug = project / '.build/debug'
    commands = json.loads((debug / 'description.json').read_text())['swiftCommands']
    flags = next(v['otherArguments'] for k, v in commands.items() if k.startswith('C.MaxPlus-'))
    maps = [arg for arg in flags if arg.startswith('-fmodule-map-file=')]
    objects = shlex.split((debug / 'MaxPlus.product/Objects.LinkFileList').read_text())
    with TemporaryDirectory() as folder:
        binary = Path(folder) / 'Live'
        subprocess.run([
            'swiftc', '-swift-version', '6', '-parse-as-library', '-target',
            flags[flags.index('-target') + 1], '-I', debug / 'Modules',
            '-module-cache-path', Path(folder) / 'Modules',
            *[part for item in maps for part in ('-Xcc', item)],
            source / 'Screen.swift', *objects, '-o', binary
        ], cwd=project, check=True)
        import shutil; shutil.copy2(binary, project / '.build/studio5-provider-screen')


if __name__ == '__main__':
    main()
