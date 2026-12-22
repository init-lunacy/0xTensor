# Autopilot in Studio 3.5

[Documentation](../../../../Docs/README.md) · [Model Studio](../Studio.md) · [How the scheduler works](../Engineering.md#follow-a-live-autopilot-run)

Autopilot measures configurations on your Mac. Each **pilot** is one configuration tried on a small set of questions. A **finalist** is a candidate that survived screening and can enter the protected comparison.

<p align="center">
  <a href="../Media/priorities.jpg"><img src="../Media/priorities.jpg" alt="Choose scoring priorities in Optimize" width="375"></a>
  <a href="../Media/autopilot.jpg"><img src="../Media/autopilot.jpg" alt="Choose a starting configuration and pilot budget" width="375"></a>
</p>

## Set up a run

1. Connect power and finish any web requests. The Mac app and web client share the local engine. Close other Max Plus builds before measuring.
2. Press **⌥⌘M → Optimize → Goals**. Set your priorities for accuracy, completion time, first visible text, decode rate and memory. Giving decode rate a positive weight requires reported rates. Autopilot caps the allowed peak at 22 GiB.
3. Under **Autopilot → Configure**, choose a starting model and compatible engines. Leave **Strategy** on **Automatic** to try the default planner. Expand **Search dimensions** to change which settings it can test.
4. Pick a depth. The **Active settings** count shows how many configurations are possible. The pilot budget limits how many the app will try.
5. Review **Resource limits**. Disable **Allow separate weight and draft builds** to restrict testing to runtime changes. A time budget limits new pilots after the first two. Follow-up measurements and protected checks can extend past it.
6. Choose **Start Autopilot** and review the estimated work. Live runs can temporarily restart the shared service. Studio attempts to restore your previous profile when the run ends.

| Depth | Up to this many pilots | Finalists | When to use it |
| --- | ---: | ---: | --- |
| Quick | 4 | 1 | Check runtime settings with builds disabled |
| Balanced | 16 | 2 | Compare a small shortlist |
| Deep | 40 | 3 | Investigate more alternatives |
| Maximum | 128 | 3 | Spend the largest preset budget |
| Custom | 2–128 | 1–3 | Match an earlier experiment or set a specific budget |

**For a short first trial**, choose Quick and turn **Protected benchmark** off. Screening alone cannot produce a winner. **For a deployment decision**, keep protection on. A full Balanced run with a large enough search space can request up to **1,268 measured replies**, plus warm-ups. Use **Require … accuracy** to enforce the absolute floor from Goals in addition to the protected checks.

## What Studio can change

| Starting point | Available options |
| --- | --- |
| Installed Heretic Focus or Swift Imprint | Compatible Splash engines, routing, reasoning allowance, cache formats, verification and GPU share. With the original calibration inputs, Studio can also build separate projection and draft variants. |
| Other installed Swift variants | Compatible runtime controls. The projection workflow is specific to the known Focus and Imprint inputs. |
| Supported MLX folder | Select a matching DFlash2 draft. Splash checks model family, context and cache support. Imported weights stay fixed. |
| Single supported GGUF | Use the locally detected llama.cpp Metal runner for an 8K text configuration, or add a matching draft to try compatible Splash engines. Split files and adapter-only GGUFs are unsupported. |

Use trusted files and leave room for isolated copies, derived checkpoints and per-profile caches. Model declarations describe capabilities. Test vision, tool calling and rate reporting on the actual backend before relying on them.

## How selection works

**Screening.** The starting configuration and each pilot answer eight questions. The planner uses completed pilot measurements to choose new settings. Survivors answer two further rounds of six questions each. Every candidate in a round gets the same questions. A timed-out screen counts as a miss.

**Controlled comparison.** The Automatic planner may check the last contested slot with eight fresh questions per profile in both orders. This costs up to 32 additional replies. Choose **Always** to request a comparison even for a clear lead, or **Off** to skip it. Power and time limits still apply. A comparison against the starting profile is diagnostic. [See an M4 comparison](Studio34/Report.md#live-m4-audit).

**Protected validation.** Studio runs Max Plus before and after the search, then compares each finalist with both controls and the starting configuration. Each profile gets two passes of 106 separate questions. The second pass rotates the order. A candidate must preserve overall accuracy and pass the original 14-question and tool checks. It must also improve the weighted score and meet the timing and resource requirements. A tie on overall hits requires at least a 3% time saving. [Read the decision code](../../Sources/MaxPlus/Optimizer/Validation.swift).

## Read the result

Open **Autopilot → Experiments**. Expand a row to see what changed, the selection reason, setup time, peak memory and thermal readings. A diamond marks a pilot for which no other eligible pilot matched or improved every measured dimension while improving at least one.

A faster aggregate time can hide a lost answer or unstable controls. Inspect **Controlled comparison** for differences between orders and the interval around the estimate. **Use validated winner** requires confirmation. To return to the original settings, choose **Model & engine → Choose Max Plus defaults → Apply**.

## Repeat or resume

- **Repeat a run** with the same search seed and settings. Changing the seed changes the generated question bank. Turn off **Use compatible experiment history** to exclude earlier pilots.
- **Resume** reuses compatible, completed screening rows before a crossover. Both controls, any interrupted crossover and subsequent comparisons run fresh.
- **Export run** saves a replayable record. **Export agent brief** creates a smaller review packet. [Agent research](../AgentGuide.md) can share an optional summary separately.
- Campaigns live in `~/Library/Application Support/Heretic Max Plus/Studio35/Experiments.sqlite`. The planner can replay decisions from stored measurements. Fresh answers and timings can vary with the model and the Mac.

The protected suite measures text and required tool behavior. It cannot establish general intelligence, image quality, internet search quality or a global optimum. Studio records timing and memory, without measuring energy in joules.
