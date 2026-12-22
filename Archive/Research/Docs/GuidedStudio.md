# Verify an improvement on this Mac

For the current preference controls and replicated decisions, see [Studio 5 Auto Tune](Studio5.md). The steps below cover the earlier guided comparison.

Open **Model Studio** with **⌥⌘M** and select **Optimize**. You can keep chatting without running any tests. Measurements use the shared engine, so finish active calls, replies and web requests before starting.

| Action | What it does | What it can decide |
| --- | --- | --- |
| Check this Mac | One warm-up and up to four local replies, including a follow-up and a changed prefix | Suggest the next measurement. Missing cache counts remain unknown. |
| Test a chart | Generate a bar chart and correct one value in a follow-up | Check the chart type, labels and values on both turns. This does not test display pixels. |
| Compare with current | Measure a supported GGUF thread count or MLX-LM prefill step against the running profile and effort | Recommend a reversible change for the chosen goal on this machine. |
| Advanced → Autopilot | Run the existing broader search and optional Max Plus challenge | Only the protected challenge can establish a comparison with Max Plus. |
| Advanced → Optimizer Bench | Compare search algorithms on simulated problems | Evaluate planning strategies without making a hardware performance claim. |

## What happens during a guided comparison

1. Pick warm completion time or first answer text. The clock for first text excludes reasoning, whitespace and hidden chart prefixes. Select the minimum improvement, memory limit and optional absolute accuracy floor. Guided comparisons never edit weights.
2. In fresh processes, run eight screening questions on your current profile, each alternative, then your current profile again. With one alternative this is 24 replies. If you screen every value, the bound is 40 replies for GGUF and 32 for MLX-LM. Each process has a separate warm-up. The provider must report its actual setting. GGUF runs disable prefix reuse during the comparison.
3. The greater of your minimum improvement and the relative difference between the two screening controls determines the threshold. A timeout or more than 15% control drift prevents advancement. Only one qualifying alternative can reach the independent questions. No qualifying alternative saves 636 confirmation replies.
4. Measure the current profile, the selected alternative and the current profile again. Each answers 106 questions twice in different orders. The candidate must keep every previously correct answer on each pass against both controls, including the 14 original questions and required tool cases. A text-only model still records its tool misses. The result covers only supported capabilities.
5. Studio groups the two passes by question when resampling. Both lower gain bounds must clear the threshold. Both completion cost upper bounds must be nonpositive. Tool retries, empty replies and truncations must each stay flat or decrease. The 95th-percentile duration cannot grow more than 5%. A confidence interval here describes sensitivity to this question set in this session. It does not establish reproducibility across future sessions.
6. Studio restores the original selection. Inspect **Results** to see the decision, limits and individual lost answers. Stopping preserves completed screening blocks. Resume replays the exact plan and repeats all confirmation work. A changed model, route, hardware, workload or power condition can require a new run.

## Apply and recover

**Apply verified profile** checks the finished local record and live inputs, switches, verifies an ordinary reply and checks again. It records profile and effort together. **Revert** restores the prior selection. A pending switch is recovered on restart. If recovery fails, retry Revert once idle or select a known model in the Library. A manual switch or default-effort edit clears the previous verification. A recheck after a restart or condition change is deliberate.

The Mac keeps the conversation and authority for paired requests. The iPhone admits concurrent speech loads using local headroom and releases reservations only after the old load settles. A phone is optional. No pairing or microphone permission is required for Studio.

## Scope of the evidence

Guided comparisons retain campaign format 4. Earlier runs keep their replay rules. A local experiment can be exported for review with the existing `MaxPlusLab studio-rank` command. A file received from another machine cannot authorize deployment. Keep full exports private. Use the [agent summary preview](AgentGuide.md) for a smaller, redacted exchange.

The provider checks live in [Build](../Build), including the isolated provider, router, tokenization and allocator experiments. Run them only with the appropriate local test fixtures. See the [engineering guide](Engineering.md#follow-a-guided-comparison) for the code map. Opt-in [MLX prompt reuse](../../../Docs/MLXProvider.md#reuse-a-saved-chats-prompt) is confined to one saved chat and excluded from Studio measurements. Speculative depth controls remain unavailable. Existing per-turn MLX cleanup stays in place.
