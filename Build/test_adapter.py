"""Run with the bundled Python 3.13. No model starts or private data reads."""
import hashlib
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from Resources import Adapter


class AdapterHostTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        for name, data in {
            "adapter/adapter_model.safetensors": b"weights",
            "adapter/adapter_config.json": b"config",
            "runtime/engine/splash": b"trial",
            "stock/engine/splash.metallib": b"original",
            "stock/engine/host-step.metallib": b"step",
            "tuned/engine/splash.metallib": b"tuned",
            "tuned/engine/host-step.metallib": b"step",
        }.items():
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        hashes = {"HOST": b"trial", "TENSORS": b"weights", "CONFIG": b"config"}
        for name, data in hashes.items():
            change = patch.object(Adapter, name, hashlib.sha256(data).hexdigest())
            change.start()
            self.addCleanup(change.stop)

    def prepare(self, variant="tuned", cache="profile"):
        destination = self.root / cache
        destination.mkdir(exist_ok=True)
        return Adapter.prepare(self.root / variant, self.root, destination)

    def test_profile_preserves_host_and_selected_kernels(self):
        for variant in ("stock", "tuned"):
            binary = self.prepare(variant, variant + "-profile")
            self.assertEqual(binary.read_bytes(), b"trial")
            self.assertEqual(binary.with_name("splash.metallib").resolve(),
                             self.root / variant / "engine/splash.metallib")
            self.assertEqual(binary, self.prepare(variant, variant + "-profile"))

    def test_rejects_different_kernel_and_modified_cache(self):
        binary = self.prepare()
        with self.assertRaises(SystemExit):
            self.prepare("stock")
        binary.write_bytes(b"changed")
        with self.assertRaises(SystemExit):
            self.prepare()
        self.assertEqual((self.root / "runtime/engine/splash").read_bytes(), b"trial")

    def test_rejects_changed_weights_before_staging(self):
        (self.root / "adapter/adapter_model.safetensors").write_bytes(b"modified")
        with self.assertRaises(SystemExit):
            self.prepare()
        self.assertFalse((self.root / "profile/rank304").exists())
