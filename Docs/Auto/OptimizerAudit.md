# Optimizer audit · M4, 24 GiB

The experiment tested search decisions and tool use. It did not rank a model for deployment.

## Which changes helped

Two local passes covered the same 20 questions on Focus with tuned Metal, INT8 cache and Auto effort. The first pass ran Apex then Computation. The second ran Computation then Apex, rotating the question order by three positions. The service restarted between rows. Each row included a warm-up outside timing.

| Questions across two passes | Apex | Computation |
|---|---:|---:|
| 8 development questions | 9/16 in 86.49 s | 12/16 in 64.89 s |
| 12 separate screening questions | 22/24 in 69.69 s | 22/24 in 51.20 s |
| All measured replies | 31/40 in 156.17 s | 34/40 in 116.09 s |

Computation used 25.7% less response time in total. All three additional correct responses came from development questions. The other 12 questions showed faster responses and tied accuracy. These are two measurements of 20 unique prompts. The check ran on battery and development work overlapped parts of it. Cache state, power management and scheduling can affect timing. A larger independent comparison is needed before drawing conclusions about general accuracy or the total duration of an Auto Tune search.

[Measured rows](PolicyPairs.json) · [Reproduction script](../../Benchmarks/optimizer.py)

## What failed

- The prior mixed-weight trial changed precision and adapter strength together. It took 3.69 times as long for the same score despite much higher draft acceptance. The new search tests each coordinate separately and records the measured parent.
- In the [saved adaptive grid](Adaptive/RoundTwoCheckpoint.json), five of 296 first-round answers exceeded 30 seconds and all five were wrong. Cutting their elapsed times at 30 seconds would have avoided 521.21 of 2,281.73 seconds before cancellation overhead. This is a retrospective estimate. Future correct answers may also exceed the deadline.
- In a live cancellation test, a deliberately short 300 ms deadline interrupted a generation. The engine then answered all eight pilot prompts and scored 7/8. One miss involved failed tools, below the two-miss threshold for suggesting retry guidance. The diagnostic harness stopped at that point. The regular search proceeds to another proposal.
- Computation had ten failed tool attempts across 40 replies compared with nine on Apex. Both Computation passes missed the same two pilot questions after repeated tool errors. A first repair using a more specific retry message scored 6/8 in 33.4 seconds and 6/8 in 31.1 seconds against the recorded parent’s 6/8 in 32.5 seconds. It recovered neither miss.

## Testing the tool repair

The restricted worker rejected dictionary `.items()` iteration. Two diagnostic runs using only retry messages reproduced the problem and scored 6/8 and 5/8. The final implementation lowers that loop form to a bounded comprehension using the existing `.get()` operation in eligible model-generated calculations. The same worker still interprets the code. Explicit Python snippets and code fences skip the translation.

| Measured first-round pair | Correct | Response time | Walk-counting task |
|---|---:|---:|---|
| Computation reference | 12/16 | 64.89 s | 0/2 |
| Retry message only | 12/16 | 64.50 s | 0/2 |
| Retry message and dictionary translation | 13/16 | 73.44 s | 2/2 |

The translated version ran in 42.39 and 31.05 seconds. It improved one task on both attempts but added time overall, and both attempts still missed the constrained multiset count. These are repeated tests of eight development prompts using the previously recorded parent. They do not replace independent validation. Tool repair stays a conditional experiment with its own profile key. No default was changed.

[Repair measurements](RepairTrials.json) include the initial retries, diagnostic runs and final compatibility trials. The protected 106-question benchmark was excluded from this optimizer audit.

## Escalation

Two completed, comparable, fresh Discovery searches with the original Max Plus winner and three consecutive unproductive refinements each triggered a review recommendation in 1.5. Version 2.0 points to [Autopilot](Autopilot.md) for broader exploration. A single comparison, a timeout and a resumed checkpoint do not establish a ceiling. The recommendation is local. See the [decision rules](Discovery.md) and [diagnostic command](../AgentGuide.md).
