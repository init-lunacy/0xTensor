# Getting started

[Overview](../README.md) · [Documentation](README.md) · [Model Studio](Studio.md)

Choose the route that matches what you have. You can explore the search logic without installing an inference engine.

| What you have | What you can do |
| --- | --- |
| Apple silicon and macOS 26+ | [Install the Mac app](#install-the-mac-app) and choose a model or run offline comparisons |
| Source and Xcode | [Run a simulation](#run-a-simulation), check an agent proposal or run the Swift tests |
| The installed app and its configured runtime | [Open Studio](#open-studio) and run live comparisons |
| Source, the Max Plus installation and compatible weights | [Build the native app](#build-the-native-app) for that installation |

## Install the Mac app

[Download 4.0 Beta 1 for Mac](https://github.com/init-lunacy/0xTensor/releases/download/v4.0.0-beta.1/0xTensor.dmg) · [Checksum](https://github.com/init-lunacy/0xTensor/releases/download/v4.0.0-beta.1/0xTensor.dmg.sha256) · [Release notes](https://github.com/init-lunacy/0xTensor/releases/tag/v4.0.0-beta.1) · [Stable version](https://github.com/init-lunacy/0xTensor/releases/latest)

**Requirements** · An Apple silicon Mac with macOS 26 or later. The 225 MiB disk image includes the app and runtime. Model weights download separately after you choose a model.

**Signing** · Build 22 is ad hoc signed and has no Apple notarization. If macOS blocks it, first [verify the download](#verify-or-build-the-disk-image). If you trust the source and macOS says it cannot verify the developer, follow [Apple’s instructions for opening an app](https://support.apple.com/en-us/102445) under **System Settings → Privacy & Security**. Stop if macOS reports malware, damage or tampering. You can also build from source.

1. If upgrading, quit the previous app when idle. Keep a copy of it and leave Application Support and Keychain items in place. Open **0xTensor.dmg**, drag the app into **Applications**, eject the disk and open 0xTensor from Applications.
2. If prompted, confirm that the request is from the app you installed before granting Keychain access. The executable can appear as **MaxPlus**. Existing encrypted chats use the original archive key. A new locally signed build can trigger a new prompt.
3. Choose a [smaller text model](#choose-a-smaller-model-in-40), **Explore offline**, or follow the starter steps below. If you already have the starter models, the app checks them and starts your saved choice. If it reports missing or changed managed files, use **Update or repair…** on the setup screen or in **Models → Downloads**. [Update and rollback guide](Updates.md)

![0xTensor disk image showing the drag to Applications](Media/install-4.png)

### Install the starter pair

1. Choose **Max Plus** for the calibrated profile with Heretic edits, or **Swift Imprint** for the original checkpoint. The edits can make Max Plus less likely to refuse requests. Both share the Swift Qwen4 35B-A3B base, vision encoder and DFlash2 draft.
2. Click **Download and start**. Allow 48 GB of free space on the internal APFS volume and 32 GB or more of unified memory. The first download is about 29 GB. You can pause and resume it.
3. Once chat says **Ready**, try “Use Python to calculate 814 × 27.” Look for **21,978**. Click the activity indicator to check which tool ran.

![First launch with the starter models and alternative setup paths](Media/setup-4.png)

### Choose a smaller model in 4.0

1. Choose **Browse Hugging Face models** on first launch, or **Models** in the sidebar. Opening Discover sends the displayed search to Hugging Face. Public listings need no account.
2. Search by name or paste a model ID. Choose **Fits my Mac** to check variants from the current result page against memory and free disk space. Fit is an estimate. Inspect the model card and license before choosing **Install**. **Compare** shows two variants side by side.
3. Initial runtime setup downloads 156 MB of browser tools and needs about 4 GB of scratch space in addition to the model. Single-file GGUF uses the included llama.cpp. MLX-LM text models add about 86 MB of verified packages. A Splash import requires a matching DFlash2 draft. Vision remains available with the starter profiles.
4. **Downloads** shows the active transfer. Pause, resume or discard it there. After installation select **Library → Test and use**. A short local response is required to save the choice. The test uses a synthetic prompt and checks that a reply was generated. **Tune** opens Autopilot with the available controls on supported hardware. Quality testing remains a separate step. Tuning requires at least 16 GB of memory.

See [Hugging Face downloads](Hub.md) for trust boundaries and [updates and recovery](Updates.md) for component repair and rollback.

### Use the workspace

**Model Studio** is the workspace for tuning, testing and switching models. Press **⌥⌘M** and use **Model & engine** to switch between installed profiles. Choose **Autopilot** for a guided comparison, or **Weight editor** to build a separate calibrated copy. The **Benchmarks** tab compares search strategies. For example, **Adaptive** is optimizer revision 3.2 and **Controlled** is revision 3.4. Those numbers identify research methods in saved experiments.

**Explore offline** skips setup. Run **Benchmarks → Run comparison** or open **Agent research** to [connect an agent](AgentGuide.md). Use **Set up local AI…** to return to the picker.

### What setup installs

The disk image contains the runtime, tuned Metal library, tool service and local web app. Starter setup downloads the original model and draft from Hugging Face, the projection pack from GitHub, and browser components from PyPI and Google. See [sources and notices](../THIRD_PARTY.md). Downloads are checked against a [pinned catalog](../Build/Distribution/Catalog.json). The app shares unchanged model files using APFS clones. Finder may report a larger logical size than the additional space used.

The managed installation lives in `~/Library/Application Support/0xTensor/Local-v1`. Its parent holds partial downloads until setup succeeds. Chat history and experiment records are [stored separately](../SECURITY.md). Local chat works offline after setup. Web, Browser and Deep research require network access. In 4.0, the lightweight installation uses a sibling `Core-v1` folder and the optional MLX-LM provider uses `Providers`. The portable build includes llama.cpp. Configured builds can still use their pinned Docker binary.

### Connect an existing runtime

If you already have the original layout, select **Use an existing installation…** and choose the **Heretic Max Plus** folder. 0xTensor checks the [reference hashes](../Build/Reference) for both engine trees. This choice applies to the current session. Quit other builds before connecting because they share the chat library, research inbox and engine ports.

### Verify or build the disk image

To check the download, save **0xTensor.dmg** and **0xTensor.dmg.sha256** in the same folder and run the following command there. Expect `0xTensor.dmg: OK`. The checksum detects corruption. It does not establish who built the app.

```sh
shasum -a 256 -c 0xTensor.dmg.sha256
```

To build the public DMG yourself, use Xcode with Swift 6.2 or later and the macOS 26 SDK, plus Python 3. Run the following from the repository root. The output is in `.build/dist/`.

```sh
python3 -m venv .build/dmg-venv
.build/dmg-venv/bin/python3 -m pip install -r Build/DMG/requirements.txt
zsh Build/dmg.zsh
```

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

1. Launch **0xTensor**. Allow file access to your configured installation if prompted. An existing encrypted chat library may require Keychain approval.
2. Wait for **Ready**. In **Local**, try “Use the calculator to multiply 814 by 27.” The expected answer is **21,978**.
3. Press **⌥⌘M** or choose **Model Studio** in the sidebar. **Benchmarks → Run comparison** exercises the simulator without switching the chat model.
4. For live tuning, leave the shared web client idle and connect power. Follow the [Autopilot walkthrough](Auto/Autopilot.md). For a manual comparison, use [Optimize](Studio.md#choose-what-to-compare).

<p align="center">
  <a href="Media/model.jpg"><img src="Media/model.jpg" width="375" alt="The Model and engine page with the default Heretic Focus profile"></a>
  <a href="Media/weights.jpg"><img src="Media/weights.jpg" width="375" alt="The Weight editor showing precision and group size for a separate checkpoint"></a>
</p>

## Build the native app

This section covers the developer build for an existing installation. To build the public app with guided setup, follow [Verify or build the disk image](#verify-or-build-the-disk-image) instead. The configured build also supports a local llama.cpp binary if detected at build time.

The reference environment is an Apple M4 with 32 GB of unified memory. The app targets macOS 26 or later. Use full Xcode with the macOS 26 SDK, Swift 6.2 or later, Python 3 and the macOS signing tools. The first Swift package build needs access to the pinned dependencies or a populated cache.

### Required local layout

The release builder reads both runtime trees. The default chat profile uses Heretic Focus and its matching draft. Keep the installed trees together under a common parent.

```text
parent/
├── 0xTensor/          this checkout, any folder name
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
app="$PWD/.build/release-bundle/0xTensor.app"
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
