# Adaptive Full grid · Paused on battery

**Keep Max Plus Auto until the comparison finishes.** All 37 first-round profiles and 7 of the 14 second-round profiles have completed screening. The second battery pause occurred at 15% during a profile change. The app verified and saved 592 measured replies, comprising 212 control responses, 296 first-round responses and 84 second-round responses. It cannot select a winner from this checkpoint.

## What the harder questions revealed

| Profile with Apex routing | Round one | Round two | Combined | Response time |
|---|---:|---:|---:|---:|
| Swift Imprint · tuned INT8 | 6/8 | 11/12 | 17/20 | 70.68 s |
| Heretic Apex 32 · stock NVFP4 | 6/8 | 11/12 | 17/20 | 71.07 s |
| Heretic Focus · stock INT8 | 6/8 | 11/12 | 17/20 | 73.88 s |
| Calibrated 8-bit G64 · stock NVFP4 | 7/8 | 9/12 | 16/20 | 63.13 s |

All four were eliminated by the earlier screen. Today's first round separated the 37 profiles into five groups. One scored 7/8, 13 scored 6/8, 12 scored 5/8, nine scored 4/8 and two scored 3/8. Studio counted two completed empty answers as misses and retained the full duration. Screening grades cannot establish full-suite quality.

The most recent Max Plus Auto control scored 96/106 and 101/106, with 13/14 and 14/14 on the original subset, in 269.08 seconds. These were different questions from screening. A resumed run measures fresh controls and all finalists. Timings can change with power state, cache reuse, concurrent development checks during part of screening and thermals.

## Continuing the run

With the Mac connected to power, choose **Model Studio → Auto Tune → Resume screening · 37 profiles saved**. The saved Full grid plan takes precedence over the separate controls for starting a new comparison. Seven round-two profiles remain, followed by three finalists. Studio uses two orders, the original-14 protection, both opening and closing controls and the 22 GiB ceiling.

The first development build saved 17 complete screening profiles before the inventory field was added. The [first resume copy](Continue.json) adds the verified inventory from the previous complete grid to the [original checkpoint](BeforePause.json). The Swift continuation check verified the profile order, screening hash, plan, operating system, memory and completeness. The [current checkpoint](RoundTwoCheckpoint.json) preserved all 17 rows and contains the other 20 screening rows plus the first seven round-two rows. An earlier failed attempt was excluded.

[Screening measurements](Screening.csv) · [Auto Tune guide](../Guide.md)

![The saved Full grid in Model Studio](Resume.png)
