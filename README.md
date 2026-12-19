<picture>
  <source media="(prefers-color-scheme: dark)" srcset="Docs/Media/studio-dark.jpg">
  <img src="Docs/Media/studio.jpg" alt="0xTensor for Mac. An example local chat plots twelve weeks of running distances in an interactive chart." width="100%">
</picture>

<p align="center">
  <strong>0xTensor</strong> &nbsp; · &nbsp; macOS 26+ &nbsp; · &nbsp; Apple silicon &nbsp; · &nbsp; <a href="LICENSE">MIT</a>
</p>
<p align="center">
  <a href="https://github.com/init-lunacy/0xTensor/releases/latest/download/0xTensor.dmg"><strong>Download for Mac ↓</strong></a> &nbsp; · &nbsp;
  <a href="Docs/GettingStarted.md">Setup</a> &nbsp; · &nbsp;
  <a href="Docs/AgentGuide.md">Agents</a> &nbsp; · &nbsp;
  <a href="Docs/README.md">Docs</a>
</p>

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="Resources/Bloom.png">
  <img src="Docs/Media/bloom.gif" align="right" width="74" height="74" alt="Ten petals turning independently, as they do while a comparison runs">
</picture>

**0xTensor** is a native Mac app for chatting with local models and tuning them on Apple silicon. Choose how much you care about accuracy, response time and memory. Model Studio tests configurations against the same questions and shows you where each one gained or lost ground.

## From download to first chat

1. [Download the DMG](https://github.com/init-lunacy/0xTensor/releases/latest/download/0xTensor.dmg), drag **0xTensor** into Applications and open it.
2. Choose **Max Plus** for the tuned profile or **Swift Imprint** for the original checkpoint. Both use Swift Qwen4 35B-A3B.
3. Click **Download and start**. 0xTensor sets up both profiles, the local engine, vision, math tools and browser. When chat opens, try “Use Python to sum the first 100 squares.”

**For local chat** you’ll need an Apple silicon Mac with macOS 26+, at least 32 GB of unified memory, 48 GB of free APFS storage and a 29 GB first download. Both profiles share the same base weights. No Terminal, Homebrew or model account is needed. Choose **Explore offline** to try Benchmarks and Agent research without the download.

The app is ad hoc signed and has no Apple notarization. macOS may block it. [Installation and verification](Docs/GettingStarted.md#install-the-mac-app) · [Sources and licenses](THIRD_PARTY.md)

## Try the optimizer

To try a policy of your own, import the [example proposal](Docs/Auto/Studio35/Proposal.json) in **Agent research** and click **Check proposal**. You can also run the same check from source with Swift 6.2 and the macOS 26 SDK.

```sh
zsh Benchmarks/build.zsh
.build/OptimizerBench research check \
  < Docs/Auto/Studio35/Proposal.json
```

This compares a proposed search policy with the Controlled planner (revision 3.4) across **96 paired simulations**. In the [recorded result](Docs/Auto/Studio35/Check.json), the proposal did better in 21 cases, worse in 12 and tied in 63. A [larger replication](Docs/Auto/Studio35/Report.md) found no reliable gain, so the original planner stayed in place.

![Optimizer Bench comparing seven search strategies on 32 simulated problems. The bars show how much of the possible improvement each strategy retained.](Docs/Media/bench.jpg)

The app’s **Benchmarks** tab runs the separate comparison shown above. Each simulated problem has a known best configuration. A score of 94.2% means the planner recovered that share of the available improvement after validation. Model accuracy is measured separately on live questions.

## Tune a model on your Mac

After setup, open **Model Studio** with <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>M</kbd>. Start in **Optimize** to set your priorities, then open **Autopilot** to choose a model and a search budget.

<p align="center">
  <a href="Docs/Media/priorities.jpg"><img src="Docs/Media/priorities.jpg" width="375" alt="Optimize with an accuracy floor, memory limit and adjustable priorities for five metrics"></a>
  <a href="Docs/Media/autopilot.jpg"><img src="Docs/Media/autopilot.jpg" width="375" alt="Autopilot with Heretic Focus, two Splash engines and a Balanced budget of 16 pilots"></a>
</p>

1. **Screen a few settings.** Choose **Quick** and turn off **Protected benchmark** for a short trial. Studio can show promising settings, but this run cannot select a replacement.
2. **Check a serious candidate.** Choose **Balanced** and turn protection back on. Finalists answer 106 questions twice. Studio checks the original 14 questions and required tools separately.
3. **Review the tradeoffs.** In **Experiments**, compare accuracy, first visible text, total time and peak memory. Applying a validated winner takes a separate confirmation.

On the [M4 test machine](Docs/Auto/Studio34/Report.md#live-m4-audit), halving the reasoning allowance cut total time from 69.28 to 44.86 seconds across 16 replies. It also cost one correct answer. Studio kept the existing configuration.

[Walk through Autopilot](Docs/Auto/Autopilot.md) · [Check model compatibility](Docs/Auto/Autopilot.md#what-studio-can-change) · [Understand weight calibration](Docs/Calibration.md)

## Chat with files and code

Ask a question about a PDF, attach an image or use the local calculator, Python and SymPy tools. With **Settings → Answers → Interactive answers** enabled, a reply can include charts, sliders or checklists. You can explore them without sending another message.

![A sample Swift conversation in dark mode with syntax highlighting, a copy button and pinned chats](Docs/Media/code.jpg)

## Choose search and voice providers

Use Exa, Wikipedia or your own SearXNG instance for web searches. Dictate a question on device or have a reply read aloud with a macOS voice or a local speech server.

<p align="center">
  <a href="Docs/Media/search.jpg"><img src="Docs/Media/search.jpg" width="375" alt="Web search settings for Exa, Wikipedia and a local SearXNG server"></a>
  <a href="Docs/Media/voice.jpg"><img src="Docs/Media/voice.jpg" width="375" alt="Voice settings with installed Mac voices, a local speech server option and on-device dictation"></a>
</p>

**Local** keeps generation on the Mac. **Web**, **Deep research** and **Browser** can contact outside services. The native app encrypts saved conversations and attachments using a key held in macOS Keychain. The shared inference engine manages its own cache.

[Search providers](Docs/Search.md) · [Voice](Docs/Voice.md) · [Interactive answers](Docs/Widgets.md) · [Privacy and security](SECURITY.md)

## Connect a research agent

![Agent research inbox showing a proposed policy awaiting review, with experiment context set to private](Docs/Media/research.jpg)

Choose **Agent research → Copy MCP configuration**. Add the entry to a client that supports the Model Context Protocol (MCP). An agent can explore search policies, propose a new precision mix or leave an idea for review. The app rechecks each proposal locally. After setup, you decide whether to start a live experiment and whether to apply its result.

[Read the agent guide](Docs/AgentGuide.md) · [Inspect the example client](Benchmarks/research_client.py) · [See the replication study](Docs/Auto/Studio35/Report.md)

## Inside the project

| I want to… | Start here |
| --- | --- |
| Build or troubleshoot Studio | [Getting started](Docs/GettingStarted.md) |
| Trace a chat or an experiment in Swift | [Architecture and code map](Docs/Engineering.md#start-here) |
| Reproduce the measurements | [Evidence by version](Docs/README.md#research-and-verification) |
| Change the app or add a test | [Contributing](CONTRIBUTING.md) |

<sub>Captured in the native Mac app with sample conversations. The benchmark panel shows a local simulation. The research inbox shows an inactive example. [Screenshot details](Docs/Media/README.md)</sub>

[MIT license](LICENSE) · [Third-party software and model files](THIRD_PARTY.md) · [Release notes](https://github.com/init-lunacy/0xTensor/releases/latest)
