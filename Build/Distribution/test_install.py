"""Offline regression checks for the release installer. No engine or model required."""
import hashlib
import json
import struct
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import Downloads
import Install
import Components
import os
import shutil


class InstallerTests(unittest.TestCase):
    def setUp(self):
        scratch = Path(__file__).resolve().parents[2] / ".build/installer-tests"
        scratch.mkdir(parents=True, exist_ok=True)
        folder = tempfile.TemporaryDirectory(dir=scratch)
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name).resolve()
        self.item = dict(path="model/data", sha256=hashlib.sha256(b"valid").hexdigest(),
                         url="https://huggingface.co/example", bytes=5)

    def test_discovery_table_is_pinned_and_managed_separately_from_weights(self):
        stage = self.folder / "stage"
        Install.install_sensitivity(stage)
        self.assertEqual(list(Components.inventory(stage)["files"]), [Components.SENSITIVITY])
        rows = json.loads((stage / Components.SENSITIVITY).read_text())
        self.assertEqual(len({entry["module"] for entry in rows}), 44)
        self.assertTrue(all(entry["power"] > 0 for entry in rows))
        self.assertFalse(Components.allowed("work/tune/raw/layer"))
        (self.folder / "im4-error.json").write_text("[]")
        with patch.object(Install, "RESOURCES", self.folder), self.assertRaises(ValueError):
            Install.install_sensitivity(self.folder / "invalid")

    def test_catalog(self):
        catalog = json.loads((Install.RESOURCES / "Catalog.json").read_text())
        for item in catalog:
            Downloads.validate(item)
        self.assertEqual(len({i["path"] for i in catalog}), len(catalog))
        self.assertEqual(sum(i["bytes"] for i in catalog), 29004279793)
        self.assertEqual(sum(i["path"].endswith(".safetensors") for i in catalog), 12)
        for patchset in [dict(path="../other"), dict(url="http://huggingface.co/example"),
                         dict(url="https://github.com.evil.example"), dict(sha256="/" * 64)]:
            with self.assertRaises(ValueError):
                Downloads.validate(dict(self.item, **patchset))

    def test_verified_download_is_reused_and_partial_is_promoted(self):
        dest = self.folder / "model"
        dest.with_suffix(".part").write_bytes(b"valid")
        with patch("Downloads.subprocess.Popen", side_effect=AssertionError):
            for _ in range(2):
                Downloads.transfer(self.item, dest, lambda _: None)
                self.assertEqual(dest.read_bytes(), b"valid")

    def test_pause_during_spawn_reaps_the_transfer(self):
        with patch("Downloads._cancelled", False), patch("Downloads.subprocess.Popen") as launch:
            process = launch.return_value.__enter__.return_value
            process.poll.return_value = None
            def interrupt(*args, **kwargs):
                Downloads.request_cancel()
                return launch.return_value
            launch.side_effect = interrupt
            with self.assertRaises(SystemExit) as stopped:
                Downloads.transfer(self.item, self.folder / "data", lambda _: self.fail())
            self.assertEqual(stopped.exception.code, 130)
            process.terminate.assert_called_once()
            launch.return_value.__exit__.assert_called_once()

    def test_small_files_allow_redirects_but_reject_wrong_content(self):
        dest = self.folder / "tiny"
        part = dest.with_suffix(".part")
        with patch("Downloads.subprocess.Popen") as launch, patch("Downloads.time.sleep"):
            process = launch.return_value.__enter__.return_value
            process.poll.return_value = 0
            def respond(command, **kwargs):
                self.assertGreaterEqual(int(command[command.index("--max-filesize")+1]), 1024)
                part.write_bytes(b"wrong" if launch.call_count == 1 else b"valid")
                return launch.return_value
            launch.side_effect = respond
            Downloads.transfer(self.item, dest, lambda _: None)
            self.assertEqual(launch.call_count, 2)
            self.assertEqual(dest.read_bytes(), b"valid")

    def test_bad_download_is_never_published(self):
        dest = self.folder / "model"
        dest.write_bytes(b"wrong")
        with patch("Downloads.subprocess.Popen", side_effect=OSError), self.assertRaises(OSError):
            Downloads.transfer(self.item, dest, lambda _: None)
        self.assertFalse(dest.exists())

    def test_symlink_cannot_redirect_a_transfer(self):
        other = self.folder / "other"
        other.write_bytes(b"other")
        path = self.folder / "file"
        path.symlink_to(other)
        with self.assertRaises(ValueError):
            Downloads.transfer(self.item, path, lambda _: None)
        self.assertEqual(other.read_bytes(), b"other")

    def test_only_replaced_tensors_are_removed(self):
        header = {name: {"data_offsets": [i, i+1]} for i, name in enumerate("abcd")}
        raw = json.dumps(header).encode()
        source, out = self.folder / "before", self.folder / "after"
        source.write_bytes(struct.pack("<Q", len(raw)) + raw + b"abcd")
        Install.strip_projections(source, out, {"b"})
        data = out.read_bytes()
        n = 8 + int.from_bytes(data[:8], "little")
        self.assertEqual(data[n:], b"acd")
        self.assertEqual(json.loads(data[8:n])["c"]["data_offsets"], [1, 2])
        self.assertEqual(source.read_bytes()[-4:], b"abcd")

    def test_existing_installation_is_never_overwritten(self):
        before = self.folder / "Local-v1"
        before.mkdir()
        with self.assertRaises(ValueError):
            Install.install(self.folder, self.folder)
        self.assertTrue(before.is_dir())


class ComponentTests(unittest.TestCase):
    setUp = InstallerTests.setUp

    def fixture(self, name, version):
        root = self.folder / name
        for file in Components.REQUIRED:
            path = root / file
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(version)
            path.chmod(0o700)
        python = root / Components.REQUIRED[1]
        python.rename(python.with_name("python3.13"))
        python.symlink_to("python3.13")
        Components.write_manifest(root, Components.inventory(root))
        Components.verify(root)
        return root

    def test_core_catalog_has_no_models_draft_or_projections(self):
        catalog = json.loads((Install.RESOURCES / "Catalog.json").read_text())
        result = Install.selected_catalog(catalog, True)
        self.assertEqual({i["path"] for i in result}, {"browser.whl", "headless.zip"})
        self.assertEqual(sum(i["bytes"] for i in result), 156467894)
        self.assertEqual(Install.selected_catalog(catalog, False), catalog)
        with self.assertRaises(ValueError):
            Install.selected_catalog(result[:1], True)

    def test_core_install_uses_separate_cache_and_no_model_assembly(self):
        def tools(outputs, stock, files):
            generated = self.fixture("generated", "runtime")
            shutil.copytree(generated / "outputs", outputs)
        with patch("Install.download", return_value={}) as download, patch("Install.install_tools", side_effect=tools), patch("Install.make_profiles", side_effect=AssertionError), patch("Install.clone", side_effect=AssertionError):
            Install.install(self.folder, self.folder, "core")
        self.assertEqual(download.call_args.args[1], self.folder / "CoreDownloads")
        self.assertEqual(download.call_args.kwargs["reserve"], 3 << 30)
        self.assertEqual({i["path"] for i in download.call_args.args[0]}, Install.CORE_FILES)
        self.assertFalse((self.folder / "Local-v1").exists())
        self.assertFalse(any((self.folder / "Core-v1").rglob("*.safetensors")))
        Components.verify(self.folder / "Core-v1")

    def test_repair_and_rollback_preserve_models_unknown_files_and_new_data(self):
        current = self.fixture("Core-v1", "old")
        source = self.fixture("new", "new")
        model = current / "outputs/Swift Local/models/mine.gguf"
        model.parent.mkdir(parents=True); model.write_bytes(b"my weights")
        state = current / "outputs/Heretic Max Plus/.state/history"
        state.parent.mkdir(parents=True); state.write_text("before")
        retired = current / "outputs/Heretic Max Plus/app/retired.py"
        retired.write_text("old managed file")
        Components.write_manifest(current, Components.inventory(current))
        custom = current / "outputs/Heretic Max Plus/app/user-note.txt"
        custom.write_text("keep me")
        scratch = self.folder / "update"; scratch.mkdir()
        Components.replace(current, source, scratch)
        backup = self.folder / "Core-v1.rollback"
        Components.verify(current); Components.verify(backup)
        self.assertEqual((current / Components.REQUIRED[0]).read_text(), "new")
        self.assertFalse(retired.exists())
        self.assertEqual((backup / Components.REQUIRED[0]).read_text(), "old")
        state.write_text("after repair")
        second = self.folder / "rollback"; second.mkdir()
        Components.replace(current, backup, second)
        self.assertEqual((current / Components.REQUIRED[0]).read_text(), "old")
        self.assertEqual(model.read_bytes(), b"my weights")
        self.assertEqual(state.read_text(), "after repair")
        self.assertEqual(custom.read_text(), "keep me")
        self.assertEqual(retired.read_text(), "old managed file")
        Components.verify(current); Components.verify(backup)

    def test_legacy_repair_does_not_adopt_or_delete_unknown_files(self):
        current = self.fixture("Local-v1", "old")
        (current / Components.MANIFEST).unlink()
        unknown = current / "outputs/Heretic Max Plus/app/custom.py"
        unknown.write_text("personal code")
        source = self.fixture("new", "new")
        scratch = self.folder / "update"; scratch.mkdir()
        Components.replace(current, source, scratch)
        self.assertEqual(unknown.read_text(), "personal code")
        backup = self.folder / "Local-v1.rollback"
        self.assertNotIn(unknown.relative_to(current).as_posix(), Components.read_manifest(backup)["files"])
        Components.verify(backup)

    def test_failed_atomic_swap_restores_previous_backup(self):
        current = self.fixture("Local-v1", "old")
        backup = self.fixture("Local-v1.rollback", "older")
        source = self.fixture("new", "new")
        scratch = self.folder / "update"; scratch.mkdir()
        with patch("Components.swap", side_effect=OSError("test")), self.assertRaises(OSError):
            Components.replace(current, source, scratch)
        self.assertEqual((current / Components.REQUIRED[0]).read_text(), "old")
        self.assertEqual((backup / Components.REQUIRED[0]).read_text(), "older")

    def test_corrupted_backup_and_manifest_model_paths_are_rejected(self):
        root = self.fixture("Local-v1", "old")
        (root / Components.REQUIRED[0]).write_text("corrupt")
        with self.assertRaises(ValueError): Components.verify(root)
        bad = Components.read_manifest(root)
        bad["files"]["outputs/Swift Local/models/model.gguf"] = "0" * 64
        bad["modes"]["outputs/Swift Local/models/model.gguf"] = 0o600
        Components.write_manifest(root, bad)
        with self.assertRaises(ValueError): Components.read_manifest(root)

    def test_corrupt_existing_runtime_can_repair_but_backup_is_not_trusted(self):
        current = self.fixture("Core-v1", "old")
        (current / Components.REQUIRED[0]).write_text("broken")
        source = self.fixture("new", "new")
        scratch = self.folder / "update"; scratch.mkdir()
        Components.replace(current, source, scratch)
        Components.verify(current)
        with self.assertRaises(ValueError): Components.verify(self.folder / "Core-v1.rollback")

    def test_failure_after_swap_restores_original_and_prior_backup(self):
        current = self.fixture("Core-v1", "old")
        backup = self.fixture("Core-v1.rollback", "older")
        source = self.fixture("new", "new")
        scratch = self.folder / "update"; scratch.mkdir()
        real = Components.write_manifest
        def fail_on_snapshot(root, value):
            if root == scratch / "candidate" and (current / Components.REQUIRED[0]).read_text() == "new":
                raise OSError("snapshot failed")
            real(root, value)
        with patch("Components.write_manifest", side_effect=fail_on_snapshot), self.assertRaises(OSError):
            Components.replace(current, source, scratch)
        self.assertEqual((current / Components.REQUIRED[0]).read_text(), "old")
        self.assertEqual((backup / Components.REQUIRED[0]).read_text(), "older")

    def test_manifest_cannot_follow_a_link_to_user_files(self):
        root = self.fixture("Local-v1", "old")
        external = self.folder / "personal"; external.mkdir()
        app = root / "outputs/Heretic Max Plus/app"
        shutil.rmtree(app); app.symlink_to(external, target_is_directory=True)
        with self.assertRaises(ValueError): Components.verify(root)
        self.assertEqual(list(external.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
