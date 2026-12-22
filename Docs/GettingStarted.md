# Getting started

[Overview](../README.md) · [Documentation](README.md) · [Research archive](../Archive/Research/README.md)

**Two versions.** The downloadable 4.0 Beta 1 is an older release. The source on `main` is newer. It adds live voice and iPhone development support, and removes Model Studio and research tools. The installation sizes and signing details below describe that downloadable beta.

| What you have | What you can do |
| --- | --- |
| Apple silicon and macOS 26+ | [Install the older Mac beta](#install-the-mac-app) and choose a model |
| Matching development builds on a Mac and iPhone | [Connect iPhone](Continuity.md#pair) from the Mac sidebar |
| Source and Xcode | Run the [contributor checks](../CONTRIBUTING.md#run-the-checks) or [build the native app](#build-the-native-app) |
| A source build with no installed model | Explore offline opens the model Library; **Back to setup** returns to first launch |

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
4. **Downloads** shows the active transfer. Pause, resume or discard it there. After installation select **Library → Test and use**. A short local response is required to save the choice. The test uses a synthetic prompt and checks that a reply was generated. Quality testing remains a separate step.

See [Hugging Face downloads](Hub.md) for trust boundaries and [updates and recovery](Updates.md) for component repair and rollback.

### Use the workspace in a source build

- **Choose an engine.** In **Models → Library**, Automatic shows the engine it would use. It favors a matching previous check when available, then the model default. Where several engines are compatible you can choose one explicitly. Review the configuration, memory estimate and context limit, then select **Test and use**. The choice is saved only after a short local reply succeeds. This checks that the engine runs. It does not rank quality or speed.
- **Resume a download.** Open **Models → Downloads** to see how much is already on disk. Resume uses the saved revision and checks completed files again. Discard only if you want to give up that transfer. If Hugging Face denies access, check the publisher’s terms and use **Hugging Face account** to save or replace a read token in Keychain.
- **Remove a copy.** On an eligible Library card, open **Manage local copy** (•••) and choose **Move local copy to Trash…**. Review the model and size before confirming. This is limited to newly downloaded single-file GGUF copies whose ownership the app can verify. Active models and copies needed for recovery are protected. Starter models, manual imports, older or reused copies and shared runtimes stay in place. Keep the Trash intact if you might need Finder’s **Put Back**. Reopen the Library after restoring. The displayed size is model data, not guaranteed free space.

**Explore offline** opens the model Library without starting a model. Choose **Back to setup** to return to first launch. The old Studio keyboard shortcut, tuning pages, simulator and research inbox are retired; see the [research archive](../Archive/Research/README.md) for historical material.

### What setup installs

The disk image contains the runtime, tuned Metal library, tool service and local web app. Starter setup downloads the original model and draft from Hugging Face, the projection pack from GitHub, and browser components from PyPI and Google. See [sources and notices](../THIRD_PARTY.md). Downloads are checked against a [pinned catalog](../Build/Distribution/Catalog.json). The app shares unchanged model files using APFS clones. Finder may report a larger logical size than the additional space used.

The managed installation lives in `~/Library/Application Support/0xTensor/Local-v1`. Its parent holds partial downloads until setup succeeds. The encrypted chat library keeps its [existing storage location](../SECURITY.md). Archived experiment files are left in place. Local chat works offline after setup. Web, Browser and Deep research require network access. In 4.0, the lightweight installation uses a sibling `Core-v1` folder and the optional MLX-LM provider uses `Providers`. The portable build includes llama.cpp. Configured builds can still use their pinned Docker binary.

### Connect an existing runtime

If you already have the original layout, select **Use an existing installation…** and choose the **Heretic Max Plus** folder. 0xTensor checks the [reference hashes](../Build/Reference) for both engine trees. This choice applies to the current session. Quit other builds before connecting because they share the chat library and engine ports. The current source uses an app-paired router and keeps the prior runtime intact; switching still requires verified ownership and compatible files.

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

The [bundle script](../Build/bundle.zsh) and [manifest generator](../Build/metadata.py) show the precise inputs. Additional profiles use their own folders. The GGUF path also needs the local llama.cpp binary detected at build time.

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

## Replace or remove the app

Quit the Mac app and let its engine stop. Keep the working app bundle as a rollback copy until the replacement opens your history and answers a local question. Run only one copy at a time. The app carries its matching router, so going back to the prior app restores its launch behavior without patching your local engine.

To remove just the app, move the closed bundle to the Trash. Leave the following items in place by default.

- Keep the encrypted chat library, its attachments and its Keychain key together. Losing the key can make history permanently unreadable. Verify a restorable backup before considering any separate data cleanup.
- Model files, imports, shared runtimes, pending transfers and migration backups live separately. A weight size in Models estimates model data, not space you can safely reclaim. Keep any files a previous version might need.
- If you are leaving permanently, revoke paired iPhones from the Mac before quitting. Removing the app does not clear browser history or site data. Preserve any wanted conversations in the same browser profile and origin. Manage any locally installed certificate separately.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| The build asks for the Max Plus folder | Verify the executable launcher and `MAX_PLUS_HOME`. The portable build has a separate setup path. |
| The build cannot find a stock runtime file | Check the sibling **Swift Local** tree, even if you normally use the tuned engine. |
| The app reports a port conflict | Quit other Max Plus builds or stop your own external launcher. The app uses loopback ports 8863 and 8864. |
| The history cannot open | Check the Keychain prompt and choose **Try again**. Keep the existing key and encrypted library together. |
| The model lacks vision, tools or rate readings | Support varies by model and backend. Verify the capability with a separate task. |

[Security and data boundaries](../SECURITY.md) · [Engineering guide](Engineering.md) · [Documentation index](README.md)
