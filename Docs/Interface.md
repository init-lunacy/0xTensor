# The native interface

0xTensor uses SwiftUI with AppKit for native editing, windows and the top-of-display panel. The web client has its own presentation layer. Both clients use the same local service.

## Precision Bloom

The native design keeps the halftone on the idle welcome, first model selection and About. [PrecisionBloom](../Sources/MaxPlus/Components/PrecisionBloom.swift) rotates one cached petal drawing ten times and clips the texture to each lobe. Motion runs on entry and interaction. On the welcome screen, entering a draft or starting work leaves a quiet outline. Text, code, navigation, charts, settings and model controls stay free of texture.

### Comparing models

The model library keeps the active configuration and last measured speed on the card. The memory bar estimates how a configuration fits. Variant bars share a scale so a larger download cannot appear to need less memory simply because the scale changed. A marker shows the budget when an option exceeds it. The text and accessibility label give the same headroom or overage. Engine choices and the switch confirmation use the same compatibility check.

### Pairing and handoff

[PhoneConnection](../Sources/MaxPlus/Continuity/PhoneConnection.swift) derives the sidebar, menu and settings labels from one Mac host. [DeviceLinkMark](../Sources/MaxPlus/Components/DeviceLinkMark.swift) supplies the shared Mac-to-phone dot field and grouped verification digits. A connection in progress can animate. Static states and Reduce Motion use a still drawing. The countdown reads the host’s monotonic deadline and never extends it. The iPhone keeps local edits available across reconnection and removes the connected label while offline.

[Preview the flow](Continuity.md#pair) · [Run the fixture captures](../Benchmarks/Interface/README.md#pairing-and-first-run)

### Identity

The reference is **Gallery → Components → Precision Bloom**. Compare the running marks at actual sizes and switch the engine state, draft, theme and motion. Other gallery directions remain historical studies.

[BloomPlate](../Sources/MaxPlus/Components/BloomPlate.swift) owns the silhouette. Ten clockwise petals sit 36° apart around an open center. Preserve orientation and clear gaps. A click turns exactly one petal with a small lift at the root. A loading sweep follows the same clockwise path. At rest the mark stays still.

| Surface | Rendering |
| --- | --- |
| Chat, controls, sidebar, menu | One ink. Below 23 pt the cut opens wider to preserve the gaps. |
| Engine and status | Solid at readiness, dimmed when idle, a sweep during loading. The menu fills each tenth of measured progress. Locks, errors and completion retain their semantic symbols. |
| Welcome, setup and About | The display outline carries a folded halftone. The working canvas stays clear of texture. |
| Dock and installer | Graphite and iris. The icon generator takes the same paths and omits detail as pixels become scarce. |

Regenerate the artwork from the project root after a geometry change. The bundle script also rebuilds missing or stale icon files. Keep historical beta screenshots tied to the version they show.

```sh
mkdir -p .build
swiftc -parse-as-library Build/Artwork.swift Sources/MaxPlus/Components/BloomPlate.swift -o .build/BloomArtwork
.build/BloomArtwork
iconutil -c icns .build/Max.iconset -o Resources/Max.icns
.build/BloomArtwork --motion
```

### Motion

| Layer | Trigger | Where to make changes |
| --- | --- | --- |
| Precision | A press, selection, toggle or new search result | [Interaction](../Sources/MaxPlus/Components/Interaction.swift) and [InteractionMotion](../Sources/MaxPlus/Components/InteractionMotion.swift) |
| Bloom | Entry, copy confirmation, file drop, suggestion dismissal or a new best | [PrecisionBloom](../Sources/MaxPlus/Components/PrecisionBloom.swift) and the shared one-shot modifiers |
| Matrix | Live work or a measured change | [MatrixPattern](../Sources/MaxPlus/Components/MatrixPattern.swift) samples a 25 × 13 dot grid. [MatrixMark](../Sources/MaxPlus/Components/MatrixMark.swift) owns the clock and the handoff between shapes. |

Use [InterfaceMotion](../Sources/MaxPlus/Components/InterfaceMotion.swift) for timing. [MotionBudget](../Sources/MaxPlus/Components/MotionPolicy.swift) caps loops at 24 updates per second, or 12 for small displays of activity. During generation those limits drop to 16 and 8. The composer also sheds its background shadow during engine work. During a brief transition the cap follows the display up to 120 Hz, 60 Hz during inference, or 30 Hz under power or thermal constraints. A new state blends from the previous ink levels over 320 ms at standard speed. An interrupted transition starts at the current blend. Terminal and measured marks stop ticking after the handoff. Background scenes and Reduce Motion use still frames. Download fill comes directly from reported progress.

[ReplyStatus](../Sources/MaxPlus/Chat/ReplyStatus.swift) keeps one disclosure mounted across tool changes. The matrix morphs over 320 ms at standard speed and the label rolls inside a clipped slot. The elapsed time stays anchored while the label changes. The first answer token freezes the clock and folds the mark into the activity summary. A plain reply with no retained details dismisses the row. Only completion shows a checkmark. The answer enters once and subsequent tokens update in place.

Native chat opts into work events with the HTTP header **X-Tensor-Activity** set to 1. The standard service and Apex router support these events. Benchmark requests omit the header. [Transport](../Sources/MaxPlus/Engine/Transport.swift) handles legacy search notices and defaults unknown stages to thinking. The first answer token retires the waiting mark. Markdown code fences and interactive cards can then own separate marks until their blocks close. Closing a code block never implies that the code ran.

The app checks the existing service against one complete pinned manifest and launches its bundled router. A mismatch blocks startup. Returning to an older build restores that build’s own service behavior.

[VoiceLevel](../Sources/MaxPlus/Voice/VoiceLevel.swift) shares only a scalar with the view. System speech uses word boundaries and local playback uses player metering.

The sidebar starts at 222 points. Drag its divider to resize it from 192 to 296 points or double-click to restore the default. Selection swaps the content in place. A full-row highlight marks selection and leaves title geometry unchanged. A compact group below a divider separates utilities from conversations. Keep controls that act on chat history and temporary sessions wired to the existing workspace.

### Following a request

1. [ChatMotion](../Sources/MaxPlus/Chat/ChatMotion.swift) holds only window coordinates, the latest send ID and per-chat scroll positions. Locking clears this state. A fresh question travels a bounded distance from the composer. Old messages render in place.
2. [EngineBloom](../Sources/MaxPlus/Components/EngineBloom.swift) uses engine readiness, weight residency and pressure. A loading sweep has no percentage. Only transfers that report a measured total can claim progress.
3. [ExecutionHistory](../Sources/MaxPlus/Chat/ExecutionHistory.swift) records elapsed intervals at the client boundary. Repeated announcements of the same phase coalesce. Missing boundaries remain untimed and stopped, failed or incomplete steps cannot become successes. Old transcripts keep their original notices. The step list is capped at 128 per turn. Public surfaces receive no step names or durations.
4. [WidgetAssembly](../Sources/MaxPlus/Widgets/WidgetAssembly.swift) draws an empty scaffold until validation finishes. [WidgetPlot](../Sources/MaxPlus/Widgets/WidgetPlot.swift) reveals the actual series without scaling the numbers. Hover temporarily overrides the user's selection. Expansion keeps the original chart and inspection controls mounted.
5. [Feedback](../Sources/MaxPlus/Components/Feedback.swift) owns the sidebar detent, shortcut acknowledgment and copy sweep. The menu commands drive feedback directly. No global event tap or keyboard monitor is needed. Haptics use the Mac's alignment feedback where supported.

Use the Motion category in Instruments to correlate handoffs with display and layout events. See the [comparison harness](../Benchmarks/Motion/README.md) for repeatable UI and model measurements.

## Try a change

Open **Settings → Appearance → Interface** for the app’s accent, spacing, corner shape and motion. Precision Bloom defaults to Graphite, Standard spacing, Precision corners and Follow Mac. Existing accent and corner selections still work, including Iris and Original. Reset affects just those four choices. The appearance mode, message size and chat options keep their existing settings. Reduce Motion in macOS always wins.

For an isolated preview, choose **Window → Interface Gallery** in a debug build or launch the gallery directly from the project root.

```sh
swift run MaxPlus --gallery
```

The standalone gallery starts before the workspace is constructed. Its controls use local state and sample data. It never sends a message, opens a model, requests notification access or changes application preferences. Release builds exclude the gallery.

## Compare directions

The gallery opens on **Precision Bloom** in dark mode. Switch between directions at any point, including during a running simulation. Switch appearance with the sun or moon, use the waveform button for reduced motion and click the central artwork to animate it again.

| Shortcut | Direction | Look for |
| --- | --- | --- |
| ⌘1 | Precision | Fine rotating linework, a short selection stroke, a scanning ruler and solid chart marks. |
| ⌘2 | Dither | A ten-petal halftone, pixel transitions on the suggestions, a moving dot field and stippled bars. |
| ⌘3 | Instrument | An interactive scope, an orange selection tab, stepped meters and a segmented chart. |
| ⌘4 | Precision Bloom | Precision throughout. A ten-petal print on the empty composer page turns on hover or click. |

With **Precision Bloom**, the [petal artwork](../Sources/MaxPlus/Components/PrecisionBloom.swift) uses a single cached halftone plate. A draft or active job leaves a quiet line drawing. The transcript, charts, navigation, and Settings use the original Precision styles. Switch between ⌘1 and ⌘4 in a new chat to compare.

Press **Play demo** or **⌘R** to start a six-second sample reply. Switch directions mid-reply and expand Thinking. Select another chat to see the background activity indicator, then click it to return. Stop cancels the active simulation. The chart, model list, dictation and performance measurements are fixtures. Prompts select a canned speed, memory or accuracy example.

Drag the sidebar edge or double-click it to reset. Use the context menu to pin chats. Compare how each direction handles quick chat and Settings changes.

[DirectionSession](../Sources/MaxPlus/Gallery/Directions/DirectionSession.swift) holds all sample data and runs. [DirectionGallery](../Sources/MaxPlus/Gallery/Directions/DirectionGallery.swift) owns the clock and resolves one [style](../Sources/MaxPlus/Gallery/Directions/DirectionStyle.swift) for the whole preview. The direction changes without replacing the session. [Tests](../Tests/MaxPlusTests/DirectionGalleryTests.swift) cover cancellation, navigation, independent drafts and background activity.

## Component reference

Choose **Components** at the upper left for the production component reference. Choose **Directions** to return.

| Page | What to try |
| --- | --- |
| Chat controls | Focus search, type a draft, watch the suggestions exit, switch modes, send, stop and disable the composer. |
| Activity & alerts | Change progress and outcome. Select None to inspect engine or voice activity. Toggle Locked. The alert example shows the text macOS receives, with a simulated layout. |
| Responses | Use Replay or select a stage directly. Open the disclosure, switch between stages, and test Stop or Fail. Turn off Keep activity details to compare plain replies. Replay the chart to inspect a value. |
| Motion | Replay tool transitions, select a mark, and change the download or voice level. |
| Transitions | Play the engine and chat sequence. Enable Fast to interrupt ongoing transitions, toggle pressure, inspect step timings and exercise the chart. |
| Design tokens | Compare the current corner radii, text styles and control dimensions as you change settings. |

## Code map

| Change | Start here |
| --- | --- |
| Color, typography, spacing, materials, curves and shadows | [InterfaceTheme](../Sources/MaxPlus/Components/InterfaceTheme.swift) resolves user choices and defines the shared roles. |
| Preferences and resets | [InterfaceSettings](../Sources/MaxPlus/Preferences/InterfaceSettings.swift) owns the four storage keys. The same binding-based controls work in Settings and the gallery. |
| Timing, stagger, springs and reduced motion | [InterfaceMotion](../Sources/MaxPlus/Components/InterfaceMotion.swift) separates animation speed from reading time. |
| Button feedback and navigation | [Design](../Sources/MaxPlus/Components/Design.swift) and [Interaction](../Sources/MaxPlus/Components/Interaction.swift) supply button styles, icons, mode badges, dots, navigation and key hints. |
| Composer, search, notices and new chat | [ChatControls](../Sources/MaxPlus/Components/ChatControls.swift) contains views that take values and actions. Feature views own the actions. |
| Buttons, switches and progress | [PrecisionControls](../Sources/MaxPlus/Components/PrecisionControls.swift) handles button feedback, accessible switches and activity. |
| Engine facts | [EngineStatus](../Sources/MaxPlus/Engine/EngineStatus.swift) associates the selected profile with current readings. Only the online phase can expose telemetry. A provider may omit optional fields. |
| Public activity | [PresenceSignal](../Sources/MaxPlus/Presence/PresenceSignal.swift) resolves the label, symbol, progress, motion and panel visibility. [Presence](Presence.md) covers privacy and delivery. |
| Fixtures | [Gallery](../Sources/MaxPlus/Gallery) uses production components with synthetic data under the debug compilation flag. |

Use `@Environment(\.tensorTheme)` in a component. Choose a role such as `ui.corner(.card)` or `ui.motion.reveal`. Keep unique illustration geometry and the native sizes of system controls local. Pass an explicit resolved theme into a detached AppKit hosting view. Keep service calls and persistent preferences outside reusable components.

## Desktop workspaces

- **Models** shows the running model, its memory estimate and available engines. Choosing a different engine stages a choice on that card. **Test and use** runs the verified switch. Only a successful check updates the saved selection.
- **Reading** uses MarkdownUI for the document and Highlight.js for local syntax highlighting. Code wrapping is a display preference. Completed math and latex fences and standalone display delimiters are typeset by [FormulaRenderer](../Sources/FormulaRenderer/main.swift). The helper takes bounded input through stdin and emits a monochrome PNG. Unavailable, malformed, oversized and unsupported equations keep their source. Inline dollar signs and inline LaTeX remain text. No model output becomes executable code. Copy and export keep the original answer.
- **Model inventory** uses [LocalModelCard](../Sources/MaxPlus/Models/LocalModelCard.swift) for installed checkpoints. ModelFit provides planning estimates. A saved local reply check or an active engine reading supplies observed throughput. Declared vision metadata alone does not verify an image response.
- **History** accepts same-process drags only. Drop a saved conversation on the pin target or above or below a pinned row. Pinned order lives in the encrypted library. Older records with no rank keep date order. Use the context menu to pin, unpin or move to the top. Temporary chats never enter the saved list.
- **Recovery** uses static, operation-specific matrix marks. A short failure label fits the menu capsule while accessibility and notifications keep the full description. The theme respects increased contrast, reduced transparency and reduced motion.

## Verify

Run the [native snapshot comparison](../Benchmarks/Interface/README.md) for the actual library, reading and recovery views. Gallery concepts remain separate from these production references.

Run `swift test` for the offline suite. [MotionTests](../Tests/MaxPlusTests/MotionTests.swift) covers ink limits, progress, event handling, audio buffers and quiet states. Run `python3 -B Build/test_activity.py` with the runtime Python environment to check both routers and their HTTP handlers with local fixtures. [InterfaceTests](../Tests/MaxPlusTests/InterfaceTests.swift) covers the default geometry, independent overrides, accessibility and activity precedence. [EngineStatusTests](../Tests/MaxPlusTests/EngineStatusTests.swift) covers disconnected services, imported models, optional fields and live measurements.

For a reproducible visual review, use a fresh output folder. The process closes after capturing five screens for each direction, the component reference, a failed download, a custom theme and the Appearance pane. Times and petal positions vary between runs.

```sh
mkdir -p .build/interface-review
TENSOR_GALLERY_SNAPSHOTS="$PWD/.build/interface-review" swift run MaxPlus --gallery
```

The separate debug preview driver captures actual native views with fixture data. Its panels include onboarding, library, Settings, chat, memory, engine and menu states.

Before shipping, check light and dark mode, keyboard focus, the narrowest supported window and a locked session. Verify notification delivery separately on a Mac with the appropriate permission.
