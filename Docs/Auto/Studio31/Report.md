# How much improvement can Studio find?

**Use Balanced for routine runs.** For a more thorough search, try Autopilot → Custom with 64 pilots and three finalists. Keep protected validation on. If early returns look erratic and extra runtime is acceptable, enable **Resource limits → Check timing predictions before stopping**. It is off by default.

The standard suite shows sharply diminishing returns beyond 64 pilots. The harder suites still benefit from additional exploration. None of these results establishes a global limit for an arbitrary model or a speedup in local inference.

![The default 32-case preview](Optimizer.png)

The screenshot shows the 32-case quick run. The main comparison below uses 768 cases. The app's Benchmarks panel always measures the standard 3.1 planner alongside 3.0, coordinate and seeded random search. It never trains a model or changes a live profile.

## What the numbers mean

For each synthetic case we enumerate every legal configuration and score the best improvement above the starting profile that passes the protection criteria. The optimizer sees only requested measurements. **Recovered gain** is the sum of the improvements that survive selection divided by the sum of the exhaustive best gains. A large opportunity contributes more weight. Cases with no possible gain still count toward time and comparisons. Exact hits exclude those cases.

A 100% result would recover every available gain in this testbed. Timing includes simulated replies, warmups, model changes, builds and validation. It excludes host CPU time spent by the simulator. The testbed has a deterministic relationship between configurations and observations. The reference workloads, response times and quality outcomes are synthetic. No tokens-per-second claim follows.

## The locked comparison

The standard set has 96 independent seed blocks with eight problem families each. The 16-pilot cap includes the starting configuration. Every method gets the same problems, priorities, two finalist slots and protections. Some stop earlier. Grid, coordinate, Bayesian and seeded random use the previous screening path. The main comparison measures the entire search and elimination system.

| Method | Best gain seen | Recovered gain | Exact best of 672 | Mean simulated minutes |
| --- | ---: | ---: | ---: | ---: |
| Studio 3.1 | 91.04% | **89.05%** | 434 | 58.93 |
| Coordinate | 78.36% | 74.81% | 267 | 60.93 |
| Random | 66.19% | 63.65% | 57 | 70.11 |
| Bayesian | 65.69% | 62.90% | 84 | 59.86 |
| Studio 3.0 | 63.92% | 60.80% | 68 | 60.57 |
| Grid | 48.55% | 46.02% | 35 | 61.87 |

3.1 won 527 cases, tied 195 and lost 46 against 3.0. The difference was **+28.25 percentage points**, with a paired 95% bootstrap interval of +26.21 to +30.22. Simulated time fell 2.70% on average. 3.1 still made more engine starts (20.91 versus 17.79) and builds (0.61 versus 0.08). Faster selected profiles and narrower cuts can offset those costs in this simulator. By 1,200 simulated seconds it had visited configurations worth 83.93% of the available gain versus 59.06% for 3.0. This last measure uses hindsight and does not imply a validated answer by then.

3.0 declared diminishing returns in 278 cases. In 222 it left more than half a utility point undiscovered. 3.1 reached the cap in every case at 16, so it made no such claims there. At 128 it made 684 plateau decisions, of which 26 missed that threshold. The diagnostic pivot matched all 192 injected memory and retry problems within three proposals after the reference, versus 163 in 3.0.

[Six-method summary](Blind/summary.json) · [Per-campaign traces](Blind/traces.jsonl) · [Paired budget analysis](Curve.json)

## Where more work pays off

| Pilot cap | 3.0 | 3.1 | 3.1 mean pilots used | 3.1 simulated minutes |
| ---: | ---: | ---: | ---: | ---: |
| 4 | 31.02% | 35.66% | 4.0 | 52.18 |
| 8 | 48.69% | 70.07% | 8.0 | 52.89 |
| 16 | 60.80% | 89.05% | 16.0 | 58.93 |
| 32 | 64.63% | 93.36% | 29.9 | 73.63 |
| 64 | 64.89% | 96.38% | 43.0 | 87.91 |
| 128 | 64.89% | 96.59% | 52.8 | 97.05 |

These are budget sweeps with other controls fixed at Balanced settings, including two finalists. The app depth presets can also change patience, permitted builds and finalist count. At 128, 3.1 spends 50.74% more simulated time than 3.0, largely because 3.0 stops much earlier.

Doubling 64 to 128 added 0.213 points (95% interval 0.022 to 0.454) for 10.4% more simulated time. At 64, the best pilots already contained 98.69% of available gain. The first cut retained 98.51%, the second 97.33% and the two finalists 96.38%. A third finalist at 64 reached **96.91% in 94.76 minutes**. With three finalists at 128, it reached 97.14% in 103.89 minutes. These are paired replays of the same pilot prefixes. Disabling early stopping at 128 with two finalists reached 97.16% in 156.42 minutes.

[Stage-by-stage results and cost](Pressure.json) · [Replay records](Pressure/)

## Harder cases

| Test | Cases | 3.0 | 3.1 | Scope |
| --- | ---: | ---: | ---: | --- |
| [Tradeoffs](Conflict/summary.json) | 256 | 61.44% | 69.18% | Latency versus correctness, narrow optima and deceptive pilots |
| [Stress](Stress/summary.json) | 256 | 34.14% | 48.23% | Hidden peaks, switched objectives and interactions |
| [History](Warm/summary.json) | 256 | 66.69% | 85.35% | Six shared historical measurements |
| [Timed](Timed/summary.json) | 384 | 61.33% | 87.05% | Eight simulated minutes for pilots, cap 32, then validation |
| [Large space](FullSpace/summary.json) | 16 | 31.54% | 62.34% | 143,360 configurations per case, small exploratory sample |

At 16 pilots, random search recovered 49.83% on Stress, ahead of 3.1. At 128 it reached 75.85% versus 67.82% for 3.1 and used nearly twice the simulated time. Full exploration up to 128 with early stopping disabled raised 3.1 to 83.17% on Stress and 84.18% on Tradeoffs. The cost rose 49.59% and 79.18% respectively. A rare unmarked optimum can provide little evidence until sampled. Even with forced continuation, the opposing speed and accuracy family retained only 22.01%. That is a remaining selection problem. On the narrow family at 16, 3.1 also regressed from 86.87% to 81.32%.

## Additional stopping experiment

We replayed early stops with four pilot-only checks against continuing unconditionally. The [exploration results](Continuation.json) use a one-time decision. The shipped optional check re-evaluates each proposed non-flat plateau. It fits on three of four interleaved folds of up to 48 recent eligible pilot measurements, predicts the remaining fold and rotates. If timing varies by over 2% and predictions fail to reduce squared error by 25% versus a constant, it keeps exploring within the limits. It does not see future outcomes.

On **512 further cases** starting at block 2000, with a 128-pilot cap, this check gave the following results against standard 3.1.

| Fresh set | Standard | Optional check | Cost change | Costly early stops |
| --- | ---: | ---: | ---: | ---: |
| [Standard](Guard/blind/summary.json) | 95.69% | 95.69% | +0.2% | 7 → 7 |
| [Stress](Guard/stress/summary.json) | 64.53% | 72.58% | +23.5% | 42 → 14 |
| [Tradeoffs](Guard/conflict/summary.json) | 77.22% | 78.63% | +16.3% | 25 → 16 |

The paired gain interval on Stress was +3.35 to +13.86 points. The Tradeoffs interval of −1.30 to +3.90 includes zero. The extra check is most useful when timings are difficult to predict and the search can afford more pilots.

## What changed and what stayed protected

- The planner estimates the effects of individual settings and pairs, discounts noisy repeats and weighs uncertainty against measured setup costs. It can pivot on memory pressure and tool retries. The large-space candidate pool mixes neighbors, recombinations, engine anchors and seeded exploration.
- Eliminations use independent follow-ups. The first cut avoids filling every slot with near-identical timings. Later cuts penalize timing drift and use the starting pilot as a reference. Cohorts are frozen before grouping by resident model. A quiet window needs coverage and local evidence before it can end exploration.
- The original 14-question regression protection, tool subset, two 106-question passes, starting model, opening and closing controls and paired timing checks remain in place for live decisions. No agent was invoked and no model was promoted.
- The simulator intentionally uses nested correct sets, uniform final timings per profile and the same reference for opening, starting and closing measurements. The exhaustive formula therefore simplifies the promotion test. Every 3.0 and 3.1 record in the main set was also checked against the production decision. The random path injects its own proposal sequence and uses the analytic score. Real model behavior can violate these assumptions.
- [Historical M4 replay](Archive.json) covers nine small panels of four previously measured configurations each. Both planners found the strongest measured pilot in six of nine panels within two tries, unchanged after three. This does not establish a live hardware advantage. A real comparison requires new paired runs on the same hardware and workload.

## Reproduction and integrity

The [development summaries](Development/) include discarded variants and the first evaluation set. The initial tradeoff regression led to a new screen. The scalar penalty variants improved little. A timing-diverse first cut with drift penalties improved the development tradeoff score from 41.56% to 67.01%. The main results above use fresh blocks starting at 1000, selected after freezing that rule. The problem families were known. New seeds test generalization within those families. Repeated budgets are paired observations. The sweep contains 24,752 simulated campaigns before the additional 1,536 stopping comparisons. Neither number represents independent models or live inference runs.

The comparison script resamples seed blocks 3,000 times. The budget and stage analyses use 5,000 draws. Trace SHA-256 digests live in each summary. The original Studio 3.0 source compiled separately and reproduced all 768 baseline traces byte for byte. All 210 original files matched the saved manifest. The signed app's runtime manifests matched 3.0. The debug panel completed its 128-campaign preview. The installed release helper produced the same records. The release app opened normally and was closed without a live inference benchmark. Prior 2.0, 3.0 and full-grid decisions replayed unchanged.

From the project root, choose a fresh output path. The independent baseline check expects the sibling 3.0 source and compares against the evidence shipped here.

```zsh
zsh Benchmarks/build.zsh
zsh Benchmarks/sweep.zsh .build/reproduction
zsh Benchmarks/diagnostics.zsh .build/reproduction
zsh Benchmarks/check-baseline.zsh
STUDIO_AUDIT_ALL=1 python3 Benchmarks/run.py .build/audit \
  --split blind --start 1000 --blocks 96 --methods 3.0,3.1
```

For another independent run, choose unused blocks with `--start`. Repeating an identical seed and workload tests reproducibility. It does not create new statistical evidence.
