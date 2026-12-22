# 0xTensor · Product scope

**Decision for the next release** · [Research plan](../Archive/Research/Docs/Planning/ResearchPlan.md) · [Current capabilities](EngineProviders.md) · [Documentation](README.md)

**Choose a local model, see exactly how it can run on this Mac, and continue the same conversation on iPhone.** A user should be able to change engines without becoming a server administrator, and put the phone away without disabling the Mac.

This is a planning decision. It does not describe a shipped update. The existing beta and development builds retain their features. The [reviewed implementation plan](ImplementationPlan.md) sets the order and acceptance criteria.

## What earns a place

The first user is someone with an Apple silicon Mac who wants private chat, voice and an optional iPhone companion. A model they already own should be as welcome as a new download. Multiple engines make more models usable. The reason to stay is a dependable switch, a clear explanation of lost capabilities, and continuity across devices.

| Keep working | Finish first | Defer or retire |
| --- | --- | --- |
| Max Plus and its matched Splash runtime, draft, tools and reasoning behavior | Reliable two-way speech, including interruption and recovery | Retire Auto Tune, weight editing, optimizer research and promotion from the shipping product |
| Native and web chat, keyboard workflows, attachments, search, interactive answers and encrypted Mac history | Model discovery, sign-in, fit, engine choice, reversible activation and safe removal | Defer new chat features, more generative controls and a general plugin system |
| Paired local link, approved models, protected phone drafts, Nano transcription and Phonon speech | Honest phone status, safe handoff, measurable battery use | Defer distributed token generation, a phone server, internet relay and cloud sync |
| Small compatibility checks, regression tests, diagnostics and rollback | Browser parity and same-origin recovery | Defer widgets and HTTPS pending independent proof. Require a measured gap for new engines or frameworks |

**Lightweight** means one selected chat engine resident by default. Install optional providers only when chosen. Keep bundled speech until a separate pack passes its own checks. Browsing, pairing and widgets should not load another model. Report base download size, additional installation size, cold start, idle memory, idle wakeups and peak working memory separately. Compare release builds with like-for-like assets. A build directory is a poor proxy for what someone installs.

## Four flows define the product

### 1 · Find a model and run it

1. Start with **Use a local file** or **Browse Hugging Face**. Public discovery needs no account. Show architecture, revision, license, download and staging space, estimated memory at the chosen context and available capabilities. Label estimates and unknowns explicitly.
2. Choose the model first. Offer **Recommended** and **Choose engine**. Recommended selects a known compatible runtime using the model format, available assets and resource limits. There is no benchmark campaign. Show why alternatives are unavailable and which capabilities change. Remember the last verified pairing per model.
3. For gated assets, show only verified authorization states. Use a generic access message when the publisher does not specify why a request failed. Use a native sign-in flow if verified. Retain the existing read-token option. Open the publisher’s [access request page](https://huggingface.co/docs/hub/models-gated) in the browser and resume at the same revision after approval. Never request a Hugging Face password. Keep credentials off the phone, web client, logs and redirect targets.
4. Pause, resume after relaunch, verify and atomically install. Report space shortfalls, partial downloads and recovery actions. Keep the current model usable while downloading. Do not run repository scripts.
5. On **Test and use**, wait for chat and voice to be idle. Disclose any shared-device impact. Preserve drafts and record the previous working selection before unloading it. Verify a local reply and the promised capabilities, then save the selection. A failed first activation returns to setup. A failed replacement restores the previous selection. If it is unavailable, preserve the record and offer explicit recovery on the unlocked Mac. Never silently substitute another model or cloud service.

| Starting point | First supported path | What the picker must establish |
| --- | --- | --- |
| Max Plus or Swift Imprint | Matched Splash setup | Correct weights, stock or tuned runtime, matching draft, tools and vision. Keep the working default intact. |
| Single supported GGUF | llama.cpp | Text and verified tools. Offer Splash only for an independently compatible model with its required draft. |
| Supported MLX-LM directory | Existing MLX-LM text provider | Supported architecture, tokenizer, pack and context. No assumed image or tool support. |
| Other variant or server | Explain missing support | Offer compatible alternatives. A similarly named checkpoint in another format counts as another asset. |

**Done when** a first-time user can import or download, change engines where supported, send a follow-up, recover from a failed switch, restart and remove a verified managed copy without Terminal. A phone sees only installed, permitted choices and the actual active model. It cannot expand its own access.

### 2 · Remove what the user chooses

Start with **discard a transfer** and **remove a verified managed copy**. Defer linked-folder management, starter deletion and shared runtime cleanup. Preview retained data, dependencies and estimated recoverable space. Block active reads and switches. Offer to change the default before removing an active model. Keep shared drafts, shards, runtimes and rollback copies while referenced. An imported copy and the original source have different owners.

Check receipts against the managed root, verified manifest and live references. Inventory and size alone cannot establish ownership. Never recursively delete a user-selected source folder. If ownership is ambiguous, keep the entry and files untouched. After interruption, reconcile the library with disk before reporting success. Protect against symlinks and stale receipts. Test shared files, failed deletion and lack of disk space in disposable homes.

Provide app removal instructions only. Keep chats and their keys by default. Show model assets, speech packs, application data, pairing, Keychain items and browser data separately. Revoke sharing before retiring device credentials. Deleting an archive key can make retained chats unreadable. Never do it silently. Explain what remains on a disconnected phone or in another browser profile. Finish with ordinary macOS app removal and explicit instructions for any leftovers. No privileged cleanup daemon.

### 3 · Speak, interrupt and pick up the conversation

**Status, December 2026.** Calls work on the maintainer’s Mac and iPhone. The later speed and turn-taking changes have passed simulated calls and still need a real one. Simulated audio cannot certify a microphone-to-speaker conversation. Keep push-to-dictate available independently.

| Surface | Required behavior |
| --- | --- |
| Mac alone | A user can speak, hear a reply, interrupt it, finish another turn and end capture. A failed voice turn leaves chat usable and recoverable text visible. |
| Phone paired | Mac owns history, inference, permissions and accepted turns. The phone can transcribe with Nano and render speech with Phonon when enabled. Show where audio is processed. Never silently forward audio when only phone transcription was authorized. |
| Phone unavailable | Keep Mac chat available. If an active call loses its playback device, end or recover explicitly. Never switch to an unexpected speaker, duplicate audio, resend a turn or mark a draft delivered without confirmation. |
| Reconnect | Restore eligible draft text and reconcile accepted turn IDs after unlock. No automatic submission. Respect pause, forget, Mac lock and revoked permissions. |

**Power policy.** Default to no phone compute while merely paired. On battery, accept short requested work only with permission, headroom and healthy power and thermal state. Give users a Mac-only choice. Release idle workers when a call ends, the app loses eligibility or memory is needed. A charger may increase the allowable budget during an active session. It does not grant background runtime. A bounded warm interval must first earn its energy cost. Avoid active polling to create an appearance of readiness.

**Platform limit.** [iOS suspends ordinary apps](https://developer.apple.com/forums/thread/685525). [Continued processing](https://developer.apple.com/videos/play/wwdc2025/227/) on iOS 26 and later can finish qualifying user-started tasks subject to scheduling, cancellation and expiration. Check [background GPU eligibility](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.background-tasks.continued-processing.gpu) separately. Preserve the foreground path on older phones. Do not depend on indefinite residency, use silent audio to stay alive or imply that a Live Activity grants execution time. Keep current lock and background protections until a specific alternative has passed review. See [App Review guidelines 2.5.2 and 2.5.4](https://developer.apple.com/app-store/review/guidelines/).

**Phone entry points.** Start with one [App Shortcut](https://developer.apple.com/documentation/appintents/hardware-interactions) for **Dictate into 0xTensor** that users can assign to the Action button. Open the authorized composer, require unlock when needed and leave an editable draft. Reuse that action for a [WidgetKit widget](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities) alongside **Continue chat**. Use the existing Live Activity for active work only. No transcripts, chat titles or credentials on locked surfaces by default. Avoid stale “connected” claims. A widget never starts inference on refresh.

### 4 · Use the same chat in a browser

Keep the Mac service as the local owner of generation and cancellation. Match Precision Bloom typography, spacing, message layout, composer, keyboard behavior, tool and reasoning states, attachments, accessible motion and chart transitions with shared example conversations. Compare screenshots and stream behavior in Safari, Chrome and Firefox. A web client must not need a second engine. Native-only controls can explain their destination.

The website currently stores its own history in [browser storage](../Service/app/chat.html). It is outside the encrypted Mac vault. Moving from HTTP to HTTPS changes the [storage origin](https://developer.mozilla.org/en-US/docs/Web/API/Window/localStorage). Before changing origins, prove an explicit export/import or controlled migration with a backup, including history that omitted large attachments. Do not silently upload browser history into the vault, discard it, or serve vault contents to every local page. Decide separately whether shared history is needed.

Keep web access bound to loopback. No separate password screen by default. Require an authorized local session for protected operations, exact Host and Origin checks, request forgery protections, restricted content sources and no wildcard access. Keep the iPhone transport separate. Evaluate opt-in, per-install HTTPS with understandable certificate trust, renewal and removal. No shared private key, silent trust-root installation or certificate-warning bypass. Browsers can treat [loopback as a secure context](https://developer.mozilla.org/en-US/docs/Web/Security/Defenses/Secure_Contexts), which is distinct from having trusted HTTPS. If zero-prompt trust cannot be delivered, document the setup honestly.

## Retire Studio without breaking the app

Freeze new optimizer development now. Preserve the working tree, previous release, tuned runtime, profiles, historical evidence and rollback independently before removal. Preserve Studio35, its history, attachment blobs and Keychain identity in place. Existing build outputs may contain unique models or backups. Do not run a blanket clean.

| Order | Ownership change | Verification before moving on |
| --- | --- | --- |
| 1 | Trace [model import](../Sources/MaxPlus/Models/ModelImport.swift), [library](../Sources/MaxPlus/Models/ModelBrowser.swift), [activation](../Sources/MaxPlus/Models/ModelCatalog.swift) and [identity](../Sources/MaxPlus/Models/ModelIdentity.swift). Move ordinary responsibilities to Models and Engine. Preserve manual selections and readable legacy profiles. | Upgrade with an installed and imported model, cold launch, failed switch and revert. No model edits or redownloads. |
| 2 | Move [voice placement settings](../Sources/MaxPlus/Voice/PlacementSettings.swift) to Voice. Keep existing preference keys. Replace checks of Lab activity with actual engine ownership in chat, phone, settings, setup, updates and shutdown. | A busy engine still refuses conflicts. Idle chats, permissions, voice and application quit work without Studio. |
| 3 | Retire Studio windows, commands, prompts, optimizer agents, builders and trial execution from the distributed app. Preserve [tuned profiles](../Sources/MaxPlus/Engine/Profile.swift), runtime helpers, search, [interactive replies](Widgets.md), diagnostic measurements and voice routing. | A clean release build has no dead commands or optimizer-only downloads. The installed model, web tools and phone still work. |
| 4 | Archive experiment-only tools and historical docs outside the release path. Preserve regression fixtures and existing user data. Update help, first run, release notes and CI after the cut. | Compare release size, dependencies, launch time and ordinary replies with the frozen build. Demonstrate restoration before discarding anything. |

## Delivery order

Use the [delivery map](ImplementationPlan.md#1-delivery-map) and [review decisions](ImplementationPlan.md#6-review-decisions). Prove recovery, including an open browser and a missing prior model, before cutting the final research dependencies. Keep optional features independent.

The proposed distribution is a signed, notarized Mac download and a separately signed iPhone companion tested through [TestFlight](https://developer.apple.com/testflight/). Review entitlements, privacy disclosures, bundled code, model redistribution and [Apple distribution requirements](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-workflow/) before release. The current public beta predates iPhone support. No distribution or account actions are part of this plan.
