"""Request-local telemetry tests. No model or sockets required."""

import unittest
from concurrent.futures import ThreadPoolExecutor

from Resources.Routing.experiment import Meter, greedy


class Measurements(unittest.TestCase):
    def test_only_local_benchmark_can_override(self):
        body = {"mode": "web", "studio_route": "repair", "studio_concise": True, "studio_seed": 1}
        self.assertEqual(Meter(body, "apex", False).route, "apex")
        body["mode"] = "local"
        m = Meter(body, "apex", False)
        self.assertEqual(m.route, "repair")
        self.assertEqual(m.budget(8192, True, "short"), 1536)
        self.assertEqual(m.budget(8192, False, "followup"), 8192)
        self.assertEqual(m.budget(8192, True, "a" * 501), 8192)
        self.assertEqual(m.budget(768, True, "short"), 768)
        self.assertRaises(ValueError, Meter, dict(body, studio_route="unknown"), "apex", False)
        self.assertRaises(ValueError, Meter, dict(body, studio_concise=1), "apex", False)

    def test_sum_all_generations_without_recording_text(self):
        m = Meter({"mode": "local", "studio_seed": 42}, "finite", False)
        for _ in range(3):
            m.event(
                {
                    "usage": {
                        "prompt_tokens": 11,
                        "completion_tokens": 7,
                        "prompt_tokens_details": {"cached_tokens": 8},
                        "completion_tokens_details": {"reasoning_tokens": 4},
                    },
                    "choices": [{"delta": {"content": "private"}}],
                }
            )
        self.assertEqual(
            [m.data[k] for k in ("input", "generated", "cached", "reasoning")], [33, 21, 24, 12]
        )
        self.assertNotIn("private", repr(m.data))

    def test_greedy_override_is_request_local(self):
        handle = greedy.set(True)
        try:
            with ThreadPoolExecutor(1) as pool:
                self.assertFalse(pool.submit(greedy.get).result())
        finally:
            greedy.reset(handle)
        self.assertFalse(greedy.get())

    def test_budgets_and_deltas_are_request_local(self):
        from unittest.mock import patch

        body = {"mode": "local", "studio_seed": 123, "studio_allowance": 50}
        for invalid in [False, 50.0, -1, 0, 101, "50"]:
            self.assertRaises(ValueError, Meter, dict(body, studio_allowance=invalid), "apex", False)
        self.assertEqual(Meter(dict(body, mode="web"), "apex", False).allowance, 100)
        high = Meter(dict(body, studio_allowance=150), "apex", False)
        self.assertEqual(high.budget(8192, False, ""), 12288)
        with patch("Resources.Routing.experiment.monotonic", side_effect=[1, 2, 3, 4, 10]):
            m = Meter(body, "apex", False)
            self.assertEqual(m.budget(512, False, ""), 256)
            m.forwarding({"thinking_token_budget": 256})
            m.event({"choices": [{"delta": {"role": "assistant"}}]})
            m.event({"choices": [{"delta": {"reasoning_content": "hidden"}}]})
            m.event({"choices": [{"delta": {"tool_calls": [{}]}}]})
            m.forwarding({"thinking_token_budget": 640})
            m.event({"choices": [{"delta": {"content": "text"}}]})
            self.assertEqual(m.data["appliedBudgets"], 2)
            self.assertEqual(m.data["forwardedTokens"], 896)
            self.assertEqual(m.data["deltas"], 3)
            self.assertEqual(m.data["firstDelta"], 2)
            self.assertEqual(m.data["firstReasoning"], 2)
            self.assertEqual(m.data["firstVisible"], 9)
            self.assertEqual(m.data["longestGap"], 1)
            self.assertNotIn("hidden", repr(m.data))
