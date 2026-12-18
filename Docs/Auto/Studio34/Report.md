# Studio 3.4 controlled comparisons

**Use Automatic for a balanced search.** It checks the decision that determines who gets the last slot in the next screen. For a deeper search, the gain from these extra measurements was uncertain. Off avoids the additional cost. Always requests a comparison even with only one candidate. A comparison against the starting profile is diagnostic only.

![Comparison settings and expanded M4 evidence rendered together in the debug preview](Controlled.png)

## What the experiment isolates

The engine freezes an incumbent and an alternate using only completed pilot and elimination measurements. It preserves the same model search, lever set and pilot order as Studio 3.3. A seed determines whether the fresh comparison runs A–B–B–A or B–A–A–B. Each paired block uses the same questions in the same order with the same requested generation seed. The second pair reverses the questions and changes the seed. This balances first versus second position and reduces sensitivity to steady drift. Warm-up and activation are recorded separately from response times.

A one-setting contrast estimates the effect of switching that setting in the tested context. Multiple changes yield a whole-profile comparison. Cache carryover, changing background load, thermal transitions and nonrepeatable generation can still confound the estimate. The app records both orders and the exact settings. It makes no assumption that model responses are deterministic.

Automatic skips uncontested slots, identical scores, clearly trailing alternatives without compensating correct answers and incomplete evidence. It skips a projected comparison costing more than half of screening so far. Both active modes check the configured time budget and power or thermal stability. A comparison takes 32 extra replies, eight questions per profile in each order. A power or thermal problem, incomplete or capped response, memory breach or missing required throughput prevents a substitution. A reasoning-allowance-only change must also have evidence of different forwarded budgets in both orders.

The alternate needs a positive lower utility bound, positive median and aggregate utility differences in both orders, and no newly missed answer in either order. It can then advance to the next independent screen. The experiment never directly promotes a model. Final validation still compares against both Max Plus controls and the starting configuration on the protected 106 twice, including the original 14 and the tool subset. Interrupted comparisons restart from the first block when resuming.

## How to read uncertainty

A positive utility change favors the alternate. Each prompt's score uses the selected objective weights and the existing utility functions normalized to 100 points. A negative response-time percentage means a speedup. The estimator averages paired log time ratios across the two orders before converting back to percentages. It clusters repeated observations by question, so the sample size is eight.

The displayed median bands use exact binomial order statistics. With eight questions the two endpoints are the second and seventh observations, giving nominal 92.97% coverage under independent sampling from a common continuous distribution. The one-sided 95% loss-risk bound counts a prompt as a loss if the alternate loses a correct answer in either order. Even zero observed losses leave a 31.23% upper bound under an independent binomial model. The selected task families and shared hardware depart from those assumptions. Treat the intervals as diagnostics. They do not guarantee the next request or establish population-level causality.

## Live M4 audit

An isolated controller run on the 32 GB M4 used 60 local measurements and disabled promotion. The 32 comparison replies reused the loaded Heretic Focus model. The single changed setting was the reasoning allowance. The procedure used Always to exercise the comparison with one challenger. The [recorded campaign](Controller.json) and [signed decision](Decision.json) contain numeric measurements and job metadata.

| Allowance | Correct across two orders | Combined response time |
| --- | ---: | ---: |
| Standard | 15/16 | 69.28 s |
| Half | 14/16 | 44.86 s |

A few expensive prompts accounted for the aggregate time savings. The median paired response took **8.52% longer** with the smaller allowance. Its interval ran from −52.62% to +33.98%. The pilot utility gap favored the smaller budget by 3.12 points, then the independent comparison estimated −1.36 points with a range of −6.25 to +3.77. The smaller budget lost one answer. The experiment provided no basis to switch. Compilation and simulations overlapped parts of this audit. No full protected model run was performed.

## Calibration and scheduler results

[Calibration](Sweep/Calibration.json) exercised 4,096 matched sets per condition with known synthetic timing ratios and symmetric noise in log time. The time interval covered the true median in 3,831 of 4,096 trials in each condition. Conditions share random draws. They do not constitute independent replications of coverage.

| Injected condition | Alternate faster in first block | Met the paired gain rule |
| --- | ---: | ---: |
| No effect | 1,825 | 83 |
| Warm-up only | 4,091 | 0 |
| Slowdown from order only | 2 | 1 |
| 5% faster | 3,602 | 1,247 |
| 20% faster | 4,096 | 4,096 |
| 20% faster with order drift | 4,075 | 4,000 |
| 15% slower with warm-up | 1,117 | 0 |
| 20% faster with a lost answer | 4,096 | 0 |

The null false-positive rate for the gain rule was 2.03%. The conservative rule detected only 30.44% of small 5% improvements. These figures describe the synthetic noise model. Real machine noise can differ.

The [matched audit](Analysis.json) covers **4,416 campaigns** across 2,208 paired cases. Both planners visited the same pilot settings in the same order. Studio 3.4 ran 1,364 comparisons, 346 of them single-setting, and changed 779 shortlists. After simulated validation, 103 cases improved, 14 got worse and 2,091 tied. The test can quantify scheduler tradeoffs because the best feasible improvement in each simulated world is known. Percentages below are gain retained after validation, separate from model accuracy and tokens per second.

| Search | 3.3 | 3.4 | Paired 95% interval for change, points | Simulated cost change |
| --- | ---: | ---: | ---: | ---: |
| [Standard, 16 pilots](Sweep/blind/summary.json) | 92.17% | 92.71% | +0.25 to +0.87 | +1.26% |
| [Weight edits](Sweep/recipes/summary.json) | 87.85% | 88.46% | +0.29 to +1.00 | +1.38% |
| [Stress](Sweep/stress/summary.json) | 57.70% | 58.07% | +0.17 to +0.59 | +1.64% |
| [Conflicting objectives](Sweep/conflict/summary.json) | 70.14% | 70.36% | −0.71 to +1.07 | +2.25% |
| [Prompt shift](Sweep/transfer/summary.json) | 50.28% | 51.96% | +0.21 to +3.37 | +2.38% |
| [Standard, 64 pilots](Sweep/blind-64/summary.json) | 98.44% | 98.42% | −0.07 to 0.00 | +1.04% |
| [Conflicting objectives, 64 pilots](Sweep/conflict-64/summary.json) | 82.82% | 82.39% | −1.66 to +0.16 | +1.64% |

These paired intervals resample simulation instance blocks and are descriptive across several suites. The simulator charges the additional measurements. This is a comparison at equal pilot counts, with more total work for 3.4. The separate [time-limited run](Sweep/timed/summary.json) skipped all extra blocks and tied 3.3. Results support targeted comparisons in balanced mode. They do not show a universal gain or a new deterministic ceiling.

## Reproduction

The release passed 86 Swift tests. An independent solver checked 9,064 generated questions in 103 banks against their reference answers and excluded the 106 protected items. All 540 files in the frozen 3.3 manifest matched. The installed 3.3 helper reproduced its 512 standard cases byte-for-byte. The debug preview and signed release agreed on the 224-record native comparison.

Run from the 3.4 source directory. The benchmark scripts use simulations and local evidence. They never start the live engine.

```zsh
zsh Benchmarks/build.zsh
out=$(mktemp -d)
zsh Benchmarks/studio34.zsh "$out/Sweep"
cp Docs/Auto/Studio34/{Controller,Decision}.json "$out/"
python3 -B Benchmarks/verify34.py "$out"
zsh Benchmarks/check34.zsh "$HOME/Applications/Max Plus Studio 3.4.app"
```
