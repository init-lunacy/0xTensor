# 0xTensor · Buy versus build research

[Product scope](../../../../Docs/ProductScope.md) · [Current provider support](../../../../Docs/EngineProviders.md) · [Voice](../../../../Docs/Voice.md) · [Continuity](../../../../Docs/Continuity.md)

**Goal** · Decide which existing code to keep, which upstream projects can remove maintenance, and what must remain ours. This is the investigation plan. The initial shortlist reflects a source and documentation review. It does not certify integrations or authorize implementation.

## Start with the cheapest decisive evidence

| Pass | Question | Exit |
| --- | --- | --- |
| 0 · Current build | Where does a real two-way turn first fail? Which everyday features depend on Studio? | A reproducible failure or a specific missing observation, plus a removal map. No framework decision based on an unlocalized bug. |
| 1 · Product blockers | Can the existing voice path be repaired? Can one app manage all three installed engines and gated downloads safely? | Decide what to keep before investigating replacements. Test phone background eligibility on paper here, ahead of any offloading design. |
| 2 · Focused comparisons | Would a dependency replace enough code to pay for its integration? | One recommendation per gap with a source trace and the smallest test that could change the answer. Eliminate weak options without installing them. |
| 3 · Proof if warranted | Does the preferred alternative actually work on our hardware? | After a build decision, use a disposable proof for the single unresolved dependency. Reject or defer when a cheaper solution works. No production migration in this round. |

Review the most relevant project first in each category. Start with a **30-minute reading budget per decision**, not a quota for every repository. Extend only for a concrete contradiction that affects the decision. Reuse previous evidence when its version and workload match. Do not rerun broad optimizer grids, train models, buy services, provision accounts or install apps during research.

## Findings from the initial read-only review

These findings describe the development working tree. They establish dependencies and risks. No removal, microphone test or device update has occurred.

| Finding | Consequence for the decision |
| --- | --- |
| The four Studio-related folders contain 85 Swift files across Optimizer (39), Workbench (20), Lab (15) and Studio (11). [Import](../../../../Sources/MaxPlus/Models/ModelImport.swift), [switch recovery](../../../../Sources/MaxPlus/Engine/VerifiedSelectionSwitch.swift) and [voice preferences](../../../../Sources/MaxPlus/Voice/PlacementSettings.swift) live inside them. | Treat the file count as a review boundary. Move ordinary behavior before deciding what to remove. Reuse recovery logic where it fits. |
| [Composer](../../../../Sources/MaxPlus/Chat/Composer.swift), [timeline](../../../../Sources/MaxPlus/Chat/Timeline.swift) and [welcome](../../../../Sources/MaxPlus/Chat/Welcome.swift) use Lab activity to disable actions. The phone host also checks that state before accepting speech. | Verify concurrent model change, speech and send attempts after retirement. Removing checks without replacing their safety function can allow overlapping work. |
| The [Mac package](../../../../Package.swift) directly declares MarkdownUI and SwiftMath. This excludes bundled engines, Python packs, voice assets and release helpers. | Preserve the renderers. Measure what ships in each distribution before claiming a smaller app. |
| A local disk inventory reported roughly 75 GiB under the ignored build directory. One candidate directory accounted for roughly 26 GiB. APFS clones or shared blocks can make the amount recoverable different. | Keep cleanup separate from product scope. Establish ownership, backups, whether any build still refers to the assets and actual recoverable space first. |
| [Live voice tests](../../../../Tests/MaxPlusTests/LiveVoiceTests.swift) cover interruption logic and receipts. The current report of failed two-way audio lacks a device and failing stage. | Begin with the missing observation. Do not assume the speech model, network or renderer is at fault. |

## Project shortlist and questions

The links below are starting points. Each researcher records the actual revision, license and relevant source lines before recommending adoption. An upstream release can change after this plan is written.

| Priority and category | Inspect first | Question and default decision |
| --- | --- | --- |
| 1 · Live voice | [Apple voice chat](https://developer.apple.com/documentation/avfaudio/avaudiosession/mode-swift.struct/voicechat), [FluidAudio](https://github.com/FluidInference/FluidAudio) | Trace capture, turn boundaries and interruption. Keep Nano and Phonon unless the failed stage is inside a provider. Consider a small component only for that stage. |
| 1 · Voice alternatives | [LiveKit Swift](https://github.com/livekit/client-sdk-swift), [Pipecat](https://github.com/pipecat-ai/pipecat) | If transport or turn coordination is implicated, inspect how each handles route changes, interruption and queued audio. Reject a new media server or Python pipeline merely to copy one behavior. |
| 1 · Engines | [Splash](https://github.com/incoai/splash), [llama.cpp](https://github.com/ggml-org/llama.cpp), [MLX-LM](https://github.com/ml-explore/mlx-lm) | Inventory supported formats, tools, templates, vision, context, streaming, cancellation, cache lifetime, memory limits, process shutdown and licensing. Retain existing adapters until a failure requires a change. |
| 1 · Optional MLX server | [oMLX](https://github.com/jundot/omlx), [server implementation](https://github.com/jundot/omlx/blob/main/omlx/server.py) | Would an independently updated local server improve a specific imported model or replace maintenance? Prefer a supported API over copying routes. No changes to Splash or device pairing. |
| 1 · Catalog and access | [Swift Hugging Face](https://github.com/huggingface/swift-huggingface), [Hub OAuth](https://huggingface.co/docs/hub/en/oauth), [gated access](https://huggingface.co/docs/hub/models-gated) | Evaluate the separate OAuth product first. Check native public-client PKCE, least privilege and actual gated-file access. Preserve anonymous access, explicit token fallback, pinned downloads and redirect stripping. |
| 2 · Model lifecycle | [Nativ](https://github.com/Neywa-Labs/nativ), [MLX-Serve](https://github.com/ddalcu/mlx-serve) | Trace discovery of owned versus external files, failed download recovery, actual space accounting and safe deletion. Borrow behavior only where receipts and ownership survive. |
| 2 · Phone connection | [Portato](https://github.com/mlx-node/mlx-node/blob/main/docs/ios-app.md), [Mira apps](https://github.com/mabaeyens/mira-apps), [Mira core](https://github.com/mabaeyens/mira-core) | Compare pairing, local-only reconnect, key revocation, role restrictions and acknowledgement after a loss. Separate remote chat from phone computation. Do not introduce a relay or replace Nano with system dictation by accident. |
| 2 · Phone power and entry | [Apple background tasks](https://developer.apple.com/videos/play/wwdc2025/227/), [App Intents](https://developer.apple.com/documentation/appintents/hardware-interactions), [WidgetKit](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities) | Which foreground, lock, user-initiated background and widget operations are allowed on the oldest and newest supported OS? Prefer native APIs. No persistent background model assumption. |
| 3 · Browser | [Open WebUI](https://github.com/open-webui/open-webui), [voice support](https://docs.openwebui.com/features/voice/), [assistant-ui](https://github.com/assistant-ui/assistant-ui) | Compare stream rendering, cancellation, Markdown, attachments and accessibility to the current browser implementation. Investigate a component before a framework rewrite. Review [branding terms](https://docs.openwebui.com/license/) before considering redistribution. |
| 3 · Web trust and release | [Caddy local HTTPS](https://caddyserver.com/docs/automatic-https), [OWASP request protections](https://cheatsheetseries.owasp.org/cheatsheets/Cross-Site_Request_Forgery_Prevention_Cheat_Sheet.html), [Sparkle](https://sparkle-project.org/documentation/), [App Review](https://developer.apple.com/app-store/review/guidelines/) | Treat Caddy as a reference for local trust and lifecycle. Compare server size and renewal burden against the existing stack. Audit signed delivery, runtime repair, uninstall, phone review and rollback independently. |

**Outside this round** · Ayna and OpenClient are fallback clients if the native UI becomes a real blocker. Distributed inference frameworks are out until a specific task justifies network overhead. Speed-tuning projects stay archived. Popularity and issue activity help assess upkeep but cannot demonstrate compatibility, security or speed.

## Assignments and operating rules

Use the project-approved research model, `gpt-6.1-sol`, for delegated work. Use clean contexts with this plan, the relevant source locations and the same acceptance criteria. Do not silently substitute another model. Start at most two focused investigations alongside one independent reviewer. Sequence the remaining investigations after earlier decisions, dropping any that no longer matter.

| Owner | First assignment | Subsequent work if needed |
| --- | --- | --- |
| Voice and devices | Inspect the reported failure from input to playback. Identify the first missing event and distinguish Mac-only from phone-only failure. | Phone permissions, resource policy, background constraints, widgets and shortcuts. |
| Models and runtime | Trace one successful and failed switch with the current providers. Compare oMLX only where a gap exists. | Hub access, downloads, asset ownership and cleanup. |
| Independent reviewer | Map Studio dependencies and flag duplicated owners, idle workers, unnecessary persistence and build-only assets. | Challenge each recommendation against keeping current code. Inspect the web and release decisions before approval. |
| Lead | Keep one decision record, reconcile contradictory claims and prevent parallel changes to the same subsystem. | Choose only justified proofs. Separate subsequent implementation and release decisions. |

### How to inspect a project

1. **Name one user problem.** Record the exact outcome that the current app cannot provide and the cheapest fix using existing code. Close the question if the feature already works.
2. **Pin evidence.** Record repository, release or commit, platform, relevant files and line links. Read code and tests for the selected path. Separate vendor claims from verified behavior. Check open failure reports and how maintainers resolved comparable changes.
3. **Trace two paths.** Follow a normal request and an interruption, cancellation or denial from the public API through state changes to cleanup. Note process boundaries, credentials, network destinations, retained data, work after cancellation and who owns rollback.
4. **Map it here.** Name the existing entry point it would replace, code that can disappear, code that still needs custom handling and any new process or runtime. Include license, attribution, model terms, update strategy and compatibility with Mac distribution and iOS review. Do not transplant unreviewed code.
5. **Compare using the same tests.** Consider keeping, using a maintained dependency, connecting to an external service, adapting a small permitted component, or deferring. Put hard failures first. Among viable options, choose the smallest lifetime maintenance cost. Do not fabricate numerical scores for untested options.
6. **Return a short decision.** Include the strongest argument against the recommendation, the next discriminating test, its cost limit and a stop condition. The reviewer can return “insufficient evidence.” Resolve disagreements with an observable check, not another speculative design.

Use one row per decision. Link longer evidence only when needed.

| Problem | Current path and baseline | Candidate and pinned evidence | What disappears / what stays | Risk and rollback | Verdict and condition to revisit |
| --- | --- | --- | --- | --- | --- |
| Example · importing an MLX model | Existing local MLX text adapter | oMLX candidate, revision pending | A new backend leaves the Mac router and iPhone link intact | Persistent cache behavior and cancellation need proof. Restore original provider. | Defer until a real unsupported workflow is identified. |

## Investigation cards

### A · Two-way audio is the first release blocker

Read [DuplexAudio](../../../../Sources/MaxPlus/Voice/DuplexAudio.swift), [LiveSession](../../../../Sources/MaxPlus/Voice/LiveSession.swift), [LiveHost](../../../../Sources/MaxPlus/Voice/LiveHost.swift), [LiveSpeech](../../../../Sources/MaxPlus/Voice/LiveSpeech.swift), [phone rendering](../../../../iPhone/HandsetSpeech.swift), [handoff](../../../../Sources/MaxPlus/Voice/SpeechHandoff.swift) and [existing checks](../../../../Tests/MaxPlusTests/LiveVoiceTests.swift).

- Use existing failure evidence first. Classify failure as permission/open, no input, no endpoint, no transcript, missing model reply, no synthesized audio, inaudible playback or failed interruption. If evidence cannot distinguish them, obtain the failing device and last visible state before choosing a fix.
- In a later proof, use synthetic PCM and a disposable thread on Mac alone, phone with Mac speech workers, then phone with one worker at a time. Record monotonic times and counts only for graph start, first input, detected end, accepted text, first visible reply, speech request, first queued and played samples, interruption and cleanup. No raw personal speech or transcript logs.
- Exercise a second turn, echo, brief noise, barge-in, headphones, route loss, lock, denied permissions, network loss before and after acceptance, model busy, low memory, worker failure and recovery. A stale callback must not replay audio or send text twice. Use [Voice Lab](../../../../Benchmarks/Voice/README.md) only as a test tool.
- Silent checks stay in the background. A physical speaker, echo and microphone check requires a deliberate live session. Do not start a microphone, play sound, interrupt an installed build or claim that silent checks prove duplex audio.

### B · Engine and model management

Compare [current launch logic](../../../../Sources/MaxPlus/Engine/EngineLaunch.swift), [model catalog](../../../../Sources/MaxPlus/Models/ModelCatalog.swift), [MLX adapter](../../../../Build/MLXHost.py), [GGUF adapter](../../../../Build/LlamaHost.py), [router](../../../../Resources/Routing/apex.py) and [existing Hub tests](../../../../Tests/MaxPlusTests/HubTests.swift). Start with one known compatible fixture per backend. Use the preset as a read-only regression control. Do not load two large models together.

| Check | Evidence required |
| --- | --- |
| Compatibility | Same model revision, tokenizer, template and effort where possible. Record differences. Prove model listing, token count, streamed text, end event, tools, attachments, context overflow, cancellation and health. Treat unsupported capabilities as unavailable. |
| oMLX boundary | Inventory actual routes and versions. Check single-request latency, temporary-chat isolation, SSD cache lifetime and purge, cancellation scope, memory enforcement, process ownership and switching back. Never kill another app’s server. Do not give the phone direct server credentials. |
| Account and transfer | Public, gated pending, approved, revoked, offline, rate-limited and disk-full paths. Ensure redirects cannot forward secrets. Restart a partial shard, handle changed revision, corrupt bytes and interrupted install. Use fixtures before a real account. |
| Removal | Use disposable files only. Include shared draft, import copy, external link, active model, rollback, interrupted deletion and unknown receipt. Confirm retained data and a usable default after relaunch. |

### C · iPhone energy and security

Inspect [PhoneHost](../../../../Sources/MaxPlus/Continuity/PhoneHost.swift), [device credentials](../../../../Sources/MaxPlus/Continuity/DeviceCredential.swift), [phone lifecycle](../../../../iPhone/TensorApp.swift), [voice placement](../../../../Sources/MaxPlus/Voice/VoicePlacement.swift), [Nano](../../../../iPhone/PhoneNano.swift) and [current Live Activity](../../../../iPhone/Activity/VoiceWidget.swift). Existing placement checks memory, thermal state, Low Power Mode and observed transcription time. Cold-load reservations are estimates. They do not establish idle battery cost.

Compare disconnected idle, paired idle, Mac-only voice and phone-assisted voice under matching screen, network and charging conditions. Repeat on battery and separately on power. Measure both devices, including cold load, resident memory, wakeups, temperature, energy per completed minute of speech, time to first audio and handoff gaps. Use [Power Profiler](https://developer.apple.com/documentation/xcode/measuring-your-app-s-power-use-with-power-profiler) on supported devices. No claim of negligible drain from battery percentage alone. If paired idle causes sustained computation or warm retention offers no repeatable benefit, release the worker and retain session-only assistance.

Verify that locked, revoked and disconnected devices cannot start new work or retrieve sensitive widget data. Pairing credentials remain device-local. Confirm whether a third-party project requires relay, account, push dependency or broad remote-control authority. Obtain an independent security review before distributing the experimental pairing protocol. Preserve the [existing privacy limits](../../../../Docs/Continuity.md#privacy-and-limits).

### D · Browser and distribution

Start at [web chat](../../../../Service/app/chat.html), [server](../../../../Service/app/server.py), [browser smoke test](../../../../Build/test_web_chat.cjs), [native transport](../../../../Sources/MaxPlus/Engine/Transport.swift) and [interface guide](../../../../Docs/Interface.md). Check which router is actually packaged for each launcher before changing either copy.

Use the same model, mode, inputs and history in both clients. Alternate order. Compare first visible answer, completion, generated tokens, tool results and cancellations. Measure service and rendering time separately. Check keyboard, accessibility, light and dark themes, reduced motion and offline assets. Verify protocol and port migration from a disposable browser profile, certificate renewal and removal, rejected foreign requests, and the absence of private chat content in logs. Include clean setup, update, reinstall and data retention. Keep local-only web testing separate from phone pairing.

## Independent review and stopping rules

The reviewer measures release bundle size separately from installed assets, build residue and downloads. Count direct and transitive dependencies, persistent workers, ports, extra permissions, disk copies and second implementations of the same workflow. Compare the baseline and candidate on the same architecture. Record unknowns rather than guessing.

Reject a recommendation if it weakens privacy, loses text, removes a supported use case without a migration, needs a permanently running phone worker, assumes trust-root installation, or introduces a second owner for conversations, pairing, active model selection or credentials. Ask which old code will be removed and who handles upstream breakage. If nothing can be retired and no repeated user problem is solved, stop.

**Research is complete** when the release blockers have named causes or one explicit missing observation, each live decision has a verdict and evidence, the first implementation slice has a rollback and tests, and deferred work has a condition for reopening. A report may conclude that no new dependency is justified.
