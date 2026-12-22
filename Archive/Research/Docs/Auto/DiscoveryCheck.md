# Live discovery check · M4, 24 GiB

On December 17, 2026, the debug app loaded a separate mixed checkpoint and selector, measured eight first-round questions and ran one weight refinement using the first row alone. It reloaded the original Max Plus service afterward. This isolated check deliberately skipped the remaining starting profiles and all final questions. It produced no recommendation.

| Trial | 8-bit / 44 | LoRA | Correct | Total wait | Engine peak | Session draft acceptance |
|---|---:|---:|---:|---:|---:|---:|
| Initial launch check | 22 | 85% | 4/8 | 39.53 s | 18.84 GiB | 55.7% |
| Parent in feedback check | 22 | 85% | 5/8 | 44.79 s | 18.81 GiB | 52.2% |
| Generated from parent misses | 27 | 75% | 5/8 | 165.24 s | 18.99 GiB | 93.4% |

The parent missed pilot IDs 02, 03 and 07. The proposal increased the 8-bit budget by five projections and reduced the adapter by ten percentage points. Both used tuned Metal, INT8 cache, Apex routing, Auto effort, 90% GPU duty, full row verification and half the saved selector adjustment. The remaining projections used 4-bit groups of 64. Timings exclude model loading, warm-up and building.

The second model took 3.69 times as long with the same number correct. One request exceeded 10,000 generated tokens. Higher draft acceptance did not translate to faster replies. Timing and hit counts can vary between runs. Development checks overlapped parts of the session. The pilot cannot establish whether either model beats Max Plus.

## Integrity

The original 24 Focus files matched the saved model manifest. The original draft file matched its pinned SHA-256. The edit shard fingerprints below distinguish the two new checkpoints.

| Checkpoint | SHA-256 of heretic.safetensors |
|---|---|
| Mix-v1-22-85-all | `6d2010e1eedf7a2abb8c02f525641175ab4089663f648430c9fb2d09567cf068` |
| Mix-v1-27-75-all | `459399cfe62ad9bd434d64e9923d6f6db0ddb0177733673dec92c493e860d4b0` |

The Swift suite ran 41 tests successfully, including installed-input verification, proposal replay, interruption recovery, refusal of reordered second passes and protection against a regression on the original 14. Three opt-in service or network tests were skipped. Seven Python tests passed. These include numerical checks for projection selection, packed group order, untouched weights, draft gain direction and exclusive publication. See [Discover](Discovery.md) for the complete protected procedure.
