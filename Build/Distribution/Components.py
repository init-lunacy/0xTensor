"""Managed-file inventory and APFS clone/swap updates; user files are never owned."""
import ctypes
import json
import os
from pathlib import Path, PurePosixPath
import stat
import subprocess

from Downloads import check_cancelled, digest

MANIFEST = "Components.json"
SENSITIVITY = "work/tune/im4-error.json"
PREFIXES = ("outputs/Heretic Max Plus/runtime/", "outputs/Heretic Max Plus/tools/",
            "outputs/Heretic Max Plus/app/", "outputs/Swift Local/runtime/",
            "outputs/Heretic Trial/runtime/")
REQUIRED = ("outputs/Heretic Max Plus/app/engine",
            "outputs/Heretic Max Plus/runtime/python/bin/python3",
            "outputs/Heretic Max Plus/runtime/engine/splash",
            "outputs/Swift Local/runtime/install/launcher.py",
            "outputs/Heretic Max Plus/tools/playwright/driver/node",
            "outputs/Heretic Max Plus/tools/chrome-headless-shell-mac-arm64/chrome-headless-shell")


def allowed(name):
    path = PurePosixPath(name)
    return (not path.is_absolute() and name == str(path) and ".." not in path.parts
            and (name == SENSITIVITY or name.startswith(PREFIXES) or
                 (path.parent == PurePosixPath("outputs/Heretic Max Plus") and path.suffix == ".command")))


def safe_path(root, name):
    if not allowed(name):
        raise ValueError("Invalid managed component path.")
    path = root / name
    for parent in path.parents:
        if parent == root:
            break
        if parent.is_symlink():
            raise ValueError("Unexpected link in a managed component directory.")
    return path


def inventory(root, names=None):
    result = dict(schema=1, files={}, links={}, modes={})
    paths = (safe_path(root, name) for name in names) if names is not None else root.rglob("*")
    for path in paths:
        check_cancelled()
        name = path.relative_to(root).as_posix()
        if not allowed(name):
            continue
        safe_path(root, name)
        if path.is_symlink():
            target = os.readlink(path)
            resolved = path.resolve()
            if Path(target).is_absolute() or not resolved.is_relative_to(root.resolve()):
                raise ValueError("A managed runtime link escapes the installation.")
            result["links"][name] = target
        elif path.is_file():
            result["files"][name] = digest(path)
            result["modes"][name] = stat.S_IMODE(path.stat().st_mode)
    return result


def read_manifest(root):
    path = root / MANIFEST
    if path.is_symlink():
        raise ValueError("Invalid managed component manifest.")
    result = json.loads(path.read_text())
    if (result.get("schema") != 1 or not isinstance(result.get("files"), dict)
            or not isinstance(result.get("links"), dict) or not isinstance(result.get("modes"), dict)
            or set(result["files"]) & set(result["links"]) or set(result["modes"]) != set(result["files"])):
        raise ValueError("Invalid managed component manifest.")
    for name in set(result["files"]) | set(result["links"]):
        safe_path(root, name)
    for value in result["files"].values():
        if not isinstance(value, str) or len(value) != 64 or any(c not in "0123456789abcdef" for c in value):
            raise ValueError("Invalid managed component checksum.")
    for value in result["modes"].values():
        if not isinstance(value, int) or not 0 <= value <= 0o777:
            raise ValueError("Invalid managed component permissions.")
    for value in result["links"].values():
        if not isinstance(value, str) or Path(value).is_absolute():
            raise ValueError("Invalid managed runtime link.")
    return result


def write_manifest(root, value):
    target = root / MANIFEST
    if target.is_symlink():
        raise ValueError("Invalid managed component manifest.")
    target.write_text(json.dumps(value, sort_keys=True, indent=2) + "\n")


def verify(root, manifest=None):
    if root.is_symlink() or not root.is_dir():
        raise ValueError("Invalid managed component directory.")
    manifest = read_manifest(root) if manifest is None else manifest
    names = set(manifest["files"]) | set(manifest["links"])
    if inventory(root, names) != manifest:
        raise ValueError("Managed components failed verification. Repair the local runtime.")
    for name in REQUIRED:
        path = safe_path(root, name)
        if name not in names or not path.is_file():
            raise ValueError("The managed runtime is incomplete.")
    for name in REQUIRED[:3] + REQUIRED[4:]:
        if not os.access(root / name, os.X_OK):
            raise ValueError("A managed component is not executable.")
    return manifest


def clone_tree(source, destination):
    if source.is_symlink() or not source.is_dir() or destination.exists():
        raise ValueError("Invalid runtime update staging directory.")
    subprocess.run(["/bin/cp", "-cR", str(source), str(destination)], check=True)


def overlay(source, target, manifest, previous):
    # Remove only formerly declared managed entries that no longer ship.
    names = set(manifest["files"]) | set(manifest["links"])
    old = set(previous["files"]) | set(previous["links"])
    for name in old - names:
        path = safe_path(target, name)
        if path.is_symlink() or path.is_file():
            path.unlink()
        elif path.exists():
            raise ValueError("A managed file was replaced by a directory.")
    for name in names:
        check_cancelled()
        src, dst = safe_path(source, name), safe_path(target, name)
        dst.parent.mkdir(parents=True, exist_ok=True)
        if dst.is_symlink() or dst.is_file():
            dst.unlink()
        elif dst.exists():
            raise ValueError("A managed file was replaced by a directory.")
        if name in manifest["links"]:
            dst.symlink_to(manifest["links"][name])
        else:
            if ctypes.CDLL(None, use_errno=True).clonefile(os.fsencode(src), os.fsencode(dst), 0):
                raise OSError(ctypes.get_errno(), "Runtime repair requires APFS file cloning.")
    write_manifest(target, manifest)
    verify(target)


def swap(first, second):
    # RENAME_SWAP is atomic on the required internal APFS volume.
    system = ctypes.CDLL(None, use_errno=True)
    function = system.renamex_np
    function.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
    function.restype = ctypes.c_int
    if function(os.fsencode(first), os.fsencode(second), 2):
        raise OSError(ctypes.get_errno(), "Atomic runtime swap failed; original installation retained.")


def replace(final, source, scratch):
    """Source is verified managed content; snapshot current user files at commit time."""
    manifest = verify(source)
    if final.is_symlink() or not final.is_dir():
        raise ValueError("Install the local runtime before repairing or rolling back.")
    previous = read_manifest(final) if (final / MANIFEST).exists() else inventory(final, set(manifest["files"]) | set(manifest["links"]))
    # Legacy installs get an integrity snapshot of known files, without adopting unknown state.
    snapshot = previous
    candidate = scratch / "candidate"
    clone_tree(final, candidate)
    overlay(source, candidate, manifest, previous)
    backup = final.with_name(final.name + ".rollback")
    if backup.is_symlink():
        raise ValueError("Invalid runtime backup directory.")
    held = scratch / "previous-backup"
    check_cancelled()
    if backup.exists():
        backup.rename(held)
    exchanged = False
    try:
        # Cancellation is checked before this transaction, not between its renames.
        swap(candidate, final)
        exchanged = True
        write_manifest(candidate, snapshot)
        candidate.rename(backup)
    except BaseException:
        if exchanged:
            swap(candidate, final)
        if held.exists():
            held.rename(backup)
        raise
