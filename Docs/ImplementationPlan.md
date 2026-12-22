# 0xTensor · Implementation plan

**Revision 2 · In progress · No release** The execution record below tracks verified work. The remaining sections preserve the reviewed design and its original code references. They supersede the alternative layouts in earlier interface studies.

**Product.** Choose a model and a compatible engine on the Mac, know what is running and continue privately on iPhone. Keep Max Plus dependable. Keep browser chat local. Retire the optimizer from the shipping product while retaining its useful runtime checks. The existing native Precision Bloom captures set the visual direction.

**Current decision.** The optimizer has left the app. Keep the existing installation and release untouched. The [engineering map](Engineering.md) describes live code. The [research archive](../Archive/Research/README.md) holds the removed implementation and its test inventory. The detailed design below is the original review record. Its proposed steps do not imply release readiness.

### Execution record

| Area | Background evidence | Remaining limit |
| --- | --- | --- |
| 0 · Recovery | Restored the original source snapshot and verified signed Mac backups. A disposable encrypted chat and attachment survived old → new → old with the same IDs and bytes. | Real Keychain migration and physical iPhone trust are unverified. |
| 1 · Voice | Shared call code separates microphone, audio setup, conversion, session and playback failures. A synthetic iPhone simulator call went through Nano, Max Plus and Phonon over the paired transport. It interrupted the first turn, received audio on the next and preserved the Mac draft. Retry waits for teardown. | Verify a second spoken turn, interruption, route change and stop on both devices. No live microphone was used. |
| 2 · Migration | The app bundles and verifies its matching router before replacing a running engine. The existing installation still supplies the original runtime, models and tools. The default Max Plus route stays standard. A clone of the configured installation retained all 17 original pins across prior app → candidate → prior app. | Only one version can own the ports. Quit before changing versions. Direct third-party engine traffic is outside the router contract. |
| 3 · Retirement | Research screens, campaigns, agent hooks and packaged optimizer helpers moved out of the live targets. The runtime retains inventory, safe switching, import, prefix support, provider checks and compatibility with saved profiles. No changes to chat, Keychain or support-directory identities. | Preserve old data, even when its directory name contains Studio. Archived commands refer to the historical checkout. |
| 4 · Switching | Max Plus → Swift Imprint → Max Plus returned matching synthetic replies. Reasoning and Python passed. Terminating a disposable process during the switch restored Max Plus on cold restart. Phone revocation tests exercise the transaction and session checks. | The simulator exercised both directions against the isolated engine with the normal Mac console lock check. The draft survived and the final saved selection was Max Plus. Physical phone switching remains open. |
| 5–6 · Library and layout | Model cards expose compatible engines and retain configuration, memory and evidence. Variant estimates share a comparison scale and show the budget marker. Invalid resume headers preserve partial data. Transfer cleanup checks the expected files and locks. Seven hidden fixtures cover the native layout. Another five cover setup and pairing, including QR decoding. | A separate library pass added user-confirmed Trash for eligible new GGUF downloads. Finder restoration, real gated credentials and signed Keychain access await hands-on checks. No shared-runtime cleanup. See the [library guide](GettingStarted.md#use-the-workspace). |
| 7–9 · Device and browser | An existing Chromium tab encountered a stale binding and recovered its draft. A fresh tab completed the bound stream. Headless Chromium passed recovery and compact layout checks. Simulator Safari restored a partial response and a newer draft on reload with no repeat submission. The iPhone app and widget include both shortcut actions. | Physical audio, battery, broader browser coverage, origin migration, signed update and distribution checks remain separate. Keep the current loopback origin. |

**Verification.** The pre-cut suite contained 272 Swift tests. The retirement pass verified 184 Swift tests and 68 Python checks. The subsequent library and engine pass verified 190 Swift tests, 36 targeted Python checks and seven offscreen fixtures. A disposable GGUF survived a move to a temporary recovery folder and back, then streamed a reply through llama.cpp. This exercised the model files independently of the Finder Trash UI. Research fixtures are accounted for in the [test inventory](../Archive/Research/RetirementInventory.md). These checks use synthetic data and isolated engines. They do not measure general model quality.

**Package checks.** Both configured and portable release-mode bundles passed local ad hoc signature verification. Their router manifests matched the migration rehearsal. Changing one byte in a disposable router copy blocked signing. The configured bundle kept all original service pins. Both helper directories contained FormulaRenderer, SwiftMath resources, NanoSpeech and Phonon. Neither build was installed, notarized or published.

**Follow-up verification.** The updated portable Mac package passed local signature verification. Using its resources, the app’s integrity check accepted all 17 pins for each of the installed, retirement and current payloads. An otherwise current copy with the previous web controls failed verification. The Mac executables and signed resource records in both existing installations still match the backups. The unsigned iPhone release and widget contain `OpenDraft` and `ContinueChat`. The phone recovery fixture observed one submission and one receipt across disconnect, resume and lock. The widget uses the same foreground route and keeps only the requested destination in memory. This adds no new model, dependency, background process, credential or permission.

**Current comparison.** Four pairs of hidden launches alternated the frozen pre-polish source and the updated source against one isolated Max Plus engine on AC power. All 24 measurements reported nominal thermals and a memory warning. The original Chromium suite and live local streaming smoke check passed. The native probe recorded 2,524 display callbacks. They reflect main-thread delivery in hidden windows. They do not establish visible GPU presentation or energy use.

| Hidden layout, three copy tasks | Frozen | Updated | Paired change and descriptive 95% interval |
| --- | ---: | ---: | ---: |
| Decode tokens/s | 200.17 | 201.56 | +0.69% [−0.09%, +1.48%] |
| End-to-end tokens/s | 163.48 | 164.58 | +0.67% [−0.45%, +1.81%] |
| First text in app state | 370 ms | 364 ms | −1.61% [−3.27%, +0.04%] |
| Mean of per-turn p95 callback gaps | 16.46 ms | 16.74 ms | +1.70% [−6.81%, +10.41%] |

Nine of 12 paired reply hashes matched exactly. All 24 hashes matched the expected number sequence, Markdown table or Swift statements with one of two fence styles. The frozen build used backticks for all four code blocks. The updated build preserved the requested tildes three times and used backticks once. This leaves the byte-for-byte check open. The timing differences are inconclusive. These tasks measure a narrow chat path, with no general accuracy claim.

**Physical acceptance.** With backups in place, first verify the signed test builds on the same network. Open a draft from the widget while locked, unlock and reconnect. Try Continue from Shortcuts and the Action button. Interrupt a spoken reply on each device, change the audio route, complete a second turn, hang up and restart. Verify the new draft and a single sent message after a Wi-Fi interruption. Confirm the allowed model switch and restore Max Plus. Test denial and recovery, lock and revocation with disposable data. Measure phone energy separately. Preserve the existing pairing and revert to the backups if the handoff fails.

**Earlier retirement comparison.** The working tree before retirement and the candidate used the same cloned Max Plus process, no effort, temporary chats and three synthetic copy tasks. Four paired launches followed AB, BA, BA, AB. All 12 pairs matched by reply hash. The hidden fixtures returned zero display-link ticks, so the normal motion check rejected that run. A separate inference-only run produced the timings below. It supplies no evidence of frame pacing, battery use or visible rendering. The intervals use paired launch resampling and are descriptive with only four launch pairs.

| Measure | Before | Candidate | Relative change and 95% interval |
| --- | ---: | ---: | ---: |
| Decode tokens/s | 213.29 | 212.87 | −0.19% [−1.29%, +1.30%] |
| End-to-end tokens/s | 172.88 | 172.42 | −0.27% [−2.08%, +1.41%] |
| First text in app state | 345 ms | 346 ms | +0.29% [−3.97%, +5.91%] |
| Turn duration | 940 ms | 943 ms | +0.36% [−1.31%, +2.35%] |

[Delivery](#1-delivery-map) · [Owners](#2-ownership-and-direction) · [Cost ledger](#additions-ledger) · [Work packages](#3-work-packages-and-proof) · [Visual contract](#4-visual-contract-and-native-polish) · [Device and web](#5-device-browser-and-delivery) · [Review decisions](#6-review-decisions)

## 1. Delivery map

Read top to bottom for integration order. Steps 2c and 4b share one implementation. The first useful delivery is the isolated call repair. The second is a smaller app after 3. A physical voice test can block the voice fix without blocking independent work.

| Order | Result to review | Stop or narrow the work if |
| --- | --- | --- |
| 0 | Reproduce the modified build, restore an isolated copy and freeze captures | Restoration, provenance or reference performance is unknown |
| 1a → 1b | Identify the first failed voice stage. Fix the confirmed cause and repeat through a full second turn | Keep diagnostics only when physical proof is unavailable. Never infer a permission failure from the generic message |
| 2a | Isolate runtime types and imports. Prove encrypted chat and attachment round trips | Any legacy identity, launch constraint, test or saved data breaks |
| 2b | Move startup, recovery, voice preferences and direct commands under existing owners | A first install fabricates a predecessor, or a missing one traps the user |
| 2c | Prove the [switch transaction](#4--one-verified-switch-for-both-devices) with the existing picker, both routers and an [open browser tab](#8--keep-browser-chat-familiar-and-local) | Keep the last safe build if recovery fails. Require a stopped engine on unsupported paths. Never expose an unverified candidate |
| 3 | Cut packaged research code after 2, preserving the ordinary paths, tests and prior voice evidence | An ordinary operation still depends on Lab, or the cut changes the shipped service unexpectedly |
| 4a → 4b | Explain eligible engines, then connect explicit choices to the proven operation | A blocked choice can be silently substituted, a revoked peer can commit or metadata disagrees |
| 5a → 5b | Resume and verify acquisitions. Preview removal. Permit only demonstrated ownership | Keep a preview only if the proof or recovery is incomplete |
| 6a → 6b | Polish sidebar details, then reflect actual switching and transfer states | Original controls or information disappear, or motion implies success without evidence |
| 7a → 7b | Measure optional phone assistance. Add entry points only after safe unlock and editable drafts | Skip new entry points if unavailable offline or prone to duplication |
| 8a → 8b | Finish browser recovery and trust checks, then match native conversation behavior | A storage change strands data or an older router serves incompatible assets |
| 9 | Review measured regressions, restoration and signed delivery | Any unresolved data, trust, performance or capability regression blocks the affected delivery |

**Scope control.** During a device wait, 2a, read-only 4a, capture comparisons and same-origin draft recovery can proceed independently after 0. Serialize edits to Workspace, ModelCatalog, the phone project and packaging. Keep ordinary checks in the background. Schedule audible or visible checks explicitly. No unattended microphone or device installation. Both physical call paths must pass before release. A safe source extraction can be reviewed separately.

After 3, decide whether to continue from actual daily use. After 6, model management must work with the phone absent. After 8, clients must fail independently. Keep OAuth, optional Nano distribution, widgets and trusted HTTPS separate from the critical path. Preserve working credentials, bundled voice and loopback while those decisions remain open.

## 2. Ownership and direction

Paths below are relative to the project. Short Swift paths start under `Sources/MaxPlus/`. Test stems name files under `Tests/MaxPlusTests/`. The inspected tree is based on `848f6a8` with substantial local changes. A checkout of that revision alone is insufficient. Symbols are anchors. Confirm them on the frozen snapshot before moving files.

```text
Mac views ─────────── user intent ───────────> Workspace / ModelCatalog
iPhone ── authenticated request ──> PhoneHost ─> same Mac operations
                                                 │
                              SelectionStore <── verified switch ──> Engine
                                                 │                    │
Browser ── bounded chat and cancellation ────────┼── local router ────┤
                                                 │                    └─ one selected runtime
LiveSession ── device audio + call protocol ──> LiveHost ── accepted turn on Mac
```

The diagram shows authority. Engine owns process lifetime. Both native and web turns use the local router for generation. The web client calls the local router directly. It does not pass through Workspace. A disabled Swift button cannot exclude a web request.

| Existing owner | Owns | Boundary reviewers should enforce |
| --- | --- | --- |
| Application/Workspace.swift | Mac user intent, locking, draft, turn and operation admission | No engine ranking, Hub credentials or ad hoc launch scripts in views. A UI readiness check is advisory |
| Models/ModelCatalog.swift | Installed inventory, transfer state and switch presentation | One catalog instance. Keep transfer progress separate from active model identity. The catalog does not own the process |
| Engine/Profile.swift and VerifiedSelectionSwitch | Durable current, previous and pending selection, effort and recovery order | A receipt or preference cannot promote a model. No selection write from a view, phone message or download callback |
| Engine/Engine.swift, EngineLaunch.swift and RuntimeIntegrity.swift | Process ownership, readiness, matched files, launch arguments and shutdown | Only touch owned processes. Preserve the external-launcher path. Never stop a foreign process to make a switch succeed |
| Hub/ and Models/HubAccess.swift | Publisher metadata, credential use, validated file fetch | Keep Keychain references local. No passwords, forwarded credentials or signing secrets in a package, browser or phone payload |
| Continuity/PhoneHost.swift and PhonePermissions.swift | Authenticated peer, allowed actions and current policy | Recheck on the Mac immediately before effects. A paired peer is not automatically authorized to change engines or send audio |
| Voice/LiveSession.swift, DuplexAudio.swift, LiveHost.swift | Respectively call lifetime, local device I/O and accepted work | One owner per turn and audio stream. Placement advises. It never grants permission or confirms playback |
| Conversations/Vault.swift, phone draft owners, browser storage | Different data stores with different recovery rules | No implicit vault export or sync. Never substitute a temporary chat for a saved one |
| ModelIdentity, PhoneConnection and PresenceSignal | Project observable facts onto UI | No timers that declare success. Keep the visual components passive and keep activity out of transcript-wide invalidation |

### Additions ledger

| Proposed change | Smallest implementation | What disappears or stays out |
| --- | --- | --- |
| Call-stage evidence | One small failure value and phase labels beside LiveSession. Pass safe detail through the existing diagnostics path | Misleading catch-all as a diagnosis. No new audio SDK or logging service |
| Ordinary model ownership | Move existing code into Models, Engine and Voice. Split mixed files only where runtime and trial dependencies meet | StudioController as the inventory source, OptimizationLab as the selection owner |
| Action eligibility | One operation-specific check on existing state plus a final check at each effect owner | Scattered Lab checks. No global busy flag or new task scheduler |
| Explicit engine choice | Extend the existing compatibility result and use an explicit backend in the existing test-and-use operation | First-eligible guess, duplicate phone activation flow and separate rollback logic |
| Removal preview | One proposed new production file, `Models/ModelRemoval.swift`, only when disk ownership is established | No new index daemon, library database or unrestricted delete API |
| Visual polish | Local variants in existing SwiftUI views, existing theme and motion roles, browser CSS | No second design framework, theme compiler, custom icon package or new preferences system |
| Phone entry | One proposed `iPhone/DictateIntent.swift` and a widget view in the existing extension if target membership permits | No new background service, model in a widget or second draft store |
| Optional proofs | Publisher sign-in, data-only speech assets, origin migration and certificate lifecycle each get a separate decision | No new dependency, listener, certificate or entitlement in the baseline. Inventory any later increase before approval |

**Cost exceptions to challenge first.** A receipt extension must decode old values, and a missing hint causes a fresh check. A router admission change must work across the installed service and the app-bundled router. A new phone field requires an older-peer test. Any new signed target, app group, Keychain access group, trust item, extra model copy or background entitlement requires a named consumer, size and privacy impact, fallback and removal path. The plan assumes none for aesthetic work.

A file move is not a new layer. Allow a new abstraction only when the author can show which callers would otherwise duplicate a consequential rule, which code is removed, and how the smaller interface is exercised. Keep exported and encoded identifiers stable even when a Swift type changes location.

## 3. Work packages and proof

### 0 · Establish the reference

- Preserve the modified and untracked source, dependency locks, signed builds, launch configuration, model and runtime hashes, fixture outputs and existing recovery information locally. Inventory ignored build assets separately. No blanket clean, archive of personal chats in source control or migration of the live vault. Verify a restore into a separate path with a disposable account state.
- Record actual app and helper identities, entitlements, included voice assets and process ownership. Build like-for-like variants with the same settings. Pin the Max Plus profile, draft, cache state, router and service hashes. Keep one reference for both performance and appearance.
- Use `Benchmarks/Interface/README.md`, `Benchmarks/Motion/README.md` and `Benchmarks/Voice/Runbook.md`. Capture the same deterministic examples on the frozen tree. Archived images guide taste. They cannot establish current behavior. Keep fixture identifiers, build provenance, scale, language and appearance with the images.

### 1 · Repair live voice before styling errors

**1a.** In `Voice/LiveSession.swift` distinguish the explicit microphone refusal near the authorization request from the generic failure around the exchange loop. Mark open, audio session, voice processing, format conversion, engine start, input, exchange, synthesis and playback at existing throw or completion sites. Use `Voice/DuplexAudio.swift`, `SpeechPCM.swift`, `LiveHost.swift`, `LiveWire.swift` and `SpeechHandoff.swift` only where that evidence is produced. Retain a stage, side, safe category and allowlisted error code. Exclude raw errors, paths, audio, credentials and transcript. End capture and invalidate stale callbacks on every exit.

“Check microphone and speaker access. Try reconnecting.” is the fallback near line 202 on both devices. The explicit refusal is near 75. Use existing session and turn identity. Report the last confirmed transition. A queued buffer does not prove sound. A local exception cannot identify a remote cause. Keep unknowns explicit. No protocol change for diagnostics alone.

**1b.** Fix only the first confirmed failure. Present the applicable recovery in `Voice/LivePanel.swift`, `iPhone/Conversation.swift` or `iPhone/VoiceComposer.swift`. Distinguish local denial, Mac policy, missing pack, lost peer and changed audio route. Only an actual denial leads to system settings. Preserve confirmed words and the existing phone dictation path. Shared Swift files are explicitly referenced by `iPhone/Tensor.xcodeproj/project.pbxproj`. Check both targets before adding files.

**Keep three distinct paths.** Dictation edits a draft. A live call binds a thread and processes turns. Read-aloud plays existing text. `Voice/LivePanel.swift` owns the live presentation on both platforms. Do not route live audio through the phone dictation editor. “Prefer iPhone Nano” currently allows Mac fallback. In LiveSession.acceptPhrase, transcription can return nil and queue PCM instead. Test that fallback only with current permission and the disclosed route. A phone-only choice or revoked Mac permission must never upload audio. Keep already accepted turns separate from recoverable unsent words. On stop or failure, release unaccepted audio, preserve recoverable draft text and reject late callbacks without erasing later edits.

**Proof.** Extend LiveVoiceTests, TranscriptionTests and VoiceTests. Exercise rejection and success, interruption during a queued clause, stale session and failed cleanup. Then a real Mac call, paired call with Mac processing, phone speech input and output separately, second turn, route change and disconnect. Observe first input through audible playback and silence after stop. A synthetic handoff alone cannot approve this fix. Revert the stage-specific repair independently if dictation regresses.

### 2 · Move the dependencies before removing the optimizer

**Protect user data before moving a single storage helper.** `Conversations/Vault.swift` uses StudioFiles.root for Library.v1 and UUID-named .asset blobs. This is the same Heretic Max Plus/Studio35 tree used by Workbench and Lab. Preserve filenames, authenticated binding, the Keychain service local.heretic.MaxPlus.Studio35.archive and account native-v1. Imported assets live under Studio35/Models. Legacy edited targets live under a different Heretic Max Plus/Models. The selection record sits above both. Never remove, rename, export or relocate this parent as part of Studio retirement. Archive research **source** only. Unknown files stay in place.

**First exit test.** On an isolated fixture, old build saves a chat with an attachment, new build opens it, edits and saves, then old build reopens the result. Compare chat IDs, text, attachment bytes and reference counts. Simulate unavailable key, corrupt index, concurrently created index and interrupted save. No replacement key, empty-library overwrite or premature blob collection. Preserve MaxPlusTests.archiveEncryptionRecoveryAndGC, HistoryTests and BoundaryTests. Move emptyLibraryDefersKeychainAndDoesNotClobberConcurrentCreation and legacyProfileAndCalibratedKeysAreDistinct out of AutoTuneTests before retiring that suite. A test-injected key does not establish Keychain access across signed builds. Verify signing and upgrade access separately with a disposable account.

| From | Retain and place | Prove before cutting |
| --- | --- | --- |
| `Optimizer/Backends.swift`, `ParameterSpace.swift`, `Capabilities.swift` | Place asset/source identity and inventory under Models. Place deployment, existing adapters and launch validation under Engine. Separate trial enumeration from validation | `Deployment.validate` uses adapter axes for cache, state, edits and selectors. Carry the required constraints forward. Test allowed and rejected legacy combinations, including MLX-LM and llama.cpp limits |
| `Optimizer/StudioFiles.swift`, `Lab/DiscoveryRecipe.swift` | Retain bounded reads, paths, digest checks and legacy recipe decoding and verification. Keep existing directory and digest conventions | Launch or safely reject a preexisting edited profile. Never execute a new edit on upgrade. Preserve old keys and references |
| `Workbench/StudioHardware.swift`, `ModelImport.swift`, `StudioController.refresh/importModel` | Move the eligibility and inventory subset to `Models/Compatibility.swift` and import handling to Models. Let ModelCatalog refresh imports for Mac and phone. Keep `Build/StudioImport.py` and its helper dependencies | Local file, imported folder, Hub receipt and invalid manifest. Refresh without querying campaign history. Reject duplicate import jobs. Cancel without losing the source |
| `Workbench/VerifiedSelectionSwitch.swift`, `Lab/OptimizationLab.recoverSelection/restore` | Move the switch to Engine. Let Workspace provide the existing SelectionStore and recovery at startup before loading any model | Legacy preferred profile, missing selection, offline previous, damaged record, interrupted switch, failed restore and restart. Keep corrupt records visible for recovery |
| `Studio/PlacementSettings.swift` | Move to Voice, expose in existing Preferences and keep `voice.placement.goal` | All saved modes survive. Voice preferences remain distinct from Mac grants to the phone |

**Less obvious compile edges.** Keep `Optimizer/Domain.swift`’s RequestTrace compatible with `Conversations/Models.swift` and `Engine/Transport.swift` for past turns and incoming frames. Check round trips of older vault fixtures. Keep the EngineStats decoding needed by `Engine/Engine.swift` and `Engine/SplashStatus.swift`. Split away trial-only splashDelta, Trial, proof settings and timing analysis in `Optimizer/ProfileProof.swift` and `Optimizer/SplashEvidence.swift` after proving no runtime reader needs them. A proof-only field can be ignored by the decoder if actual status, readiness, prefix policy and diagnostics remain valid. Never retain the search engine for one value type. Check `Engine/MLXPrefix.swift` exclusions and revoke behavior before removing request fields.

**2a · Move order.** Extract the bounded file and digest helpers first, then source identity and inventory, adapter constraints, profile verification and legacy recipe reads. Keep the current encoded cases during the moves. Update Build/optimizer-sources.zsh and any explicit benchmark compile lists in the same move while those tools still build. Expose inventory to the catalog before removing Studio refresh callers.

**2a** moves and characterizes values and file verification. **2b** changes callers. Keep a buildable checkpoint between them. Keep Studio’s old operations guarded during coexistence. Avoid a second writable inventory. Check `Engine/Profile.swift` for discovery, deployment, routing and missing legacy policy. Keep `Selection.json` version 1, `preferredProfile`, `defaultEffort`, `hub.imports.v1` and `hub.pending.v1` readable. Decoding cannot grant access or change the current model.

**Proof for 2.** Run BoundaryTests, GuardianTests, CatalogTests, EngineLaunchTests, VerifiedSelectionTests, UpdateTests and the specific legacy-profile tests now in Studio suites. Check mixed test contents before moving them. Compare the effective launch arguments and profile keys against the frozen fixtures. If any differ, revert that move without rewriting the existing records.

**2b · Startup is a selection writer.** Trace `Setup/LocalSetup.swift` begin → Profile.remember → saveManual. That write can replace a pending record before connectInstallation verifies the root. `Application/MaxPlusApp.swift` then runs a task keyed to standalone. It can call Workspace.start and resume sharing while the first selection is still being tested. Use the throwing SelectionStore.load to resolve startup. Read back the durable result after recovery. Do not launch from the fallback selection getter after a corrupt record. Keep vault readiness distinct from model readiness. Share startup and recovery results with the ordinary picker, phone resume, menu Start and explicit retries.

| State on launch | Required outcome |
| --- | --- |
| No committed model, fresh portable setup | Prepare core or starter files. Bind the chosen root for the probe only. No synthetic Max Plus predecessor. On first failure return to setup with reusable files, no promoted default and no listener left serving the failed candidate |
| Existing selection and owned engine | The committed previous choice and actual running binding must agree before a switch. Preserve effort. Stop and reconcile mismatch first |
| Pending record | Only the startup owner recovers before normal start. A same-process in-flight switch cannot be mistaken for a crash. Validate previous files and root. Restore online or deliberately offline. Leave pending intact on failure |
| Damaged record or unavailable prior root | Keep vault data safe. Offer explicit recovery when unlocked. No silent default, substitution or remote operation |
| External service or another installed copy | Attach only where already allowed. No automatic drain, takeover or selection mutation. Verify a second process cannot overwrite a pending transaction. Atomic file replacement alone does not serialize writers |

The version 1 pending record requires a previous model. A first-run setup draft has none. Keep clean installation separate from replacement. Before enabling the first-use path, test no file, legacy defaults, core-only, full alongside core, session-only external root and a crash before first verification. Directory existence alone cannot certify a selection. Use a minimal setup-completion distinction only if the existing state cannot disambiguate first run from an old installation. Keep rollback compatibility with both bundle identifiers.

**Two recovery cases that cannot use ordinary replacement.**

- **First activation.** SelectionStore.load can return Profile() even with no selection file. VerifiedSelectionSwitch.apply requires a previous selection. OptimizationLab.restore verifies its files even when offline. On a core-only Mac there may be nothing to restore. Keep the original record or absence unchanged during the private probe, publish only a verified first choice, and tear down a failed candidate. Check for a surviving process before retry. Test a crash before and after connectInstallation, before commit and immediately after it. Trigger the standalone task during activation. There must be one launch, no fictitious predecessor and no startup reentry.
- **Unrecoverable prior choice.** Workspace.start sets ready before recovery and skips later calls. Unlock alone is no retry. Give the unlocked Mac explicit **Retry restoration** and **Choose another installed model** actions in existing recovery UI. The latter replaces the escape currently provided by saveManual. Preserve the original record privately before any overwrite. Never overwrite a newer unsupported schema. Run the same private validation and probe, conditional on the original still matching, then atomically publish the verified replacement. Cancellation, crash or write failure leaves the old evidence and a usable recovery action. No automatic reset, phone override or assumption that the old volume will return. Test missing files, unlock, cancel, failed write, successful replacement, restart and the next chat.

Use one implementation of validation, probe and publication. Ordinary replacement retains begin/commit/restore. First activation and deliberate recovery have different prerequisites and rollback destinations. Neither needs a fake selection, another journal or a general migration framework.

**Guard operations at their owner.** Make Workspace the shared coordinator for existing user commands. Keep Engine responsible for process checks. Only startup/recovery or the admitted operation may request changes. No new service, event bus or global lock. Separate vault-unlocked, engine-available, allowed-to-send and allowed-to-replace facts. Reuse these decisions to render disabled reasons and enforce them again at execution.

| Entry point | Critical exclusion or exception | Regression proof |
| --- | --- | --- |
| `Application/Home.swift` Start, `Preferences/Preferences.swift` Connect, Disconnect and Stop | Route direct engine calls through the same startup or idle policy. Recheck after confirmation. Never start from Profile.preferred fallback while recovery is unresolved | Corrupt record and failed restore through both entry points. Disconnect leaves a foreign process alive |
| Menu unload, repair, runtime rollback, signed relaunch | No active local or remote voice, capture, queued request, pending write or switch. Require a fresh owner check. Do not use presence animations as locks | Start work after the menu or confirmation opens. Cancel and verify no unload |
| Lock, forced quit, user cancellation | Safety shutdown can always stop own capture and cancel unsent work. It cannot confirm success or erase a pending transaction. Keep the existing ordered save barrier | Kill while awaiting launch or verification. Unlock/reopen resolves intent once before resuming sharing |
| Mac send, phone send, web turn, effort edit | Use the check for the specific action. An unrelated download alone need not block a phone send. Preserve interrupt and stop while a reply runs | A paused transfer, active voice and a browser tool request must give different outcomes |

**Callers to migrate.** Replace checks at `Application/Workspace.swift`, `Chat/Composer.swift`, `Chat/Timeline.swift`, `Setup/LocalSetup.swift`, `Continuity/PhoneAccess.swift`, `PhoneHost.swift`, `PhonePermissions.swift`, `Voice/LiveHost.swift`, `Components/QuickMenu.swift` and `Updates/Updates.swift`. Include startup, effort saves, lock and quit. A transfer alone should permit chat on the existing engine when the transfer does not modify its files. A switch, repair or update must exclude conflicting work. Check active requests, live call, dictation, setup, import, ownership, lock and pending recovery according to the operation. Unknown activity blocks destructive effects. Test cancellation and reentrancy across awaits.

**2c · Prove the existing picker before the cut.** Use the existing picker and the [transaction rules in 4b](#4--one-verified-switch-for-both-devices). Freeze entry to new trials while migrating the last selection writer. Keep existing guards until no research operation can be running. Start with the disposable two-router proof. Check a real A → B → A switch, a failed B, first activation, missing A and an already open client. Defer live replacement on unsupported installations. A stopped-engine path is acceptable only if it can still keep the probe private. Do not classify a previously active legacy path as expendable. Record any lost capability as a release blocker. If neither path is safe, keep the current build intact and stop the cut. No new picker, framework or provider in this step.

### 3 · Cut the shipping research paths

1. Remove commands, deep links, panels, promotional prompts, Tune buttons and trial-only preview paths from `Application/MaxPlusApp.swift`, `Home.swift`, `Workspace.swift`, `Conversations/Sidebar.swift`, `Components/QuickMenu.swift`, `Models/ModelBrowser.swift`, `ModelIdentity.swift`, Preferences, Setup, Presence and Gallery. Preserve model verification, diagnostics, voice settings and the iPhone destination.
2. Archive research sources outside the shipping target. Retire remaining trial-only code in Lab, Optimizer, Studio and Workbench after confirming callers. SwiftPM includes source files in the executable target automatically. Hiding a window is insufficient. Account for the standalone helper source list, command line modes, benchmark drivers and mixed test files. Keep useful checks before archiving obsolete ones.
3. Audit `Build/bundle.zsh`, `Build/optimizer-sources.zsh`, `Build/metadata.py`, `Build/DMG/sign.py`, `Benchmarks/build.zsh`, `Package.swift` and `.github/workflows/ci.yml`. Remove MaxPlusLab, OptimizerBench, research-only scripts and fixtures from shipping copies. Preserve FormulaRenderer, both provider hosts, MLXPrefix, importer, model assets, speech helpers, notices, provider tests and all required manifest checks. `StudioRuntime`, `StudioStock` and `StudioLlamaSHA` are runtime trust inputs. `Resources/Routing/apex.py` imports `experiment.py`. Names alone are unsafe removal criteria.

**Preserve first run.** Explore offline in `Setup/FirstRun.swift` currently opens a benchmark via MaxPlusApp. Redirect to the existing local library and compatibility view without fetches, model loads or a Studio window. A fresh portable app hides Import while standalone. Offer local import through prepareCore after explicit confirmation of any missing runtime download. An offline machine without core can inspect files and defer install. Test first launch without network, existing trusted installation, and a fresh core with no starter weights.

**Replace the test dependency before deleting its subject.** `Benchmarks/Interface/Snapshots.swift`, `Benchmarks/Interface/PhoneSmoke.swift` and `Benchmarks/Interface/WindowSmoke.swift` construct Lab or Studio. Rebind shared fixtures to an isolated ordinary workspace. Move lock, resize and repeated-navigation assertions to surviving surfaces. Archive only Studio-specific cases. Replace the old expected image list and count in `Benchmarks/Interface/check.py` with reviewed names for remaining and new states. Keep the pairing and phone recovery checks. Update `Benchmarks/Motion/MotionProbe.swift`’s digest reference after the helper moves. Preserve the same measurement logic in both arms. Check `Application/LabCheck.swift` for non-research installation checks and `Gallery/GalleryMotion.swift` for shared preview dependencies.

**Build provenance.** `Build/Distribution/packs.py` reads pins from `Build/Calibrate.py`. Remove the calibrator from the app, keeping reproducible maintainer inputs outside the target. Check `Build/Distribution/Fetch.zsh` and `Build/metadata.py`. A portable build includes Service files and a generated managed manifest. A configured build signs against a separate installation. The configured build reuses its output directory. Stage each comparison in an empty isolated destination and check for stale helper binaries and resource globs. No deletion based on filename alone.

**Proof.** Build both development and portable bundles. Compare their executable, resource, manifest and dependency inventories. Exercise fresh setup, existing profile, cold launch, chat, tools, image, web, iPhone, dictation, voice, lock, update deferral and quit. Verify an invalid signed payload still fails closed. Restore the prior bundle against a disposable upgraded library. Keep historical files, receipts and acquired weights untouched. No packaging cleanup if recovery is uncertain.

### 4 · One verified switch for both devices

**4a · Resolve choices without starting anything.** Extend `Models/Compatibility.swift` and the extracted backend eligibility checks. Inputs are a validated source identity, requested engine or recommended selection, installed components, known device budget and context. Return eligible choices, specific blocked reasons, changed capabilities and the recommended reason. Reuse the last verified choice when still valid. Otherwise prefer the preserved default for that asset. Keep an explicit blocked choice visible. Do not silently substitute another model, file or engine.

- Preserve the default `Profile()` shortcut in `Engine/EngineLaunch.swift` to `Service/Start Heretic Max Plus.command` and its standard router. A generic deployment with Apex routing is observably different. Compare argument vectors, model and draft hashes, environment, cache identity, route, tool and reasoning results before and after. Keep tuned and stock Splash distinct.
- Offer llama.cpp for supported GGUF and compatible Splash only with its matching draft and files. MLX-LM stays text-only unless separately proven. Honor actual context and modality limits. In the local picker, `ModelImport.choose` currently requests a draft for a folder while the Hub path sets `nativeMLX` explicitly. Resolve this discrepancy before promising local MLX-LM import. Never infer file interchangeability from a family name.

**4b · Wire the explicit choice to the same transaction.** Add explicit engine controls to the existing picker. `Models/ModelCatalog.testAndUse` resolves a compatible engine and `checkAndCommit` handles the transition. `Engine/VerifiedSelectionSwitch.apply` records intent, runs checks and commits an ordinary switch with no research run ID. The selection lease spans router publication. A failed reopen after commit leaves the new choice on disk. The receipt follows publication. Use the distinct first-install and recovery rules in 2b. Apply the following sequence to a genuine replacement with a verified predecessor.

Illustrative caller contract, using existing entry points. The names inside the calls describe data, not required new types.

```text
Mac confirmation → catalog.testAndUse(source, explicit engine, workspace)
Phone request   → requestPhoneModel(allowed ID) → same operation with Mac-approved pairing

Reject before unload → reason returned to requesting client, no selection change
Accepted → reserve switch → validate files and authority → record previous + target
         → drain owned idle engine → launch → verify local reply and promised capabilities
         → revalidate authority and actual profile → commit selection → publish result
Failure after intent → restore previous online/offline state → clear pending only on proof
Unknown restoration → keep evidence → block ordinary switches → explicit Mac recovery in 2b
```

- Reject stale IDs, a locked workspace, revoked device, incompatible engine, in-flight turn, pending recovery and external ownership. For a no-op on an already running engine, do not relabel it owned. Keep the initiating PhoneLink identity and authorization tied to this operation across awaits. PhoneHost.receive already checks link identity, but requestPhoneModel passes only fromPhone into the async catalog operation. A disconnect followed by a different authenticated peer cannot inherit that operation. Check the originating link, selected scope, grant and lock again immediately before commit. The phone chooses an approved model ID only. Do not add a remote engine, path or command parameter.
- Close the web race with the lifecycle proof below. Snapshot reads of engine activity are an extra check only.

- A short nonempty reply establishes text only. Match capabilities to actual test results and label untested support as declared. Record verification against source digest or revision, engine variant and relevant runtime build. Reuse catalog receipts where possible. Keep per-model preference a hint. A stale test cannot earn a new badge. Commit the selection before recording success. A receipt-write failure leaves a valid active model with evidence unavailable. Never rewrite an already committed selection to hide this error.
- Keep effort changes out of a pending switch. `SelectionStore.saveEffort` currently clears previous evidence. Test its effect on any promised user undo separately. Automatic failure recovery is mandatory. A new persistent undo history is out of scope.

**What clients can claim.** ModelBrowser.installed currently disables the entire active asset. Permit another supported engine on that asset. Treat only an identical, verified running configuration as already in use. ModelIdentity currently prefers targetName, and phoneModelID reads engine.profile during testing. Keep committed model, actual readiness and requested target distinct. Derive them from the operation and existing selection, with no second persistent current-model flag. Never grant phone scope from a candidate. Close the gap where testAndUse silently returns and requestPhoneModel returns controls anyway. Return rejection or accepted work explicitly, then publish the committed or restored state via existing controls. Check an old client, two rapid requests and a disconnect followed by another peer.

**Router proof for 2c.** The default command and `Resources/Managed.zsh` select `Service/app/server.py` or `Resources/Routing/apex.py`. Both accept ordinary work as soon as they serve. `Service/app/lifecycle.py` tracks one request. `Engine/Listener.swift` verifies process identity. Neither prevents admission while replacing a router.

1. Use disposable routers with a controlled pause at admission, prefill, a tool gap and stream completion. Attempt to reproduce the admission race and record the interleaving. At the old router, check for whole admitted turns and close entry in the same operation. Refuse the switch if a turn is in progress. Reject new turns with a retryable result. Never cancel an accepted turn for a model change.
2. Start the candidate closed to ordinary work from its first request. Permit health checks and only the owning app’s bounded probe. A browser-provided flag or a missing Origin is insufficient. Pin the admission state to that launch. Prove a stale request from a previous process cannot authorize a probe or release a newer gate. Use one shared mechanism in both routers, no extra listener.
3. Commit to disk before reopening. If reopening fails after commit, reconcile the committed target, never announce Ready or undo it as an uncommitted failure. On pre-commit failure during replacement, restore the previous online or offline state under the same rules. Without a valid predecessor follow 2b. On crash the next startup reconciles the durable record before serving. Include an old browser tab, an external launcher, owner loss and two competing installations.
4. Stop if the deployed payload cannot establish ownership across the restart. Keep the existing verified model, require an explicit stop and supported service upgrade before hot replacement, and retain draft recovery. Do not ship a switch with a sample-and-sleep workaround. Define the guarantee for supported app and browser traffic. Verify direct engine traffic separately before claiming universal exclusion.

**Proof.** Extend CatalogTests, VerifiedSelectionTests, EngineLaunchTests and ContinuityTests. Interrupt after intent, drain, launch, probe and before commit. Kill and relaunch in a disposable store. Inject write failure, mid-test revocation, duplicate taps, web admission, late completion and failed restoration. Verify the stored record, owned process, receipt, permission projection and next successful chat. Restore the pre-change selection and bundle together on incompatibility.

### 5 · Complete the model lifecycle

**5a · Acquire.** Edit `Setup/FirstRun.swift`, `LocalSetup.swift`, `Models/ModelDiscovery.swift`, `ModelDetail.swift`, `HubAccess.swift`, `Hub/HubClient.swift`, `HubModels.swift`, `HubDownload.swift` and the catalog where responsible. Keep public search anonymous, local import reachable and offline use visible. Preserve publisher, revision, variant, filters, focus and scroll on return. Show license, files, needed staging space, supported engine and device impact before download.

- Preserve manual read-token entry. A separate optional OAuth proof must demonstrate scoped public-client sign-in, callback binding, cancellation, expiration, Keychain lifecycle, sign-out and a real permitted gated download. Keep manual token syntax checks off OAuth credentials. Use the publisher for access requests. Never guess pending versus denied from a generic 403. Reject extra dependencies unless their linked size and maintenance cost beat the existing fallback.
- Reuse the current single pending package and transfer ID. Show queued, bytes, paused, verifying, installed and repair states. Restore the pinned revision after interruption. Validate redirects and resumed ranges, changed upstream files, space available at resume, hashes and complete shard set. Verify before publishing. Reconcile a managed copy with a missing receipt on restart. Never clear the only usable staged data after a failed receipt save. Keep the running model available while unrelated bytes transfer. ModelCatalog.save currently encodes with try? into defaults. Treat the verified on-disk manifest as import truth. Receipts enrich display and test evidence. Rebuild missing metadata from trusted facts where possible, and leave unknown facts unknown. A successful encode alone cannot justify deleting a source.
- Check `Build/StudioImport.py`, `Build/Distribution/Downloads.py`, `Install.py` and provider installers only for shared installation behavior. Do not merge starter installation and Hub transfer into one speculative universal downloader.

**5b · Start with a preview.** ModelInventory describes models and sizes. `Build/Distribution/Components.py` tracks selected runtime, tool and service paths. Neither proves ownership of starter weights. Allow discarding a known transfer by ID and removing a validated, uniquely owned managed import only after the checks below. A Hub receipt alone is insufficient. Defer starter deletion, shared runtime cleanup, linked-folder management and automatic app cleanup. No general ownership database to enable them. Never cross the protected history boundary in [step 2](#2--move-the-dependencies-before-removing-the-optimizer).

1. Resolve canonical managed roots and receipts. Exclude original imports, unexpected paths, shared files, external volumes with uncertain identity, current/previous/pending models, active readers, in-flight transfers and rollback dependencies. Unknown ownership leaves the entry and files untouched.
2. Revalidate at confirmation under the same operation guard. Prefer a recoverable move on the same volume and reconcile interrupted moves before final cleanup. Report partial failures and conservative space estimates. Offer to switch before removing an active default. Never delete a shared store by name.
3. For app removal provide a guide only. Distinguish app-owned assets, migration backups, keys, linked phone, browser profiles and local certificate material. Default to keeping personal data. Explain the consequence of losing decryption keys. Require a separate destructive decision and a recoverable export first. Avoid an app-owned privileged uninstaller.

**Proof.** HubTests, CatalogTests, `Build/test_studio_import.py` and `Build/Distribution/test_install.py` with synthetic accounts and files. Exercise interrupted install, relaunch, mismatched bytes, a reused draft, duplicate receipt, swapped symlink, rollback and insufficient space. Before enabling removal, restore a staged disposable model and send a reply. Never exercise destructive tests on the real library.

## 4. Visual contract and native polish

**Do not implement the alternative mockups.** Use the supplied captures as the starting composition. Preserve native type, graphite and accent choices, user spacing, existing compact Mac controls, platform touch targets and the ten-petal Bloom. Keep meaningful information visible. Keep the changes local. The utility sizes below are starting values to check against production captures.

### 6a · Sidebar, navigation and controls

| Surface | Keep and refine | Where and how to judge |
| --- | --- | --- |
| Chat selection | Remove the vertical pill in both motion and reduced-motion paths. Use the full-row selection fill, a modest title weight change and the native selected trait. Increase the outline in high contrast if required. Keep hover visibly weaker. No moving strip, dot or global crossfade | `Components/Interaction.swift` and `Conversations/Sidebar.swift`. Give conversation rows a specific presentation within the existing row modifier. Include the current/new thread path. Settings, gallery and model search share the modifier, so compare them before changing shared defaults |
| Chat entries | Keep familiar section labels, pin and activity symbols. Give titles a stable start and a reserved action slot. Use one title line in compact mode, one title plus a quieter preview in preview mode, and a dedicated match excerpt in search. Use a subtle weight change for unread activity only if such state already exists | `Conversations/HistoryInteraction.swift` and Sidebar. Selection never changes line budget. Preserve accessibility reflow, title help, keyboard menu, context actions, search highlights and scroll anchor. No new unread database |
| Utilities | Group Models, Memory, iPhone and Settings on one faintly tinted inset surface with a single separator above. Try 12 pt labels, 14 pt glyphs and 24–26 pt visual rows against the 28 pt standard chat row. Keep full accessible hit regions and shortcuts. Allow phone status text to fit. Keep engine status separate | Local footer styling in Sidebar with existing `Components/InterfaceTheme.swift` roles. These open destinations, so do not give them switch behavior. No four competing pills. Check narrow, roomy, high contrast and long device labels |
| Arrows and actions | Inspect actual rendered controls first. Center a native symbol in a fixed square, with the title on its text baseline. Use directional symbols for navigation and preserve send direction. No arbitrary Unicode arrow or one-off optical offset copied from the study | Check `Components/ChatControls.swift`, `PrecisionControls.swift`, `Chat/Composer.swift`, `iPhone/Conversation.swift` and the web SVG view boxes. Compare hover, pressed, disabled, 1×/2× rasterization and RTL. If production already aligns, make no change |

### 6b · Model library and the rest of Precision Bloom

**Library.** Preserve the Build 6 header, large active model name, Ready state, engine/version/draft line, Bloom, Apple silicon and budget summary, individual model cards, configuration facts, memory visualization, last decode and primary action. Retire only the research actions. Do not replace cards with a table or hide standard facts in an inspector.

- In `Models/ModelBrowser.swift`, retain Discover, Library and Downloads in the same location. Try a closely fitted three-way control with a quiet tinted selected surface, a compact transfer count or activity mark while busy and one short motion on selection. Keep keyboard semantics, the account affordance, Done and focus restoration. Prefer styling existing controls over creating a navigation system.
- In `Models/LocalModelCard.swift`, preserve architecture, precision, inputs, weights, engine variants, estimate and headroom. For a forecast above budget, keep the bar, add a budget marker on a common scale across visible candidates and show the numeric overage. Distinguish measured peak and last test from estimated RAM. Label unavailable values. A ready model can exceed a conservative forecast. Do not infer live pressure from the estimate.
- Prefer a wrapping facts grid to shrinking text. At narrow widths preserve facts in two rows. Only secondary metadata such as shards and verification history goes under Details. Keep model choice and engine choice separate. Explain missing drafts, unavailable features, shared-device impact and restoration before confirmation.

**Switch choreography.** Reuse `Models/ModelIdentity.swift`, `Components/ModelBloom.swift`, `EngineBloom.swift`, `MatrixMark.swift`, `InterfaceMotion.swift`, `MotionPolicy.swift`, `iPhone/ModelControls.swift` and the existing phone response. Project a small typed phase from the operation where needed. Never parse a localized status string or invent a progress percentage.

| Actual event | What changes | What stays put |
| --- | --- | --- |
| Review requested | Show candidate facts, capability changes and confirmation | Active header and previous choice |
| Accepted and validated | Candidate action becomes a compact matrix and stage label | Card positions, title baselines and focus |
| Old engine drained | Mark prior choice as previous. Name the loading candidate in the status area. Clear stale Ready | The prior identity stays identifiable for recovery |
| Candidate online | Show “Testing reply” while the probe runs | No success turn, verified mark or automatic sheet dismissal |
| Committed | Settle the matrix and use the existing single petal turn. Publish identity and Ready once the router accepts work | No full-pane fade or repeated flourish after reconnect |
| Failed, cancelled or restoring | Show the reason and restoration stage. Confirm restored only after validation. Offer repair if unresolved | Preserve candidate context and drafts. Never animate a failed test as a win |

**Other surfaces.** Keep the captures recognizable even if the labels are hidden.

| Surface | Protected details and limited changes | Owners |
| --- | --- | --- |
| iPhone library | Keep the lock and settings pills, centered 0xTensor, search, Chats heading, model pill, grouped history, previews, connection strip and large New chat pill. Keep the Mac continuation card with its cropped dither. Tighten age, origin and hit area. Use “Continue here” for a conversation and “Review draft” only for a real unsent draft. Disable stale actions cleanly | `iPhone/LibraryView.swift`, `PhoneStyle.swift`, `ModelControls.swift`, `Continuity/PhoneHandoffBar.swift` |
| Dictation and live voice | Keep the original phone transcript ink, activity trace, Listening state, cancel and checkmark. Let an open transcript expand in place for longer speech or live review. Keep provisional words distinguishable. Preserve the original phone composition. No replacement voice screen | `iPhone/VoiceComposer.swift`, `Dictation.swift`, `Conversation.swift`, `Voice/LivePanel.swift` |
| Menu and activity | Keep the captured menu’s metrics, action groups, engine detail, ownership explanation, lock and quit. Remove obsolete Studio entry without rearranging the whole menu. Align values and distinguish historical metrics. Keep device colors and glyphs on active work | `Components/QuickMenu.swift`, `Presence/PresenceSignal.swift`, `PresenceCenter.swift`, `iPhone/Activity/VoiceWidget.swift` |
| Settings, pairing and setup | Retain native navigation, existing toggles, theme choices, setup cards and paired-device artwork. Group verification digits identically. Keep permissions separate from preferences. Add short “next message” or “requires reload” text only where accurate. Reuse the existing destinations | `Preferences/PreferencesWindow.swift`, `SettingsLayout.swift`, `InterfaceSettings.swift`, `Continuity/PhoneSettings.swift`, `Components/DeviceLinkMark.swift`, `iPhone/PhoneSettings.swift`, `Setup/FirstRun.swift` |
| Conversation and charts | Preserve message spacing, welcome petals, composer anchor, tool activity, readable code and chart motion. Only fix verified jumps, focus loss, raw markup flashes and unclear selected values. No perpetual decorative movement | `Chat/Welcome.swift`, `ChatMotion.swift`, `Timeline.swift`, `ReplyStatus.swift`, `Widgets/WidgetStream.swift`, `WidgetAssembly.swift`, `WidgetPlot.swift`, `iPhone/InteractiveCard.swift` |

**Control costs.** Start with ChatRow, Sidebar.footer and the existing RailButton. Leave the common row height and other destinations intact. Add one local style parameter only if the existing shared modifier would otherwise impose the rejected selection capsule. Keep one set of navigation actions. No switch-shaped buttons that behave like links. Start with an unchanged menu and phone screen as the control arm.

**Visual gate.** Put the changed states in the existing Gallery or native specimens. Compare old and new at matching widths with long labels, compact and preview history, light/dark, accent choices, contrast, larger type, keyboard, VoiceOver, RTL and reduced motion. Rapidly alternate chats, settings and a cancelled switch. Check first, interrupted and settled frames. Keep gestures and keyboard focus stable. Require no new idle animation or transcript-wide timer. Reject a redesign that needs an explanation to recognize the old screen. Preserve an unchanged reference until review. Do not refresh golden images merely to pass a diff.

## 5. Device, browser and delivery

### 7 · Make phone assistance optional and accountable

**7a · Trust and power.** Keep `Continuity/PhoneConnection.swift`, `PhoneLink.swift`, `DeviceCredential.swift`, `PhoneDrafts.swift`, `DraftHandoff.swift`, `LocalEdits.swift` and `iPhone/Companion.swift` as the starting points. Pairing, authentication, engine readiness and permission are different facts. Preserve explicit pause, forget, revocation, same-network reconnect and lock. Reconcile an uncertain send by its accepted ID before offering retry. Preserve failed checkpoints and newer edits. A legacy peer missing a required field cannot grant a new capability.

**Keep the existing acknowledgment boundary.** PhoneHost.receive captures the ordered vault write for a successful send or positive receipt, waits, then checks the original link and unlock before replying. Leave it there. If this boundary changes, hold the write open, fail it, disconnect and reconnect before the reply, and check that a newer edit survives a late confirmation. No second queue or new acknowledgment protocol.

Keep `Voice/VoicePlacement.swift` responsible for per-turn decisions and cold-load reservations. Use `iPhone/PhoneNano.swift`, `PhoneRecorder.swift`, `Voice/NativePhonon.swift`, `SpeechHandoff.swift` and `iPhone/Activity/VoiceNotice.swift` for actual worker lifetime, audio and visible state. Distinguish recording device, compute device and speaker in labels. Never forward phone-only audio or redirect output to a surprise speaker. Deny extra work on lock, revocation, thermal or memory pressure. Stop and reconcile an interrupted clause rather than duplicate it. Keep Mac-only operation independent.

Compare disconnected idle, paired idle, Mac-only voice and phone assistance on power and on battery separately. Compare immediate release to the existing retention behavior. Measure wakeups, memory, energy per completed speech minute, first audio, silent gaps, duplicate samples and recovery. No promise of negligible battery drain without device measurements. If assistance loses or is inconclusive, keep the conservative release policy. Do not add always-on inference, background keepalive, a phone server or distributed token generation.

**Optional pack proof.** The previous local measurement found 908.3 MiB of Nano assets in a 1,192.6 MiB installed bundle. This is allocated disk use. Measure download size separately. Check `Voice/NanoProvider.swift`, `Build/Transcription/files.json`, `prepare.py`, `iphone.zsh`, `Build/Live/voice.py` and bundling. Trial a verified versioned data pack only after licensing, offline reuse, missing-pack prompts, interruption, repair, rollback and a real call pass. Keep executable helpers signed in the app. Verify the actual Phonon inclusion flags. Keep the bundled option until equivalence is demonstrated.

**7b · Entry.** In `iPhone/TensorApp.swift`, use the existing unlock and navigation route. An App Intent opens an editable dictation draft. Do not overwrite an existing draft or auto-send. Reuse the same intent for the Action button and widget. Continue chat opens the last eligible chat after unlock. Check `iPhone/Activity/VoiceWidget.swift`, target membership and privacy before adding a widget. No inference on refresh or disclosure of transcript, credential, title or an unverified connection. Revert the entry point alone if it creates a second authority.

**Proof.** ContinuityTests, DraftTests, PlacementReservationTests, LiveVoiceTests, the existing phone recovery and voice replay harnesses, then supported physical devices. Include denied microphone, low power, loss of Wi-Fi after acceptance, stale receipt, duplicate invocation, peer version skew, lock during call, revoked grant, no model, Mac asleep and a draft typed during reconnect.

### 8 · Keep browser chat familiar and local

**8a · Recovery first.** In `Service/app/chat.html`, persist a recoverable failed submission separately from the current draft. The failure branch in complete() currently drops the outgoing row if new text exists and prepends old attachments to newer ones. Keep each failed submission’s text, attachments, mode and effort together. Keep any partial answer labeled incomplete, outside the next prompt. Retry by explicit choice with the original destinations visible. Cover abort, missing terminal frame, quota failure, edited next draft, page reload and new attachments in flight. Never silently resend a tool action or persist temporary content. Show storage quota failures, unavailable attachments and origin boundaries. Use a disposable browser profile to export, restore and compare message order, content and attachment availability before changing scheme or port. Keep the old profile intact on failure or cancellation.

**Open-tab check shared with 2c.** The original loadModel ran on startup and key changes. It also filters attachments out of the draft. Replace that destructive behavior before refreshing. On focus and before submitting, refresh /v1/models, ignore out-of-order results, and recheck the intended destination, inputs, limits and effort. Keep incompatible files visible with an explanation and a choice to remove them or change model. Preserve supported input too. On missing metadata or a changed destination, pause submission and keep the draft. Validate again at router admission to cover a switch between refresh and POST. Verify what each router actually forwards. If the existing ID cannot distinguish the relevant choices, require the smallest compatible binding before claiming protection. No polling or new browser service.

Exercise Max Plus with an image draft → text-only MLX-LM → restored Max Plus, a failed switch, stale metadata and the next follow-up. Check the same tab across both routers. Include the additional metadata request in the time to first visible answer.

**Trust proof.** Trace `Engine/PrivateHTTP.swift`, `Engine/Transport.swift`, `Engine.openWeb`, `Service/app/server.py`, `Resources/Routing/apex.py` and launcher/manifest paths. Keep exact loopback hosts, port and origin policy for each router, validate protected requests, and distinguish authenticated native requests from cross-site browser writes. Test absent and foreign Origin, malformed Host, local session expiry and reconnect. Do not expose phone routes or the Mac vault to web chat. No separate lock screen by default.

Evaluate per-install opt-in HTTPS only after recovery. Document trusted issuance, private key storage, renewal, user-visible trust, removal and rollback before adoption. No silent root install, shared key, ignored certificate warning or new always-on proxy. If outstanding, keep the documented local HTTP path and describe its limits. Display polish need not wait for a certificate change if the origin stays unchanged.

**Delivery check.** The configured backend adjacent to this checkout differs from the repository in server.py, chat.html, controls.js and the launch command. Compare variants against their own baseline. Identify the served HTML, CSS, JS and router from the launched installation and check hashes in the packaged output. The configured metadata list omits controls.css. Account for the complete served asset set and pin supported manifest versions without relaxing the old verifier. A changed app bundle alone does not update an existing managed service tree.

**8b · Visual parity.** Start with the original native conversation, history and composer. In `Service/app/chat.html`, `controls.css` and `controls.js`, reconcile duplicate styles, replace the old slash mark and stale Swift references, align the mode/effort grouping and arrow geometry, retain keyboard focus and name the real provider. Match native activity, stop, sources, file states, charts and scroll behavior where supported. Do not draw controls that cannot act. Preserve storage labels. Check short placeholders at 320 px, long provider names, keyboard viewports and light/dark rail contrast. No new frontend framework or Markdown stack.

**Proof.** Extend `Build/test_web_chat.cjs` and both router integration checks. Run the same conversations in isolated Safari, Chromium and Firefox profiles. Compare role sequence, tool results, privacy cues, attachments, overflow, cancellation and draft recovery. Verify packaged files, not just the development HTML. Rebuild signed integrity manifests as appropriate. Keep a supported migration path for already installed service payloads.

### 9 · Release proof and stop rules

| Change | Required evidence | Reject or revert when |
| --- | --- | --- |
| Every slice | Focused checks of the valid and failing path, stored result and effect count. Inspect the diff, affected test inventory and changed resources | A passing UI is the only proof of an underlying action |
| Runtime and retirement | Swift suite, distribution installer, provider controls, launcher, prefix reuse, integrity rejection, update and legacy restoration. Compare cold launch, installed bytes, memory, resident workers, listeners and permissions | Max Plus changes setup, an unowned process is touched, previously readable data is stranded or checks disappear |
| Native and web | Matching synthetic fixtures, light/dark comparisons and interrupted motion. Use the hidden Motion A/B probe for render overhead. Run router and client parity separately | A previously correct answer, tool, attachment, keyboard or assistive path regresses. A hidden window cannot prove foreground smoothness |
| Real calls and phone | Physical mic-to-speaker evidence, a second turn, permission enforcement, battery and failure matrix | Unknown audio destination, duplicate work, lost draft or missing permission check |
| Distribution | Fresh install and upgrade in isolation, offline repair, rollback, retained data after uninstall, signing, entitlement and dependency diffs, security review of pairing, model notices and privacy disclosures | A trust change is unexplained or restoration fails. Publishing and replacing installations are separate decisions |

**Performance discipline.** Freeze the comparator before editing. Alternate paired baseline and candidate with the same model, runtime, effort, context, cache class, prompt, power and thermal conditions. Use deterministic reply hashes where appropriate and task assertions for tools, media and variable replies. Separate service time, first visible answer, completion, decode rate and UI overhead. Include cold and warm voice alongside idle chat. Record the original variance and a practical tolerance before inspecting the candidate. Use the existing paired analysis. No speed claim on an inconclusive interval. Repeat only the affected comparison if a decision would change. No optimizer grids or repeated full reasoning sweeps for spacing edits.

**Small verification sets.** For 6a and 6b start with InterfaceTests, MotionTests, BloomTests, ThinkingMatrixTests, HistoryTests, PresenceTests, ResponseActivityTests and WidgetStreamTests as applicable. For 8 compare both router entry points plus ToolTests and SearchTests. Inspect Build/test_provider_controls.py, Build/test_mlx_prefix.py, Build/test_llama_host.py and Benchmarks/Providers/splash_test.py for the affected runtime paths. Retain meaningful cases even if the old runner is research-specific. The portable build and iPhone target are distinct checks from SwiftPM unit tests.

**Review record per change.** Record the responsibility, previous owner removed, modified paths, new production files, dependencies including transitives, permissions, persistent fields, cache copies, background tasks, evidence and restoration command or procedure. Mark unknown costs explicitly. Keep routine CI lean. Use existing `.github/workflows/ci.yml` and separate hardware evidence rather than installing model weights on CI.

**Closeout.** Update README and Docs/GettingStarted.md, EngineProviders.md, Hub.md, Voice.md, Continuity.md, Interface.md, Presence.md, Updates.md, Distribution.md and SECURITY.md as each behavior becomes real. Label historical Studio documentation and preserve benchmarks outside the release. Refresh screenshots only from the accepted build. Validate an actual signed Mac update, deferred relaunch, DMG and separately signed iPhone build before claiming readiness. Release distribution remains outside this planning request.

## 6. Review decisions

**Verdict · Revise before implementation.** A fresh reviewer traced the source before reading the proposal. The three P1 findings below change the order of work. P2 items block the affected feature. These are source observations and failure scenarios. None is a reproduction on a live installation.

| Priority | Source and challenge | Decision and proof location |
| --- | --- | --- |
| P1 | `Workbench/VerifiedSelectionSwitch.swift` apply requires a predecessor. `Lab/OptimizationLab.swift` restore verifies it even offline | Separate first activation in 2b. Fail and relaunch on core only, including a reentrant startup |
| P1 | `Engine/Profile.swift` begin refuses pending work. Removing saveManual loses the escape. Workspace.start can already be ready | In 2b explicitly retry or verify a replacement on the unlocked Mac. Preserve the original evidence across another failure |
| P1 | Home and Preferences invoke lifetime methods directly. A stale confirmation can run after eligibility changes | Guard every command in 2b. Prove corrupt selection, stale confirmation and a foreign engine are safe |
| P2 | `Service/app/chat.html` caches capabilities and loadModel discards unsupported files | Check open tabs in 2c and 8a. Refresh without dropping draft content. Bind submission to current capabilities |
| P2 | `Conversations/Vault.swift` shares the Studio35 namespace with research files | Freeze the exact archive, attachment and Keychain identities in 2a. Prove old → new → old before cutting packaging |
| P2 | ModelInventory and Components.json do not establish ownership of every model | Narrow 5b to proven managed assets. Leave unknown files, starter assets and shared runtimes untouched |

**Challenge resolved without code.** An initial concern that phone sends could be acknowledged before saving was withdrawn after tracing PhoneHost.receive through the reply. Preserve that behavior in 7a. The visual review found no reason for another design system. Keep the original captures and local edits in the [visual contract](#4-visual-contract-and-native-polish).

**Still requires evidence.** The precise call failure, exclusion of competing work across both router lifetimes and safe installed-service upgrades are open. No new claim about energy, sign-in, asset licensing, browser trust or performance follows from this review. Each optional item stays deferred until its own proof changes the decision.
