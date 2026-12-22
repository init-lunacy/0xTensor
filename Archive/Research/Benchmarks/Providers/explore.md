# Grouped Splash exploration

Use this development benchmark for a change that affects only the request after a successful short Python result. The normal Max Plus request is the reference. The second policy restores low reasoning with a 640-token thinking budget and a 16,384-token output cap. This comparison measures the whole policy. Keep ordinary Studio comparisons, the 106 suite and certification on [fresh workers](splash.md).

## Run from the project root

Use trusted local runtime and model directories. Supply an array of synthetic cases with unique public identifiers. The grader strips surrounding whitespace and outer Markdown stars, checks the expected string, and optionally requires a successful calculation. Include both eligible requests and unaffected controls.

```json
[
  {"id":"product","prompt":"Use Python to multiply 12 by 13. Return only the integer.","expected":"156","tool":true},
  {"id":"word","prompt":"Return only the second label in RED BLUE GOLD.","expected":"BLUE","tool":false}
]
```

```sh
python3 -B Benchmarks/Providers/explore_test.py
python3 -B Benchmarks/Providers/explore.py \
  --core '../Heretic Max Plus' \
  --model '../Heretic Focus/models/Heretic-Focus' \
  --model '../Heretic M4/models/Heretic-M4' \
  --draft '../Swift Local/models/Qwen4-35B-A3B-DFlash2' \
  --fixture /path/to/cases.json --evidence /path/to/new-folder
```

The command prints the plan. Add `--run` for hardware. Repeat with `--fresh` and a different folder to measure separate launches. Use AC or explicitly select `--battery` for a battery-only diagnostic at 60% or higher. Keep Low Power Mode off. The runner checks for released production weights, normal starting pressure and safe temperatures. It permits warning pressure during a diagnostic and stops on critical pressure, production activity or engine errors. Ten minutes maximum with cleanup always allowed. It never quits the app or releases its weights.

## Interpretation

* Each model gets two launches. The second pass reverses model, policy and task order. The grouped path holds the model, engine, draft, KV, GPU and verifier fixed within a launch. It gives each policy a new cache salt on every request belonging to that block, including token counts and follow-up calls. The same warm-up must succeed with zero reused tokens. Predictor state, allocator state and thermals can carry over. A separate process remains necessary for confirmation.
* Each run uses private scratch storage, nonpersistent cache, ephemeral loopback and a new evidence directory. It imports the router in an isolated, single-client child. Only use synthetic data. The structured samples omit questions, answers, code and tool output. Keep raw engine logs private.
* A complete `summary.json` accounts for every turn and checks identities, sequence and request counts. Inspect exposures and failures before comparing speed. `initial`, `recovery` and `after_success` are model-call durations. `rejected_call_seconds` overlaps those calls. `tool_seconds` measures the worker or calculator separately. A malformed argument rejected before execution increments `unmeasured_attempts`. Engine prefill and decode clocks overlap model-call time. Do not sum the two views or equate recovery time with removable work. Draft and batch counts are proxies only. No verifier-specific clock is inferred.
* Native Auto Tune also displays per-block setup, prompt processing, decoding, acceptance and reuse under **Splash measurements**. Replies with tool failures are labeled with their whole duration. Missing clocks on older engines or records remain unavailable. The timing fields do not participate in scoring or selection.

No grouped evidence can enter a Studio campaign or qualify a profile for use.
