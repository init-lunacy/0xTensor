# Auto Tune on this Mac

Open **Model Studio → Optimize** with ⌥⌘M. Start with the original Max Plus profile or an active imported GGUF or MLX-LM model. Keep the machine plugged in, leave the engine idle and finish any temporary work before testing. Each block launches the local engine. There is no weight edit or automatic switch.

For **Max Plus**, Auto Tune holds the model, DFlash2 draft, effort and standard router fixed. Turn on **Explore all supported values** to compare seven alternatives drawn from automatic or all-row verification, INT8 or NVFP4 KV and 90% or 100% GPU share. The shorter screen tests all-row verification alone. The original Max Plus challenge stays available under **Advanced → Autopilot**. Previous optimizers and saved measurements remain available.

Each Splash block launches a fresh worker with a temporary 1 GiB disk cache. The ordinary Max Plus launcher and its persistent chat cache stay separate. Studio reads the live verification mode, GPU allocation, cache type, model identity and runtime build. It measures drafts, accepted tokens, decode batches, prompt tokens and prefix reuse across the entire reply, including calls after tools. A zero draft count has no acceptance rate. A reset, changed worker or unexpected extra request invalidates the block. GPU share records the configured limit. Actual utilization remains unmeasured.

## Choose an outcome

1. Choose **Faster replies**, **First text**, **Balanced**, **Accuracy** or **Lower launch peak**. Change the relative weights with sliders or number fields. Zero on every axis is invalid.
2. Expand **Limits**. The default permits no newly wrong answers. A two-point allowance permits two new misses per 106, on each pass against each reference. Original 14 and required tool successes remain protected. An absolute accuracy floor is separate.
3. Expand **Search**. Start with one setting or explore all supported values. For GGUF and MLX-LM, a second routing policy adds an isolated comparison and matched combinations. Auto Tune keeps model and reasoning effort fixed. Automatic time uses a finite reply schedule. A time cap reserves estimated confirmation work and can end the search early.
4. Review the count and confirm. The app checks pressure, temperature and ownership. **Stop** cancels measurements and initiates restoration. Closing a view does not cancel a run.
5. In **Results**, expand blocks and both control comparisons. A single measured gain needs **Repeat this comparison** on the same deployment before application. Review before changing the default. **Revert** restores the previous model and effort.

**Scope** covers warmed requests with empty history. Imported GGUF and MLX-LM comparisons disable prefix reuse. Splash can reuse matching prefixes within the block, and reports how many tokens it reused. Caching can change the ordering on follow-ups. This is a fixed public workload. A second order and a second session do not turn previously seen questions into independent evidence about future prompts.

## Read the numbers

Weights use fixed units. For a 2.0-second reply becoming 1.6 seconds, the completion contribution is +2 units. Two new misses without gains cost about 1.887 accuracy units. At 80% completion and 20% quality, this yields +1.223 units. Reversing the priorities yields −1.109. Loss protections still apply. A first-text reduction of 20% or a peak reduction of 10% is one unit. A weighted utility interval is computed by resampling whole question pairs, never one observation per pass.

| Status | Interpretation |
| --- | --- |
| Keep current | No setting cleared screening or a measured requirement failed. |
| Inconclusive | Check drift, missing observations, budget and uncertainty. Diagnostic preferences also stop here even when the point estimate looks attractive. |
| Measured gain | A finalist cleared both controls on this workload. Save a reference or repeat the run locally. |
| Verified improvement | Two matching eligible local decisions with successful restoration have the same winner. The app checks live conditions and ordinary operation again during an explicit switch. |

The replicated switch path requires the default minimum margin, zero new losses, zero slowdown and unchanged routing. Eligible priorities are pure completion, Balanced (40 completion, 20 first text, 40 quality), Completion and first text (50 each), and Accuracy with speed (20 completion, 80 quality). Earlier saved decisions retain their original eligibility. Other combinations support screening, ranking and diagnostic comparison. A 0% completion limit can leave a first-text gain inconclusive under noise. Energy and parallel capacity have no verified instrument on these serial providers. Peak memory includes initialization and warm-up. When memory has a positive weight, the new schedule runs control, finalist, finalist, control in fresh processes. It compares each finalist launch against both controls and checks drift in both pairs. This costs 848 confirmation replies. Two launch peaks per setting remain diagnostic. Previous records retain their three-block schedule.

**Cost** includes preflight, setup, warm-up, measured work, interruptions and recorded restoration. A terminated process may leave a reservation whose duration is unknown. Resume charges that reservation and repeats matching blocks in a new linked run. Cleanup is exempt from the measurement deadline. Failed restoration leaves an interrupted record. The app must regain the original reference before it can resume.

## Engineering map

| Question | Owner |
| --- | --- |
| What is eligible? | [TuneIntent](../Sources/MaxPlus/Optimizer/TuneIntent.swift) and [CampaignInputs](../Sources/MaxPlus/Workbench/CampaignInputs.swift) |
| What runs next? | [Campaign.next](../Sources/MaxPlus/Optimizer/Campaign.swift) and [TuneSearch](../Sources/MaxPlus/Optimizer/TuneSearch.swift) |
| What changed? | [TuneMeasurement](../Sources/MaxPlus/Optimizer/TuneMeasurement.swift) and [TuneDecision](../Sources/MaxPlus/Optimizer/TuneDecision.swift) |
| How are native counters checked? | [SplashStatus](../../../Sources/MaxPlus/Engine/SplashStatus.swift) and [SplashEvidence](../Sources/MaxPlus/Optimizer/SplashEvidence.swift) |
| Who owns effects and recovery? | [CampaignRunner](../Sources/MaxPlus/Workbench/CampaignRunner.swift), [KnowledgeStore](../Sources/MaxPlus/Workbench/KnowledgeStore.swift), [OptimizationLab](../Sources/MaxPlus/Lab/OptimizationLab.swift) |
| Who can propose or apply? | [TuneResearch](../Sources/MaxPlus/Optimizer/TuneResearch.swift), [StudioController](../Sources/MaxPlus/Workbench/StudioController.swift), [VerifiedSelectionSwitch](../../../Sources/MaxPlus/Engine/VerifiedSelectionSwitch.swift) |

V5 stores a typed intent. V4 retains its proof. Older versions use neither. The decision helper reads an exported campaign via `MaxPlusLab studio-rank`. Full exports contain private hardware and measurement details. A report from a file cannot authorize activation. Use [Agent research](AgentGuide.md) for a redacted exchange.

## Reproduce the checks

Run these from the package root, choosing fresh output directories. The calibration scripts compile isolated tools and preserve protocol, seed ranges, source digests, raw outcomes and summary. Each panel is evaluated separately.

```sh
swift test --disable-automatic-resolution -j 4
zsh Benchmarks/decision.zsh ../decisions
zsh Benchmarks/decision-calibrate.zsh ../calibration 128
zsh Benchmarks/decision-calibrate.zsh ../calibration-repeat panel2
```

The historical simulator's selected field scores the best finalist in a known world. The decision benchmark additionally scores the production report, explicitly separating rejection, invalid replay and oracle regret. Historical random bypasses the production scheduler and cannot produce a valid replay. See [objective calibration](../Benchmarks/Objectives/Holdout.md), the [physical Splash screen](../Benchmarks/Providers/splash.md) and the [provider checks](../Benchmarks/Providers/README.md) for the independent native screen and conversation fixtures. See [Engineering](Engineering.md) for the signed helper and historical replay checks.
