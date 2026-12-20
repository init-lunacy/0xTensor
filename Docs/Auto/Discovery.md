# Discover on Apple silicon

Open **Model Studio → Auto Tune → Discover**. Keep the Mac connected to power, finish web requests and choose **Auto Tune** to confirm. Set memory, accuracy and timing preferences in **Optimize**. Enable the additional absolute accuracy floor if needed. All model changes stay local. You can stop the search and resume completed screening rows. Controls and finalists always run fresh.

**The default run** measures 11 starting profiles and 3 successive refinements. Up to 9 profiles take a second screening round. Two finalists and both Max Plus controls each answer 106 questions twice. That gives at most 1,068 scored replies plus warm-ups. Change the refinement count from 1 to 6 or select 1 to 3 finalists. A full run can take considerable time. The estimate excludes building weights and switching models.

![Discover in Model Studio](Discover.png)

## What changes

| Component | Search method |
|---|---|
| Precision | Rank eligible projections by saved importance-weighted 4-bit error divided by signal power. Fit the most sensitive at 8 bits in groups of 32, and the rest at 4 bits in groups of 64. Vary the split during refinement. |
| LoRA | Start from Imprint and apply the original unit-scale Heretic factors at 85% to attention, shared experts or both. Refit only the selected projections. Unselected projections preserve the original quantized values. Bound the strength to 25–125%. |
| Draft | Test the original DFlash2 selector and signed adjustments of the saved 256-element diagonal. The percentage scales the adjustment. Each row gain remains between 0.90 and 1.10. The original selector stays available. |
| Hardware | Run the tuned and stock Metal builds, INT8 and NVFP4 cache formats, automatic or full verification, and 90% or 100% GPU duty on this Mac. GPU share limits duty. It does not measure energy. |
| Feedback | Use only the eight first-round outcomes to adjust the next candidate. Transfer a measured improvement or test one new change against a measured parent. Skip duplicate profiles. Recompute the leaders after every measured candidate. |

The starting reference uses Focus with Apex routing. The protected control uses the original Max Plus launcher and Auto effort. Proposals use Auto effort with Apex, Computation or Tool repair routing. Compare profiles with the same routing to isolate weight effects.

## Why a candidate was tried

Open **Results → How Auto Tune chose each candidate** for the proposal, engine settings and session draft acceptance. **Pilot results** shows hits and elapsed times. **Show runs** opens the underlying JSON.

- Discovery version 2 stops a first-round generation after 30 seconds. A timeout costs the actual elapsed time and counts as a miss. It cannot earn a speed wildcard or be a refinement parent. The deadline does not apply to normal chat, the second round, controls or finals. Cancellation and transport errors never become scored misses.
- Computation guides small standalone numerical tasks toward the existing restricted Python worker. Two or more misses with failed calculations can trigger a trial adapting dictionary loops to the supported worker operations and improving the retry message. The worker and its permissions remain unchanged.
- Weight refinements test precision and adapter strength separately. A miss favors testing more high-precision edits. A perfect pilot favors trying fewer. A prior successful change can be transferred to the leader when its effect was measured against a matching profile.
- Selector refinements keep the parent’s other settings fixed. Draft acceptance is diagnostic. It cannot compensate for a slower reply or lost accuracy.
- Hardware refinements combine the strongest eligible runtime measurements with a leading profile. Failed memory limits remove profiles from consideration. The engine ceiling stays at 22 GiB.

The next 12 questions are reserved for elimination. The full 106 questions are reserved for comparison. Against **each** opening and closing control a challenger must match or exceed the total hits, preserve the original 14-question score on each pass, take no longer and improve the weighted score. A tie on hits also requires at least 3% less time. The original 14 threshold follows the measured control on each pass. This is a text and tool benchmark. It does not establish vision, writing or web quality.

**Use winner** requires confirmation. The app restores the prior profile after a run. Select **Model & engine → Choose Max Plus defaults → Apply** to return to the original.

## When to ask an agent

Results flags a stall after three successive refinements fail to improve on their respective parents. A counted improvement requires better utility within the memory limit, no timeout and more hits without taking longer or equal hits with at least 3% less time. The summary highlights questions missed by all three pilot leaders.

**Agent review recommended** appears after two comparable, completed, fresh Discovery runs both stall and keep Max Plus. The app checks the recent local history for matching goals, machine information, test fingerprints and search settings. Select at least three refinements to evaluate that signal. A stall describes the current search space. It cannot establish a hardware ceiling. No agent starts and no data leaves the Mac automatically.

## Files and reproducibility

The portable installer and full runtime repair supply the pinned 44-row sensitivity table and preserve the separate calibration data. For configured builds keep the original installation, Heretic adapter, calibration inputs, `work/tune/im4-error.json` and `work/max/diagonal.npy`. The builder verifies inputs, writes independent APFS clones and refuses to replace existing targets. Models live in `~/Library/Application Support/Heretic Max Plus/Models` under `Mix-v1-…` and `Selector-v1-…`. Copies and per-profile caches use disk space and remain available for reuse. The original activation capture is missing, so the draft search calibrates the saved selector direction with live measurements. It cannot retrain that direction from scratch.

The search decisions replay from the saved evidence. Independent live runs can produce different timing, tool choices and answers. A short pilot can drop a strong candidate early. A discovered winner applies only to this workload and hardware. See the [agent guide](../AgentGuide.md) for how to replay a run.
