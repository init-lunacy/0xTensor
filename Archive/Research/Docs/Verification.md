> **Historical verification** · See the [build 15 report](Build15.md) for Studio 3.5.

# Version 1.3 · 17 December 2026

The installed release passed strict signature verification. The Desktop shortcut still resolves to the installed bundle. Its scoring helper reproduced the previous Full grid and checked control decisions byte for byte. The Swift suite ran 36 passing cases and skipped three optional live tests. The [interface review](Interface/Review.md) used native preview windows and in-memory sample chats. The installed update has not had a cold start during the paused benchmark.

The paired process identity check matched the previous executable and working-directory lookup across 12 samples on the local Python listeners. Median time for this part of request verification went from 95.73 ms under load to 0.094 ms. The earlier idle external lookup measured 23.46 ms. The independent listener and owner check still runs. These timings do not measure model throughput.

The [adaptive checkpoint](Auto/Adaptive/Progress.md) includes the first 37 screening rows and seven second-round rows. The new version accepts this checkpoint for resuming and rejects it as a completed result. The original default remains in place.

# Full grid and cold start · 17 December 2026

The installed 1.2 app reached Ready following Documents approval. After a normal quit the app process and both listeners were absent. Opening the Desktop shortcut at 17:54:52 started the headless launcher at 17:54:53 and the engine was ready at 17:55:11, with loopback listeners on 8863 and 8864. No Terminal or browser was needed. This measures a process cold start with existing caches.

The [Full grid report](Auto/FullGrid/Results.md) documents the 1.2 adapter incompatibility, the clean 1.2.1 development run and all 1,356 replies. The release and development resource directories compared identically. Both signed scoring helpers reproduced the same decision. The Swift suite passed 29 tests with three optional live tests skipped. The adapter tests passed under both bundled Python runtimes using `python3 -B -m unittest Build.test_adapter` with the corresponding runtime executable.

The 1.2.1 update replaced the installed bundle with version 1.2 preserved as a backup. Its signature passed strict verification, and the installed helper reproduced the Full grid decision byte for byte. With both ports idle, the Desktop shortcut opened at 19:10:41. The app launched its own headless service at 19:10:43 and reported the engine started at 19:11:03. The same two loopback listeners were live.

# Version 1.2 · Auto Tune

The installed 1.1 application completed a cold start after Keychain approval. It measured 106 local prompts directly from Model Studio. The new controller then screened three challengers with eight independent prompts each and measured two finalists on all 106 prompts. A second full reference run checked timing drift. The 448 replies exclude warm-ups. The [checked results](Auto/Control.md) keep the original profile.

The [offline test log](Auto/OfflineTests.log) covers the expanded model selection, closing control, reference preservation, original-subset protection and vault checks. 29 cases ran, and three live tests from the earlier integration suite were disabled. The new closed-loop decision was also replayed with the actual 448 observations and inspected in the native results view. The speed comparisons are single runs and workload-specific.

# Release verification · Max Plus 1.1 · 17 December 2026

## Installed client and startup

The idle Terminal-launched Max Plus instance was stopped after its identity and active request list were checked. Both 8863 and 8864 were verified free. Launching the installed 1.0 app at 16:41:00 brought up the real model and chat service at 16:41:19. Its process tree showed Max Plus → Guardian → launcher with --headless → engine and chat service. The app did not open Terminal or a browser. Quitting released both ports. This is a process cold start on a running Mac with model files and persistent caches already installed. It does not represent a reboot or empty filesystem cache.

Version 1.1 passed release compilation and deep signature verification including its signed helper. The installed copy matched the release bundle. The user’s Desktop shortcut still points to it. The updated window appeared, but its read of the old Keychain item was waiting for macOS authorization. Documents access may also be requested. The updated app’s packaged supervisor was cold-started separately for the final tests, then shut down. The integrated Studio exercise used the debug build with no user history. After approval, the installed 1.1 client passed a complete restart. No app process or listeners remained at 17:06:21. The native launcher started at 17:06:35 and reached Ready at 17:06:52. The app owned both processes, opened the library and completed all 106 items from the native Studio interface. No Terminal or browser launch was required.

## Client comparison

- [Reasoning and timing](Comparison.md) covers two alternating passes of 14 prompts on both clients. Both scored 28/28. A real web rendering bug surfaced in an initial run. When a tool disclosure preceded the reasoning disclosure, JavaScript could look for the reasoning element in the wrong panel. The original HTML was backed up, a dedicated selector was added, and all 56 measurements were collected again.
- [Sustained generation](Sustained.md) uses the updated Swift transport and the actual web JavaScript. Both returned 8/8 matching sequences. The median engine-reported rate on these predictable prompts differed by under 0.5%.
- The Swift benchmark excludes SwiftUI drawing. The web side includes the web completion function and its DOM updates in isolated WebKit. The shared model and caches make these paired client comparisons. No general model-quality conclusion follows from repeated familiar prompts.

## Studio and weight checks

A real debug run called the Studio controller, shut down its own engine, built a group-32 4-bit checkpoint in Application Support, restarted Max Plus, compared effort levels, switched engines and restored the original default. Separate measurements were taken in different engine sessions and should not be interpreted as a controlled single-variable weight benchmark.

| Run | Correct | Median | Selection |
|---|---:|---:|---|
| [Max Plus Auto](SmokeEffort.json) | 4/4 | 3.13 s | Selected |
| [Max Plus Low](SmokeEffort.json) | 4/4 | 3.85 s | Eligible |
| [4-bit group 32, stock Metal, NVFP4](SmokeCalibration.json) | 3/4 | 4.12 s | Failed the 100% floor |

The installed command helper reproduced the eligible winner and rejected the below-floor run. These early records predate the optional decode-rate priority and replay with weight zero. The separate [group-64 reproduction](Calibration.md) matched the prior M4 edited weight file byte for byte and rejected a corrupted fixture. The full 106-prompt option is available. It was not used to choose a new default.

## Other checks

[All 24 tests](Tests.log) passed in a serial run. Live tests covered calculator, restricted Python, SymPy, images, PDFs, Wikipedia, Browser, Web and Deep research. Tests also checked plan validation, ranking, cancellation, history integrity, voice pressure handling, local network bounds and widget validation. The installed app and project previews were checked in the Mac UI. The studio preview includes the real rejected test result. Conversation previews use illustrative fixture data.

The local SearXNG and external loopback speech connections were not tested with live servers. Microphone recording, live audio playback, device authentication, menu bar behavior across displays, and every possible engine/model combination were not exercised. The native top-of-screen indicator is a public AppKit panel.

## Prior 1.0 release record

Version 1.0, Apple silicon M4, macOS 26. The installed copy is in the user's Applications folder. The Desktop entry points to that copy.

| Check | Observed |
|---|---|
| Optimized release | SwiftPM release build succeeded. Installed bundle passed strict signature verification. |
| Mac launch | Opened the installed application and verified the main window, Local mode, Auto effort and an existing server connection. |
| Native request | In temporary chat, Return submitted 314 × 82. The model woke from idle. The calculator trace and visible answer both showed 25748. |
| Engine status | The keyboard shortcut opened the live panel. It reported existing web server ownership, memory, pressure, thermal state, session speed and draft acceptance. |
| Quit and reopen | The original service process remained available. The app reconnected and the temporary exchange did not appear in the library. |
| Seven offline tests | Passed across encrypted storage and recovery, wire format, event parsing, privacy rules, temporary history, launcher lifetime, and cancellation with retry and lock. |
| Local integration | Verified actual Calculator, Python and SymPy actions plus the expected image color and reference code from a PDF. |
| Public integration | Fixed example.org prompts produced 1 Browser source, 5 Web sources and 5 Deep research sources. The browser answer included the expected heading. |
| Appearance | Inspected light, dark, narrow and populated views with fixtures. Inspected the installed dark window during a live response. |

Nine Swift Testing cases passed across separate runs. Online availability, latency and results can vary. This release check covers the client and service integration. It is not a new model accuracy or performance benchmark.
