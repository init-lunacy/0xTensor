# Presence and background completion

Presence is an event-driven, content-free companion to the workspace. The menu bar, top-of-display capsule and native completion alerts read the same operation state. Neither surface creates an inference request or a status polling loop.

The optional menu bar panel also links directly to [iPhone settings](Continuity.md#pair) while unlocked. Its label follows the same connection state as the sidebar. Opening the page never enables sharing. Only the settings page displays codes.

## Lifecycle hooks

`Workspace.presence` owns `PresenceCenter`. Generate a UUID for each real operation and retain it through cancellation and failure:

```swift
let id = UUID()
store.presence.begin(id: id, category: .catalog)
store.presence.update(id: id, progress: 0.4) // optional; 0…1
store.presence.finish(id: id, outcome: .succeeded) // or .failed / .cancelled
```

Categories are `.chat`, `.setup`, `.tune`, and `.catalog`. Begin and finish belong at the actual operation boundary; a disappearing view or `busy == false` is not evidence of success. Unknown or already finished IDs are ignored. IDs cannot be reused within an app session. Progress is clamped; nonfinite and unknown progress become indeterminate. Setup and optimization progress also bridge from their existing observed state. There is no timer for progress.

Only category, operation ID, progress and outcome cross this boundary. Do not add prompts, response previews, conversation titles, filenames, download URLs, model paths or raw errors. Failure details stay in the main app. Failed and successful operations briefly remain in the capsule; cancelled operations disappear quietly. Remaining active work takes priority over a completion. Ready and voice-ready states do not occupy the top of the screen.

## Display and control center

[PresenceSignal](../Sources/MaxPlus/Presence/PresenceSignal.swift) resolves public activity once per snapshot. A locked workspace hides progress and the panel. Active work or a recent success or failure supplies the menu heading and symbol. Cancellation drops back to any remaining activity or the engine state. The engine row reports health independently, so a download can run while the engine is stopped. [EngineStatus](../Sources/MaxPlus/Engine/EngineStatus.swift) discards stale measurements when a service disconnects.

Use the [Interface Gallery](Interface.md) to inspect these states without creating an operation or requesting notification permission.

`PresenceObserver` must be attached outside the setup/main-workspace conditional. It owns one nonactivating, click-through AppKit panel and the notification delegate. The panel follows the main display and respects the screen’s menu bar and camera safe area. It never steals keyboard focus; it is excluded from screen sharing. Chat shows a compact dot matrix until the first answer token. The workspace sends only the operation ID to the presence center when the answer starts and public surfaces switch to Responding. Model loads and optimization use monochrome matrix animations. Known download progress fills the matrix directly. A successful operation resolves to a checkmark. The panel retracts on normal dismissal and disappears immediately when locked or suspended. Reduce Motion disables movement in the panel and menu bar. Private tool names and audio levels stay inside the app.

`MenuBarExtra` uses `.menuBarExtraStyle(.window)` to host `QuickMenu`. The ready menu-bar template and the active sweep share the [Precision Bloom silhouette](Interface.md#precision-bloom). Measured progress lights one petal per completed tenth. Lock, error and completion symbols take priority. The control center shows the selected model, actual engine state, memory, context, last measured decode rate, thermal state and memory pressure. Missing metrics remain unavailable. Stop buttons act on the current response, optimization or setup. Unload calls the engine’s existing `drain()` boundary: only an owned, idle engine can stop, and the engine rechecks active requests. An external engine remains under its launcher’s control. Unload stops the owned service; it is not an unsupported weights-only API.

## Native notification policy

Each category is off by default. Opting in and granting macOS permission are separate explicit controls in Settings. Permission is requested only by the “Allow macOS notifications…” button. Native delivery is available in the bundled app, not a SwiftPM test executable.

Only real success and failure outcomes qualify. Delivery requires all of: category opted in, OS authorization, another application active, workspace unlocked, and the macOS user session active. Gates are rechecked after the authorization await. Notifications contain a fixed category summary and no sound. Foreground presentation is suppressed. Each operation ID is attempted once; lock and sleep remove this session’s pending and delivered presence alerts. Clicking an alert opens the main window; normal unlocking still applies. System Focus, banner preferences and notification scheduling remain under macOS control.

## Verification

`swift test --filter Presence` covers lifecycle identity/deduplication, unknown callbacks, true cancellation, progress bounds, concurrent work priority and each notification privacy gate. Manual bundled-app checks remain necessary for permission prompts, banners, click-to-reopen, screen locking, multiple displays, camera placement and Reduce Motion. Source and unit tests cannot verify those OS presentation details.
