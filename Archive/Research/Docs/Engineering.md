# 0xTensor engineering guide

The Mac application is a SwiftUI executable with AppKit integration. The native and web clients share the local router on port 8863. It owns reasoning policy, tool calls and access to the inference engine on port 8864. Send chat requests through the router.

## Start here

[Studio 5 execution and calibration](Studio5.md#engineering-map) · [Native provider checks](../Benchmarks/Providers/README.md)

[Build and verify](#building-locally) · [Follow a chat](#follow-a-request) · [Service lifetime](#service-lifetime-and-trust) · [Research protocol](AgentGuide.md)

The Mac app owns interaction and engine access. The optimizer chooses the next job from a recorded campaign. The same Swift source runs in the app and both local helpers. Each has a different entry point and different permissions.

| To change | Start here | Boundary to keep |
| --- | --- | --- |
| Native styling and controls | [Interface guide](../../../Docs/Interface.md) → [Gallery](../../../Sources/MaxPlus/Gallery) | Resolve theme choices per scene. Keep gallery data and actions isolated. |
| iPhone pairing and recovery | [PhoneHost](../../../Sources/MaxPlus/Continuity/PhoneHost.swift) → [PhoneLink](../../../Sources/MaxPlus/Continuity/PhoneLink.swift) → [Companion](../../../iPhone/Companion.swift) | Only the Mac approves a new credential. A lost receipt leads to a lookup. Never retry a send automatically. |
| Work placement | [VoicePlacement](../../../Sources/MaxPlus/Voice/VoicePlacement.swift) → [LiveHost](../../../Sources/MaxPlus/Voice/LiveHost.swift) | Max Plus stays on the Mac. Route individual speech jobs within the selected permissions and device limits. |
| Model discovery | [ModelBrowser](../../../Sources/MaxPlus/Models/ModelBrowser.swift) → [ModelDiscovery](../../../Sources/MaxPlus/Models/ModelDiscovery.swift) → [HubClient](../../../Sources/MaxPlus/Hub/HubClient.swift) | Requests identify a specific publisher and revision. The hardware fit check is a planning estimate. |
| Installation and switching | [ModelCatalog](../../../Sources/MaxPlus/Models/ModelCatalog.swift) → [ModelImport](../../../Sources/MaxPlus/Models/ModelImport.swift) → [Backends](../../../Sources/MaxPlus/Engine/Backends.swift) | Downloads resume separately from import. Activate a default baseline only after a local probe. Optimized profiles retain the protected gate. |
| Activity and completion | [PresenceCenter](../../../Sources/MaxPlus/Presence/PresenceCenter.swift) → [System integration](../../../Docs/Presence.md) | Send operation IDs, state and progress only. |
| App updates | [Updates](../../../Sources/MaxPlus/Updates/Updates.swift) → [Distribution](../../../Docs/Distribution.md) | A trusted key enables Sparkle. Model files have an independent lifecycle. |
| First launch | [FirstRun](../../../Sources/MaxPlus/Setup/FirstRun.swift) → [LocalSetup](../../../Sources/MaxPlus/Setup/LocalSetup.swift) → [Bootstrap](../../../Build/Distribution/Bootstrap.zsh) | The UI owns selection, cancellation and startup. The signed bundle supplies Python and pins both engine archives. |
| Model installation | [Downloads](../../../Build/Distribution/Downloads.py) → [Install](../../../Build/Distribution/Install.py) → [RuntimeIntegrity](../../../Sources/MaxPlus/Engine/RuntimeIntegrity.swift) | Resume by digest, assemble profiles with APFS clones, check the edited shards and publish atomically. Managed and external installations have distinct service manifests. |
| Local tools and web chat | [Service](../../../Service/app/server.py) | Only the portable build ships this copy. Configured builds continue to use their original service. |
| Chat, attachments or memory | [Workspace](../../../Sources/MaxPlus/Application/Workspace.swift) → [ChatContext](../../../Sources/MaxPlus/Chat/ChatContext.swift) → [Transport](../../../Sources/MaxPlus/Engine/Transport.swift) | The workspace owns the active turn and ordered saves. Only saved local chats with memory enabled can use recall. |
| Network policy | [PrivateHTTP](../../../Sources/MaxPlus/Engine/PrivateHTTP.swift), [SearchBridge](../../../Sources/MaxPlus/Search/SearchBridge.swift), [LocalSpeechClient](../../../Sources/MaxPlus/Voice/LocalSpeechClient.swift) | Every service has a separate session. Redirects, cookies and credential storage are disabled. Only local destinations bypass proxies. |
| Studio navigation and review | [ModelStudio](../Sources/MaxPlus/Studio/ModelStudio.swift) → [StudioView](../Sources/MaxPlus/Workbench/StudioView.swift) → [CampaignSetup](../Sources/MaxPlus/Workbench/CampaignSetup.swift) or [StudioResults](../Sources/MaxPlus/Workbench/StudioResults.swift) | Model and engine selections stay staged through confirmation. |
| New engine or setting | [Backends](../../../Sources/MaxPlus/Engine/Backends.swift) → [ParameterSpace](../Sources/MaxPlus/Optimizer/ParameterSpace.swift) → [Domain](../Sources/MaxPlus/Optimizer/Domain.swift) | Admission, stable trial identity, launch arguments and echoed controls must agree. [ModelImport](../../../Sources/MaxPlus/Models/ModelImport.swift) only imports data. |
| Agent tools | [ResearchAPI](../Benchmarks/Optimizer/ResearchAPI.swift) → [ResearchProposal](../Sources/MaxPlus/Optimizer/ResearchProposal.swift) → [ResearchController](../Sources/MaxPlus/Workbench/ResearchController.swift) | The inbox grants no execution rights. Only the signed helper can issue a local check in the app. |
| Simulator and comparisons | [OptimizerHelper](../Sources/MaxPlus/Workbench/OptimizerHelper.swift) → [Simulator](../Benchmarks/Optimizer/Simulator.swift) → [BenchmarkResult](../Sources/MaxPlus/Workbench/BenchmarkResult.swift) | This path never opens a model or contributes simulated observations to live history. |
| Manual comparisons and classic Auto Tune | [OptimizationLab](../Sources/MaxPlus/Lab/OptimizationLab.swift) → [AutoTune](../Sources/MaxPlus/Lab/AutoTune.swift) → [MeasurementArchive](../Sources/MaxPlus/Lab/MeasurementArchive.swift) | These use versioned JSON files. Autopilot stores complete campaigns and indexed history in SQLite. |

### Why keep the current device link?

The app already uses Network.framework for local discovery and authenticated transport. [AppleConnect](https://github.com/saagarjha/AppleConnect) wraps similar Bonjour and TLS-PSK plumbing. The app would still own the invitation lifecycle, session lock, device permissions, delivery receipts and speech routing. Reconsider the wrapper if it removes a demonstrated transport problem and passes the existing [recovery fixture](../../../Docs/Continuity.md#background-recovery-test).

[Mira](https://github.com/mabaeyens/mira-apps) is a useful example of a paired chat app. [Infer Ring](https://github.com/N1k1tung/infer-ring) distributes a model across devices to fit larger weights. That would make the phone part of the inference path. Keeping speech tasks independent lets Mac chat continue when the phone leaves. These are architectural comparisons. No third-party benchmark was run.

### Follow a guided comparison

[Optimize](GuidedStudio.md) opens [GuidedStudio](../Sources/MaxPlus/Studio/GuidedStudio.swift). The short [diagnostic](../Sources/MaxPlus/Workbench/MacDiagnostic.swift) and [chart check](../Sources/MaxPlus/Workbench/AssistantCheck.swift) use ordinary chat and never grant permission to switch.

1. [ProfileProof](../Sources/MaxPlus/Optimizer/ProfileProof.swift) freezes the current trial, eligible alternatives and objective. Campaign format 4 uses the existing scheduler and [runner](../Sources/MaxPlus/Workbench/CampaignRunner.swift). Only screen results select the finalist.
2. [TrialEvaluation](../Sources/MaxPlus/Lab/TrialEvaluation.swift) measures fresh processes. An observation requests routing telemetry without a seed or policy override. Confirm the actual setting through the host independently of router telemetry.
3. [ProofResult](../Sources/MaxPlus/Optimizer/ProofResult.swift) compares each question with both controls. Keep a question's repeated passes together. Replay, the local results page and the CLI use the same verdict.
4. [KnowledgeStore](../Sources/MaxPlus/Workbench/KnowledgeStore.swift) seals a completed local record. [VerifiedSelectionSwitch](../../../Sources/MaxPlus/Engine/VerifiedSelectionSwitch.swift) records a pending selection, verifies ordinary chat and revalidates the exact record before committing. Restore the previous selection if a check fails or a switch was interrupted.

The opt-in scripts in Build use isolated fixtures. Run [provider controls](../../../Build/test_provider_controls.py) for settings, [the router screen](../Build/test_provider_screen.py) for a short integration check, [tokenization](../../../Build/test_mlx_tokenization.py) with `--snapshot` for independent MLX branches, and [the allocator experiment](../../../Build/test_mlx_memory_experiment.py) for cleanup behavior. No fixture output authorizes activation.

### Follow a live Autopilot run

1. [StudioController.start](../Sources/MaxPlus/Workbench/StudioController.swift) snapshots the options and scoring goals. [OptimizationLab.perform](../Sources/MaxPlus/Lab/OptimizationLab.swift) reserves the engine and restores its previous state on exit.
2. [CampaignInputs](../Sources/MaxPlus/Workbench/CampaignInputs.swift) verifies hardware and question banks. [CampaignRunner](../Sources/MaxPlus/Workbench/CampaignRunner.swift) creates a fresh campaign, owns the build cache and publishes each checkpoint after [KnowledgeStore](../Sources/MaxPlus/Workbench/KnowledgeStore.swift) saves it.
3. [Campaign.next](../Sources/MaxPlus/Optimizer/Campaign.swift) selects the replay version. Read [Orchestrator.next](../Sources/MaxPlus/Optimizer/Orchestrator.swift) top to bottom for the current stage order. [TrialSchedule](../Sources/MaxPlus/Optimizer/TrialSchedule.swift) owns cohort sizes, the reply estimate, pass counts and the rotation used to pair answers.
4. [TrialEvaluation](../Sources/MaxPlus/Lab/TrialEvaluation.swift) warms the selected profile and returns samples together with their setup timing. On resume, only completed screens before the first crossover can be reused. Controls and interrupted comparisons run fresh.
5. [Validation](../Sources/MaxPlus/Optimizer/Validation.swift) replays the evidence and compares finalists with both Max Plus controls and the starting model. Applying a reviewed winner requires another hardware check and user confirmation.

The sections below explain the versions that produced historical records. Preserve their replay rules when adding new behavior. The [standalone source list](../Build/optimizer-sources.zsh) is shared by the app's helpers and current benchmark scripts. Keep app lifecycle, SwiftUI and live measurement code outside that list.

## Studio 3.5 research layer

The ordinary planner is the sealed 3.4 algorithm. Optional research data lives in `StudioOptions`. A nil proposal preserves the old encoding and planner paths. A full proposal is part of the campaign identity, scoring replay and compatible-history filter. Replaying an old campaign does not depend on the inbox. Switching models detaches a staged proposal.

- `Optimizer/ResearchProposal.swift` owns the version-one data contract and the bounded expression evaluator. A policy can change candidate acquisition inside `FactorSearch`. A novel precision recipe appends one level in `ParameterSpace`. Both surrogate models use the campaign-specific mix list. After the origin the orchestrator tests that recipe separately. Open ideas stay inert. New typed interventions need structural validation, a deterministic placement in the scheduler, a replay test, a local check and a visible review surface.
- `Optimizer/ResearchExchange.swift` defines the private per-account exchange. Only lowercase hex content IDs resolve to proposal filenames. Submissions use exclusive atomic renames, reads check type, ownership, length, links and digest, and the review flow checks identity again at staging. Hashes identify content. They do not authenticate an author. The same local account can read the inbox and any shared snapshot. Existing OS file access granted to an external client lies outside this bridge.
- `Benchmarks/Optimizer/ResearchAPI.swift` is the common registry for CLI and MCP tool discovery. `ResearchTransport` implements the line-framed local transport. `ResearchBench` pairs each policy with frozen 3.4 and audits each run with the production promotion logic. The signed helper has no tool for model control, deployment or live evaluation. The scorer cannot change endpoints, case budgets, random seeds or the protected gate. No effect is attributed to a recipe until a real build and protected comparison.
- `Workbench/OptimizerHelper.swift` owns the verifier subprocess. `Workbench/ResearchController.swift` binds the in-memory receipt to the selected ID. The SwiftUI view can stage only a locally rechecked proposal. Only the normal user confirmation path starts a run or applies a winner. Only an explicitly shared, replaceable summary crosses back into the research exchange.
- The [research guide](AgentGuide.md) covers inputs and connection options. The [verification record](Auto/Studio35/Report.md) links the independent client, test results, replication and frozen manifests.

## Studio 3.4 controlled comparisons

Automatic campaigns use `SearchRevision.controlled` or `.controlledGuarded`. Earlier revisions never enter the new stage. `StudioOptions.bankDesign` adds eight disjoint verification items to the hashed pool. The planner seals the pair before reading comparison results. `Crossover` uses only pilot and elimination rows for admission. It can change a single contested slot. `Racing` and `QuestionDesign` keep the extra measurements separate from ordinary rounds. No comparison can promote a deployment.

The four `Stage.crossover` jobs have ordered block numbers and their own screen IDs. The live evaluator uses a shared generation seed within each pair and a second seed in reversed order. `Campaign.validate` regenerates the job sequence. On resume, rerun the complete crossover and downstream stages as a unit. `PairedEstimate` groups both orders by question. `StudyReview` and the native evidence panel expose signed differences, uncertainty and the intervention details. The separate app bundle, database, vault, import root and runtime state preserve 3.3.

The [3.4 study](Auto/Studio34/Report.md) records held-out trials, a local experiment and commands. `Benchmarks/verify34.py` checks prompt alignment, original search trajectories, slot changes, uncertainty and measured totals independently.

## Studio 3.3 measurement and search

Studio 3.3 plans use `SearchRevision.observed` or `.observedGuarded`. The optional `extendedControls` flag separates backend capability expansion from equal-domain comparisons. Studio 3.3 uses a separate bundle identifier, vault, history, imported-model root and engine cache. Only one version should own the inference service at a time.

- `ParameterSpace` supplies cardinalities and backend-specific settings. `Domain` filters inactive combinations. Deployment validation and the launchers enforce backend restrictions. Reasoning allowance travels with each request. A KV format or physical microbatch change requires a restart.
- `ProbeFactory` builds seeded problems and reference answers. `QuestionDesign` chooses round membership from previous screens. A bank fingerprint, a frozen ordered question list and a full prefix replay protect each campaign. Changing the generator requires a new revision or preserved generator for old replays.
- `Experience` imports compatible pilots only. A one-byte mask records correctness on the most recent complete eight-item pilot for each matching profile. `RepeatEvidence` discounts apparent disagreements on unstable items. A new prompt receives no such discount. No protected outcomes enter the selector.
- `Observation` pairs identical prompt orders. Robust timing adjustments are confined to discovery. The user-facing first text and router-level first engine content remain distinct. Missing counters stay missing. A forwarded budget counts what the router sent, including tool follow-ups. The service might consume less.
- `Campaign.screeningLimit` and the controller use the same cutoff for every profile within a stage. Protected validation has no screening deadline. A timeout is censored, cannot promote a profile and must pass replay validation.
- `Benchmarks/Optimizer/InformationStudy.swift` tests question choice separately from positional scheduler simulations. `Benchmarks/verify33.py` audits digests and paired results. See the [3.3 report](Auto/Studio33/Report.md) for commands and limitations.

## Studio 3.2 optimizer

Studio 3.2 plans use `SearchRevision.adaptive` or `.guarded`. The two earlier 3.1 paths and the absent revision (3.0) retain their own replay semantics. The current planner takes the 3.1 path at a pilot cap of eight or less. `ProposalPolicy` scores observed tradeoffs, `FactorModel` shares evidence across related edits, and `Racing` handles diversity and changing prompt difficulty. `Orchestrator` replays each prefix when validating a campaign. Continuing a completed stage never adds new pilots. `StudyReview` stops checking a pair after its second difference.

Use [the optimizer report](Auto/Studio32/Report.md) and `Benchmarks/studio32.zsh` for the current evaluation. The simulator, information-limit construction and archive comparison are separate from the production proposal code. The panel uses the same signed helper as the command line. Existing sessions retain their original planner. Historical benchmark results below refer to the earlier builds.

## Studio 3.1 search and benchmark

New Autopilot plans use `StudioOptions.current`. The optional planner revision participates in the replay fingerprint. A missing revision preserves the 3.0 search path. `Orchestrator` owns stage transitions. `SearchRevision` selects the strategy, `FactorModel` estimates quality and utility from completed pilots, and `Racing` ranks frozen cohorts before grouping compatible resident profiles. The protected decision stays in `Validation`.

The offline benchmark links the same optimizer sources into a signed helper. `BenchmarkController` reads its bounded, paired records and keeps simulations separate from live search history. `Benchmarks/Optimizer/Landscape.swift` owns test cases and the exhaustive reference. `Simulator.swift` delivers only requested measurements to the scheduler. Add a new test family to its partition, update the case counts and keep the original partition order stable. Use [the benchmark report](Auto/Studio31/Report.md) to reproduce the sweeps, compare trace hashes and verify the independent 3.0 build.

## Studio 3 control flow

`StudioController.start` snapshots the intent and owns effects. `Campaign.next` selects the scheduler by version. Keep version 2 replay frozen for the independent desktop baseline. The pure Swift files under `Optimizer` also compile into MaxPlusLab. Use `swift test --disable-automatic-resolution` with `MAXPLUS_DISCOVERY_ROOT` set to the local Heretic Max Plus directory. Use the bundled runtime Python for `-B -m unittest Build.test_adapter Build.test_finite Build.test_discovery Build.test_studio_import Build.test_studio3`.

| Concern | Extension point and contract |
| --- | --- |
| Discovery | `ModelInventory` reads model declarations. `StudioHardware` verifies code manifests, hardware and power. `BackendAdapter` owns executable availability and typed translation. Model files are data only. |
| Interventions | Register a typed axis and values in `ParameterSpace`, declare its activation and cost in `Domain`, verify launch or request translation. Count and proposal admission share the same condition. Preserve old mixed-radix coordinates. |
| Measurement | `experiment.py` records per-request work across tool cycles. `Transport` decodes a final measurements event. `OptimizationLab` records setup and request timing independently. No prompt or generated text goes into study rows. |
| Evaluation | Add stateless per-row evaluators to `EvidenceChecks`. Keep mandatory execution and promotion gates separate. `Validation` owns cross-control decisions. |
| Mathematics | `ResponseModel` learns matched sensitivities and uses categorical and numerical kernels. The two outputs share a Cholesky factor. Predictions are search heuristics. |
| Scheduling | `Orchestrator` owns transitions, stop checks and cuts. `SearchRound` scores feasible interventions from the first-round data. Register competing rules in `Strategies`. Sort candidates and quantize acquisition scores before tie breaks. |
| Execution | `Profile.resident` ignores only per-request overrides. An owned compatible engine can serve different request policies. Verify the echoed controls on warm-up and live responses. The deployed service gets its own launch defaults. |
| Knowledge | `KnowledgeStore` commits the campaign snapshot and measurements atomically. `Experience` reindexes compatible trials by full identity. Repeated measurements supply medians, worst peak and utility variance. |
| Adaptation | `StrategyScore` combines utility improvement relative to the starting pilot, cost, success rate and an exploration term. `StudyReview` reports time and matched observations. |
| Convergence | `Orchestrator.untested` blocks premature claims. `StudyReview` computes single-run eligibility. Only the app can compare fresh runs and enable the handoff signal. `AgentExchange` validates allowlisted proposals. |

Use `--verify-auto --studio-check --portfolio` on a debug bundle with both service ports idle. Add `--request-pair` for two adaptive budget settings on one resident engine. The paired run checks the 1,536-token cap where applicable. Use `Benchmarks/studio3.py` with the helper path and two full screen exports for a matched budget comparison. The [verification record](Auto/Studio3/Guide.md) links actual rows and limitations.

## Autopilot in 2.0

Trace a run from `Studio/ModelStudio.swift` into `Workbench/StudioView.swift` and `StudioController.swift`. The controller coordinates the existing exclusive lab session, import, hardware preflight, calibration and restoration. The files in `Optimizer/` are shared with the read-only CLI. Keep the scheduler independent of UI, SQLite and process control.

- Implement `BackendAdapter` in `Backends.swift` and register a typed `StudioBackend`. Specify admissible sources, dimensions, defaults, validation and launch arguments. Extend `Resources/Managed.zsh` and pin dependencies in `Build/metadata.py`. Preserve the existing launcher contract. Test streaming, status, cancellation, memory and process cleanup.
- Define each dimension in `StudioAxis`. Check the default at index zero and uniqueness of trial IDs. `ParameterSpace` allocates separate mixed-radix ranges per backend. Treat range order, feature order, proposals, evidence and tie breaks as versioned data. Introduce a new campaign version for incompatible changes and retain the previous replay implementation.
- Add strategies to `Portfolio`. Only first-stage observations may guide proposals. `Campaign.next` drives live execution, recovery and validation. Do not give a strategy access to final outcomes. `Validation.swift` owns the paired decision and review conditions.
- `StudioHardware` scopes the experiment. `KnowledgeStore` publishes results and pilot observations in one SQLite transaction. The app records completed rows, skips unfinished runs as priors and seals completed IDs. `AgentExchange` only accepts a bounded, typed proposal.
- Run Swift tests, Python adapter, discovery, finite and import tests, and the local GGUF bridge fixture. Debug bundles support `--verify-auto --studio-check --portfolio`, an imported check with `STUDIO_IMPORT_ID` and `--verify-auto --studio-check`, and `--verify-auto --studio-artifact` for a registered mixed checkpoint and draft. These checks require the local runtime, idle ports and the relevant assets. See [verification evidence](Auto/Studio2/Verification.md).

## Discovery in 1.5

Version 2 uses `FeedbackSearch` for matched settings, tool repair and single-coordinate refinement. The original strategy order is frozen for historical reports. Add new independent axes through `FeedbackSearch.Axis` and keep proposal ordering versioned. `PilotDeadline` bounds the first round. Transport cancellation shuts down only its own task. `BuiltArtifacts` remembers completed builds within one search. `SearchReview` derives parent comparisons and a cross-run agent review signal. The UI and CLI consume the same analysis.

Run `--verify-auto --audit-discovery` on a debug bundle to exercise the two routing options in both orders. Add `--repair` to test deadline recovery followed by a pilot and conditional tool-repair proposals. The optional debug variable `STUDIO_REPAIR_PARENT` takes one recorded eight-probe Computation row for reproducing the proposal. These audits cannot pick a winner. Run `Benchmarks/optimizer.py` using the bundled Python to summarize the recorded comparison.

## Discovery in 1.4

Follow a run from `Studio/AutoView.swift` through `AutoOptions.protected` and `OptimizationLab.race`. The controller owns the service lifecycle, measurements and checkpoints. `Discovery.next` receives first-round rows. `AdaptiveScreen` decides who advances. `AutoSelection.winner` compares the held-out results. `DiscoveryLedger` and the signed CLI replay the same proposal code.

- To extend the proposal set, add a typed strategy in `Lab/Discovery.swift` and register it in the ordered list. Return bounded values and a reason. Keep the existing order for historical replay and introduce a new search version for changed rules. No strategy receives a command runner or user chat history.
- `DiscoveryRecipe.swift` owns allowed values, output identities, argument encoding and launch checks. `ModelBuilder.swift` runs the isolated builder. `Build/Discovery.py` implements projection and selector arithmetic. `Build/Calibrate.py` supplies the fitter, integrity checks and atomic publication. Preserve old artifact names for unchanged recipes and version any numerical change.
- Extend `Tests/MaxPlusTests/DiscoveryTests.swift` for proposals, validation and recovery. Add numerical and isolation tests to `Build/test_discovery.py`. The debug-only `--verify-auto --smoke-discovery` exercises a real parent and child and reloads the control. It never produces an eligible benchmark. `--verify-auto --discover` runs a complete protected comparison with one finalist.

## Module boundaries in 1.1

- `Studio/ModelStudio.swift` presents one native navigation surface. Changes to model and engine are staged until Apply. `Engine/Profile.swift` maps closed choices to trusted installation locations. `Resources/Managed.zsh` runs nondefault configurations with the original Max Plus server and isolated caches. The original headless launcher is still the default.
- `Lab/Experiment.swift` owns typed plans, fixed-suite grading, deterministic ranking and replay validation. `OptimizationLab.swift` serializes switches, calibration and measurements, restores the original engine and commits local records. `Build/Calibrate.py` owns numerical work in an isolated process. `Build/MaxPlusLab.swift` is a signed, read-only stdin/stdout adapter for agents. The helper reuses the same scoring source.
- `Search/` resolves explicit provider choices, fetches permitted snippets, and constructs evidence. `Voice/` isolates capture, playback and pressure handling. `Widgets/` owns a versioned value schema, parser and native previews. `Presence/` receives generic status changes and draws the bloom and optional panel.
- The user-facing guide links [Studio](Studio.md), [weight calibration](Calibration.md), [agent exchange](AgentGuide.md) and [verification](Verification.md).

## Follow a request

1. `Application/MaxPlusApp.swift` owns one workspace across the main window, app commands, settings and optional menu bar item. `Home.swift` presents the primary chat, sheets, locked state and recovery actions.
2. `Chat/Input.swift` uses NSTextView for marked text, selection and undo. The composer emits a draft. `Application/Workspace.swift` snapshots the current intent and owns conversation transitions on the main actor. A request belongs to one chat ID and one turn ID. Late deltas cannot overwrite a retry.
3. `Engine/Transport.swift` builds requests from completed turns and the current question. It excludes prior hidden thinking. Attachments are retrieved by ID. URLSession consumes server-sent events incrementally and presents snapshots at roughly 75 ms intervals, with immediate tool activity. Only a terminal frame commits a completed answer.
4. `Chat/Timeline.swift` renders messages, evidence, timing, actions and follow-scroll state. `Chat/MarkdownAnswer.swift` uses MarkdownUI 2.4.1 and swift-cmark 0.9.0. A JavaScriptCore actor supplies tokens from the existing Highlight.js asset for completed code blocks. Code is passed as a string argument. Plain text is the fallback. NetworkImage is a transitive package, and remote Markdown image loads are disabled.
5. `Conversations/Models.swift` defines the versioned library and memory policy. `Conversations/Vault.swift` serializes reads and writes, encrypts blobs and the index separately with CryptoKit AES-GCM and binds ciphertext to filenames. Writes commit referenced blobs before replacing the index and collecting removed attachments. Saves are ordered, and quit waits for pending writes. On reopening, incomplete turns become stopped. Temporary threads are filtered before saving.
6. `Preferences/Preferences.swift` owns the settings, curated memory, and engine status views. `Components/` provides shared controls, appearance, file actions, previews and the menu bar item.

## Service lifetime and trust

| Step | Owner | Contract |
| --- | --- | --- |
| Verify files | [RuntimeIntegrity](../../../Sources/MaxPlus/Engine/RuntimeIntegrity.swift) | Use the managed service manifest for Local and Core. Studio fingerprints the same manifest. Verify stock components when selected. |
| Select and launch | [EngineLaunch](../../../Sources/MaxPlus/Engine/EngineLaunch.swift) → [Guardian](../../../Resources/Guardian.zsh) → [Managed](../../../Resources/Managed.zsh) | The default profile uses the headless launcher. Each other profile produces a typed adapter argument list. Test the actual shell boundary when adding a backend. |
| Admit a connection | [Listener](../../../Sources/MaxPlus/Engine/Listener.swift) | Bind the router to 8863 and the selected runtime to 8864. Check loopback, process owner, working directory and the binary for each role. |
| Exchange a turn | [Transport](../../../Sources/MaxPlus/Engine/Transport.swift) → [Evidence](../Sources/MaxPlus/Optimizer/Evidence.swift) | Commit only terminal streams. Measured Studio turns must confirm the requested policy before the evaluator accepts them. |
| Switch or repair | [Engine](../../../Sources/MaxPlus/Engine/Engine.swift) → [LocalSetup](../../../Sources/MaxPlus/Setup/LocalSetup.swift) | Drain owned idle engines and wait for both sockets. After a failed repair, recheck files before attempting to restore the previous profile. |

`Engine/Engine.swift` checks the build-time manifest, reuses a verified running server or launches the packaged guardian from the backend directory with fixed arguments. The guardian runs the original launcher with `--headless` and watches its parent. Stop, quit or loss of the parent asks the owned launcher to clean up. Disconnect leaves independently launched processes alone. The existing engine enforces the 64K context, 22 GiB memory budget, INT8 KV, BF16 state, DFlash2, persistent cache and ten-minute idle release.

`Engine/Listener.swift` checks listener addresses, ownership, working directories and Python binaries before sending chat requests. Startup also checks the page title and model ID. The native transport uses literal loopback URLs and ephemeral sessions with redirects disabled. Engine lifecycle events use the `local.heretic.MaxPlus` log subsystem. Diagnostics omit prompts, answers and paths.

The app has a local ad hoc signature and hardened runtime. It is unsandboxed to manage the existing process tree. It has no Developer ID notarization. The audio-input entitlement permits asking the user for microphone access. The app requires explicit consent for dictation. The manifest covers selected launcher, runtime and app files. It does not attest every shared library, model weight, browser asset or running process. The two HTTP ports have no per-client authentication. Keep them on loopback. These checks do not isolate the engine from a malicious local user or process.

The Mac app stores the library key under the Keychain service `local.heretic.MaxPlus.Studio35.archive`. Auto-lock is optional and uses device-owner authentication. Locking covers the UI, and the loaded library can remain in memory. Keychain access depends on local signing identity and the user's Keychain. Rebuilding can trigger a new access prompt. Preserve the original key and archive. Review legitimate changes before approving access.

Online tools can contact Exa and destination sites. The native client omits notes and recall for those turns. The local service plans retrieval from the latest question. Replies can still use conversation history on the Mac. Memory filters reduce accidental capture of sensitive text but cannot identify every secret. The shared engine has a separate persistent cache of up to 6 GiB in `Heretic Max Plus/.state/prefix`. The native vault does not encrypt or erase that cache.

## Building locally

For a fresh checkout, start with [Getting started](../../../Docs/GettingStarted.md). The commands below target the full reference installation. The last command additionally requires the 3.4 project and app.

Use Xcode with the macOS 26 SDK, Swift 6.2 or newer, Python 3 and the macOS developer tools. From the package root run

```sh
export MAXPLUS_DISCOVERY_ROOT="$(cd '../Heretic Max Plus' && pwd -P)"
swift test --disable-automatic-resolution -j 5
"$MAXPLUS_DISCOVERY_ROOT/runtime/python/bin/python3" -B -m unittest Build.test_adapter Build.test_finite Build.test_discovery Build.test_studio_import Build.test_studio3
zsh Build/bundle.zsh release
zsh Benchmarks/check35.zsh "$PWD/.build/release-bundle/0xTensor.app"
```

The last command checks the **newly built bundle** against the frozen 3.4 source and app, the original controller decision and the 3.5 proposal and replication evidence. Without an argument it checks the installed copy. The three opt-in tests for a live model and public sites are separate from the offline suite. Debug Autopilot audits using `--verify-auto` use a temporary experiment database.

Keep `Package.resolved` under version control. The bundle script uses those locked revisions. It generates the app icon from `Build/Artwork.swift` and the shared `Components/BloomPlate.swift` when needed, includes licenses, sets the backend location in Info.plist, and writes SHA-256 hashes to Backend.json before signing. Default backend location is the sibling folder `../Heretic Max Plus`. Set `MAX_PLUS_HOME` to an absolute path when building for a relocated installation. Verify the engine and supporting folders first. The generated bundle is machine-specific.

Quit the old copy before updating. Keep a backup of the existing app and encrypted library. Place the reviewed release bundle in `~/Applications/0xTensor.app` and update any shortcuts that point to the old name. Opening a bare SwiftPM executable skips required bundle resources.

## Verification

Offline tests use disposable archives and a supervised fixture. Live tests are opt-in. Start the trusted service first, leave its single generation slot free and run each command separately.

```sh
export MAXPLUS_SERVICE="$(cd '../Heretic Max Plus' && pwd -P)"
MAXPLUS_LIVE=1 swift test -j 4 --filter liveService
MAXPLUS_PUBLIC_TOOLS=1 swift test -j 4 --filter publicToolRoundTrips
```

The second test contacts public websites via Brave and Exa. It uses fixed example.org questions and checks tool events and citations. It does not measure factual accuracy. Availability and rate limits depend on external services.

To capture fixture screenshots, quit any running Mac copy and use

```sh
Build/bundle.zsh debug
mkdir -p .build/shots
MAXPLUS_SHOTS="$PWD/.build/shots" ".build/debug-bundle/0xTensor.app/Contents/MacOS/MaxPlus" --preview
```

The preview driver exists in debug builds only. Its Studio screenshots may display the latest local run summary. The debug-only --exercise-lab flag executes real fixed test prompts with the ports empty. Adding --build-copy creates a local 4-bit, group-32 model copy. Neither flag is included in release builds. Release checks should also include a real conversation, a reply after idle release, cancellation and retry, a second launch and a check of engine ownership. Test managed cold start when neither port is occupied. Confirm clean shutdown with ⌘Q. Avoid stopping a user-owned server for this test.

[Build 15 verification](Build15.md) · [Earlier releases](Verification.md)

## Repeating the client comparison

With the default service idle and ready, run `Benchmarks/compare.zsh regression` and `Benchmarks/compare.zsh sustained` separately. Both use a temporary WKWebView store and the production Swift transport. The regression command regenerates the comparison report and raw records in Docs. The sustained command writes `.build/sustained.jsonl` and regenerates the sustained report and records in Docs. Keep previous benchmark records if you want to compare runs.

## Automatic selection in 1.2

The Auto Tune view snapshots its settings in OptimizationLab. AutoSelection performs ordered, bounded candidate generation and selection. Experiment records the exact shortlist in a separate internal field. The agent validator rejects this field on external plan input. The same ranked evidence can be replayed through the signed helper. The pilot and full-suite hashes are recorded separately. The original 1.1 profiles, cache keys and manual plans remain compatible.

Resources/Routing contains the local Apex policy and existing restricted exact-computation shortcuts. Managed.zsh starts it from the verified Max Plus working directory with isolated Python. The original local tools and web assets remain shared. The optional greedy policy changes temperature for model calls. The default Max Plus path still starts its original launcher. Every nondefault router receives a separate cache key.

The development-only AutoCheck entry exercises this same controller with a recent measured reference after checking suite hash, host, plan, prompt order and age. A production Auto Tune always measures a fresh control. The first [verification record](Auto/Results.md) and the [second control](Auto/Control.md) document the difference. The controller saves complete candidate rows. A failed or interrupted stage does not produce a winner.
