# Studio 3.5 · Agent research

**Keep 3.4 as the reference.** The agent bridge found a plausible search policy and the larger replication did not establish a gain. The policy remains an inactive example. Max Plus and the 3.4 installation have not changed.

![Native Agent research page with the example waiting for review](Inbox.png)

## Scope

The [agent guide](../../AgentGuide.md) describes the six local tools. A connected agent can invent a policy from bounded numeric expressions, propose a new precision allocation outside the stock grid or submit a text-only idea for a new primitive. New executable capabilities require reviewed source changes. Nothing from the inbox is executed as native code. Model measurements, protected validation and deployment remain separate, user-controlled actions.

Use **Agent research → Copy MCP configuration** to connect your chosen client. The bridge was exercised through a standalone [client](../../../Benchmarks/research_client.py). No external client configuration was edited. Optional context sharing was off during the study. A proposal alone cannot read a conversation, obtain a reference answer, select the user's machine budget or launch inference.

## Discovery study

The client compared [six policies](Development.json) in the same 24 development problems. It ranked them by retained improvement minus the reference score and one tenth of the percentage change in simulated cost. The [selected formula](Proposal.json) weights unexplained variation early and predicted gain later. It modifies candidate acquisition. The planner, scoring criteria, case selection, protections and evaluator remain under application control. No specific prompt, case label or expected answer enters the expression.

The [96-case check](Check.json) uses a separate seed set and the same 16-pilot cap for both methods. The independent [replication](Replication.jsonl) runs two budgets on further simulated instances with full replay checks. All numbers here measure the share of the available simulated optimization gain retained after protected selection. They do not measure response speed, answer accuracy or real hardware performance.

| Set | Cases | 3.4 | Policy | Better / worse / tied | Simulated time change |
| --- | ---: | ---: | ---: | ---: | ---: |
| Policy check | 96 | 77.46% | 79.43% | 21 / 12 / 63 | +0.52% |
| Replication, 16 pilots | 384 | 77.13% | 77.03% | 76 / 67 / 241 | +0.70% |
| Replication, 64 pilots | 96 | 87.09% | 86.17% | 12 / 9 / 75 | −1.33% |

The [replication audit](Analysis.json) found a 95% paired block interval of −2.36 to +2.04 percentage points for the 16-pilot change. The 64-pilot run has only four instance blocks, too few to quote an interval. The policy changed the visited settings in 451 of 480 cases. Changing the search trajectory alone is insufficient evidence of a useful optimization.

The [pending example](Example.json) has the same formula with a parent link and a revised title and hypothesis to make the failed replication visible. Its content ID therefore differs. The app's standard check always shows the fixed 96-case comparison. The larger replication is a separate diagnostic.

## Verification

- The [source manifest](Source34.sha) covers 582 files in the reference project, excluding build caches. The [installed manifest](Bundle34.sha) covers 30 bundle files. Both were rechecked. The ordinary planner reproduced 512 reference traces byte-for-byte and replayed saved control decisions.
- The original suite enumerated 92 Swift tests. The offline checks included protected replay, a previously unregistered projection mix, a disabled editing path, invalid signal programs, file substitution, repeated submissions and snapshot privacy.
- The local protocol client initialized the server, listed tools, compared policies, checked a recipe and an idea, rejected unauthorized fields and replayed the selected policy twice. Two identical submissions through the installed helper produced one inbox item. The native debug review recomputed the receipt, verified its identity and staged it in Autopilot with protected evaluation enabled. No agent model or external service was launched.
- The Apple Silicon app and bundled helpers were signed locally. Native preview and release comparison exports matched on 224 records. No live checkpoint was built or switched. No new full 106-question model run was performed.

## Reproduce

From a source checkout, build the standalone helper and use a temporary output directory. This takes longer than the [single check](../../../../../Docs/GettingStarted.md#run-a-simulation).

```zsh
zsh Benchmarks/build.zsh
out=$(mktemp -d)
python3 -B Benchmarks/research_client.py .build/OptimizerBench "$out"
zsh Benchmarks/replicate.zsh
.build/Replication < "$out/Proposal.json" > "$out/Replication.jsonl"
python3 -B Benchmarks/verify35.py "$out"
```

The full reference check additionally needs the preserved 3.4 sources and both installed apps.

Run `zsh Benchmarks/check35.zsh` on that installation. See [build 15 verification](../../Build15.md) for the current suite.
