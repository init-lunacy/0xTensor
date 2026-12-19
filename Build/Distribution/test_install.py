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


class InstallerTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)
        self.item = dict(path="model/data", sha256=hashlib.sha256(b"valid").hexdigest(),
                         url="https://huggingface.co/example", bytes=5)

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


if __name__ == "__main__":
    unittest.main()
