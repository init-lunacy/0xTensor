# Auto Tune

Choose [Discover](Discovery.md) to build new candidates from measured results with all protections enabled. Use the earlier grids for fixed comparisons.

The earlier [protected Full grid run](FullGrid/Results.md) includes all 37 pilot configurations, both passes of each finalist and both Max Plus Auto controls. Version 1.2.1 loads the original Heretic LoRA using the trial’s rank-304 host. Studio checks the adapter files and host hashes and keeps the chosen Metal library separate for each profile.

Open **Model Studio → Auto Tune**. Start with **Focused** and choose **Auto Tune** again to confirm. Choose **View last Auto Tune results** to inspect the completed comparison. **Recent runs** in Results lets you reopen other local measurements.

![Auto Tune settings](Auto.png)

## How adaptive screening works

1. Studio measures the original Max Plus Auto on 106 separate text questions. It uses the verified local engine and excludes your conversations and private memory.
2. With adaptive screening enabled, every candidate answers eight new questions. These test conditional probability, bookkeeping, counting, code and reasoning. The next round uses 12 more questions. These 20 questions are independent of the final 106 and the earlier pilot. Only the question goes to the model. Studio grades the output and any required tool locally. A completed empty response counts as a miss with the full wait charged. A broken stream stops the comparison.
3. Studio keeps the leading third by hit count, with at least one extra profile beyond the requested finalists when available. Ties can extend the cut to 16 on the Full grid. It scores advancing candidates cumulatively on all 20 questions. Total quality comes first, with the weighted score and trial ID resolving ties. In each round with multiple places, the fastest profile within one hit of the leader can take the last place. Ineligible memory readings prevent advancement. Screening hits never count toward the full test.
4. Each finalist answers all 106 questions. A challenger needs at least the control’s hit count, at most its total time and better weighted utility. With equal accuracy, it needs a 3% time reduction. Turn on **Protect the original 14-question score** to enforce that subset separately. Turn on **Repeat** to use a second pass with a rotated order on each profile.
5. By default Studio remeasures Max Plus Auto. A challenger must qualify against both controls. Turn off **Recheck Max Plus after the finalists** only if you want a shorter run with a single reference.
6. The app restores the previous engine and displays its recommendation. **Use winner** requires confirmation. You can keep your current profile and inspect the per-question JSON via **Show runs** instead.

A focused run with three candidates, two finalists, one pass and the closing control measures up to 484 replies with adaptive screening or 448 with the old pilot. Full grid with 37 candidates, 3 finalists, two passes and both controls measures up to 1,548 replies. The estimate adjusts after the first cut. Loading, calibration and warm-up take extra time.

Keep web chats idle and the Mac on power during long runs. Critical thermal or memory pressure halts a run. An incomplete run cannot select a winner. When **Resume screening** appears, Studio can use completed screening rows from the saved plan, after checking the machine configuration, question hashes, recorded inventory, order and sample completeness. It measures both controls and all finalists again. Resume retains prior screening conditions, including timing effects. Start a new run for an uninterrupted comparison.

## Search choices

| Scope | Candidate generation |
|---|---|
| Focused | Focus with Apex routing, Apex 32 weights with Apex routing, and optionally Focus with temperature-zero Apex routing. |
| Wide | Adds targeted changes to routing, reasoning effort, stock Metal, NVFP4, M4, Imprint and available calibrated checkpoints. |
| Full grid | All available weight × Metal runtime × KV combinations using Apex, plus the optional greedy trial. Nine weights, two runtimes and two cache formats give up to 37 pilots. |
| [Discover](Discovery.md) | Eleven starting profiles, then 1–6 refinements based on pilot measurements. Both controls and two 106-question passes per finalist are required. |

For fixed grids, building missing checkpoints is optional. The weight editor fits 44 saved BF16 projections using recorded importance weights at 4 or 8 bits in groups of 32 or 64. Original files are preserved. Some rebuilt weights may match existing profiles. Neither the controller nor a pilot can guarantee a global optimum, and pilots can eliminate candidates that would perform better on a longer test.

## Which decisions repeat

The candidate list for a fixed inventory, test prompts, evaluation order, grading, shortlisting and selection can be replayed. The [signed helper](../AgentGuide.md) recomputes the shortlist and winner from the recorded evidence. It rejects incomplete or inconsistent reports. The automatic weighted score uses mean completion latency so longer waits count. The Optimize panel controls the pressure ceiling and five metric weights. Its absolute accuracy floor is optional for Auto Tune because the default compares against the measured control.

The model's answers, tool choices, generation speed, thermals, prefix reuse and memory pressure can vary. Greedy mode reduces sampling variability. It does not make the engine or computer deterministic. The test covers text, exact-format answers and selected tools. It does not rank open-ended writing, vision, voice or web research.

## Boundaries of the earlier tuning work

| Operation | Current coverage |
|---|---|
| Compare and rank installed profiles | Automated with the same local service and off-by-default profile replacement. |
| Engine and cache | Tuned or stock Splash Metal, INT8 or NVFP4, with DFlash2 and the 22 GiB runtime budget. |
| Routing | Original Max Plus, Apex restricted exact tool shortcuts and short factual routing, or Apex with temperature zero. Direct tool answers can finish without any model-generated tokens. |
| Weight work | Select existing checkpoints, runtime Heretic adapter and calibrated variants. Discover can also mix projection precision, vary LoRA strength and calibrate the saved draft selector. |
| New training | Fresh training data, arbitrary adapters, speculative selector retraining, kernel compilation and new reasoning policies remain separate development work. The historical selector training capture is absent. The agent exchange can propose and replay supported plans. It cannot install arbitrary code. |

[Full measurements](Results.md) · [Follow-up control](Control.md) · [Per-question comparison](Per-question.csv)


## Reading the M4 results

The first recorded comparison nominated Focus with Apex Greedy. A separate 106-question control then reached 98 correct, two more than the selected profile. Studio now includes this recheck by default. The [checked replay](Checked.json) pairs the original evidence with that real follow-up control. It is a replay of the same data, not an additional measured run. The [checked decision](CheckedDecision.json) keeps Max Plus Auto. The [first decision](Decision.json) remains available for comparison.

![Checked Studio results](Checked.png)
