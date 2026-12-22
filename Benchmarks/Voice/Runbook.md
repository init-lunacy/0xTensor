# Voice Lab 2 • Conversation tuning

The iPhone app replays measured Mac scores and runs the Swift search locally. The Mac runner is responsible for model inference. Installing Voice Lab does not install these benchmark models into 0xTensor or start a microphone. No candidate can replace the chat engine.

## Try it on iPhone

1. Open **Tune → Priorities**. Set relative weights for accuracy, response time, low compute and naturalness. Set the acceptable false alarm rate, interruption sensitivity and minimum pause. Expand the results by scrolling. Reset priorities to return to the reference run.
2. In **Voices**, compare the same line across all four anonymous choices. Change the script to check names, numbers and questions. Tap a speaker to play or stop. Rate all voices before revealing the names. Ratings and order are session-local. The model selection uses your ratings only after reveal.
3. In **Record**, tap Record and read at least three lines at your usual pace. Stop after each line and edit any incorrect reference text. The Apple vs Whisper comparison is optional. Return to **Tune** without backgrounding. Tap **Measure my pauses**, then choose whether to try the suggested wait.
4. Tap **Calibrate interruptions**. Record three acknowledgments and three ways you would interrupt. Wait a beat on either side of each phrase. The control proposes a minimum only if the measured durations separate within the tested range. It does not perform a live echo test.
5. **Copy benchmark summary** copies metrics only to the local clipboard for five minutes. Raw mic audio stays in memory and clears on background. The original transcription test remains available under Record.

## Evidence and limits

| Area | Input | Measured outcome |
|---|---|---|
| Turn end | 240 English human clips from one public test shard, 120 per class | Premature decisions, misses, decision delay and compute after the annotated boundary |
| Interruptions | 24 scripted phrases × 2 synthetic voices × 2 conditions, plus 12 noise cases | False stops, missed floor claims, conditional delay after a known onset |
| System 1 | 48 labelled text requests × 3 routers | Final route accuracy and compute. 16 requests held out per router |
| Speculation | The same requests at 40% and 70% of their word count | Wrong guesses, route changes and net local template encoding cost. No actions, authority or external calls |
| Speech | 4 common scripts, a setup render and two opposite-order passes per voice | Complete file render time, compute-to-duration ratio and blind user ratings |
| Contention | Optional local 8-prompt A/B/B/A crossover, including an order rotation | Exact reference + reply hash, decode speed, first visible text, total time and working set |
| Personalization | Voluntary mic recordings | Speech spans, estimated words/minute, within-phrase gap distribution and relative acknowledgment duration |

**Reading delay.** Each end-of-turn model scores the same clip with 160, 320, 480 and 640 ms of additional quiet. Each interrupt model has its native step. We timestamp predictions at the end of the available chunk. The latency statistic charges missed detections 1,200 ms and missed interruptions 1,000 ms. Timings include the deciding model call, exclude continuous audio processing before the annotated event and cannot be interpreted as speech-to-speech latency. The synthetic interruption set supplies speech onset and simulates residual playback and noise. It cannot establish real-world interruption quality.

**Ranking.** Confidence thresholds span 10–99% and timing candidates derive from measured ticks. Every model competes on the same development rows within its task. Order is frozen before validation. The first row is the training pick, even if it fails on held-out examples. A false-alarm budget and 30% miss ceiling take precedence over the relative weights. Routes must meet the error budget on both splits to qualify as advisory. Speculation additionally needs positive estimated net compute and no incorrect early guesses on either split. A blind voice ranking favors faster-than-real-time engines first. Adjusting preferences repeatedly makes the validation set exploratory. Use a fresh bank for shipping decisions.

**Reproducibility.** Replay is deterministic for fixed evidence, ratings and settings. Collection timing is hardware dependent. The scheduler uses measured probabilities, not a model leaderboard. Confidence intervals are diagnostic. Correlated synthetic samples reduce effective sample size. Model Studio and Voice Lab share paired median bands and upper loss-risk math in PairedStatistics.swift. Search domains and preferences are separate. Ties resolve by stable model and policy labels.

## Rebuild the Mac evidence

Use an Apple Silicon Mac with the macOS 26 SDK, Xcode, Python 3.13 and the Samantha voice installed. Run from the repository root. The initial prepare downloads pinned weights, a public speech shard, Swift benchmark assets and isolated Python packages. It uses several GB of disk. Run collection separately from other compute workloads.

```sh
zsh Benchmarks/Voice/run.zsh prepare
zsh Benchmarks/Voice/run.zsh collect
zsh Benchmarks/Voice/run.zsh contention
zsh Benchmarks/Voice/run.zsh verify
```

Only the optional contention command contacts 0xTensor. It requires a warm idle Max Plus already running locally, nominal thermal state, normal memory pressure and at least 512 MiB of host headroom above the existing reserve. If a check fails, the run stays blocked. The workload replays Pipecat microphone chunks alongside MiniLM routing and CPU Phonon generation. The current check covers this exact subset only. A pass requires complete matched outputs and paired bounds no worse than −3% decode and +5% first-text and total time. There is no automatic deployment even on pass. The bench never changes the memory budget, running model or app preferences.

The driver writes to `.build/voice2`. Inspect `results.txt` and the JSON files. Rebuild the VoiceLab scheme after collecting fresh evidence to put the new replay on iPhone. Only numerical traces and the 16 synthesized listening samples go in the Replay folder. The original Whisper comparison weights are still bundled separately. For a new adapter supply the same chronological score series in detectors.py, implement predict in routing.py or render in synthesis.py and register it in the corresponding collection entry point. The phone enumerates providers from the report. Use distinct model names and aligned episode IDs. The verifier checks split isolation and validates the resource pack before use.

## Sources

The public human clips are a subset of [Pipecat Smart Turn v3.2 test](https://huggingface.co/datasets/pipecat-ai/smart-turn-data-v3.2-test), CC BY 4.0, revision dfc17924. They are filtered, resampled where needed and scored locally. Human audio is excluded from the app. Accuracy on a model author's test distribution may favor that model.

Models and runtimes are pinned in [assets.json](assets.json). The detectors are [Pipecat Smart Turn](https://huggingface.co/pipecat-ai/smart-turn-v3), [Pipecat Backchannel Detector](https://huggingface.co/pipecat-ai/backchannel-detector) and [p99lab Turn-1 Mini v2](https://huggingface.co/p99lab/turn-1-mini). The classifiers use [MiniLM](https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2) and [SmolLM2](https://huggingface.co/HuggingFaceTB/SmolLM2-135M-Instruct). Synthetic samples use Apple Samantha, [Gradium Phonon 31M](https://huggingface.co/gradium/phonon-31m-en), [Kokoro ONNX](https://github.com/thewh1teagle/kokoro-onnx) and [Kyutai Pocket TTS without voice cloning](https://huggingface.co/kyutai/pocket-tts-without-voice-cloning). This personal development build is not a distribution of the benchmark engines. Review voice sample and model licenses before redistributing.
