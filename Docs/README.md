# 0xTensor documentation

[Project overview](../README.md) · [Getting started](GettingStarted.md) · [Security](../SECURITY.md) · [Contributing](../CONTRIBUTING.md)

[4.0 Beta 1](https://github.com/init-lunacy/0xTensor/releases/tag/v4.0.0-beta.1) · [Install on Mac](GettingStarted.md#install-the-mac-app) · [Verification report](Verification40.md)

## Using 0xTensor

| Goal | Guide |
| --- | --- |
| Try the simulator or set up the full Mac app | [Getting started](GettingStarted.md) |
| Find and download a model | [Hugging Face](Hub.md) · [Supported engines](EngineProviders.md) |
| Update the app, repair components or roll back | [Updates and recovery](Updates.md) · [Building a disk image](Distribution.md) |
| Choose a profile, compare models or edit weights | [Model Studio](Studio.md) |
| Run a search, interpret uncertainty or resume a trial | [Autopilot](Auto/Autopilot.md) |
| Add a compatible MCP client or check a proposal | [Agent research](AgentGuide.md) |
| Find the right network and voice settings | [Search](Search.md) · [Voice](Voice.md) |
| Show a native chart or checklist in a reply | [Interactive answers](Widgets.md) |
| Show the menu bar item or top activity indicator | [Presence](Presence.md) |
| Explore the interface | [Screenshot gallery](Media/README.md) |

## Developing Studio

Start with the [code map](Engineering.md#start-here). It traces a request from the chat window to the engine and a campaign from setup to validation. The [contributor guide](../CONTRIBUTING.md) separates checks you can run on a fresh checkout from those that need the full local installation.

- [Calibration](Calibration.md) covers model-specific inputs, checkpoint integrity and numerical verification.
- [Auto Tune](Auto/Guide.md) and [Discover](Auto/Discovery.md) describe the earlier workflows retained for comparing older experiments.
- [Dependency references](../THIRD_PARTY.md) identify pinned Swift packages and the bundled runtime and downloaded components.

## Research and verification

The reports below describe specific versions and machines. Older menu names, paths, budgets and commands reflect those builds. Use the current guides above for setup.

| Version | What the evidence covers |
| --- | --- |
| [4.0 · Local verification](Verification40.md) | Installation, component rollback, Hub transfers, packaged chat and update signing tests |
| [3.5 · Build 15](Build15.md) | Native app, local tools, regression tests and replay compatibility after refactoring |
| [3.5 · Agent research](Auto/Studio35/Report.md) | Six proposed policies, a 96-case test and a separate 480-case replication |
| [3.4 · Controlled comparisons](Auto/Studio34/Report.md) | Live M4 measurements, uncertainty and order effects |
| [3.3 · Measurements](Auto/Studio33/Report.md) | Prompt design, repeated observations and budget controls |
| [3.2 · Search](Auto/Studio32/Report.md) | Planner changes, stopping behavior and simulation limits |
| [3.1 · Optimizer Bench](Auto/Studio31/Report.md) | Known optima, paired simulations and reference strategies |
| [3.0](Auto/Studio3/Guide.md) and [2.0](Auto/Studio2/Verification.md) | Early Autopilot designs, commissioning and local measurements |
| [Earlier releases](Verification.md) | [Full grid](Auto/FullGrid/Results.md), [client comparison](Comparison.md) and [sustained generation](Sustained.md) |

Simulation results describe how well the optimizer finds and retains available gains. Live results describe particular models, prompts and hardware. A successful replay verifies the recorded decision.
