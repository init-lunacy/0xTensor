# Model Studio 2.0 verification

Tested on 18 December 2026 with an Apple M4, 10 CPU cores, 10 GPU cores, 32 GiB unified memory and macOS 26.5.2. The measurement record reports 34,359,738,368 bytes. The existing 22 GiB engine budget remains active.

## Live screening

Two development runs exercised the actual app, local tool router, backend switching, recording and replay. Both disabled protected benchmarking. No result qualified for deployment. The times below sum measured request durations and exclude setup, warm-ups and model loading. Compare like rounds only.

| Starting model | Engine and routing | First 8 | Seconds for 8 | All rounds completed by this profile |
| --- | --- | ---: | ---: | ---: |
| Imported Swift Imprint | Tuned Splash · Apex | 5/8 | 43.40 | 5/8 |
| Imported Swift Imprint | Stock Splash · Apex | 6/8 | 29.67 | 15/20 |
| Heretic Focus | Tuned Splash · Apex | 4/8 | 45.46 | 8/14 |
| Heretic Focus | Stock Splash · Apex | 5/8 | 39.80 | 5/8 |
| Heretic Focus | Stock Splash · Computation | 6/8 | 34.91 | 16/20 |
| Heretic Focus | Stock Splash · Greedy | 3/8 | 39.65 | 3/8 |

The [import experiment](ImportedRun.json) moved from battery at preflight to AC at measurement. Its [replayed decision](ImportedDecision.json) flags the change and excludes it from future suggestions. A local import of Imprint and its DFlash2 draft remains available in Studio. It represents about 26 GiB of logical files. APFS clones can share underlying storage.

The [Focus experiment](PortfolioRun.json) ran on AC at nominal temperatures with routing and KV precision enabled. Two engine defaults were followed by a Bayesian proposal and an evolutionary proposal. Configuration 9 took 57.89 seconds across 20 screening questions. The [decision](PortfolioDecision.json) shows four of 16 configurations screened for this scope and four misses by the remaining leader. The final build has additional runtime integrity manifests, so these development measurements remain visible for review but have a different history scope.

A separate live artifact check loaded the existing 85% LoRA recipe with 22 of 44 projections at 8-bit and the +50% draft selector through the new registry. The app completed one measured reply with 18.81 GiB reported peak. A tiny zero-weight GGUF exercised the local llama.cpp bridge, streaming, memory accounting and shutdown. This verifies transport only. No production GGUF, image, live web or full protected 106-question comparison was measured here.

## Release checks

- 55 Swift tests passed. Three opt-in service and public web tests were skipped. All 15 Python unit tests passed. The standalone GGUF integration fixture passed.
- Synthetic runs covered each search strategy, repeats with fixed evidence, rejection of altered rows, timing uncertainty, the original 14-question gate, control drift, history isolation and a complete 96-configuration search with repeated validation for the review signal.
- Native configuration and history panels were rendered and inspected. The locally signed release passed strict nested signature verification. The installed command-line helper reproduced the saved Focus decision and legacy full-grid decision. The release helper also replayed both live screenings, the earlier checked decision and an agent proposal with protection enabled.
- The previous app was retained as `work/native/Max Plus v1.5.backup` in the workspace. Both original manifests match the previous build. The recorded adaptive checkpoint was byte-identical. All 16 backend entries, four stock entries and 52 additional Python entries per runtime matched the installed manifests when read through the Desktop shortcut.

[Return to Autopilot](../Autopilot.md)
