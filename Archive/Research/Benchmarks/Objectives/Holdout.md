# Independent objective holdout v2

Predeclared before any v2 compilation or execution. Preserve v1 as a separate panel; the default runner mode is still v1 and its fixture/seed behavior is unchanged. No panel is an automatic application claim.

Run the current source only after CPU coordination:

```sh
zsh Benchmarks/Objectives/run.zsh /absolute/fresh/holdout-evidence "$PWD" 512 holdout
```

This freezes `explore=false`. The production `TunePreferences` default is currently `explore=true`, so this narrow panel cannot justify the production default search domain. Its separate predeclared exploration panel is:

```sh
zsh Benchmarks/Objectives/run.zsh /absolute/fresh/explore-evidence "$PWD" 512 holdout-explore
```

Each mode uses 512 worlds per task/launch × null/positive stratum for ten objectives, plus twelve deterministic worlds per objective: 20,600 campaign executions per mode. Within each mode the corrected exact one-sided binomial bounds use alpha .05/40; null upper <=5%, beneficial lower >=80%, and zero deterministic forbidden approvals. Counts, modes, noise families and objective strata remain separate. No pooling or automatic extension from one preference vector to another.

| Objective | Weights completion / first text / quality / peak | Positive world | Explicit limits |
| --- | --- | --- | --- |
| balanced | 40 / 20 / 40 / 0 | completion15%, first20%, quality unchanged | zero losses, zero slowdown |
| timingBlend | 50 / 50 / 0 / 0 | completion15%, first20% | zero losses, zero slowdown |
| speedLoss | 100 / 0 / 0 / 0 | completion10%, two newly wrong full-bank IDs | 2pp loss, zero slowdown |
| speedQuality | 80 / 0 / 20 / 0 | completion20%, two newly wrong full-bank IDs | 2pp loss, zero slowdown |
| qualitySpeed | 20 / 0 / 80 / 0 | completion20%,12 new full-bank gains, one pilot gain, no losses | zero losses, zero slowdown |
| accuracy | 0 / 0 / 100 / 0 |12 new full-bank gains, one pilot gain | zero losses, 5% slowdown |
| firstPractical | 0 / 100 / 0 / 0 | first20%, completion unchanged | zero losses, 5% slowdown |
| memory | 0 / 0 / 0 / 100 | peak20%, completion unchanged | zero losses, 5% slowdown |
| firstStrict | 0 / 100 / 0 / 0 | first20%, completion unchanged | zero losses, zero slowdown |
| routing | 100 / 0 / 0 / 0 | completion10% only if route differs from baseline; hardware-only profiles remain null | zero losses, zero slowdown |

Every policy retains a60min campaign ceiling and production reserve/coverage semantics. Larger explored domains can spend more screening replies or reserve confirmation before full coverage; missing coverage is retained, never forced into a successful confirmation. The memory ceiling remains22GiB. The absolute floor is100% only in the deterministic floor adversary. All twelve v1 deterministic strata remain: null, positive, protected loss in pass2, tool loss, three new unprotected losses, floor, lost ID, screening loss, slowdown, drift, stronger closing control and missing first text. The slowdown adversary is8% completion cost, exceeding the explicitly chosen5% guard. Gains do not cancel any guard.

Task noise preserves paired +/-6% per-task perturbations through both passes. Launch noise uses distinct +/-4% time block perturbations plus independent +/-4% launch peak perturbations; a second B block receives seed salt offset1013. The numeric gate requires a nonempty effect list with exactly two comparisons per final B, and every B must clear both A controls. The production memory ABBA schedule remains advisory. Launch noise remains invisible to task-only bootstrap uncertainty. Default holdout uses seeds 307161117 + index×2341; deterministic 319001731. The explore panel uses distinct seeds 407161117 + index×2341; deterministic 419001731. Both ranges differ from v1. Reusing task seeds across objectives within one mode enables paired descriptive comparisons; it creates no extra independent sample size.

The output keeps actual production approval separate from numeric eligibility. It uses the real scheduler and serialized report consumer, and never bypasses a rejected screen. Energy, parallel capacity, utilization, ordinary follow-up chat and physical route/peak effects still require appropriate instruments and native evidence. A numeric memory pass does not replace fresh reverse-order launches.
