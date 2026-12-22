import contextlib
import json
import unittest
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import explore
from explore_report import breakdown, summarize
from splash_trace import counters, measure


def snapshot(n):
    return {
        "requests": {"submitted": n, "completed": n, "cancelled": 0, "timed_out": 0, "failed": 0},
        "active_requests": [],
        "instance": {"id": "worker"},
        "identity": {"model": "test"},
        "cache": {"prompt_tokens": 120 * n, "reused_tokens": 0},
        "metrics": {
            "prefill_wall_ms": 90 * n,
            "decode_wall_ms": 310 * n,
            "decode_output_tokens": 10 * n,
            "accepted_draft_tokens": 4 * n,
            "drafted_tokens": 7 * n,
        },
        "scheduler": {"decode_batches": 6 * n},
        "memory_pressure": "normal",
        "thermal_state": "nominal",
        "memory_actual": {"peak_bytes": 200},
    }


class Router:
    def __init__(self):
        self.requests = []

    @contextlib.contextmanager
    def local(self, path, body):
        self.requests.append(body)
        yield None

    def compute(self, *args):
        if len(self.requests) == 1:
            raise ValueError("Unsupported or excessive calculation")
        return "42"

    def calc(self, *args):
        raise AssertionError("Unexpected calculator")

    def respond(self, body, emit):
        self.requests.clear()
        for _ in range(2):
            with self.local(
                "/v1/chat/completions",
                {"messages": body["messages"], "max_tokens": 680, "reasoning_effort": "none"},
            ):
                pass
            try:
                self.compute("python", "PRIVATE")
            except ValueError:
                emit({"activity": "Calculation unavailable · checking another way"})
        request = {
            "messages": [{"role": "tool"}],
            "max_tokens": 256,
            "reasoning_effort": "none",
            "tool_choice": "none",
        }
        with self.local("/v1/chat/completions", request):
            emit({"choices": [{"delta": {"content": "42"}}]})


ITEM = {"id": "task", "prompt": "PRIVATE", "expected": "42", "tool": True}


class Screening(unittest.TestCase):
    def sample(self, policy="short"):
        states = iter([snapshot(0), snapshot(3)])
        router = Router()
        row = measure(router, lambda: next(states), ITEM, policy, "namespace")
        self.assertTrue(all(r["cache_salt"] == "namespace" for r in router.requests))
        self.assertNotIn("PRIVATE", json.dumps(row))
        self.assertNotIn("answer", row)
        self.assertTrue(row["correct"])
        self.assertEqual(row["calls"][-1]["budget"], 640 if policy == "review" else None)
        return row

    def test_call_time_and_retry_scope(self):
        rows = [self.sample(p) for p in ("short", "review")]
        self.assertEqual(
            [c["phase"] for c in rows[0]["calls"]], ["initial", "recovery", "after success"]
        )
        result = breakdown(rows)
        self.assertEqual(result["failures"], {"worker rejected": 2})
        self.assertEqual(result["recovery"], sum(r["calls"][1]["seconds"] for r in rows))
        self.assertEqual(result["rejected_call_seconds"], sum(r["calls"][0]["seconds"] for r in rows))
        self.assertEqual(result["exposures"], 2)
        self.assertAlmostEqual(result["decode"], 1.86)

    def test_actual_router_and_restricted_worker(self):
        # Only replace the engine stream. Real requests, tool dispatch and retries
        # are important here. The service imports certifi for unrelated web routes.
        import sys

        with (
            patch.dict(sys.modules, certifi=object()),
            patch.object(
                sys, "path", [str(Path(__file__).resolve().parents[4] / "Service/app"), *sys.path]
            ),
        ):
            import server

        def stream(delta):
            return ("data: " + json.dumps({"choices": [{"delta": delta}]}) + "\n").encode()

        for policy in ("short", "review"):
            requests = []

            @contextlib.contextmanager
            def engine(path, body, requests=requests):
                requests.append(body)
                if len(requests) < 3:
                    code = "raise ValueError()" if len(requests) == 1 else "6*7"
                    delta = {
                        "tool_calls": [
                            {
                                "id": "x",
                                "function": {"name": "python", "arguments": json.dumps({"code": code})},
                            }
                        ]
                    }
                else:
                    delta = {"content": "42"}
                yield iter((stream(delta), b"data: [DONE]\n"))

            states = iter([snapshot(0), snapshot(3)])
            item = dict(ITEM, prompt="Use Python to multiply 6 by 7. Return only the integer.")
            with patch.object(server, "local", engine):
                row = measure(server, states.__next__, item, policy, "separate")
            self.assertTrue(row["correct"])
            self.assertEqual(row["tools"][0]["failure"], "worker rejected")
            self.assertIsNone(row["tools"][1]["failure"])
            self.assertEqual(requests[-1]["reasoning_effort"], "low" if policy == "review" else "none")
            self.assertTrue(all(r["cache_salt"] == "separate" for r in requests))

    def test_counters_fail_closed(self):
        for section, key, bad in [
            ("instance", "id", "different"),
            ("requests", "completed", 6),
            ("metrics", "decode_wall_ms", 0),
            ("metrics", "decode_wall_ms", float("nan")),
            ("cache", "reused_tokens", 1000),
            ("requests", "failed", 1),
        ]:
            after = snapshot(3)
            after[section][key] = bad
            with self.assertRaises(ValueError):
                counters(snapshot(1), after, 2)

    def test_cache_domains_and_reversed_order(self):
        import sys
        from types import SimpleNamespace

        log = []

        def record(router, status, item, policy, salt):
            log.append((item["id"], policy, salt))
            return {"correct": True, "counts": {"reused_tokens": 0}, "calls": [{}]}

        with (
            patch.dict(sys.modules, server=SimpleNamespace()),
            patch.object(explore, "measure", record),
            patch.object(explore, "cases", return_value=[ITEM]),
            patch("builtins.print"),
        ):
            explore.batch(".", "1", "file", "0", ["short", "review"])
        self.assertEqual(log[0][2], log[1][2])
        self.assertNotEqual(log[1][2], log[2][2])
        self.assertEqual(log[2][2], log[3][2])
        models = [Path("A"), Path("B")]
        pairs = list(explore.schedule(models, False))
        fresh = list(explore.schedule(models, True))
        self.assertEqual(len(pairs), 4)
        self.assertEqual(len(fresh), 8)
        self.assertEqual([(m, (p,), r) for m, ps, r in pairs for p in ps], fresh)
        self.assertEqual([p for m, p, r in fresh][:4], [p for m, p, r in fresh][4:][::-1])

    def test_replay_requires_isolation_and_coverage(self):
        plan = [(Path("A"), ("short",), False)]
        with TemporaryDirectory() as tmp:
            folder = Path(tmp) / "1"
            folder.mkdir()
            (folder / "launch.json").write_text(
                json.dumps(
                    {
                        "model": "A",
                        "policies": ["short"],
                        "layout": "x",
                        "target": "abc",
                        "build": "y",
                        "reverse": False,
                        "setup": 4,
                        "instance": "uid",
                        "completed": 4,
                    }
                )
            )
            row = dict(self.sample(), policy="short")
            warm = deepcopy(row)
            warm["id"] = "warm"
            warm["calls"] = warm["calls"][:1]

            def replay(rows):
                (folder / "samples.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
                return summarize(Path(tmp), plan, [ITEM])

            self.assertEqual(replay([warm, row])["setup"], 4)
            with self.assertRaises(ValueError):
                replay([warm])
            warm["counts"]["reused_tokens"] = 2
            with self.assertRaises(ValueError):
                replay([warm, row])


if __name__ == "__main__":
    unittest.main()
