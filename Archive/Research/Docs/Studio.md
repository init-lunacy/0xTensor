# Model Studio

[Documentation](../../../Docs/README.md) · [Setup](../../../Docs/GettingStarted.md) · [Autopilot](Auto/Autopilot.md)

Open the studio from the sidebar, the model name, or ⌥⌘M. **Max Plus** is the tuned profile called **Heretic Focus** in older records. Its defaults are **M4 tuned**, **INT8** and **Auto** thinking. The native and web clients share one inference service. A model switch also affects any open web tabs. Finish any web turns first.

![Model and engine controls](Media/model.jpg)

## Autopilot

[Open the Autopilot walkthrough](Auto/Autopilot.md) to import a checkpoint, choose compatible engines, review the available search dimensions and run a protected comparison. Results are under **Autopilot → Experiments**. The original Auto Tune and manual optimizer remain available for reproducing past experiments.

## Automatic selection

Open [Auto Tune](Auto/Guide.md) for a baseline, pilot screening and independent full workload evaluations. [Discover](Auto/Discovery.md) generates new weight and runtime combinations from measured results. The settings below describe manual comparisons.

## Choose what to compare

**Optimize → Goals** sets hard eligibility limits independently from scoring. The defaults require a perfect score and an engine peak of at most 22 GiB. A weight of zero ignores that scoring dimension. The separate runtime memory budget remains 22 GiB. Only some replies report a generation rate. If decode rate matters, check the number of readings in Results.

**Candidates** enumerates every combination of the selected weights, Splash Metal builds, KV cache formats and thinking efforts. Both builds use DFlash2 and the Max Plus tool router. Model choices refer to installed variants of the Swift Qwen4 family. The stock selection runs the stock Metal runtime from Swift Local. Existing launchers keep their original settings. A nondefault profile has a separate cache under the backend's `.state/studio35` directory.

**Test set** summarizes all choices. Quick uses four of the 14 regression items. Regression repeats the original 14. Broader uses the 92 text items with fixed answers and optional tool requirements from the larger 120-item suite. The remaining 20 media items and eight generated-code items have different grading requirements. Combined uses the 106 fixed text prompts. An experiment supports one to three passes. Each candidate has a separate warm-up. Watch duration, memory and thermal conditions, and keep the web client idle.

![Metric priorities](Media/priorities.jpg)

## Run and review

Choose **Compare** and review the workload. Missing local weight recipes build first. Each benchmark uses a fresh local single-turn prompt with chat memory, interactive answer hints and online search omitted. Accuracy uses exact answers or the original regular expressions. The app measures request-to-completion time, first answer text, available decode rates and session high-water memory. Warm-up and loading are excluded from per-reply time. The engine cache and earlier session memory allocations can affect measurements. For deployment decisions, rerun a shortlist with several passes and a different question set.

The app returns to the preceding model and settings after a comparison. A complete result can recommend one eligible profile. **Use winner** changes the default after confirmation. Missing measurements for an opted-in throughput goal, a failed accuracy floor or excessive engine peak prevent selection. Partial or interrupted runs cannot win. If restoration fails, select **Model & engine → Choose Max Plus defaults → Apply**.

Results reopens the latest complete local run. **Show runs** opens the JSON records. These contain the plan, question IDs, health readings, outcomes and timings. They exclude user messages and generated text. See the [scoring implementation](../Sources/MaxPlus/Lab/Experiment.swift) and the [agent guide](AgentGuide.md) for the JSON exchange. Live scores can vary between repetitions even with the same configuration.

[See a rejected candidate in an earlier version](scores.png).

## Fit new weights

![The Weight editor builds a separate checkpoint](Media/weights.jpg)

**Weight editor** fits the 44 saved Heretic projections from BF16 source data with the saved importance estimates. The two precisions and two group sizes produce four possible separate checkpoints. Use **Build copy** to prepare one or **Add to comparison** to include it in an experiment. The app stops only its own idle engine, checks inputs and creates an APFS clone. Existing build verification checks saved hashes. Original model and adapter files stay intact. Protect the original `work/tune/raw` folder. It is a required input. See [calibration](Calibration.md) for full dependencies and numerical checks.

This editor supports the saved projection calibration workflow. It cannot train a new LoRA from a dataset, refit the speculative selector from missing activation captures, compile arbitrary Metal kernels, or adapt unrelated model architectures. The strength of this approach is that every accepted configuration corresponds to a supported, testable operation on this Mac.

## Other local options

- [Search](../../../Docs/Search.md) changes Web mode. Deep research uses Exa. Browser uses an isolated browser session.
- [Voice](../../../Docs/Voice.md) lives in Settings. Use the speaker under a reply to read aloud and the microphone beside the composer to dictate. Local server mode needs a running, compatible speech service.
- [Interactive answers](../../../Docs/Widgets.md) can be enabled in the composer or Settings. The model may supply native charts, controls and checklists. Controls operate locally and return no data to the model. Invalid payloads appear as code.
- [Presence](../../../Docs/Presence.md) explains optional menu bar and top-of-screen activity. Both are off by default. The overlay uses a native panel below the safe area.
