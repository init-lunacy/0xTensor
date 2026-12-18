# Model Studio 3.2 · Where deterministic tuning levels off

## Choosing a budget

**Use Custom with 64 pilots and three finalists for a thorough standard run.** With the original protection checks enabled, moving to 128 pilots recovered only 0.024 additional percentage points on the standard simulation. The paired 95% interval was −0.232 to +0.247 points. Simulated end-to-end cost rose 11.3%. The 64-pilot setting still missed the exact optimum in 33 of 336 cases with room to improve.

- For everyday use, **Balanced** caps search at 16 pilots with two finalists. Caps through eight use 3.1 decisions. Broader initial exploration lost ground in early four-pilot trials.
- For the entire 143,360-setting domain, 128 pilots with three finalists still added 3.97 points over 64 at 48.9% extra simulated cost. Use the extra budget if that tradeoff is worthwhile.
- For rare peaks and unreliable timing, consider **Resource limits → Check timing predictions before stopping**. On Stress, 128 pilots with this option reached 84.48% versus 70.87% without it. This was substantially more expensive. It did little for weight-edit cases at 128.
- Keep protected validation on for real decisions. A benchmark run cannot promote a model. No agents took part.

![Native benchmark with a 32-case preview](Optimizer.png)

The default preview uses the first 32 cases. It shows 3.1 slightly ahead on that subset. The full standard comparison below uses 768. The preview and installed release helper returned identical records.

## How the comparison works

The denominator is the total utility gain that the best eligible configuration in each synthetic problem could achieve over its starting point. The numerator is the gain that survived the planner's search, elimination and protected selection. This weights cases by the size of the opportunity. Percentages are optimizer recovery. They do not represent accuracy, throughput or a speedup on an M4.

The oracle enumerates legal configurations. The planner receives measurements only for the settings it requests. Utility uses weights of 50 for quality, 35 for completion time, 10 for time to first text and 5 for memory. Every competing planner sees the same generated cases and the same cap. Stopping, setup and follow-up costs can differ. Timings below include simulated activation, builds, warmup, replies and validation.

## Frozen results

At 16 pilots and two finalists on the [standard suite](Standard/summary.json), 3.0 recovered **63.15%**, 3.1 **89.46%**, and 3.2 **91.20%**. The paired 3.2 improvement over 3.1 was 1.74 points, with a 95% interval of +0.77 to +2.72 points. 3.2 improved 103 cases, tied 597 and lost 68. The exact optimum was selected in 471 of 671 improvable cases, compared with 447 for 3.1 and 71 for 3.0. The mean simulated tuning cost increased 2.30% versus 3.1.

The first 256-case evaluations showed lower results on [prompt shifts](transfer/summary.json) and [tradeoffs](conflict/summary.json). We kept the planner fixed and repeated **all four** difficult suites on 1,536 fresh cases each. These figures describe that second comparison.

| Suite | Studio 3.1 | Studio 3.2 | Difference in points, paired 95% interval | Simulated cost change |
| --- | ---: | ---: | --- | ---: |
| [Weight edits](Repeat-recipes/summary.json) | 74.28% | 89.12% | +14.84 [+13.87, +15.81] | +2.34% |
| [Stress](Repeat-stress/summary.json) | 48.58% | 58.00% | +9.41 [+7.97, +10.84] | +0.66% |
| [Prompt shift](Repeat-transfer/summary.json) | 47.81% | 50.52% | +2.71 [+0.80, +4.64] | −0.51% |
| [Tradeoffs](Repeat-conflict/summary.json) | 69.54% | 70.51% | +0.97 [−0.59, +2.53] | +0.48% |

The tradeoff result is inconclusive. The strongly opposing speed and accuracy family recovered only 22.12%. With 16 pilots on the rare-peak family, recovery was 7.29%. When multiple configurations behave alike on the screen, more confident ranking cannot supply missing information.

The [history comparison](Warm/summary.json) increased recovery from 85.76% to 89.62%. The [eight-minute discovery comparison](Timed/summary.json) was inconclusive at 86.51% versus 86.89%. Protected checks run after the discovery limit. The time limit does not bound a whole session.

### Budget and selection

These sweeps hold Balanced patience and build permissions fixed. They vary the pilot and finalist counts, so they are not timings of every app preset. The large-space comparison uses its own 192 problems. The other rows here use the same 384 standard problems.

| Domain | Cap | Finalists | 3.1 | 3.2 | 3.2 simulated minutes |
| --- | ---: | ---: | ---: | ---: | ---: |
| Standard | 4 | 2 | 37.99% | 37.99% | 53.3 |
| Standard | 8 | 2 | 70.37% | 70.37% | 54.1 |
| Standard | 32 | 2 | 94.11% | 95.33% | 74.9 |
| Standard | 64 | 2 | 96.80% | 97.49% | 90.5 |
| Standard | 128 | 2 | 96.99% | 97.61% | 101.5 |
| [Standard](Deep/summary.json) | 64 | 3 | 97.38% | **98.48%** | 97.6 |
| [Standard](Extended/summary.json) | 128 | 3 | 97.57% | **98.50%** | 108.7 |
| [Full space](Full-16/summary.json) | 16 | 2 | 61.42% | 62.60% | 58.7 |
| [Full space](Full-64/summary.json) | 64 | 3 | 85.92% | 90.53% | 117.0 |
| [Full space](Full-128/summary.json) | 128 | 3 | 91.91% | 94.51% | 174.2 |

At 64 pilots the standard search visited configurations worth 99.60% of available gain. A third finalist recovered another 0.99 points over two for 7.93% more time. With three finalists, even perfect choice among the tested candidates could have recovered at most another 1.12 points. More samples cannot remove all uncertainty about which candidate will pass the protected questions.

## Exact information limit

The [hidden-winner experiment](Bounds.json) constructs 255 possible worlds, each with a different uniquely faster configuration. Every pilot and follow-up answer, timing and trace is identical across worlds. Exactly one alternative improves time during protected validation. All 255 possible winners are equally likely.

With three distinct finalists, any deterministic shortlist succeeds in exactly three worlds. The best success probability is **3/255, or 1.18%**. This remains true at 16, 64 or 128 pilots. The test checks that a flat run promotes nothing and that each selected hidden winner passes the real decision code when its speed improves. This proves a ceiling for that information pattern alone. It is not a universal bound for ordinary models.

## Changes and safeguards

The proposal score estimates how much utility comes from quality versus other metrics. It shifts toward settings predicted to improve both when slower configurations tend to be more accurate. The model shares evidence using the projection family, fraction of weights at higher precision and edit strength. An exact recipe still has its own effect. Early proposals account for measured reload costs. Screening keeps a moderate improvement available when the pilot evidence is ambiguous. When prompt lengths vary widely, later rounds compare timing drift against the shift experienced by peers. Each cohort freezes before future observations arrive.

The optional timing check uses held-out pilots to challenge early stops. Search and elimination remain separate from the final decision. The original 14 questions, tool subset, two passes over 106 questions, opening and closing Max Plus controls, starting model and paired timing vetoes remain intact. Shared screening IDs, shorter matched-axis comparisons and avoiding repeated stop checks reduce scheduler overhead.

## What transfers to the M4

The [archive](Archive.json) contains nine historical four-configuration panels. All three planners reached the top measured pilot within two attempts in six panels, unchanged after three. No live inference advantage was established. A separate [comparison of 37 real profiles](Shift.json) found 8/8 for every configuration on the earlier easy screen and 3–7/8 on the harder screen. Only 53.75% of all 666 pairs preserved their utility ordering. The top three did not overlap. This is descriptive evidence from different screens and runs. It cannot separate changes in questions from run conditions.

The new transfer suite varies prompt costs, introduces bursts or misleading first impressions and varies which final questions fail. It counts protected tool and regression outcomes separately in each pass. Synthetic final per-question times are constant within a configuration, which makes the paired timing bound exact. The synthetic opening, starting and closing controls share the same underlying reference. Live runs can include drift, nonuniform timings and different controls. No live model or weights were changed.

## Beyond the shipping limit

A [separate proposal-only diagnostic](Headroom.json) replayed the exact initial 3.2 decisions on 192 large-space cases. It then continued the acquisition algorithm without early stopping to 512 proposals per case. The production limit stays at 128. These results use hindsight to identify the best feasible gain among visited candidates. There is **no selection, protected promotion or deployable run** beyond the cap.

| Proposals | Available gain visited | Simulated pilot minutes |
| ---: | ---: | ---: |
| 64 | 91.67% | 54.7 |
| 128 | 95.80% | 98.2 |
| 192 | 96.86% | 140.0 |
| 256 | 97.09% | 181.9 |
| 384 | 97.56% | 266.1 |
| 512 | 97.76% | 350.9 |

The last step added 0.195 points (paired 95% interval +0.001 to +0.478) for 31.87% more simulated discovery time. A further 2.24 points remained unseen. This is a practical plateau on the tested distribution. A different estimator, new measurements or another workload can change it.

## Measured benchmark runtime on this Mac

The [timing test](Timing.json) alternated installed helpers, warmed each path and recorded nine samples per path. Each invocation ran the same set of 16 synthetic cases in one process. Median elapsed time includes process startup, synthetic measurement generation, planning and serialization. The 3.1 replay inside the 3.2 binary produced byte-identical output to the original for the timed problems.

| Pilot cap | Original 3.1 helper | 3.1 replay in new helper | Current 3.2 helper |
| ---: | ---: | ---: | ---: |
| 16 | 153 ms | 94 ms | 106 ms |
| 64 | 696 ms | 388 ms | 433 ms |

The new helper completed those workloads in 30.8% and 37.8% less wall time respectively. These numbers apply to the benchmark helper. Actual inference, Metal token throughput and time spent performing a live tuning campaign were not measured.

## Reproducibility and scope

- The [analysis](Analysis.json) covers 28,608 simulated campaign rows. Budget comparisons reuse the same problems. The pilot-only extension reuses the large-space cases. These are not independent models.
- The [development folder](Development/) contains intermediate numerical comparisons, including unsuccessful controls. Development included repeated control measurements, alternate proposal functions, hedged finalist selection, different interaction strengths, projection sharing, varying setup penalties and follow-up adjustments. The first evaluation at block 3000 exposed a short-run regression. The final planner was fixed before block 4000. Repeats start at 5200 and the large-space extension at 6200. The generators were known, so the findings test new seeds within those families.
- Paired intervals in the tables use 5,000 bootstrap draws of complete seed blocks. Each suite summary also contains a separate 3,000-draw comparison. The intervals do not correct for multiple exploratory comparisons. Finalists and validation conditions are matched within each comparison.
- All 5,376 campaigns in the initial standard and four difficult 16-pilot comparisons also passed the production decision audit. The original 3.1 executable reproduced all 1,536 original 3.0 and 3.1 standard traces. The baseline manifests covered 210 files in 3.0 and 323 in 3.1. The signed builds reproduced the archived 2.0, 3.0 and full-grid decisions. The native panel ran in debug preview, and the installed helper reproduced its 160 records. The checks included the Swift test suite and 18 Python tests. Three optional live service and network checks were skipped.
- The release app is installed separately. It may request its own Keychain and Documents access. Quit other versions before using the same local engine for real measurements. No live chat benchmark was performed.

Run these commands from the Studio 3.2 project root with a new result directory. The scripts use local SDK tools and the checked-in fixtures.

```zsh
zsh Benchmarks/build.zsh
zsh Benchmarks/studio32.zsh .build/reproduction32
zsh Benchmarks/headroom.zsh
python3 -B Benchmarks/headroom.py .build/reproduction32
python3 -B Benchmarks/scheduler_time.py \
  "$HOME/Applications/Max Plus Studio 3.1.app/Contents/Helpers/OptimizerBench" \
  "$HOME/Applications/Max Plus Studio 3.2.app/Contents/Helpers/OptimizerBench"
```

To verify the published files, run `shasum -a 256 -c Evidence.sha256` from this report's directory. Repeating an identical run checks reproducibility. Use fresh blocks for another independent test.
