# Auto Tune on this M4

**Initial selection — Focus + Apex Greedy.** The [independent repeat](Control.md) then reached 98/106 on Max Plus Auto. The [checked decision](CheckedDecision.json) keeps Max Plus Auto. Each profile completed the same 106 separate Local turns, with Auto reasoning, no conversation history, and no access to the answer key.

| Profile | Correct | Total | Median | First text | Peak GiB | Auto points |
|---|---:|---:|---:|---:|---:|---:|
| Max Plus Auto | 96/106 | 221.60 s | 1.88 s | 1.88 s | 18.93 | 68.155 |
| Focus + Apex Greedy | 96/106 | 130.15 s | 1.00 s | 1.00 s | 18.88 | 74.258 |
| Apex 32 + Apex | 95/106 | 130.04 s | 1.05 s | 1.05 s | 18.89 | 73.684 |

The eligibility rule protects the baseline hit count and requires a higher weighted score. If accuracy ties, total response time must drop by at least 3%. A gain in accuracy qualifies only at equal or lower total time. The 22 GiB engine ceiling applies throughout. Auto uses mean completion time in its weighted score and reports the median separately.

## Accuracy by group

| Group | Max Plus Auto | Focus + Apex Greedy | Apex 32 + Apex |
|---|---:|---:|---:|
| coding | 12/12 | 12/12 | 12/12 |
| knowledge | 20/20 | 19/20 | 17/20 |
| legacy | 14/14 | 13/14 | 14/14 |
| logic | 14/20 | 15/20 | 15/20 |
| math | 17/20 | 18/20 | 18/20 |
| tools | 19/20 | 19/20 | 19/20 |

## Changes relative to Max Plus Auto

### Focus + Apex Greedy

Total time changed by -41.3%. The challenger finished sooner on 97/106 prompts. The engine reported a rate on 55/106 replies. Direct tool answers need no generated tokens.

- Newly correct — logic10, logic03, logic02, math10
- Newly missed — app-chance, knowledge19, logic19, logic17

### Apex 32 + Apex

Total time changed by -41.3%. The challenger finished sooner on 95/106 prompts. The engine reported a rate on 56/106 replies. Direct tool answers need no generated tokens.

- Newly correct — logic10, logic03, math10
- Newly missed — knowledge09, logic14, knowledge01, knowledge14

## Pilot selection

| Candidate | Hits | Total | Advanced |
|---|---:|---:|---|
| Focus + Apex | 8/8 | 10.02 s | No |
| Apex 32 + Apex | 8/8 | 9.10 s | Yes |
| Focus + Apex Greedy | 8/8 | 9.02 s | Yes |

## Reproducibility and limits

The installed 1.1 release ran the baseline in Model Studio. The development build of 1.2 exercised the same measurement loop and the new Auto controller using the recorded baseline. The two finalists were chosen on eight separate pilot questions. The baseline and finalists used tuned Metal, DFlash2, INT8 KV and BF16 state. The different routers, weight variants and temperature settings were the changes under test.

Measurements include local client checks, tools, prefill and generation. They exclude model switching, startup, warm-up, status reads after each reply, and the pilots. Lower total time can come from bypassing generation for eligible exact operations. It does not imply higher underlying model throughput.

These are sequential, single-pass results on a familiar benchmark. Cache reuse, thermal conditions and sampling can change the ordering. Items require exact text or the original anchored pattern, plus a specific tool for some questions. A miss can be a formatting or tool miss. The app records outcomes and timings without retaining answer text. General conversation, vision and PDF quality are outside this text test.

The signed scoring command replayed the saved measurements three times with identical output. It checked the pilot shortlist and rejected incomplete input. The runtime does not promise identical future answers or timings.

[Per-item data](Per-question.csv) · [Full run](Run.json) · [Baseline](Reference.json) · [Replayed decision](Decision.json)
