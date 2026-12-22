# Decision benchmark

Run `zsh Benchmarks/decision.zsh <outside-repo-results> [frozen-source-root]`.
The script snapshots its source, builds a fresh `.build/decision-*` binary,
executes deterministic regressions, and runs the small descriptive smoke suite.
It refuses to replace existing result rows. No app, model, installation or
application switch is involved.

`<binary> decision <historical benchmark arguments>` opts into the new metrics.
Without `decision`, historical `selected`/`selectedID`, search scores and the
fatal historical oracle audit retain their original meaning. In decision mode,
the historical fields still describe the oracle-best finalist. The separate
`decision` object describes a JSON-roundtripped campaign's validated production
report. Disagreement is recorded instead of aborting.

The evaluator enumerates its simulated world and separately reports the best
feasible setting, best setting reached in this run, and actual recommendation.
The new finite-workload feasibility contract protects each previously correct
ID in both passes, the accuracy/memory limits and no completion slowdown. It
uses the historical fixed utility units. This contract is intentionally stricter
than the legacy aggregate-subset oracle; their scores must not be pooled.
Keeping a feasible baseline has zero incremental gain. Invalid replay or an
infeasible recommendation has no `actualGain`, is counted as a failure, and still
pays its actual measured cost. An infeasible baseline and no feasible setting
are explicit. Legacy nil-winner reports are labeled `abstain`, because that
report does not distinguish Keep from Inconclusive.

Metrics include discovery and selection losses, false approvals, missed gains,
wrong picks, abstentions, signed utility regression, lost correct answers,
completion slowdown, memory change, measured/inherited/confirmed coverage,
stage/setup/request costs, and time to a useful **final recommendation**.
Simulator discovery times remain historical fields. Inherited pilot rows have
separate coverage; costs from their earlier session are not invented. The
provided smoke suite uses cold history.

Historical `random` submits unscheduled proposals. Production replay rejects
that evidence; decision mode records the invalidity rather than attributing an
oracle's chosen finalist to Studio. It is not a supported deployable baseline.
The smoke suite matches pilot allowance; it reports differing all-in costs and
makes no equal-spend superiority claim.

`decision-test` executes independent expected decisions in a four-setting world:
a clear win, deliberately wrong finalist verdict, real thermal abstention,
invalid replay, no feasible setting and a false approval. It also reproduces the
historical memory/first-text and protected-ID-swap counterexamples and separately
checks that the new truth evaluator rejects identity swaps.

## Calibration

`zsh Benchmarks/decision-calibrate.zsh <outside-repo-results> [128|panel2] [source-root]`
builds a separate executable using the production v4/v5 pure campaign paths.
Both arms see the same baseline and provider alternative, input worlds and
external maximum of 660 replies, six launches and 3,600 seconds. Keep is a
zero-work baseline. Every measured row carries request trace and provider
receipts and is replayed after JSON persistence before report evaluation.

The original 128-world panel covers 0%, 2.9%, 3.1% and 10% effects in completion
and first text across deterministic, correlated-task and launch noise regimes.
`panel2` is a separate, unpooled panel: 512 new worlds per completion/effect/noise
stratum for equality and 10%, plus a separately labeled 64-world first-text
10% diagnostic per regime. Its scenario and stability seeds are disjoint from
the original panel. Protocol files are written before measurement. Lost-ID
cases test deterministic guards. Costs, screening elimination reasons and
production keep/inconclusive/approved outcomes are preserved.

The report provides exact one-sided Clopper-Pearson bounds and the declared
conservative Bonferroni `alpha = .05 / 24` bounds. Null approval upper bounds
must be <=5%; clear-10% detection lower bounds must be >=80%. These are
synthetic engineering checks, not device calibration. First-text v5 currently
withholds approval under its diagnostic-only production policy. The 1,000 vs
10,000-draw check varies scenario seeds; the production bootstrap seed remains
fixed. No badge or application authority follows from these results.
