<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Media/studio-dark.jpg">
  <img src="Docs/Media/studio.jpg" alt="0xTensor for Mac. An example local chat plots twelve weeks of running distances in an interactive chart." width="100%">
</picture>

<p align="center">
  <strong>0xTensor 4.0 Beta 2</strong> &nbsp; · &nbsp; macOS 26+ &nbsp; · &nbsp; Apple silicon &nbsp; · &nbsp; <a href="LICENSE">MIT</a>
</p>
<p align="center">
  <a href="https://github.com/init-lunacy/0xTensor/releases/download/v4.0.0-beta.2/0xTensor.dmg"><strong>Download the beta for Mac ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/init-lunacy/0xTensor/releases/tag/v4.0.0-beta.2">Release notes</a> &nbsp; · &nbsp;
  <a href="Docs/GettingStarted.md">Setup</a> &nbsp; · &nbsp;
  <a href="Docs/README.md">Docs</a>
</p>

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="Resources/Bloom.png">
  <img src="Docs/Media/bloom.gif" align="right" width="74" height="74" alt="Precision Bloom turns one petal clockwise and settles">
</picture>

**0xTensor** is a native Mac app for chatting with local models on Apple silicon. Choose a model and a compatible engine, work with files and local tools, and continue on iPhone with matching development builds.

**What the download includes.** 4.0 Beta 2 is the Mac app with local dictation. Live voice calls and the iPhone companion need a build from source. Model Studio, Auto Tune and the research agents are retired, and earlier research is kept in the [research archive](Archive/Research/README.md). Some screenshots show older builds.

**Before you install** · Apple silicon, macOS 26 or later, and a 980 MB download that includes the dictation model. This beta is ad hoc signed and has no Apple notarization. macOS may block it. [Installation and verification](Docs/GettingStarted.md#install-the-mac-app) · [SHA-256](https://github.com/init-lunacy/0xTensor/releases/download/v4.0.0-beta.2/0xTensor.dmg.sha256) · [Stable release](https://github.com/init-lunacy/0xTensor/releases/latest)

## From download to first chat

<p align="center">
  <a href="Docs/Media/install-4.png"><img src="Docs/Media/install-4.png" width="400" alt="Disk image layout with 0xTensor on the left and Applications on the right"></a>
  <a href="Docs/Media/setup-4.png"><img src="Docs/Media/setup-4.png" width="400" alt="First launch offers Max Plus, Swift Imprint, Hugging Face and offline exploration"></a>
</p>

1. [Download the disk image](https://github.com/init-lunacy/0xTensor/releases/download/v4.0.0-beta.2/0xTensor.dmg), drag **0xTensor** to **Applications**, eject the disk and open the app. No Terminal or Homebrew required.
2. Choose one of the paths below. The app handles the runtime and downloads.
3. When chat says **Ready**, try “What is 814 × 27?” The answer is **21,978**. With Max Plus, click the activity indicator to inspect the calculation.

| Start with | Best for | What you need |
| --- | --- | --- |
| **Max Plus** or **Swift Imprint** | Chat with images, PDFs and local tools | 32 GB unified memory, 48 GB free on APFS and a shared 29 GB download |
| **Browse Hugging Face models** | Smaller text models in GGUF or MLX-LM format | Space for the model plus about 4 GB for setup. [Check compatibility](Docs/EngineProviders.md) |
| **Explore offline** | Browse the local model Library before setup | No model download |

## Continue on iPhone

**Needs Xcode.** The iPhone app isn’t in the download or on the App Store, so you build it from source. Then open **Connect iPhone** in the Mac sidebar, enable sharing, then tap **Scan Mac code** on the unlocked phone. Compare six digits before approving. Both devices need the same Wi-Fi.

Keep Max Plus on the Mac and use the phone for chat, dictation, camera input or speech playback. The Mac controls access. The iPhone keeps encrypted drafts for recovery. No cloud history or public server is required.

[Pair and troubleshoot](Docs/Continuity.md#pair) · [Choose where speech runs](Docs/Voice.md#placement-and-turns)

## Talk to your model

**Source builds with the speech pack.** Click the waveform in a chat and start talking. The Mac transcribes, thinks and speaks without a cloud service.

- **Pause to think.** A small local model judges whether you sounded finished.
- **Speak over a reply.** It stops to listen. A quick “yeah” lets it carry on, and anything else takes the turn.
- **Pick up where you left off.** The model knows how much of its reply you actually heard.

[How calls work](Docs/Voice.md#live-voice) · [Build the speech pack](Build/Phonon/README.md)

## Find a model that fits

Open **Models** and search Hugging Face. **Fits my Mac** estimates memory and storage for variants on the current page. Compare two options, review the license and select **Install**. After the download, choose **Library → Test and use**. The app checks for a local reply before saving the new default.

[![0xTensor showing two GGUF quantizations with download sizes and estimated memory use on an Apple M4](Docs/Media/models-4.png)](Docs/GettingStarted.md#choose-a-smaller-model-in-40)

[Browse and install models](Docs/Hub.md) · [Updates and repair](Docs/Updates.md) · [Historical verification](Archive/Research/README.md)

## Chat with files and code

Ask a question about a PDF, attach an image or use the local calculator, Python and SymPy tools. With **Settings → Answers → Interactive answers** enabled, a reply can include charts, sliders or checklists. You can explore them without sending another message.

<p align="center">
  <a href="Docs/Media/building-4.png"><img src="Docs/Media/building-4.png" width="400" alt="The app shows a chart placeholder while the answer streams"></a>
  <a href="Docs/Media/chart-4.png"><img src="Docs/Media/chart-4.png" width="400" alt="The completed weekly distance chart with interactive point selection"></a>
</p>

![A sample Swift conversation in dark mode with syntax highlighting, a copy button and pinned chats](Docs/Media/code.jpg)

## Choose search and voice providers

Use Exa, Wikipedia or your own SearXNG instance for web searches. Dictate a question on device or have a reply read aloud with a macOS voice or a local speech server.

<p align="center">
  <a href="Docs/Media/search.jpg"><img src="Docs/Media/search.jpg" width="375" alt="Web search settings for Exa, Wikipedia and a local SearXNG server"></a>
  <a href="Docs/Media/voice.jpg"><img src="Docs/Media/voice.jpg" width="375" alt="Voice settings with installed Mac voices, a local speech server option and on-device dictation"></a>
</p>

**Local** keeps generation on the Mac. **Web**, **Deep research** and **Browser** can contact outside services. The native app encrypts saved conversations and attachments using a key held in macOS Keychain. The shared inference engine manages its own cache.

[Search providers](Docs/Search.md) · [Voice](Docs/Voice.md) · [Interactive answers](Docs/Widgets.md) · [Privacy and security](SECURITY.md)

## Inside the project

| I want to… | Start here |
| --- | --- |
| Build or troubleshoot the app | [Getting started](Docs/GettingStarted.md) |
| Trace a chat or a model switch in Swift | [Architecture and code map](Docs/Engineering.md#start-here) |
| Reproduce the measurements | [Verification and historical research](Docs/README.md#research-and-verification) |
| Change the app or add a test | [Contributing](CONTRIBUTING.md) |

<sub>Captured in earlier native Mac builds with sample conversations. [Screenshot details](Docs/Media/README.md)</sub>

[MIT license](LICENSE) · [Third-party software and model files](THIRD_PARTY.md) · [Release notes](https://github.com/init-lunacy/0xTensor/releases/tag/v4.0.0-beta.2)
