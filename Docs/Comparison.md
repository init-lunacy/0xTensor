# Native and web comparison

Validated 56 observations: 14 regression prompts × two passes × two clients. Every prompt/client pair appears exactly once in each pass, in the prescribed alternating order.

| Client | Correct | Total measured latency | Mean | Median | Range |
| --- | ---: | ---: | ---: | ---: | ---: |
| Mac | 28/28 | 59.937 s | 2.141 s | 1.638 s | 0.941–8.059 s |
| Web | 28/28 | 62.838 s | 2.244 s | 1.557 s | 0.779–9.035 s |

Paired Mac/Web latency ratio: geometric mean **0.989×**, median **1.043×** across 28 matched prompt/pass pairs (below 1 favors Mac). Mac was faster in 11/28 pairs. The geometric-mean ratio corresponds to 1.1% lower Mac latency in this run. This small repeated fixture is descriptive evidence, not a statistical claim of general superiority.

The measures disagree: Mac has a lower summed latency but a higher response median and loses most individual pairs. The result supports comparable completion-path performance on this fixture, with no consistent native latency advantage.

## Pass and order checks

| Pass | Mac correct | Web correct | Mac median | Web median | Paired Mac/Web geometric mean |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 14/14 | 14/14 | 1.470 s | 1.380 s | 0.966× |
| 2 | 14/14 | 14/14 | 2.028 s | 2.000 s | 1.011× |

| Pair order | Mac observations / median | Web observations / median | Paired Mac/Web geometric mean |
| --- | ---: | ---: | ---: |
| Mac then Web | 14 / 1.638 s | 14 / 1.642 s | 0.992× |
| Web then Mac | 14 / 1.581 s | 14 / 1.485 s | 0.986× |

Within-pair second/first latency ratio: geometric mean 0.997×, median 0.956×. Each prompt reverses client order in pass two. Position summaries combine different prompts; cache reuse, warm-up and time drift can still affect them.

## Reported decode rates

- Mac: 12/28 responses report a rate; median 51.59 tok/s, range 22.34–123.04 tok/s.
- Web: 12/28 responses report a rate; median 59.10 tok/s, range 16.09–97.97 tok/s.

Missing rates are excluded, never treated as zero. Reported decode rates are not end-to-end latency and may cover different generated token counts; short answers and cached work make them especially noisy.

## Per-prompt results

| Prompt | Mac correct | Web correct | Mac mean | Web mean | Paired geometric ratio |
| --- | ---: | ---: | ---: | ---: | ---: |
| app-queue | 2/2 | 2/2 | 1.359 s | 1.474 s | 0.928× |
| app-chance | 2/2 | 2/2 | 1.540 s | 1.472 s | 1.046× |
| app-filter | 2/2 | 2/2 | 1.190 s | 1.090 s | 1.092× |
| app-paths | 2/2 | 2/2 | 1.449 s | 1.449 s | 1.001× |
| app-schedule | 2/2 | 2/2 | 1.670 s | 1.606 s | 1.040× |
| app-median | 2/2 | 2/2 | 4.403 s | 3.924 s | 1.080× |
| app-constraints | 2/2 | 2/2 | 4.846 s | 7.199 s | 0.521× |
| app-trace | 2/2 | 2/2 | 1.295 s | 1.556 s | 0.815× |
| app-overlap | 2/2 | 2/2 | 1.853 s | 1.804 s | 1.048× |
| app-average | 2/2 | 2/2 | 2.307 s | 2.163 s | 1.089× |
| app-permutations | 2/2 | 2/2 | 2.653 s | 2.732 s | 1.015× |
| app-dice | 2/2 | 2/2 | 2.209 s | 2.209 s | 1.027× |
| app-physics | 2/2 | 2/2 | 1.417 s | 0.994 s | 1.429× |
| app-reading | 2/2 | 2/2 | 1.778 s | 1.745 s | 0.992× |

Slowest observations: pass 2 app-constraints Web 9.035 s; pass 2 app-constraints Mac 8.059 s; pass 2 app-median Mac 6.541 s; pass 2 app-median Web 5.567 s. Longer requests affect aggregate latency disproportionately; the raw file preserves every observation.

## Method and limits

`Benchmarks/Compare.swift` times production `ChatClient.generate` in a compiled native Swift CLI with no SwiftUI rendering, against the actual shipping web JavaScript loaded in an isolated, nonpersistent WKWebView. Web timing includes JavaScript evaluation/bridge and completion-side DOM work; native timing does not include the native window, layout or Markdown rendering. This is a transport/completion-path comparison, not a measurement of interactive application responsiveness or visible time to first token.

Both clients use the same local engine, new single-turn Local/Auto requests and the same 14 fixed prompts. Web memory is enabled with empty notes and recall disabled. The two passes alternate client order by prompt and reverse it on the next pass. Requests run sequentially. Total latency sums request durations; it excludes initial WebKit setup and gaps between requests. No memory, power or UI responsiveness measurements are present.

The engine stays running between requests: shared prefix/prompt caches, repeated prompts and warmed weights are not reset or isolated. Alternating order reduces a simple always-first bias but cannot eliminate cache differences or changing thermal/load conditions. The benchmark contains no cold-start measurements, large attachments, long conversations or rendering stress. Accuracy is fixture-regex matching after trimming whitespace and outer asterisks, not independent semantic grading; this report rechecks every saved result.

A web selector bug interrupted an initial attempt. The selector was fixed and both clients were restarted for the complete run reported here; aborted-attempt observations are excluded. The raw data has no timestamps or engine/cache snapshot, so restart provenance comes from the execution record, not the JSONL alone.

Generated 2026-12-17T23:45:42+00:00 from `compare.jsonl`. Raw observations are preserved in `Docs/Comparison.jsonl`. Reproduce the report with `python3 Benchmarks/report.py [path/to/compare.jsonl]`; incomplete, duplicate, reordered or invalid data fails without replacing artifacts.
