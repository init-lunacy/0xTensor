"""Numerical and isolation checks for the offline discovery builder."""

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from Build import Discovery as d

np = d.np


class DiscoveryTests(unittest.TestCase):
    def test_budget_uses_relative_loss_and_respects_family(self):
        rows = [
            {"module": "x.linear_attn.out_proj", "weighted_error": 2, "power": 100},
            {"module": "x.mlp.shared_expert.down_proj", "weighted_error": 1, "power": 10},
            {"module": "y.self_attn.o_proj", "weighted_error": 1, "power": 20},
        ]
        self.assertEqual(list(d.allocate(rows, 1, "all").values()), [8, 4, 4])
        self.assertEqual(
            d.allocate(rows, 1, "attention"), {"y.self_attn.o_proj": 8, "x.linear_attn.out_proj": 4}
        )
        self.assertEqual(d.allocate(rows, 1, "expert"), {"x.mlp.shared_expert.down_proj": 8})
        for args in [(44, 85, "all"), (0, 25, "expert"), (17, 126, "expert"), (1, 70, "../")]:
            with self.assertRaises(ValueError):
                d.Target(*args)

    def test_group_order_and_unedited_projection(self):
        codes = np.arange(256, dtype="u4").reshape(2, 128) % 16
        scales = np.array([[1.0, 2.0], [0.5, 0.25]], dtype="f4")
        biases = np.array([[3.0, 0.0], [0.5, -1]], dtype="f4")
        parts = [d.fit.pack(codes, 4), scales, biases]
        expected = codes * scales.repeat(64, axis=1) + biases.repeat(64, axis=1)
        np.testing.assert_array_equal(d.dequantize(parts), expected)
        recipe = d.Target(12, 70, "expert")
        recipe.parts = {"key": parts}
        recipe.bits = {}
        bits, group, out, metrics = recipe.fit(None, "key")
        self.assertIs(out, parts)
        self.assertEqual((bits, group, metrics["strength"]), (4, 64, 0))

    def test_selector_sign_clamp_and_invalid_direction(self):
        original = np.full((256, 2048), 0x3F80, dtype="<u2")
        direction = np.full(256, 1.08, dtype="f4")
        pos, neg = [d.floats(d.scale_selector(original, direction, i)) for i in (50, -50)]
        self.assertTrue(np.allclose(pos, 1.04, atol=0.004))
        self.assertTrue(np.allclose(neg, 0.96, atol=0.004))
        self.assertTrue((original == 0x3F80).all())
        direction[0] = float("nan")
        with self.assertRaises(ValueError):
            d.scale_selector(original, direction, 10)

    def test_publication_never_replaces_an_existing_directory(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            destination = root / "original"
            stage = root / "candidate"
            stage.mkdir()
            destination.mkdir()
            (destination / "marker").write_text("protected")
            with self.assertRaises(OSError):
                d.fit.publish(stage, destination)
            self.assertEqual((destination / "marker").read_text(), "protected")
            self.assertTrue(stage.exists())
