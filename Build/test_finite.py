"""The calculation profile narrows tool choice. The existing interpreter stays unchanged."""

import unittest

from Resources.Routing.finite import guidance, repair_hint


class ComputationTests(unittest.TestCase):
    def test_general_tasks(self):
        self.assertIn(
            "loop", guidance("Repeat 8 times, swap A and B. Return only letters.", None, False)
        )
        self.assertIn(
            "Fraction", guidance("Probability of a draw? Reply only with odds.", "python", True)
        )
        self.assertIn("counts", guidance("Count paths with 5 moves. Only a number.", None, False))

    def test_respects_opt_out_and_existing_symbolic_and_tutorial_routes(self):
        q = "Swap two entries 6 times. Return only the final list. "
        for suffix in ("Do not use tools.", "Without Python.", "No code.", "Explain each step."):
            self.assertEqual(guidance(q + suffix, None, False), "")
        for kind, force in (("symbolic", True), ("python", False)):
            self.assertEqual(guidance(q, kind, force), "")
        self.assertEqual(guidance("Describe a process in detail.", None, False), "")

    def test_repair_describes_safe_alternatives_without_echoing_input(self):
        self.assertIn("d[k]", repair_hint("for k,v in private.items(): pass"))
        self.assertNotIn("private", repair_hint("for k,v in private.items(): pass"))
        self.assertIn("multisets", repair_hint("combinations_with_replacement(values,4)"))
        self.assertIn("for loops", repair_hint(None))


class CompatibilityTests(unittest.TestCase):
    def test_only_named_dictionary_iterations(self):
        from Resources.Routing.compatibility import worker_source

        for source in (
            "x = d.items()",
            "for a,b in x().items(): pass",
            "for a,b in x.items(1): pass",
            "for k,v in d.items(): d[k]=0",
            "studioKey=0\nfor a,b in x.items(): pass",
            "bad syntax .items()",
            "x" * 1801,
        ):
            self.assertEqual(worker_source(source), source)

    def test_real_worker_accepts_rewritten_loop_and_still_rejects_unsupported_code(self):
        import sys
        from pathlib import Path

        from Resources.Routing.compatibility import worker_source

        sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Heretic Max Plus/app"))
        self.addCleanup(sys.path.pop, 0)
        from verify import compute

        source = "d={1:3,2:4}\nn=0\nfor key,value in d.items():\n n+=key*value\nprint(n)"
        with self.assertRaises(ValueError):
            compute("python", source)
        self.assertEqual(compute("python", worker_source(source)), "11")
        self.assertEqual(
            compute("python", worker_source("d={1:2,2:4}\nsum(v for k,v in d.items())")), "6"
        )
        with self.assertRaises(ValueError):
            compute("python", worker_source("import collections\n" + source))
        with self.assertRaises(ValueError):
            compute("python", worker_source("d=[1,2]\nprint(sum(v for k,v in d.items()))"))
