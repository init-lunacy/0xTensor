"""Pure lifecycle tests. No model, network or Apple hardware required."""
import base64
import hashlib
import hmac
import unittest
from unittest.mock import patch
from types import SimpleNamespace

if __package__:
    from .MLXPrefix import Prefill, PrefixStore, eligible, launch_key, matched_tokens
else:
    from MLXPrefix import Prefill, PrefixStore, eligible, launch_key, matched_tokens

KEY = bytes(range(32))


def ticket(number, action='use'):
    tag = hmac.digest(KEY, f'{action}:{number}'.encode(), hashlib.sha256)
    return f'{number}.' + base64.b64encode(tag).decode()


class PrefixTests(unittest.TestCase):
    def setUp(self):
        self.store = PrefixStore(KEY)
        self.one = ticket(1)

    def test_only_launch_authorized_native_scope(self):
        for token in (None, '', 'forged', ticket(1, 'clear'), '01.' + self.one.split('.')[1],
                      self.one + 'x', '1.🌷', ticket(123456789012345678901)):
            self.assertIsNone(self.store.authorize(token))
        self.assertEqual(self.store.authorize(self.one), 1)
        self.assertIsNone(PrefixStore(None).authorize(self.one))
        self.assertFalse(self.store.clear(self.one))

    def test_interrupted_request_cannot_restore_snapshot(self):
        self.store.take(1)
        self.assertTrue(self.store.clear(ticket(1, 'clear')))
        self.assertFalse(self.store.publish(1, 'late'))
        self.assertIsNone(self.store.take(1))
        self.store.take(2)
        self.assertTrue(self.store.publish(2, 'current'))
        self.store.clear(ticket(1, 'clear'))
        self.assertIsNone(self.store.take(1))
        self.assertEqual(self.store.take(2), 'current')
        self.assertIsNone(self.store.take(2))

    def test_scope_change_timeout_and_pressure_drop_references(self):
        self.store.take(1)
        self.store.publish(1, 'old')
        self.assertIsNone(self.store.take(2))
        self.assertFalse(self.store.publish(1, 'late'))
        self.store.publish(2, 'new')
        self.store.expire(False)
        self.assertIsNone(self.store.take(2))
        self.store.publish(2, 'new')
        self.store.expire(True, now=float('inf'))
        self.assertIsNone(self.store.take(2))

    def test_template_changes_reprocess_entire_divergent_block(self):
        previous = tuple(range(768))
        self.assertEqual(matched_tokens(previous, list(previous) + [99], 256), 768)
        self.assertEqual(matched_tokens(previous, list(previous[:700]) + [0] * 200, 256), 512)
        self.assertEqual(matched_tokens(previous, list(previous), 256), 512)
        self.assertEqual(matched_tokens(previous, [0] + list(previous), 256), 0)
        self.assertEqual(matched_tokens(previous, list(previous[3:]), 256), 0)

    def test_proof_process_ignores_even_valid_launch_key(self):
        with patch.dict('os.environ', TENSOR_MLX_PREFIX_KEY=KEY.hex(), TENSOR_PROOF_COLD_PREFIX='1'):
            self.assertIsNone(launch_key())

    def test_capture_requires_complete_bounded_kv_blocks(self):
        def capture(width=256, offset=256, size=4096, total=301):
            item = object.__new__(Prefill)
            item.prompt, item.block, item.reused = list(range(total)), 256, 0
            item.messages = 1
            item.snapshot = item.target = None
            values = SimpleNamespace(shape=(1, 1, width, 4), nbytes=size)
            item.layers = [SimpleNamespace(offset=offset, keys=values, values=values)]
            item.progress(256, total)
            return item.snapshot
        self.assertEqual(len(capture()[1]), 256)
        self.assertIsNone(capture(width=512))
        self.assertIsNone(capture(offset=257))
        self.assertIsNone(capture(size=33 << 20))
        self.assertIsNone(capture(total=256))

    def test_sampling_history_and_seeds_are_never_shortened(self):
        request = dict(repetition_penalty=1.0, presence_penalty=0, frequency_penalty=0, seed=None, stream=True)
        self.assertTrue(eligible(request))
        for key, value in [('repetition_penalty', 0.9), ('presence_penalty', 0.1),
                           ('frequency_penalty', -0.1), ('seed', 0), ('stream', False)]:
            self.assertFalse(eligible(dict(request, **{key: value})))


if __name__ == '__main__':
    unittest.main()
