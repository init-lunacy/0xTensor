# 0xTensor engineering guide

The Mac app is a SwiftUI executable with AppKit integration. Native and browser chat use the local router on port 8863; the selected inference engine uses port 8864. The `main` branch is ahead of 4.0 Beta 1 and has retired Model Studio, Auto Tune and research-agent tools. The older guide and research sources are preserved in the [research archive](../Archive/Research/README.md).

## Start here

[Build and verify](#building-locally) · [Follow a chat](#follow-a-request) · [Service lifetime](#service-lifetime-and-trust) · [Implementation plan](ImplementationPlan.md)

| Concern | Existing owner | Boundary |
| --- | --- | --- |
| User intent, locking and drafts | [Workspace](../Sources/MaxPlus/Application/Workspace.swift) | Own operation admission, recovery and ordered saves. Keep engine policy out of views. |
| Model inventory and transfers | [ModelCatalog](../Sources/MaxPlus/Models/ModelCatalog.swift), [ModelImport](../Sources/MaxPlus/Models/ModelImport.swift) | Imports are data. A download or receipt cannot promote a model. |
| Engine eligibility | [Compatibility](../Sources/MaxPlus/Models/Compatibility.swift), [Backends](../Sources/MaxPlus/Engine/Backends.swift) | Explain compatibility and validate typed settings at launch. Never silently substitute an unavailable choice. |
| Durable selection | [Profile](../Sources/MaxPlus/Engine/Profile.swift), [VerifiedSelectionSwitch](../Sources/MaxPlus/Engine/VerifiedSelectionSwitch.swift) | Persist intent before effects, verify a local reply, revalidate authority, then commit. Restore the predecessor on failure. |
| Processes and router admission | [Engine](../Sources/MaxPlus/Engine/Engine.swift), [RuntimeIntegrity](../Sources/MaxPlus/Engine/RuntimeIntegrity.swift), [RouterAdmission](../Sources/MaxPlus/Engine/RouterAdmission.swift) | Verify matched files and process ownership. A private candidate is not the public selection. |
| Phone requests and access | [PhoneHost](../Sources/MaxPlus/Continuity/PhoneHost.swift), [PhonePermissions](../Sources/MaxPlus/Continuity/PhonePermissions.swift) | Recheck the authenticated session and current grants before effects and commit. Reconnection never resubmits a turn. |
| Live calls and speech | [LiveSession](../Sources/MaxPlus/Voice/LiveSession.swift), [LiveHost](../Sources/MaxPlus/Voice/LiveHost.swift), [VoicePlacement](../Sources/MaxPlus/Voice/VoicePlacement.swift) | Separate capture, transport, accepted turns and playback. Placement advice grants no permission. [File map in turn order](Voice.md#where-the-time-goes). |
| Chat storage | [Vault](../Sources/MaxPlus/Conversations/Vault.swift), [StudioFiles](../Sources/MaxPlus/Models/StudioFiles.swift) | Preserve paths, filenames, authenticated binding and Keychain identity. Retiring research source does not delete stored records. |
| First launch and repair | [LocalSetup](../Sources/MaxPlus/Setup/LocalSetup.swift), [Distribution](Distribution.md) | Keep cancellation, download integrity and restoration independent of model selection. |
| Interface and activity | [Home](../Sources/MaxPlus/Application/Home.swift), [Presence](Presence.md), [Interface](Interface.md) | Views project observable facts. Keep fixtures isolated from real inventory, accounts and history. |

Legacy `Studio` names remain in encoded identifiers, runtime types and storage helpers for compatibility. They do not imply that research workflows still ship.

## Follow a request

1. `Application/MaxPlusApp.swift` owns one Workspace across windows, commands, settings and the menu bar item. Home presents chat, lock and recovery states.
2. Workspace snapshots the draft and binds work to a conversation and turn. Late updates cannot overwrite a newer turn. The workspace admits ordinary chat only when the selected engine and current operation state permit it.
3. `Engine/Transport.swift` sends the request through the verified loopback router and consumes server-sent events. A terminal frame is required to complete an answer. The router owns tool calls and reasoning policy.
4. Conversation models retain the answer, activity, evidence and compatible historical request traces. Vault writes referenced attachments before replacing the encrypted index; ordered saves finish before quit.

Temporary chats are excluded from the saved library. The inference engine's cache is separate from the encrypted vault; see [security boundaries](../SECURITY.md).

## Service lifetime and trust

The app bundles its matching router, policies and browser client. Engine verifies that payload before launching through the packaged guardian. The existing runtime, tools and models stay in their verified installation. This avoids rewriting the prior runtime during the source retirement and allows the older app to use its own service again after the new app stops.

Listener checks cover loopback addresses, process ownership, working directories and expected executables. Only owned processes may be drained or stopped. A foreign launcher must remain untouched. Runtime manifests and router admission are separate checks; neither a receipt nor a disabled control is authorization to switch.

The switch transaction records its predecessor and pending target before activation. It checks a short local reply and revalidates the saved state and phone authority before commit. Startup recovers interrupted intent through Workspace. A missing or corrupt selection must remain visible for recovery rather than silently replacing it.

Supported router clients are excluded from an unverified candidate. Direct engine traffic has no universal exclusion guarantee. Both HTTP ports lack per-client authentication; keep them on loopback. Local tools and engine code run with the user's permissions. See [SECURITY.md](../SECURITY.md) for the storage and network boundaries.

The native library remains under `Heretic Max Plus/Studio35`; imports remain under its `Models` shelf. The archive key service stays `local.heretic.MaxPlus.Studio35.archive`. Source moves must preserve these identities. Signed Keychain upgrade access requires separate evidence; a test-injected key does not establish it.

## Building locally

Use full Xcode with Swift 6.2 or later and the macOS 26 SDK. Start with [Getting started](GettingStarted.md#build-the-native-app) for the required runtime layout and [Contributing](../CONTRIBUTING.md#run-the-checks) for ordinary checks. Keep `Package.resolved` and runtime pins intact.

```sh
swift test --disable-automatic-resolution -j 5
zsh Build/bundle.zsh release
```

The configured bundle records a local backend path and is machine-specific. `MAX_PLUS_HOME` selects an existing trusted runtime at build time. Portable packaging is a separate [distribution path](Distribution.md). Opening a bare SwiftPM executable omits required bundle resources. Build and review an isolated candidate before changing an installed app.

## Verification

Use disposable archives, isolated defaults and synthetic fixture data for ordinary tests. Selection and phone-authority tests exercise durable transactions without launching a model. Installer and provider checks have their own fixture and asset requirements. Do not infer live speed, model quality, physical audio or signed upgrade access from those checks.

Keep live model, public-network and physical-device checks opt-in. A release needs evidence for the exact app and router, safe return to the prior version, browser recovery, cancellation and ownership, encrypted history compatibility and the relevant real-device voice paths. The [implementation plan](ImplementationPlan.md) records the remaining gates. Historical results in the [research archive](../Archive/Research/README.md) describe their recorded versions only.
