"""Exercise the real publication path without loading a model or using a network."""

import tempfile
import unittest
from pathlib import Path

from Build import StudioImport as intake
from Build.test_llama_host import toy


class ImportTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.model = self.root / "tiny.gguf"
        self.models = self.root / "models"
        toy(self.model)

    def publish(self):
        return intake.intake(self.model, None, self.root, self.models)

    def test_content_identity_and_isolation(self):
        key = self.publish()
        self.assertEqual(self.publish(), key)
        asset = self.models / key
        self.assertEqual(intake.digest(asset / "asset.json"), key)
        original = intake.digest(self.model)
        (asset / "model.gguf").write_bytes(b"changed")
        self.assertEqual(intake.digest(self.model), original)
        with self.assertRaisesRegex(ValueError, "changed"):
            self.publish()

    def test_only_new_publication_reports_directory_identity(self):
        key, created = intake.publish(self.model, None, self.root, self.models)
        self.assertEqual(created, (self.models / key).stat().st_ino)
        self.assertEqual(intake.publish(self.model, None, self.root, self.models), (key, None))

    def test_invalid_gguf_and_links(self):
        for data in (
            b"bad",
            self.model.read_bytes() + b"adapter.type",
            self.model.read_bytes() + b"split.count",
        ):
            self.model.write_bytes(data)
            with self.assertRaises(ValueError):
                self.publish()
        link = self.root / "link.gguf"
        link.symlink_to(self.model)
        with self.assertRaisesRegex(ValueError, "local model"):
            intake.intake(link, None, self.root, self.models)
        self.assertEqual(list(self.models.iterdir()), [])

    def test_mlx_requires_draft_and_local_shards(self):
        source = self.root / "source"
        source.mkdir()
        (source / "config.json").write_text("{}")
        (source / "a.safetensors").write_bytes(b"test")
        with self.assertRaisesRegex(ValueError, "DFlash2"):
            intake.intake(source, None, self.root, self.models)
        (source / "a.index.json").write_text('{"weight_map":{"a":"../secret"}}')
        with self.assertRaisesRegex(ValueError, "shard"):
            intake.intake(source, None, self.root, self.models)
        self.assertEqual(list(self.models.iterdir()), [])
