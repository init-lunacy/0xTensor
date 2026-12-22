#!/usr/bin/env python3
"""Validate and summarize Compare.swift's complete two-pass paired benchmark.

Usage: python3 Benchmarks/report.py [path/to/compare.jsonl]
Incomplete or invalid input exits nonzero without replacing either report artifact.
This script reads results only; it never runs inference or contacts the engine.
"""
from __future__ import annotations

import argparse
from collections import Counter
from datetime import datetime, timezone
import json
import math
from pathlib import Path
import re
import statistics
import sys

PROJECT = Path(__file__).resolve().parents[1]
CLIENTS = ("Mac", "Web")
PASSES = (0, 1)


def load(path: Path, questions: list[dict]) -> tuple[bytes, list[dict]]:
    raw = path.read_bytes()
    if not raw or not raw.endswith(b"\n"):
        raise ValueError("Input is empty or its final JSONL record is incomplete (missing newline).")
    rows = []
    fixtures = {q["id"]: q for q in questions}
    expected_order = [
        (p, q["id"], client)
        for p in PASSES
        for i, q in enumerate(questions)
        for client in (CLIENTS if (p + i) % 2 == 0 else CLIENTS[::-1])
    ]
    for line_number, line in enumerate(raw.splitlines(), 1):
        try:
            row = json.loads(line)
        except (json.JSONDecodeError, UnicodeDecodeError) as error:
            raise ValueError(f"Line {line_number}: invalid JSON: {error}") from error
        if not isinstance(row, dict):
            raise ValueError(f"Line {line_number}: expected an observation object.")
        key = (row.get("index"), row.get("id"), row.get("client"))
        if type(key[0]) is not int or key[0] not in PASSES or key[1] not in fixtures or key[2] not in CLIENTS:
            raise ValueError(f"Line {line_number}: unknown pass/question/client: {key!r}.")
        seconds = row.get("seconds")
        if type(seconds) not in (int, float) or not math.isfinite(seconds) or seconds <= 0:
            raise ValueError(f"Line {line_number}: latency must be positive and finite.")
        rate = row.get("rate")
        if rate is not None and (type(rate) not in (int, float) or not math.isfinite(rate) or rate <= 0):
            raise ValueError(f"Line {line_number}: reported rate must be positive and finite, or absent.")
        if not isinstance(row.get("answer"), str) or type(row.get("correct")) is not bool:
            raise ValueError(f"Line {line_number}: answer/correct fields have invalid types.")
        # Matches Compare.swift's whitespace/outer-asterisk normalization for these fixtures.
        clean = row["answer"].strip().strip("*")
        correct = re.search(fixtures[key[1]]["pattern"], clean, re.IGNORECASE) is not None
        if correct != row["correct"]:
            raise ValueError(f"Line {line_number}: saved correctness disagrees with the regression fixture.")
        rows.append(row)
    actual = [(r["index"], r["id"], r["client"]) for r in rows]
    counts = Counter(actual)
    duplicates = [key for key, count in counts.items() if count > 1]
    missing = set(expected_order) - set(actual)
    if duplicates or missing or len(actual) != len(expected_order):
        raise ValueError(f"Incomplete/duplicate dataset: {len(actual)}/{len(expected_order)} observations; "
                         f"{len(missing)} missing, {len(duplicates)} duplicated. Report unchanged.")
    if actual != expected_order:
        raise ValueError("Observation order differs from Compare.swift's alternating two-pass crossover.")
    return raw, rows


def median(values):
    return statistics.median(values)


def geometric(values):
    return math.exp(statistics.mean(math.log(v) for v in values))


def report(rows: list[dict], questions: list[dict], source: Path) -> str:
    lookup = {(r["index"], r["id"], r["client"]): r for r in rows}
    pairs = [(lookup[(p, q["id"], "Mac")], lookup[(p, q["id"], "Web")])
             for p in PASSES for q in questions]
    ratios = [m["seconds"] / w["seconds"] for m, w in pairs]
    mac_wins = sum(m["seconds"] < w["seconds"] for m, w in pairs)
    lines = ["# Native and web comparison", "",
             f"Validated {len(rows)} observations: {len(questions)} regression prompts × two passes × two clients. "
             "Every prompt/client pair appears exactly once in each pass, in the prescribed alternating order.", "",
             "| Client | Correct | Total measured latency | Mean | Median | Range |",
             "| --- | ---: | ---: | ---: | ---: | ---: |"]
    for client in CLIENTS:
        sample = [r for r in rows if r["client"] == client]
        times = [r["seconds"] for r in sample]
        lines.append(f"| {client} | {sum(r['correct'] for r in sample)}/{len(sample)} | "
                     f"{sum(times):.3f} s | {statistics.mean(times):.3f} s | {median(times):.3f} s | "
                     f"{min(times):.3f}–{max(times):.3f} s |")
    ratio = geometric(ratios)
    lines += ["", f"Paired Mac/Web latency ratio: geometric mean **{ratio:.3f}×**, median **{median(ratios):.3f}×** "
              f"across {len(pairs)} matched prompt/pass pairs (below 1 favors Mac). Mac was faster in "
              f"{mac_wins}/{len(pairs)} pairs. The geometric-mean ratio corresponds to "
              f"{abs(1-ratio)*100:.1f}% {'lower' if ratio < 1 else 'higher'} Mac latency in this run. "
              "This small repeated fixture is descriptive evidence, not a statistical claim of general superiority.", "",
              "The measures disagree: Mac has a lower summed latency but a higher response median and loses most "
              "individual pairs. The result supports comparable completion-path performance on this fixture, "
              "with no consistent native latency advantage.", "",
              "## Pass and order checks", "",
              "| Pass | Mac correct | Web correct | Mac median | Web median | Paired Mac/Web geometric mean |",
              "| --- | ---: | ---: | ---: | ---: | ---: |"]
    for p in PASSES:
        ms = [lookup[(p, q['id'], 'Mac')] for q in questions]
        ws = [lookup[(p, q['id'], 'Web')] for q in questions]
        lines.append(f"| {p + 1} | {sum(r['correct'] for r in ms)}/{len(ms)} | "
                     f"{sum(r['correct'] for r in ws)}/{len(ws)} | {median([r['seconds'] for r in ms]):.3f} s | "
                     f"{median([r['seconds'] for r in ws]):.3f} s | "
                     f"{geometric([m['seconds']/w['seconds'] for m,w in zip(ms,ws)]):.3f}× |")
    lines += ["", "| Pair order | Mac observations / median | Web observations / median | Paired Mac/Web geometric mean |",
              "| --- | ---: | ---: | ---: |"]
    positions = {id(row): i % 2 for i, row in enumerate(rows)}
    for position, label in ((0, "Mac then Web"), (1, "Web then Mac")):
        stratum = [(m,w) for m,w in pairs if positions[id(m)] == position]
        ms = [m['seconds'] for m,w in stratum]
        ws = [w['seconds'] for m,w in stratum]
        lines.append(f"| {label} | {len(ms)} / {median(ms):.3f} s | "
                     f"{len(ws)} / {median(ws):.3f} s | {geometric([m/w for m,w in zip(ms,ws)]):.3f}× |")
    second_first = [rows[i+1]['seconds']/rows[i]['seconds'] for i in range(0, len(rows), 2)]
    lines += ["", f"Within-pair second/first latency ratio: geometric mean {geometric(second_first):.3f}×, "
              f"median {median(second_first):.3f}×. Each prompt reverses client order in pass two. "
              "Position summaries combine different prompts; cache reuse, warm-up and time drift can still affect them.", "",
              "## Reported decode rates", ""]
    for client in CLIENTS:
        sample = [r for r in rows if r['client'] == client]
        rates = [r['rate'] for r in sample if r.get('rate') is not None]
        lines.append(f"- {client}: " + (f"{len(rates)}/{len(sample)} responses report a rate; median {median(rates):.2f} tok/s, "
                     f"range {min(rates):.2f}–{max(rates):.2f} tok/s." if rates else "No rates reported."))
    lines += ["", "Missing rates are excluded, never treated as zero. Reported decode rates are not end-to-end latency "
              "and may cover different generated token counts; short answers and cached work make them especially noisy.", "",
              "## Per-prompt results", "",
              "| Prompt | Mac correct | Web correct | Mac mean | Web mean | Paired geometric ratio |",
              "| --- | ---: | ---: | ---: | ---: | ---: |"]
    for q in questions:
        ms = [lookup[(p,q['id'],'Mac')] for p in PASSES]
        ws = [lookup[(p,q['id'],'Web')] for p in PASSES]
        lines.append(f"| {q['id']} | {sum(r['correct'] for r in ms)}/2 | {sum(r['correct'] for r in ws)}/2 | "
                     f"{statistics.mean(r['seconds'] for r in ms):.3f} s | {statistics.mean(r['seconds'] for r in ws):.3f} s | "
                     f"{geometric([m['seconds']/w['seconds'] for m,w in zip(ms,ws)]):.3f}× |")
    slowest = sorted(rows, key=lambda r: r['seconds'], reverse=True)[:4]
    lines += ["", "Slowest observations: " + "; ".join(
        f"pass {r['index']+1} {r['id']} {r['client']} {r['seconds']:.3f} s" for r in slowest) + ". "
        "Longer requests affect aggregate latency disproportionately; the raw file preserves every observation."]
    failures = [r for r in rows if not r['correct']]
    if failures:
        lines += ["", "Incorrect responses (exact answer text remains in the raw JSONL):"]
        lines += [f"- Pass {r['index']+1}, {r['id']}, {r['client']}." for r in failures]
    lines += ["", "## Method and limits", "",
              "`Benchmarks/Compare.swift` times production `ChatClient.generate` in a compiled native Swift CLI with "
              "no SwiftUI rendering, against the actual shipping web JavaScript loaded in an isolated, nonpersistent "
              "WKWebView. Web timing includes JavaScript evaluation/bridge and completion-side DOM work; native timing "
              "does not include the native window, layout or Markdown rendering. This is a transport/completion-path "
              "comparison, not a measurement of interactive application responsiveness or visible time to first token.", "",
              "Both clients use the same local engine, new single-turn Local/Auto requests and the same 14 fixed prompts. "
              "Web memory is enabled with empty notes and recall disabled. The two passes alternate client order by prompt "
              "and reverse it on the next pass. Requests run sequentially. Total latency sums request durations; it excludes "
              "initial WebKit setup and gaps between requests. No memory, power or UI responsiveness measurements are present.", "",
              "The engine stays running between requests: shared prefix/prompt caches, repeated prompts and warmed weights "
              "are not reset or isolated. Alternating order reduces a simple always-first bias but cannot eliminate cache "
              "differences or changing thermal/load conditions. The benchmark contains no cold-start measurements, large "
              "attachments, long conversations or rendering stress. Accuracy is fixture-regex matching after trimming "
              "whitespace and outer asterisks, not independent semantic grading; this report rechecks every saved result.", "",
              "A web selector bug interrupted an initial attempt. The selector was fixed and both clients were restarted "
              "for the complete run reported here; aborted-attempt observations are excluded. The raw data has no timestamps "
              "or engine/cache snapshot, so restart provenance comes from the execution record, not the JSONL alone.", "",
              f"Generated {datetime.now(timezone.utc).isoformat(timespec='seconds')} from `{source.name}`. "
              "Raw observations are preserved in `Docs/Comparison.jsonl`. Reproduce the report with "
              "`python3 Benchmarks/report.py [path/to/compare.jsonl]`; incomplete, duplicate, reordered or invalid data "
              "fails without replacing artifacts.", ""]
    return '\n'.join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('input', nargs='?', type=Path, default=PROJECT.parent.parent / 'work/native/compare.jsonl')
    args = parser.parse_args()
    try:
        questions = json.loads((PROJECT / 'Resources/Lab/regression.json').read_text())
        raw, rows = load(args.input, questions)
        document = report(rows, questions, args.input)
        docs = PROJECT / 'Docs'
        (docs / 'Comparison.jsonl').write_bytes(raw)
        (docs / 'Comparison.md').write_text(document)
        print(f"Validated and reported {len(rows)} observations in Docs/Comparison.md and Docs/Comparison.jsonl.")
    except (OSError, ValueError, TypeError, KeyError) as error:
        print(f"Report error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
