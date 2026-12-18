# Model Studio 3.3 · What the optimizer can measure

**Keep Max Plus as the active model.** Studio 3.3 adds measurement, question design and controls. The evidence supports a practical stopping range for the current search procedure. It does not establish a universal optimum or a faster replacement model.

Use **Custom, 64 pilots and three finalists** for a focused search. For the full installed runtime and editing space, choose **Maximum, 128 pilots and three finalists**. Keep the protected benchmark on. The exact question set depends on the seed and completed earlier stages. Keep the seed fixed for a repeatability check. Change it for a fresh bank. An already started screen always replays the same evidence.

## What changed

- Each seed produces 80 items across 12 task families. Eight pilots feed two independent six-item rounds. Studio ranks fresh questions by disagreement, coverage, time and reliability. A Python exercise is reserved each round. Family difficulty is pulled toward the cohort's pilot score. On a repeated profile, a change in correctness reduces confidence in that item's apparent split. Every profile at the same stage gets the same ordered questions.
- The service distinguishes the first stream activity, first reasoning, first engine text, user-visible text, longest within-generation gap, tool time, cache use and the sum of reasoning budgets actually forwarded. Missing usage stays missing. A global speculative acceptance ratio cannot stand in for a per-request measurement.
- Matching is by prompt and pass. Small raw versus robust timing differences keep their raw weight. Larger differences can shift up to 80% toward a median-deviation-clipped estimate during discovery. Validation always uses the actual timings. The original 14 checks, full 106, two orders, tool subset, control runs, memory limits and paired validation remain separate.
- New settings include half or 1.5 times the normal reasoning allowance, BF16 KV alongside INT8 and NVFP4 on compatible Splash models, and a 64-token physical microbatch option on llama.cpp Metal. The router can still disable reasoning or impose fixed tool-step limits. Studio omits incompatible settings. A reasoning allowance can change with the model resident. KV changes require a restart.
- A pilot still has 30 seconds per item. Follow-ups get four times the pilot p90, rounded up and clamped to 30–120 seconds. An expired item fails screening. Protected stages have no screening timeout.

## Evidence from the M4

The live checks used the installed Heretic Focus model and tuned Splash runtime. They exercised the optimizer's screening path. They did not train or promote a model. The old and generated pilots were interleaved. The generated pilots were then repeated in reverse configuration order with rotated prompts. The two sets of follow-ups used the same items across profiles. The second set added the shared deadline. The generated screens here predate the final pooled difficulty rule.

| Screen | Standard | Half allowance | BF16 KV |
| --- | ---: | ---: | ---: |
| Earlier eight | 5/8 | 3/8 | 3/8 |
| Generated eight | 5/8 | 7/8 | 7/8 |
| Generated eight repeated | 8/8 | 6/8 | 7/8 |
| First 20 including follow-ups | 15/20 | 17/20 | 16/20 |
| Second 20 including follow-ups | 18/20 | 16/20 | 16/20 |

The first eight generated prompts took 27.6, 28.6 and 29.5 seconds, compared with 38.6, 37.3 and 77.9 seconds for different earlier prompts. These are workload times, not a model speedup. One uncapped follow-up consumed 130.5 seconds before hitting an output cap. Its repeat finished in 4.7 seconds without hitting the deadline. The difference cannot be credited to the new limit.

Across the 20 generated items and three profiles, 9 of 57 uncapped matched outcomes changed correctness. Four items had mixed outcomes on the first run. Only one reproduced the full split. A one-off lead would be weak evidence. See the [live summary](Live.json), [pilots](Pilots.jsonl), [first follow-ups](Follow.jsonl) and [repeat](Bounded.jsonl). Early pilot logs include the service-wide draft acceptance field. It is excluded from this analysis.

Two further 28-question runs used the actual Studio controller, an isolated experiment database, the pooled question design and promotion disabled. The first tested a half allowance after the baseline. The second imported two pilots, remeasured the baseline and explored 1.5 times the normal allowance. The released helper identified one changed answer among the eight comparable baseline measurements. Both reused the resident model for all three subsequent jobs. Different follow-up sets prevent a direct score comparison. See the [first decision](DecisionFirst.json) and [repeat decision](DecisionSecond.json). Across all stages the audit collected 200 live item measurements. Toolchain and simulator work overlapped some runs. These timings are unsuitable for a throughput claim. A zero-weight GGUF fixture checked Metal microbatch loading, memory reporting and streaming only.

## Can the selector tell profiles apart?

An independent solver checked 8,240 rendered questions across 103 seeds, including integer boundaries. No generated text or identifier overlapped the protected 106. [Development results](Calibration.json) compare fixed, family-only and several blends of family and cohort evidence. An equal blend had the smallest average selection loss. It uses the same rule for every model and family.

The [fresh evaluation](Matched/Information.json) uses 1,024 groups in each of four populations, eight candidates per group, equal question cost and identical latent item draws across policies. It scores pair order against an unseen balanced expected score, giving half credit to ties. At 20 questions the mixed-answer rate rose from 23.85% to 27.17%, pair ranking from 79.87% to 81.85%, and average selection loss fell from 2.46 to 2.14 percentage points. These are simulated abilities, with no language model in the loop. The test isolates difficulty and coverage. It does not model repeat history or actual text comprehension.

| Population | Fixed ranking | Adaptive ranking |
| --- | ---: | ---: |
| Weaker | 76.60% | 80.75% |
| Middle | 83.96% | 83.67% |
| Stronger | 77.08% | 81.43% |
| Specialized | 81.84% | 81.58% |

## Scheduler comparison

The [matched suite](Matched/Standard/summary.json) holds configuration IDs, responses by question position, budgets, seeds and validation rules constant. This isolates scheduler changes. A generated prompt cannot alter a synthetic answer in this test. The [history run](Matched/Warm/summary.json) verified that both planners received six prior pilots per case. An earlier invalid run omitted 3.3 history and was discarded. The harness now fails if a pilot is lost.

Recovered gain is the sum of retained improvements divided by the sum of the best feasible improvements. It is distinct from test accuracy. Standard performance tied 3.2 at 91.44% for 16 pilots with two finalists and 98.39% for 128 with three. Stress cases still left substantial room. With 128 pilots the timing guard raised stress recovery from 61.15% to 73.85% while increasing simulated cost by about 23%. It remains optional.

[Timing development](TimingDevelopment.txt) tested raw, noise-adjusted, constant and selective robust weights. The selective variant avoided perturbing steady measurements. On transfer problems the small deep sample regressed and the larger independent run improved. Pooling both sets at 128 pilots gives 70.01% for 3.2 and 70.74% for 3.3. The paired block bootstrap interval for the change spans −0.28 to +1.90 points. The pooled 16- and 64-pilot intervals also include zero. There is no reliable overall scheduler win.

## Where more search stops paying off

The [expanded budget sweep](Expanded/128/summary.json) includes three installed-model families with 591,360 active settings and one GGUF family with 192. Across 48 matched cases, each with three finalists, retained gain rose from 69.39% at 16 pilots to 81.19% at 32, 91.19% at 64 and 94.77% at 128. The independent 128-pilot [replication](Repeat/Expanded/128/summary.json) retained 93.35%. Availability of physical levers was tested separately. These synthetic objectives cannot predict which real settings will win.

The offline diagnostic continued the exact initial decisions on 36 large cases and [36 fresh cases](Repeat/Headroom.json). Each had 591,360 settings. After the normal stopping point, the diagnostic kept asking for proposals. It recorded the best improvement seen in hindsight. This is an upper bound on what could survive selection among those proposals. It does not measure promotion or M4 wall time.

| Proposals | Available gain discovered | Exact optimum found | Average simulated discovery time |
| ---: | ---: | ---: | ---: |
| 64 | 87.34% | 30/72 | 53 min |
| 128 | 94.83% | 54/72 | 99 min |
| 192 | 96.35% | 60/72 | 143 min |
| 256 | 96.84% | 61/72 | 186 min |
| 384 | 97.03% | 62/72 | 274 min |
| 512 | 97.32% | 63/72 | 362 min |
| 768 | 97.75% | 65/72 | 540 min |
| 1,024 | 97.89% | 65/72 | 720 min |

The [initial sweep](Headroom.json) was flat between 384 and 512, then improved again. That is why stopping on one flat interval would overstate the evidence. All seven misses were in the family where an early measurement can favor a misleading alternative. The [extension](Extension.json) replayed the same policy on all seven unsolved cases and verified every earlier checkpoint. Across the original 72, the share discovered reached 97.99% at 1,536 proposals and 98.13% at 2,048. The exact count stayed at 65/72. Skipping already solved cases preserves this discovery statistic because their best possible gain was known. No policy was adjusted for the failure family. The additional 1,024 proposals per unresolved case bought just 0.24 points overall. At most 1.87 percentage points remain discoverable on these specific simulated objectives. A global ceiling is unproven.

The app retains its 128-pilot cap. Beyond it, 128 to 192 added 1.52 points of potential discovery for about 44% more simulated pilot time. Later doublings showed diminishing returns. Raising the production cap would also require testing actual finalist retention and campaign replay at higher budgets.

There is also an [exact limit](Matched/Bounds.json) in the deliberately uninformative control. If one of 255 alternatives is uniformly better only on protected validation and all earlier observations are identical, three finalists cover at most 3/255, or 1.18%. Visiting more indistinguishable profiles cannot resolve that case. Real workloads need not obey that assumption.

## Reproduce

From this project on the original Mac, choose a fresh output directory. The following commands run the synthetic studies and verify the archived results. The live measurements are preserved separately.

```zsh
zsh Benchmarks/build.zsh
zsh Benchmarks/headroom.zsh
out=$(mktemp -d)
zsh Benchmarks/studio33.zsh "$out/Matched"
zsh Benchmarks/expanded.zsh "$out/Expanded"
python3 -B Benchmarks/run.py "$out/Repeat/Expanded/128" --split expanded --start 8800 --workers 3 --blocks 12 --pilots 128 --finalists 3 --methods 3.3
python3 -B Benchmarks/headroom.py "$out"
python3 -B Benchmarks/headroom.py "$out/Repeat"
python3 -B Benchmarks/extend.py "$out"
python3 -B Benchmarks/verify33.py "$out"
zsh Benchmarks/check33.zsh "$HOME/Applications/Max Plus Studio 3.3.app"
```

## Release checks

The signed application and helper replayed the archived decisions. All 455 files in the Studio 3.2 reference manifest matched. The installed 3.2 helper produced byte-identical standard traces for all 512 cases. The six-method native comparison exported 192 records identical to the signed release run. The Swift suite passed 83 tests. The Python suite passed 19 tests. See [the verification script](../../../Benchmarks/check33.zsh).

The [aggregate audit](Analysis.json) checks trace hashes, budgets, match identities, campaign counts, comparable history, extension prefixes and aggregate results. Only the scoring layer sees reference answers. The optimizer sees outcomes from completed screens. It has no access to terrain labels or the protected answers when proposing settings.
