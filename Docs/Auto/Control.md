# Follow-up control

After the automated decision, the same 106 turns ran again with the original Max Plus Auto configuration, in the same order. This control used the development build of the Studio loop, just like the finalists. Selection was already complete. This check did not change the recorded score or the default.

| Run order | Correct | Original 14 | Total | Median | Median reported tok/s | Thermal readings |
|---|---:|---:|---:|---:|---:|---|
| Max Plus Auto · start | 96/106 | 14/14 | 221.60 s | 1.88 s | 40.9 (66 replies) | 95 nominal, 11 fair |
| Focus + Apex Greedy | 96/106 | 13/14 | 130.15 s | 1.00 s | 65.2 (55 replies) | 106 fair |
| Apex 32 + Apex | 95/106 | 14/14 | 130.04 s | 1.05 s | 57.8 (56 replies) | 106 fair |
| Max Plus Auto · end | 98/106 | 13/14 | 150.79 s | 1.23 s | 69.8 (64 replies) | 106 fair |

Max Plus Auto changed by +2 correct and -32.0% in total time between controls. Against the later control, the selected profile changed by -2 correct and -13.7% in total time. It answered sooner on 72/106 paired prompts.

Both rounds shared the default engine’s persistent cache. Each profile had a warm-up, and measurements omit model loading and the time spent moving between profiles. Thermal conditions, output length, sampling, prefix reuse, client build and run order can all affect results. The median rate excludes replies without engine speed readings. It is not a common workload across routes.

This is a sensitivity check on a repeated, non-blind test set. It cannot establish general model quality or separate the individual causes of every timing difference.

## What changed on the same questions

Max Plus Auto changed its result on eight questions between runs. It gained five and lost three. Both controls got 93 questions right and missed the same five. Neither finalist recovered any of those five. Each finalist also missed three questions that both controls got right.

| Profile | Faster than both controls | Missed despite both controls passing |
|---|---:|---|
| Focus + Apex Greedy | 71/106 | app-chance, knowledge19, logic19 |
| Apex 32 + Apex | 61/106 | knowledge09, knowledge01, knowledge14 |

All four runs missed the clock angle, ring movement, tree spacing, binary strings and required SymPy derivative items. These are useful cases for investigating failures separately from tuning. The saved grades do not distinguish an incorrect answer from a formatting or tool-selection error.

[Compare all four runs by question](Per-question.csv) · [Original comparison](Results.md) · [Second control data](Control.json)

## Checked decision

The new default rule requires a finalist to qualify against both controls. [Replaying all measurements](Checked.json) with that rule [retains Max Plus Auto](CheckedDecision.json). This combines the completed run with the independently measured repeat, preserving the original measurements and initial decision. The automatic closing-control step was added after the repeat. The 448 live measurements were not repeated a second time through that revised sequence.
