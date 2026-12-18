# Sustained generation · 17 December 2026

The two clients ran four 64-integer sequences twice on the local Max Plus service, alternating which client went first and reversing that order in pass two. Thinking was off. The grader independently constructs the comma-delimited sequence and checks the entire answer after trimming whitespace and outer Markdown emphasis.

| Client | Exact | Median reported tok/s | Median time | Total |
|---|---:|---:|---:|---:|
| Mac | 8/8 | 110.27 | 2.659 s | 21.334 s |
| Web | 8/8 | 110.81 | 2.624 s | 21.151 s |

These predictable sequences favor speculative decoding. They isolate streaming throughput and cannot predict typical mixed chat or reasoning speeds. The engine reports generation rates. The native test uses the optimized Swift client without SwiftUI drawing. The web test runs the real JavaScript app in a nonpersistent WKWebView. Both share one warm engine and cache.

[Raw measurements](Sustained.jsonl) · [Short reasoning comparison](Comparison.md)
