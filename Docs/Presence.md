# Presence and background completion

Presence is an event-driven, content-free companion to the workspace. The menu bar, top-of-display capsule and native completion alerts read the same operation state. Neither surface creates an inference request or a status polling loop.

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

`PresenceObserver` must be attached outside the setup/main-workspace conditional. It owns one nonactivating, click-through AppKit panel and the notification delegate. The panel follows the main display and respects the screen’s menu bar and camera safe area. It never steals keyboard focus; it is excluded from screen sharing. The original Bloom petals animate only for active work, settle when done, and honor Reduce Motion. The panel uses the same system preference for its entrance.

`MenuBarExtra` uses `.menuBarExtraStyle(.window)` to host `QuickMenu`. The control center shows the selected model, actual engine state, memory, context, last measured decode rate, thermal state and memory pressure. Missing metrics remain unavailable. Stop buttons act on the current response, optimization or setup. Unload calls the engine’s existing `drain()` boundary: only an owned, idle engine can stop, and the engine rechecks active requests. An external engine remains under its launcher’s control. Unload stops the owned service; it is not an unsupported weights-only API.

## Native notification policy

Each category is off by default. Opting in and granting macOS permission are separate explicit controls in Settings. Permission is requested only by the “Allow macOS notifications…” button. Native delivery is available in the bundled app, not a SwiftPM test executable.

Only real success and failure outcomes qualify. Delivery requires all of: category opted in, OS authorization, another application active, workspace unlocked, and the macOS user session active. Gates are rechecked after the authorization await. Notifications contain a fixed category summary and no sound. Foreground presentation is suppressed. Each operation ID is attempted once; lock and sleep remove this session’s pending and delivered presence alerts. Clicking an alert opens the main window; normal unlocking still applies. System Focus, banner preferences and notification scheduling remain under macOS control.

## Verification

`swift test --filter Presence` covers lifecycle identity/deduplication, unknown callbacks, true cancellation, progress bounds, concurrent work priority and each notification privacy gate. Manual bundled-app checks remain necessary for permission prompts, banners, click-to-reopen, screen locking, multiple displays, camera placement and Reduce Motion. Source and unit tests cannot verify those OS presentation details.
