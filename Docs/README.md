# 0xTensor documentation

[Project overview](../README.md) · [Getting started](GettingStarted.md) · [Security](../SECURITY.md) · [Contributing](../CONTRIBUTING.md)

[4.0 Beta 1](https://github.com/init-lunacy/0xTensor/releases/tag/v4.0.0-beta.1) · [Install on Mac](GettingStarted.md#install-the-mac-app) · [Historical verification](../Archive/Research/README.md)

## Next release planning

[Reviewed implementation plan](ImplementationPlan.md) · [Blind review decisions](ImplementationPlan.md#6-review-decisions) · [Approved visual baseline and proposed refinements](ImplementationPlan.md#4-visual-contract-and-native-polish)

[Product scope and Studio retirement](ProductScope.md) · Archived: [Buy versus build research plan](../Archive/Research/Docs/Planning/ResearchPlan.md) · [Findings and UI fixtures](../Archive/Research/Docs/Planning/ResearchFindings.md) · [Precision Bloom visual review](../Archive/Research/Docs/Planning/InterfaceReview.md)

These guides describe the `main` branch. It adds live voice and the iPhone companion, and retires Model Studio, Auto Tune and research agents. The downloadable 4.0 Beta 1 is older, and the screenshots show that build.

## Using 0xTensor

| Goal | Guide |
| --- | --- |
| Continue a chat on iPhone in the development build | [Pairing](Continuity.md#pair) · [Access controls](Continuity.md#sharing-and-permissions) · [Recovery](Continuity.md#diagnostics) |
| Set up the Mac app or build from source | [Getting started](GettingStarted.md) |
| Find and download a model | [Hugging Face](Hub.md) · [Supported engines](EngineProviders.md) |
| Update the app, repair components or roll back | [Updates and recovery](Updates.md) · [Building a disk image](Distribution.md) |
| Talk to a model or dictate | [Live voice](Voice.md#live-voice) · [Dictation](Voice.md#dictation) |
| Choose a web search provider | [Search](Search.md) |
| Show a native chart or checklist in a reply | [Interactive answers](Widgets.md) |
| Show the menu bar item or top activity indicator | [Presence](Presence.md) |
| Explore the interface | [Screenshot gallery](Media/README.md) |

## Developing the app

The [native interface guide](Interface.md) covers appearance, shared components and the development gallery. Start with the [code map](Engineering.md#start-here), then use the [implementation plan](ImplementationPlan.md) for current ownership, switch safety and required proof. The [contributor guide](../CONTRIBUTING.md) lists routine checks.

[Dependency references](../THIRD_PARTY.md) identify pinned Swift packages, runtime components and model files. Preserve the existing library, import and selection paths when changing source ownership.

## Research and verification

The archive includes the recorded 4.0 installation, transfer and packaged-chat checks. Those results do not certify the current source.

The [research archive](../Archive/Research/README.md) preserves older Studio guides, experiment reports and tools. Their menu names, budgets and commands belong to those versions. Simulations and historical measurements do not establish current speed, model quality, physical audio or release readiness.
