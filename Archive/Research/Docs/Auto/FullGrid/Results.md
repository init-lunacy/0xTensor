# Full grid on the M4 · 17 December 2026

**Keep Max Plus Auto.** Focus with Apex took 15.0% less time than the closing control and answered sooner on 148 of 212 paired turns. The control got all 194 of the same turns right plus seven more. That accuracy gap vetoed the faster profile, even with its higher weighted score. The original Max Plus Auto profile stayed selected.

Swift Imprint was the only finalist to score 14/14 twice. One tool turn took 111.83 seconds, which accounts for much of its total. Its scores on the broader set still fell short of the closing control. Auto itself varied by eight hits between controls, so this run supports keeping the default without establishing a permanent ranking.

The completed run took 47 minutes 42 seconds including loading, calibration and profile changes. It recorded 296 pilot replies and 1,060 full-suite replies. The eight screening questions were separate from the 106-question text suite. Each control and finalist answered all 106 twice, with the second order rotated by three places. The tables exclude model loading, profile changes and warm-up. Paired values show the first and second pass in order.

## Two passes per profile

| Profile | Correct /106 | Original /14 | Seconds per pass | Combined /212 | Total seconds | Median seconds | Peak GiB | Points |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Max Plus Auto opening | 96 / 97 | 13 / 14 | 143.43 / 119.46 | 193 | 262.89 | 1.08 | 18.97 | 74.223 |
| Focus + Apex · tuned INT8 | 97 / 97 | 13 / 14 | 124.08 / 109.21 | 194 | 233.29 | 0.91 | 18.95 | 75.866 |
| Swift Imprint + Apex · stock NVFP4 | 94 / 99 | 14 / 14 | 120.82 / 235.06 | 193 | 355.88 | 1.01 | 19.03 | 71.810 |
| Heretic M4 + Apex · stock INT8 | 99 / 94 | 13 / 13 | 141.61 / 133.76 | 193 | 275.38 | 1.08 | 18.78 | 73.838 |
| Max Plus Auto closing | 100 / 101 | 13 / 14 | 146.01 / 128.58 | 201 | 274.59 | 1.13 | 18.93 | 75.630 |

## Eligibility

Each finalist must match or exceed each control on total hits and the original subset in each corresponding pass. A tie in overall hits requires at least 3% less total time. Higher accuracy still requires equal or lower total time. The weighted score must improve, with peak engine allocation at most 22 GiB.

| Challenger | Failed criteria vs opening | Failed criteria vs closing | Time vs opening | Time vs closing |
|---|---|---|---:|---:|
| Focus + Apex · tuned INT8 | Pass | accuracy | -11.3% | -15.0% |
| Swift Imprint + Apex · stock NVFP4 | elapsed time, weighted score | accuracy, elapsed time, weighted score | +35.4% | +29.6% |
| Heretic M4 + Apex · stock INT8 | elapsed time, weighted score, original 14 in pass 2 | accuracy, elapsed time, weighted score, original 14 in pass 2 | +4.7% | +0.3% |

Studio weighted accuracy at 50%, mean completion time at 35%, median time to first text at 10% and peak memory at 5%. Generation rate had zero weight. A separate requirement for 100% accuracy on the entire suite was disabled.

## Response times and variation

| Profile | Median first text | 95th percentile time | Longest reply | Median reported tok/s | Rates /212 | Thermal samples |
|---|---:|---:|---|---:|---:|---|
| Max Plus Auto opening | 1.08s | 2.90s | tools18 · 6.37s | 79.2 | 132 | 212 nominal |
| Focus + Apex · tuned INT8 | 0.91s | 3.29s | logic05 · 7.63s | 69.0 | 111 | 212 nominal |
| Swift Imprint + Apex · stock NVFP4 | 1.01s | 3.28s | tools17 · 111.83s | 68.9 | 121 | 105 fair, 107 nominal |
| Heretic M4 + Apex · stock INT8 | 1.08s | 3.86s | app-permutations · 10.64s | 66.5 | 115 | 212 fair |
| Max Plus Auto closing | 1.13s | 2.90s | tools18 · 6.58s | 74.1 | 129 | 212 fair |

The 95th percentile uses the nearest rank. All delays count in the official decision. The reported token rates cover different subsets of replies because some requests went directly to tools. The saved evidence records grades, durations and engine readings, without the generated text or a trace establishing why a specific request was slow.

## Correct answers by category

| Profile | Original /28 | Knowledge /40 | Math /40 | Logic /40 | Tools /40 | Coding /24 | Correct both times /106 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Max Plus Auto opening | 27 | 39 | 35 | 30 | 38 | 24 | 94 |
| Focus + Apex · tuned INT8 | 27 | 38 | 36 | 31 | 38 | 24 | 96 |
| Swift Imprint + Apex · stock NVFP4 | 28 | 36 | 37 | 32 | 36 | 24 | 92 |
| Heretic M4 + Apex · stock INT8 | 26 | 36 | 38 | 33 | 36 | 24 | 93 |
| Max Plus Auto closing | 27 | 40 | 37 | 35 | 38 | 24 | 99 |

## What Studio tested

All 37 profiles scored 8/8 in screening. Their response times, first-text latency and memory therefore determined which three advanced. The grid includes nine weight choices with tuned or stock Metal and INT8 or NVFP4 cache, all with Apex routing, plus one zero-temperature Focus trial. Studio built missing 4-bit G64, 8-bit G32 and 8-bit G64 copies from the existing 44 projection edits. The 4-bit G32 copy already existed.

The initial installed 1.2 run stopped after 17 pilots when its stock loader rejected Heretic LoRA ranks above 256. Those 348 completed replies are excluded. The corrected 1.2.1 development build ran the entire sequence from a fresh baseline using the same Studio controller. All four LoRA trials used the previously validated rank-304 host with the requested kernels. No weights, scoring rules or benchmark questions were changed to resolve the launch failure.

An independent calculation checked the 37 unique profiles, pass order, shortlist and decision. The signed MaxPlusLab helper replayed the data. These are repeated local text measurements on a familiar suite. They do not establish general chat or multimodal quality. Cache reuse, thermal state, run order and sampling can affect timings and grades.

Run SHA-256  `4681d145d65e4a978cd2dbfbea22042c63b1a4ae754841541c601da8b01cf3ce`

[All 37 pilots](Pilots.csv) · [Every measured reply](Measurements.csv) · [Native report](Run.json) · [Decision replay](Decision.json) · [Auto Tune guide](../Guide.md)
