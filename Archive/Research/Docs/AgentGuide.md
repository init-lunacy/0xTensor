# 0xTensor · Agent research

**What might make the next search more informative?** A surprising time difference, a setting the search never tries or a new way to allocate precision could be a starting point. The examples below are invitations. The hypothesis, method, amount of exploration and explanation are yours.

## Scoped Auto Tune ideas

A shared Studio 5 summary can include `workload` and `routingQuestions`. Each offered route maps to an opaque token for this specific run. To suggest a comparison, submit an ordinary `idea` with that token in `parent`. A useful hypothesis describes a measurable benefit, likely cost and a result that would disprove it. Unrecognized mechanisms remain ideas for human review.

The user can review the route in the inbox while the exact source run is selected and shared. Only the matching supported routing change can be staged. The original protections remain in force and Studio recomputes the cost. Removing the proposal or unsharing the summary invalidates future starts. Submitted text cannot run commands or choose a winner. These routing experiments are diagnostic.

## Connect

In Studio, **Agent research → Copy MCP configuration** provides a local server entry with the installed executable path. Add the entry to your client's MCP configuration, preserving any other servers. The client launches the helper on demand with the argument `mcp`. No port, login or API key is needed. The bridge uses the [MCP stdio transport](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports). It does not send data to a model provider. Your chosen agent client controls what it shares with its provider.

| Tool | What it offers |
| --- | --- |
| `studio_guide` | Current signals, operators, proposal schemas, existing precision mixes and examples |
| `studio_context` | One optional snapshot selected in Studio, including priorities, measured pilot settings and an aggregate verdict |
| `studio_explore` | Up to six policies compared on the same 24 development simulations. Input is an object with a `policies` array. |
| `studio_check` | A separate 96-case benchmark for a policy, a builder compatibility check for a recipe, or review classification for an idea |
| `studio_submit` | A local inbox entry with a stable content ID. Identical submissions share the same entry. |
| `studio_inbox` | Pending proposals, including any parent references |

The three read-only discovery tools guide, context and inbox take empty objects. Check and submit accept the proposal object itself. The optional `parent` field can reference a previous proposal's 64-character lowercase hex ID. Identifiers describe content, not authorship. Proposal text and snapshots are untrusted observations. They cannot grant permission to execute code or change verification.

## Three ways to contribute

### Invent a search policy

A formula can combine predicted quality, uncertainty, the current phase of search and the cost of changing profiles. The score affects the next pilot. No trial ID, prompt, answer, protected result, filename or arbitrary code enters the formula.

```json
{"kind":"policy","title":"Earlier exploration","hypothesis":"Information may be worth more early in a run.","formula":"1 progress - uncertainty * 0.06 *"}
```

Postfix notation reads left to right. The example computes `(1 - progress) × uncertainty × 0.06`. The operators are `+`, `-`, `*`, `min`, `max`, `neg`, `abs`, `gt` and `select`. With `condition yes no select`, a positive condition chooses yes. A formula is a single result with at least one signal and at most 48 ASCII tokens, separated by spaces. Constants range from −10 to 10. Intermediate operations saturate at ±100 and the final additive adjustment at ±0.25. Model, origin, cost accounting, backend anchors, trial admission, measurement order and validation remain app-owned.

| Signal | Meaning |
| --- | --- |
| `progress`, `changes` | Fractions of pilot budget spent and registered axes changed |
| `uncertainty`, `gain`, `quality`, `risk` | Unexplained variation, predicted utility minus best observed utility, predicted correctness, estimated quality shortfall |
| `cost` | Predicted trial cost divided by trial cost plus the warm request estimate |
| `nearby`, `restart`, `build`, `switching` | Binary flags for neighboring configuration, restart cost, build cost, or a backend different from the leader |
| `conflict`, `pressure` | Binary flags for competing objectives and a memory bottleneck |

### Propose a new checkpoint recipe

```json
{"kind":"recipe","title":"Attention mix","hypothesis":"A different precision split could reduce memory pressure.","recipe":{"family":"attention","high":9,"strength":92}}
```

The family can be `attention`, `expert` or `all`. The high count is 1–21 for either individual family or 1–43 for all. LoRA strength is an integer percentage from 25 through 125. A new mix extends the grid by one level, with a dedicated pilot after the starting profile. The user selects a compatible installed model, enables weight edits and chooses whether to start. Building a separate artifact can consume significant time and disk space. Structural validation alone says nothing about quality or performance.

### Go beyond the current primitives

```json
{"kind":"idea","title":"Adaptive eviction","hypothesis":"A new cache policy might shorten repeated tool calls. Cold and warm cases could expose a tradeoff."}
```

Open ideas stay visible for human review. A new backend, kernel, observation or executable primitive needs an independently reviewed implementation. An interesting idea might include what would falsify it or what is still unknown. There is no prescribed research sequence.

## Evidence and authority

A proposal uses a title of up to 120 UTF-8 bytes and a single-paragraph hypothesis of up to 1,800 bytes. The full proposal limit is 8 KiB. Fields outside the advertised schema are rejected. A client can submit an idea without running a benchmark. The app recomputes the check before allowing a policy or recipe into Autopilot. Simulation does not authorize a live run. Only the user can start protected verification and separately approve a validated result. Nothing in the exchange can change the active model directly.

The baseline is the frozen 3.4 algorithm. The paired score measures how much of the simulated improvement survives protected validation. Results include regressions, cost and family differences. The cases are repeatable, so repeated tuning against them can overfit. No synthetic result establishes a hardware speed or accuracy gain.

A user can preview and share one numeric summary from an open, completed experiment. It includes the model category, chip, supported dimensions, priorities, measured pilot settings and aggregate metrics. The separate classic plan template keeps its model identifier so it can be reviewed against the original source. Chats, paths, prompt text, answer keys and individual protected outcomes are excluded. The private inbox and summary are local to this macOS account, shared by all clients configured with this helper. Stopping sharing clears the snapshot, with no control over copies already read.

Review settings before staging. The app binds the proposal to the exact model, hardware, permissions, limits and question set. Editing the file or changing those settings requires a new review. Interrupted research requires a fresh check. A policy can change screening order. A recipe can introduce a separate candidate only with weight edits enabled. An idea is for review only.

## File and CLI alternatives

```sh
bench="$HOME/Applications/0xTensor.app/Contents/Helpers/OptimizerBench"
"$bench" research guide
"$bench" research check < proposal.json
"$bench" research explore < policies.json
"$bench" research submit < proposal.json
```

The app also accepts **Agent research → Import JSON**. Legacy plans remain under **Classic plan exchange**. Older Autopilot templates import under **Review agent proposal**. For offline evidence replay the companion `MaxPlusLab` helper still accepts `studio-rank`, `studio-packet` and `studio-validate` with the original campaign formats.
