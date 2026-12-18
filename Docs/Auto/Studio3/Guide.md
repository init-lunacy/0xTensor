# Model Studio 3.0 · Autopilot

Launch **Max Plus Studio 3** from the Desktop. Press **⌥⌘M → Autopilot**. The original **Max Plus** shortcut still opens 2.0. Both builds share the engine ports and local installations. Quit the other app and finish active web turns before benchmarking. Use the same power mode, let the machine cool and avoid concurrent work for comparable timings.

![Configure on the M4](Configure.png)

## First run

1. Choose the model and compatible engines. Imports use local copies. A supported MLX folder needs a matching DFlash2 draft. The installed llama.cpp Metal bridge accepts a single supported text GGUF with an 8K context. Imported weights stay fixed. Projection recipes require the original Focus or Imprint calibration inputs. Vision declared means the configuration advertises a vision component. Verify image quality separately.
2. In **Optimize**, set the priorities for quality, completion time, time to first visible text, peak memory and reported token rate. The optional accuracy floor in Autopilot adds a separate eligibility condition. A positive throughput weight requires reported rates. The engine allocation limit stays at 22 GiB.
3. Choose depth and leave strategy on **Automatic**. Quick starts with four pilots, one finalist and builds disabled. Balanced allows 16 pilots and two finalists. Deep allows 40 and three. Maximum allows 128 and three. Custom exposes both counts. Each is a per-run budget. The optional time limit applies to new pilots after a minimum of two. Follow-up questions and protected checks can extend past that limit.
4. Leave **Protected benchmark** on for a decision. Turn it off for a short screen that can never change the model. Start Autopilot. Each completed row is saved. A resumed experiment can reuse complete screening rows while repeating all protected measurements. Studio restores the previous profile when the experiment ends.
5. Open **Experiments**. Expand rows to see the reason for a proposal, setup phases, observed bottleneck and checks. Experiment cost separates preparation from replies. The tool failure time includes the entire affected reply. A first pilot gain is provisional. A validated result requires the closing control and explicit approval before activation.

![Measured screening history](Experiments.png)

## What changes the next experiment

The registry removes unavailable combinations before ranking. In the original Focus grid, Computation and Repair had no additional behavior with fixed reasoning. Eliminating those combinations reduces the original 179,200 coordinates to 107,520. Adding a concise budget on supported Auto requests brings the active count to 143,360 with all controls enabled. This is a count of potential settings. The pilot budget determines how many are actually measured.

Each round can compare targeted changes, coordinate refinements, Bayesian predictions, recombination, coverage and Pareto exploration. A request can reuse an owned engine when the only changes are routing, effort or the adaptive budget. A different runtime or cache format requires a reload. New projection or draft builds are costed separately. The planner uses observed setup costs, matched changes, repeated measurements and strategy results per unit of time. Its estimates are heuristics. Scores and intervals describe the current workload.

Compatible history comes from up to 64 recent completed records with a matching model fingerprint. It is matched again by device, software, power, suites and source. Settings are reconstructed and checked for exact trial identity even after dimensions change. Interrupted, resumed and thermally or power-unstable sessions supply no priors. The app can re-score previous pilots against changed priorities. Outcomes from the final 106 never train the proposal model.

Studio uses three screening rounds of 8, 6 and 6 questions. The shortlist for each round uses only evidence available up through that round. A timer on the first eight records a 30-second timeout as a miss. Stable operation, eligible measurements, multiple strategies, engine anchors and isolated comparisons for every active dimension are required for an automatic plateau stop. A fresh seed or different method can challenge a plateau. The app can suggest a human-reviewed [agent handoff](../../AgentGuide.md) after two comparable, fresh, stable protected searches with recurring limitations and no winner. No remote agent starts automatically. This signal cannot prove a global optimum.

## Promotion safeguards

Max Plus Auto runs at opening and closing. The starting configuration and each surviving challenger get the same two passes of 106 with the second order rotated. Each challenger must preserve per-pass overall hits, per-pass original 14 hits and hits on 20 required-tool items against all three references. The time, utility, memory and paired bootstrap gates remain in force. A tie on aggregate accuracy requires at least 3% lower total time. The upper 95% paired time endpoint must be at most zero. Power changes, serious thermal state or control time drift over 15% veto promotion. The reference is the original Max Plus launcher, independently of your selected chat profile.

## Measured on this Mac

Apple M4 with 10 CPU cores, 10 GPU cores and 32 GiB unified memory. The following screening runs were on AC power with nominal thermal readings. Each used Focus, Automatic, seed 42, two Splash builds, routing and cache precision, four pilots, one finalist and 50 replies. These were separate runs, with different selected profiles and cache histories. Setup includes loading, warm-up and preparation. Reported totals sum setup and measured requests. They exclude preflight, orchestration between rows and restoring the previous service.

| Measured quantity | [2.0](../Studio2/PortfolioRun.json) | [3.0](FocusRun.json) |
| --- | ---: | ---: |
| Preparation | 180.71 s | 106.14 s |
| Measured replies | 196.82 s | 192.68 s |
| Total | 377.53 s | 298.83 s |
| Leader, 20 questions | 16/20 | 18/20 |
| Leader time, 20 questions | 57.89 s | 59.98 s |

The new search used 78.70 seconds less recorded time, a 20.85% reduction. Most savings came from setup. The leading profile took 2.10 seconds longer on its 20 questions. Studio 3 detected tool errors, tried Repair and Computation without reloading, measured stock Splash, then advanced the two strongest pilots. Its first provisional gain was recorded after 105.63 seconds. The original ranking bug in 2.0 is preserved only in legacy replay. See the [3.0 decision](FocusDecision.json) and [comparison](Comparison.json).

The [adaptive budget experiment](BudgetRun.json) recorded 28 additional replies. Standard Auto got 4/8 in 63.99 seconds. Concise got 5/8 in 51.06 seconds with seven failed tool calls versus six. Three of the eight prompts had their planned reasoning limit reduced from 3,072 to 1,536. One question accounted for more than the net time saved. The concise profile alone continued to 16/20. This single-order check cannot establish a general gain. See the [decision](BudgetDecision.json).

These live development runs are preserved for replay. Runtime fingerprints and inventory checks can exclude earlier development runs from suggestions after repackaging. The full protected decision path was exercised with synthetic data. No new real 106-question comparison, image benchmark, web benchmark, power-in-joules measurement or production GGUF quality evaluation was performed. There is no new approved winner.

## Verification

67 Swift tests passed, including regression replay, negative controls, hard gates, independent plateau evidence and SQLite history transfer. Three opt-in service and public internet tests were skipped. All 18 Python tests passed. A standalone zero-weight GGUF smoke test checked the local Metal bridge, memory accounting, streaming and shutdown. The 24 Focus files and DFlash2 weights passed SHA-256 checks. The original 2.0 source manifest, installed backend manifests, adaptive checkpoint and saved decisions also matched. See the [engineering guide](../../Engineering.md) for reproduction commands and extension points.
