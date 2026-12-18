# Getting started

[Overview](../README.md) · [Documentation](README.md) · [Model Studio](Studio.md)

Choose the route that matches what you have. You can explore the search logic without installing an inference engine.

| What you have | What you can do |
| --- | --- |
| Source and Xcode | [Run a simulation](#run-a-simulation), check an agent proposal or run the Swift tests |
| The installed app and its configured runtime | [Open Studio](#open-studio) and run live comparisons |
| Source, the Max Plus installation and compatible weights | [Build the native app](#build-the-native-app) for that installation |

## Run a simulation

Use an Apple silicon Mac with Xcode, Swift 6.2 or later and the macOS 26 SDK. From the root of the checkout, run

```sh
zsh Benchmarks/build.zsh
.build/OptimizerBench research guide
.build/OptimizerBench research check < Docs/Auto/Studio35/Proposal.json
```

The build script uses the Swift compiler and the [shared source list](../Build/optimizer-sources.zsh). It needs no model files, API key or live service. The first build may take a minute.

The final command writes JSON. Look for `comparison.cases` equal to 96. The example gives 21 wins, 12 losses and 63 ties. The [saved check](Auto/Studio35/Check.json) contains per-family results. One successful simulation is only a reason to investigate further.

To change the example, copy [Proposal.json](Auto/Studio35/Proposal.json), edit the hypothesis and formula, then pass your copy to the same command. See the [formula reference](AgentGuide.md#invent-a-search-policy). The check runs locally and leaves your inbox unchanged.

## Open Studio

1. Launch **Max Plus Studio 3.5**. Allow file access to your configured installation if prompted. An existing encrypted chat library may require Keychain approval.
2. Wait for **Ready**. In **Local**, try “Use the calculator to multiply 814 by 27.” The expected answer is **21,978**.
3. Press **⌥⌘M** or choose **Model Studio** in the sidebar. **Benchmarks → Run comparison** exercises the simulator without switching the chat model.
4. For live tuning, leave the shared web client idle and connect power. Follow the [Autopilot walkthrough](Auto/Autopilot.md). For a manual comparison, use [Optimize](Studio.md#choose-what-to-compare).

<p align="center">
  <a href="Media/model.jpg"><img src="Media/model.jpg" width="375" alt="The Model and engine page with the default Heretic Focus profile"></a>
  <a href="Media/weights.jpg"><img src="Media/weights.jpg" width="375" alt="The Weight editor showing precision and group size for a separate checkpoint"></a>
</p>

## Build the native app

**This checkout contains the Mac client and optimizer.** The model server, its web frontend, inference runtimes, model weights and calibration inputs are separate. If you only have this repository, use the simulation or [Swift tests](../CONTRIBUTING.md#run-the-checks). Importing a GGUF does not replace the runtime.

The reference environment is an Apple M4 with 32 GB of unified memory. The app targets macOS 26 or later. Use full Xcode with the macOS 26 SDK, Swift 6.2 or later, Python 3 and the macOS signing tools. The first Swift package build needs access to the pinned dependencies or a populated cache.

### Required local layout

The release builder reads both runtime trees. The default chat profile uses Heretic Focus and its matching draft. Keep the installed trees together under a common parent.

```text
parent/
├── Max Plus Studio 3.5/          this checkout, any folder name
├── Heretic Max Plus/
│   ├── Start Heretic Max Plus.command
│   ├── app/                     engine, router and web assets
│   └── runtime/                 Python, Splash, server and notices
├── Swift Local/
│   ├── runtime/                 stock engine and launcher
│   └── models/Qwen4-35B-A3B-DFlash2/
└── Heretic Focus/
    └── models/Heretic-Focus/
```

The [bundle script](../Build/bundle.zsh) and [manifest generator](../Build/metadata.py) show the precise inputs. Additional profiles use their own folders. The [weight editor](Calibration.md) needs the original adapter, calibration captures and pinned model files. The GGUF path also needs the local llama.cpp binary detected at build time.

### Build and verify

From the checkout root, with the layout above, run

```sh
swift package resolve
zsh Build/bundle.zsh release
app="$PWD/.build/release-bundle/Max Plus Studio 3.5.app"
codesign --verify --deep --strict "$app"
open "$app"
```

If the checkout lives elsewhere, set `MAX_PLUS_HOME` to the absolute path of the **Heretic Max Plus** directory before building. The companion folders still need to sit alongside that directory. The build records the backend path, hashes local dependencies and signs the app on this Mac. Rebuild after moving the backend. Launch the bundle so the helpers, manifests and permission descriptions are present.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| The build asks for the Max Plus folder | Verify the executable launcher and `MAX_PLUS_HOME`. The simulator is independent of this folder. |
| The build cannot find a stock runtime file | Check the sibling **Swift Local** tree, even if you normally use the tuned engine. |
| Studio reports a port conflict | Quit other Max Plus builds or stop your own external launcher. The app uses loopback ports 8863 and 8864. |
| The history cannot open | Check the Keychain prompt and choose **Try again**. Keep the existing key and encrypted library together. |
| A trial offers no winner | Confirm that protection was enabled, then inspect the limits, control drift, tool scores and timing uncertainty. |
| The model lacks vision, tools or rate readings | Support varies by model and backend. Verify the capability with a separate task. |

[Security and data boundaries](../SECURITY.md) · [Engineering guide](Engineering.md) · [Documentation index](README.md)
